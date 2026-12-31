/*
 * MoonMemo Web 演示 —— 调度算法复刻（静态演示，非 MoonBit 编译产物）
 *
 * 本文件是为 GitHub Pages 静态演示而写的 JavaScript 复刻，
 * 公式与权重逐行对照仓库根目录的 fsrs.mbt / sm2.mbt / parser.mbt：
 *   - FSRS-4.5 默认权重 w0..w16、grade 0-5 -> rating 1-4 的映射
 *   - 初始难度 D0(G) = w4 - (G - 3) * w5（Good = 5.1618）
 *   - 难度更新向 D0(3) 均值回归（FSRS-4.5 形式，无 FSRS-5 阻尼）
 *   - 可提取性 R(t,S) = (1 + 19/81 * t/S)^(-1/2)
 *   - 间隔换算、[1, 365] 天截断、遗忘后稳定性下限 0.1
 *   - SM-2：间隔 1 -> 6 -> interval * ease，ease 下限 1.3
 *
 * 核心算法以 MoonBit 库为准；如两者出现差异，以 .mbt 源码为准。
 * 本文件无依赖，可在浏览器与 Node 中直接运行（Node 验证见 docs/README.md）。
 */
(function (global) {
  "use strict";

  var FSRS_WEIGHTS = [
    0.4872, 1.4003, 3.7145, 13.8206, 5.1618, 1.2298, 0.8975, 0.031,
    1.6474, 0.1367, 1.0461, 2.1072, 0.0793, 0.3246, 1.587, 0.2272, 2.8755,
  ];

  function clamp(x, lo, hi) {
    return x < lo ? lo : x > hi ? hi : x;
  }

  function clampGrade(grade) {
    grade = Math.trunc(grade);
    return grade < 0 ? 0 : grade > 5 ? 5 : grade;
  }

  /* grade 0-5 映射到 FSRS 评分 1-4（对照 fsrs_rating） */
  function fsrsRating(grade) {
    var g = clampGrade(grade);
    if (g <= 2) return 1; // Again（<3 分算答错，与 SM-2 同口径）
    if (g === 3) return 2; // Hard
    if (g === 4) return 3; // Good
    return 4; // Easy
  }

  /* 可提取性：距上次复习 elapsed 天后仍记得的概率（对照 retrievability） */
  function retrievability(elapsed, stability) {
    if (stability <= 0) return 0;
    if (elapsed <= 0) return 1;
    return Math.pow(1 + (19 / 81) * (elapsed / stability), -0.5);
  }

  /* 目标保持率下由稳定性换算间隔天数（对照 fsrs_interval） */
  function fsrsInterval(stability, retention) {
    var r = clamp(retention, 0.7, 0.97);
    var days = stability * (81 / 19) * (Math.pow(r, -2) - 1);
    var rounded = Math.trunc(days + 0.5);
    if (rounded < 1) return 1;
    if (rounded > 365) return 365;
    return rounded;
  }

  /* FSRS-4.5 初始难度（对照 fsrs_initial_difficulty） */
  function fsrsInitialDifficulty(rating) {
    var w = FSRS_WEIGHTS;
    return clamp(w[4] - (rating - 3) * w[5], 1, 10);
  }

  function newCardState() {
    return {
      repetitions: 0,
      interval: 0,
      ease: 2.5,
      dueDay: 0,
      lapses: 0,
      lastGrade: -1,
      stability: 0,
      difficulty: 0,
      lastReviewDay: -1,
    };
  }

  /*
   * FSRS 复习：输入旧状态，返回新状态（不修改入参，便于按钮间隔预览）。
   * 逻辑对照 Card::review_fsrs。
   */
  function reviewFsrs(state, grade, today, retention) {
    var w = FSRS_WEIGHTS;
    var s = Object.assign({}, state);
    var rating = fsrsRating(grade);
    s.lastGrade = clampGrade(grade);

    if (s.stability <= 0) {
      // 首次复习：初始稳定性与难度
      s.stability = w[rating - 1];
      s.difficulty = fsrsInitialDifficulty(rating);
      if (rating === 1) { s.lapses += 1; s.repetitions = 0; } else { s.repetitions += 1; }
    } else {
      var elapsed = s.lastReviewDay < 0 ? 0 : today - s.lastReviewDay;
      var r = retrievability(elapsed, s.stability);
      // FSRS-4.5 难度更新：向 D0(3) 均值回归
      var meanTarget = fsrsInitialDifficulty(3);
      s.difficulty = clamp(
        w[7] * meanTarget +
          (1 - w[7]) * (s.difficulty - w[6] * (rating - 3)),
        1,
        10
      );
      if (rating === 1) {
        // 遗忘后稳定性
        var sFail =
          w[11] *
          Math.pow(s.difficulty, -w[12]) *
          (Math.pow(s.stability + 1, w[13]) - 1) *
          Math.exp(w[14] * (1 - r));
        s.stability = sFail < s.stability ? sFail : s.stability;
        if (s.stability < 0.1) s.stability = 0.1;
        s.lapses += 1;
        s.repetitions = 0;
      } else {
        // 成功回忆后稳定性增长；Hard 惩罚、Easy 奖励
        var hardPenalty = rating === 2 ? w[15] : 1;
        var easyBonus = rating === 4 ? w[16] : 1;
        var growth =
          Math.exp(w[8]) *
          (11 - s.difficulty) *
          Math.pow(s.stability, -w[9]) *
          (Math.exp(w[10] * (1 - r)) - 1) *
          hardPenalty *
          easyBonus;
        s.stability = s.stability * (1 + growth);
        s.repetitions += 1;
      }
    }
    s.interval = fsrsInterval(s.stability, retention);
    s.dueDay = today + s.interval;
    s.lastReviewDay = today;
    return s;
  }

  /* SM-2 复习：返回新状态，逻辑对照 Card::review（sm2.mbt） */
  function reviewSm2(state, grade, today) {
    var s = Object.assign({}, state);
    var g = clampGrade(grade);
    s.lastGrade = g;
    s.lastReviewDay = today;
    if (g < 3) {
      s.repetitions = 0;
      s.interval = 1;
      s.lapses += 1;
    } else {
      s.repetitions += 1;
      if (s.repetitions === 1) s.interval = 1;
      else if (s.repetitions === 2) s.interval = 6;
      else s.interval = Math.trunc(s.interval * s.ease);
      if (s.interval < 1) s.interval = 1;
      if (s.interval > 365) s.interval = 365;
    }
    var q = 5 - g;
    var newEase = s.ease + (0.1 - q * (0.08 + q * 0.02));
    s.ease = newEase < 1.3 ? 1.3 : newEase;
    s.dueDay = today + s.interval;
    return s;
  }

  function review(state, grade, today, algorithm, retention) {
    return algorithm === "sm2"
      ? reviewSm2(state, grade, today)
      : reviewFsrs(state, grade, today, retention);
  }

  /*
   * 问答文本导入解析（对照 README 的导入格式与 parser.mbt 规则）：
   * 问题行 Q: / Q： / 问： / 问:，答案行 A: / A： / 答： / 答:，
   * 多行续行追加到当前部分，--- 与空行忽略，无答案的卡片丢弃。
   */
  function parseCards(text) {
    var cards = [];
    var current = null;
    var mode = null; // "q" | "a" | null
    function flush() {
      if (current && current.question.trim() && current.answer.trim()) {
        cards.push({
          question: current.question.trim(),
          answer: current.answer.trim(),
        });
      }
      current = null;
      mode = null;
    }
    String(text)
      .split(/\r?\n/)
      .forEach(function (raw) {
        var line = raw.trim();
        if (!line || line === "---") return;
        var q = line.match(/^(?:Q|问)\s*[:：]\s*(.*)$/i);
        var a = line.match(/^(?:A|答)\s*[:：]\s*(.*)$/i);
        if (q) {
          flush();
          current = { question: q[1], answer: "" };
          mode = "q";
        } else if (a && current) {
          current.answer = a[1];
          mode = "a";
        } else if (current && mode === "q") {
          current.question += "\n" + line;
        } else if (current && mode === "a") {
          current.answer += "\n" + line;
        }
      });
    flush();
    return cards;
  }

  var api = {
    FSRS_WEIGHTS: FSRS_WEIGHTS,
    clampGrade: clampGrade,
    fsrsRating: fsrsRating,
    retrievability: retrievability,
    fsrsInterval: fsrsInterval,
    fsrsInitialDifficulty: fsrsInitialDifficulty,
    newCardState: newCardState,
    reviewFsrs: reviewFsrs,
    reviewSm2: reviewSm2,
    review: review,
    parseCards: parseCards,
  };

  if (typeof module !== "undefined" && module.exports) {
    module.exports = api;
  }
  global.MoonMemoDemo = api;
})(typeof window !== "undefined" ? window : globalThis);
