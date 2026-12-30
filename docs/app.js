/*
 * MoonMemo Web 演示交互层。
 * 调度计算全部调用 fsrs.js（静态演示复刻，非 MoonBit 编译产物；
 * 公式对照 fsrs.mbt / sm2.mbt，核心算法以 MoonBit 库为准）。
 */
(function () {
  "use strict";
  var M = window.MoonMemoDemo;

  var DECKS = {
    "数据库": [
      ["什么是主键？", "能唯一标识一条记录的属性（或属性组），不能为空、不能重复。"],
      ["事务的四个特性（ACID）是什么？", "原子性、一致性、隔离性、持久性。"],
      ["为什么索引常用 B+ 树而不是二叉搜索树？", "B+ 树扇出大、树高低，磁盘 I/O 次数少；叶子节点链表相连，范围查询快。"],
      ["第二范式（2NF）要求什么？", "先满足 1NF，且非主属性完全依赖于候选码，消除部分函数依赖。"],
      ["脏读、不可重复读、幻读分别是什么？", "脏读：读到未提交数据；不可重复读：同一行两次读结果不同；幻读：同一条件两次查行数不同。"],
      ["内连接和左外连接的区别？", "内连接只保留两边都匹配的行；左外连接保留左表全部行，右表无匹配处补 NULL。"],
    ],
    "操作系统": [
      ["进程和线程的根本区别？", "进程是资源分配的基本单位，有独立地址空间；线程是 CPU 调度的基本单位，共享所属进程的资源。"],
      ["死锁的四个必要条件？", "互斥、请求与保持、不可剥夺、循环等待——四者同时成立才会死锁。"],
      ["分页机制解决了什么问题？", "把逻辑地址空间切成固定大小的页、物理内存切成页框，消除外部碎片，支持虚拟内存与按需调页。"],
      ["信号量 P / V 操作分别做什么？", "P（wait）：信号量减 1，小于 0 则阻塞等待；V（signal）：信号量加 1，唤醒一个等待进程。"],
      ["时间片轮转调度适合什么场景？", "分时系统：每个进程轮流用一个时间片，响应快、公平，但上下文切换有开销。"],
      ["inode 存什么、不存什么？", "存文件元数据（大小、权限、数据块指针等），不存文件名——文件名存在目录项里。"],
    ],
    "电磁学": [
      ["静电场高斯定理说什么？", "穿过任一闭合曲面的电通量等于面内总电荷除以 ε₀：∮E·dS = Q内/ε₀。"],
      ["静电场为什么是保守场？", "环路定理 ∮E·dl = 0，电场力做功与路径无关，因此可以引入电势。"],
      ["法拉第电磁感应定律的内容？", "感应电动势等于穿过回路磁通量变化率的负值：ε = -dΦ/dt，负号对应楞次定律。"],
      ["位移电流为什么要引入？", "变化的电场也能激发磁场；引入位移电流后安培环路定理对含电容的电路也成立，电荷守恒得以自洽。"],
      ["电介质极化后，束缚电荷出现在哪里？", "均匀介质内部净束缚电荷为零，只在介质表面（及不均匀处）出现面束缚电荷 σ' = P·n。"],
      ["坡印廷矢量 S = E×H 表示什么？", "电磁场能流密度：单位时间穿过单位面积的电磁能量，方向为能量传播方向。"],
    ],
  };

  var GRADE_LABELS = ["完全没印象", "没记住", "眼熟", "勉强记住", "记住", "毫不费力"];
  var RATING_NAMES = { 1: "Again", 2: "Hard", 3: "Good", 4: "Easy" };

  var els = {};
  [
    "deckTabs", "dayLabel", "nextDayBtn", "restartBtn", "progressTrack",
    "progressBar", "progressText", "cardScene", "cardInner", "cardTag",
    "cardQuestion", "cardAnswer", "ratingHint", "ratingGrid", "resultBox",
    "skipBtn", "wrongBtn", "nextBtn", "retentionRow", "retentionRange",
    "retentionVal", "curS", "curD", "curR", "curveSvg", "curveCaption",
    "statDone", "statWrong", "statQueue", "statAvg",
    "importText", "importBtn", "importMsg",
  ].forEach(function (id) { els[id] = document.getElementById(id); });

  var deckName = "数据库";
  var cards = [];
  var states = [];
  var queue = [];        // 待复习卡片下标，队首为当前卡
  var sessionIds = new Set();
  var doneIds = new Set();
  var wrongIds = new Set();
  var algorithm = "fsrs";
  var retention = 0.9;
  var today = 0;
  var flipped = false;
  var rated = false;
  var pickedGrade = -1;
  var finished = false;

  function currentId() { return queue.length ? queue[0] : -1; }

  function loadDeck(name, list) {
    deckName = name;
    cards = list.map(function (c) {
      return Array.isArray(c)
        ? { question: c[0], answer: c[1] }
        : { question: c.question, answer: c.answer };
    });
    states = cards.map(function () { return M.newCardState(); });
    queue = cards.map(function (_, i) { return i; });
    sessionIds = new Set(queue);
    doneIds = new Set();
    wrongIds = new Set();
    today = 0;
    flipped = false;
    rated = false;
    pickedGrade = -1;
    finished = cards.length === 0;
    els.resultBox.hidden = true;
    renderTabs();
    render();
  }

  function renderTabs() {
    els.deckTabs.innerHTML = "";
    Object.keys(DECKS).forEach(function (name) {
      var b = document.createElement("button");
      b.type = "button";
      b.className = "deck-tab" + (name === deckName ? " active" : "");
      b.textContent = name;
      b.setAttribute("role", "tab");
      b.setAttribute("aria-selected", name === deckName ? "true" : "false");
      b.addEventListener("click", function () { loadDeck(name, DECKS[name]); });
      els.deckTabs.appendChild(b);
    });
  }

  function previewInterval(grade) {
    var id = currentId();
    if (id < 0) return null;
    return M.review(states[id], grade, today, algorithm, retention).interval;
  }

  function renderRating() {
    els.ratingGrid.innerHTML = "";
    for (var g = 0; g <= 5; g++) {
      (function (grade) {
        var b = document.createElement("button");
        b.type = "button";
        b.className = "rate-btn" + (grade < 3 ? " low" : " high") +
          (rated && grade === pickedGrade ? " picked" : "");
        b.disabled = finished || !flipped || rated;
        var iv = finished ? null : previewInterval(grade);
        b.innerHTML =
          '<span class="score">' + grade + "</span>" +
          '<span class="label">' + GRADE_LABELS[grade] + "</span>" +
          '<span class="preview">' + (iv === null ? "—" : iv + " 天后") + "</span>";
        b.setAttribute("aria-label",
          "自评 " + grade + " 分，" + GRADE_LABELS[grade] +
          (iv === null ? "" : "，下一次复习在 " + iv + " 天后"));
        b.addEventListener("click", function () { rate(grade); });
        els.ratingGrid.appendChild(b);
      })(g);
    }
    els.ratingHint.textContent = finished
      ? "本轮已完成。可以重新开始，或导入自己的题再来一轮。"
      : rated
        ? "已记录排期。点「下一张」继续（或按 Enter）。"
        : flipped
          ? "对照答案打分；按钮下方是选它之后下一次复习的间隔预览。"
          : "翻面后才能打分；每个按钮下方是选它之后下一次复习的间隔预览。";
  }

  function currentRetrievability(state) {
    if (state.lastReviewDay < 0) return null;
    var s = state.stability > 0 ? state.stability
      : state.interval > 0 ? state.interval : 1;
    return M.retrievability(today - state.lastReviewDay, s);
  }

  function renderCurve() {
    var id = currentId();
    var svg = els.curveSvg;
    if (id < 0) { svg.innerHTML = ""; return; }
    var state = states[id];
    var isPreview = !(state.stability > 0);
    var stability = isPreview
      ? M.reviewFsrs(M.newCardState(), 4, today, retention).stability
      : state.stability;
    var interval = state.interval > 0 ? state.interval
      : M.fsrsInterval(stability, retention);
    var xMax = Math.min(120, Math.max(14, Math.ceil(interval * 1.7), Math.ceil(stability * 2.2)));
    var W = 320, H = 150, padL = 30, padR = 10, padT = 12, padB = 24;
    var iw = W - padL - padR, ih = H - padT - padB;
    function x(t) { return padL + (t / xMax) * iw; }
    function y(r) { return padT + (1 - r) * ih; }
    var pts = [];
    for (var i = 0; i <= 60; i++) {
      var t = (i / 60) * xMax;
      pts.push(x(t).toFixed(1) + "," + y(M.retrievability(t, stability)).toFixed(1));
    }
    var parts = [];
    parts.push('<line x1="' + padL + '" y1="' + y(0) + '" x2="' + (W - padR) + '" y2="' + y(0) + '" stroke="#2a3866"/>');
    parts.push('<line x1="' + padL + '" y1="' + padT + '" x2="' + padL + '" y2="' + y(0) + '" stroke="#2a3866"/>');
    [0, 0.5, 1].forEach(function (r) {
      parts.push('<text x="' + (padL - 5) + '" y="' + (y(r) + 3) + '" fill="#a7b0d4" font-size="10" text-anchor="end">' + Math.round(r * 100) + '%</text>');
    });
    parts.push('<text x="' + (W - padR) + '" y="' + (H - 6) + '" fill="#a7b0d4" font-size="10" text-anchor="end">' + xMax + ' 天</text>');
    if (algorithm === "fsrs") {
      parts.push('<line x1="' + padL + '" y1="' + y(retention) + '" x2="' + (W - padR) + '" y2="' + y(retention) + '" stroke="#ffd97a" stroke-dasharray="4 4" opacity="0.7"/>');
      parts.push('<text x="' + (padL + 4) + '" y="' + (y(retention) - 4) + '" fill="#ffd97a" font-size="10">目标 ' + Math.round(retention * 100) + '%</text>');
    }
    if (interval <= xMax) {
      parts.push('<line x1="' + x(interval) + '" y1="' + padT + '" x2="' + x(interval) + '" y2="' + y(0) + '" stroke="#4ade80" stroke-dasharray="3 3" opacity="0.8"/>');
      parts.push('<text x="' + Math.min(x(interval) + 4, W - 58) + '" y="' + (padT + 10) + '" fill="#4ade80" font-size="10">复习日 +' + interval + ' 天</text>');
      parts.push('<circle cx="' + x(interval) + '" cy="' + y(M.retrievability(interval, stability)) + '" r="3.5" fill="#4ade80"/>');
    }
    parts.push('<polyline fill="none" stroke="#8fb3ff" stroke-width="2.5" points="' + pts.join(" ") + '"/>');
    svg.innerHTML = parts.join("");
    els.curveCaption.textContent =
      "遗忘曲线 R(t, S)，S = " + stability.toFixed(2) + " 天" +
      (isPreview ? "（当前卡未复习，按评 4 分的初始稳定性预览）" : "") +
      "；横轴天数，纵轴记得的概率。";
  }

  function render() {
    var id = currentId();
    els.dayLabel.textContent = "模拟第 " + today + " 天";
    els.cardInner.classList.toggle("flipped", flipped && !finished);

    if (finished || id < 0) {
      els.cardTag.textContent = "完成";
      els.cardQuestion.textContent = "本轮完成 ✓";
      els.cardAnswer.textContent = "";
      els.curS.textContent = els.curD.textContent = els.curR.textContent = "—";
    } else {
      els.cardTag.textContent = deckName + " · 第 " + (doneIds.size + 1) + " 张";
      els.cardQuestion.textContent = cards[id].question;
      els.cardAnswer.textContent = cards[id].answer;
      var st = states[id];
      if (algorithm === "fsrs") {
        els.curS.previousElementSibling.textContent = "当前卡稳定性 S";
        els.curD.previousElementSibling.textContent = "当前卡难度 D";
        els.curS.textContent = st.stability > 0 ? st.stability.toFixed(2) + " 天" : "未复习";
        els.curD.textContent = st.difficulty > 0 ? st.difficulty.toFixed(2) : "未复习";
      } else {
        els.curS.previousElementSibling.textContent = "当前卡间隔";
        els.curD.previousElementSibling.textContent = "难度系数 ease";
        els.curS.textContent = st.interval > 0 ? st.interval + " 天" : "未复习";
        els.curD.textContent = st.ease.toFixed(2);
      }
      var r = currentRetrievability(st);
      els.curR.textContent = r === null ? "未复习" : Math.round(r * 100) + "%";
    }

    var total = sessionIds.size;
    var pct = total ? Math.round((doneIds.size / total) * 100) : 0;
    els.progressBar.style.width = pct + "%";
    els.progressTrack.setAttribute("aria-valuenow", String(pct));
    els.progressText.textContent = doneIds.size + " / " + total;

    els.statDone.textContent = String(doneIds.size);
    els.statWrong.textContent = String(wrongIds.size);
    els.statQueue.textContent = String(queue.length);
    if (doneIds.size) {
      var sum = 0;
      doneIds.forEach(function (i) { sum += states[i].interval; });
      els.statAvg.textContent = (sum / doneIds.size).toFixed(1) + " 天";
    } else {
      els.statAvg.textContent = "—";
    }

    els.nextBtn.disabled = !rated || finished;
    els.skipBtn.disabled = finished || rated || queue.length < 2;
    els.wrongBtn.disabled = wrongIds.size === 0;
    els.wrongBtn.textContent = "只练错题（" + wrongIds.size + "）";
    els.retentionRow.style.opacity = algorithm === "fsrs" ? "1" : "0.45";
    els.retentionRange.disabled = algorithm !== "fsrs";

    renderRating();
    renderCurve();
  }

  function rate(grade) {
    var id = currentId();
    if (id < 0 || finished || !flipped || rated) return;
    var before = states[id];
    var after = M.review(before, grade, today, algorithm, retention);
    states[id] = after;
    rated = true;
    pickedGrade = grade;
    if (grade < 3) wrongIds.add(id);

    var msg;
    if (algorithm === "fsrs") {
      msg = "自评 " + grade + " 分（FSRS " + RATING_NAMES[M.fsrsRating(grade)] + "）：" +
        "稳定性 S " + (before.stability > 0 ? before.stability.toFixed(2) : "—") +
        " → " + after.stability.toFixed(2) + " 天，难度 D = " + after.difficulty.toFixed(2) +
        "，下一次复习排在 " + after.interval + " 天后（模拟第 " + after.dueDay + " 天）。";
    } else {
      msg = "自评 " + grade + " 分（SM-2）：间隔 " + after.interval + " 天，ease = " +
        after.ease.toFixed(2) + "，下一次复习排在模拟第 " + after.dueDay + " 天。";
    }
    if (grade < 3) msg += "这张进了错题本，本轮稍后还会再出现。";
    els.resultBox.textContent = msg;
    els.resultBox.className = "result" + (grade < 3 ? " wrong" : "");
    els.resultBox.hidden = false;
    render();
  }

  function next() {
    if (!rated || finished) return;
    var id = queue.shift();
    if (pickedGrade < 3) {
      queue.push(id); // 错题本轮重练
    } else {
      doneIds.add(id);
      wrongIds.delete(id);
    }
    flipped = false;
    rated = false;
    pickedGrade = -1;
    els.resultBox.hidden = true;
    if (queue.length === 0) {
      finished = true;
      els.resultBox.textContent =
        "本轮 " + sessionIds.size + " 张全部完成" +
        (wrongIds.size ? "，仍有 " + wrongIds.size + " 张在错题本。" : "，错题本已清空。") +
        "可以点「重新开始」，或推进模拟天数后重练看间隔如何变长。";
      els.resultBox.className = "result";
      els.resultBox.hidden = false;
    }
    render();
  }

  els.cardScene.addEventListener("click", function () {
    if (finished) return;
    flipped = !flipped;
    render();
  });
  els.nextBtn.addEventListener("click", next);
  els.skipBtn.addEventListener("click", function () {
    if (finished || rated || queue.length < 2) return;
    queue.push(queue.shift());
    flipped = false;
    els.resultBox.hidden = true;
    render();
  });
  els.wrongBtn.addEventListener("click", function () {
    if (!wrongIds.size) return;
    queue = Array.from(wrongIds);
    sessionIds = new Set(queue);
    doneIds = new Set();
    flipped = false;
    rated = false;
    pickedGrade = -1;
    finished = false;
    els.resultBox.hidden = true;
    render();
  });
  els.restartBtn.addEventListener("click", function () {
    loadDeck(deckName, DECKS[deckName] || cards);
  });
  els.nextDayBtn.addEventListener("click", function () {
    today += 1;
    render();
  });

  document.querySelectorAll(".seg").forEach(function (btn) {
    btn.addEventListener("click", function () {
      if (btn.dataset.algo === algorithm) return;
      algorithm = btn.dataset.algo;
      document.querySelectorAll(".seg").forEach(function (b) {
        b.classList.toggle("active", b === btn);
      });
      // 切换算法后重置本副卡，便于公平对比两种排期
      loadDeck(deckName, DECKS[deckName] || cards);
      els.resultBox.textContent =
        "已切换到 " + (algorithm === "fsrs" ? "FSRS-4.5" : "SM-2") +
        "，卡组已重置，重新打分即可对比间隔。";
      els.resultBox.className = "result";
      els.resultBox.hidden = false;
    });
  });

  els.retentionRange.addEventListener("input", function () {
    retention = Number(els.retentionRange.value) / 100;
    els.retentionVal.textContent = els.retentionRange.value + "%";
    render();
  });

  els.importBtn.addEventListener("click", function () {
    var parsed = M.parseCards(els.importText.value);
    if (!parsed.length) {
      els.importMsg.textContent =
        "没解析出卡片：请确认每张卡都有 Q:/问： 和 A:/答：，且答案不为空。";
      return;
    }
    DECKS["我的卡组"] = parsed;
    els.importMsg.textContent = "已生成 " + parsed.length + " 张卡，开始抽卡。";
    loadDeck("我的卡组", parsed);
    document.querySelector(".stage").scrollIntoView({ behavior: "smooth", block: "start" });
  });

  document.addEventListener("keydown", function (e) {
    var tag = (e.target && e.target.tagName) || "";
    if (tag === "TEXTAREA" || tag === "INPUT") return;
    if (e.code === "Space" && tag !== "BUTTON") {
      e.preventDefault();
      if (!finished) { flipped = !flipped; render(); }
    } else if (/^[0-5]$/.test(e.key)) {
      rate(Number(e.key));
    } else if (e.key === "Enter" && rated) {
      next();
    }
  });

  loadDeck(deckName, DECKS[deckName]);
})();
