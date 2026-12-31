///|
/// FSRS 记忆算法（与 SM-2 并列可选的第二套调度器）。
///
/// 出处：FSRS（Free Spaced Repetition Scheduler）由 Jarrett Ye 等人提出，
/// 2023 年起成为 Anki 内置调度器。本实现采用 FSRS-4.5 的公开公式与
/// 默认权重（w0..w16），三状态模型：
/// - `stability`（S）：记忆稳定性，回忆概率衰减到 90% 所需天数
/// - `difficulty`（D）：卡片难度，1-10
/// - 可提取性 R(t,S) = (1 + 19/81 * t/S)^(-1/2)，t 为距上次复习天数
///
/// 自评 grade 0-5 映射到 FSRS 四档评分，与 SM-2「grade < 3 为遗忘」
/// 同一口径：0-2 -> Again(1)，3 -> Hard(2)，4 -> Good(3)，5 -> Easy(4)。
/// 即 1、2 分都算答错（计 lapse、进错题本），3 分勉强记住为 Hard。

///|
fn fsrs_weights() -> Array[Double] {
  [
    0.4872, 1.4003, 3.7145, 13.8206, 5.1618, 1.2298, 0.8975, 0.031, 1.6474, 0.1367,
    1.0461, 2.1072, 0.0793, 0.3246, 1.587, 0.2272, 2.8755,
  ]
}

///|
fn clamp_double(x : Double, lo : Double, hi : Double) -> Double {
  if x < lo {
    lo
  } else if x > hi {
    hi
  } else {
    x
  }
}

///|
/// grade 0-5 映射到 FSRS 评分 1-4。
pub fn fsrs_rating(grade : Int32) -> Int32 {
  let g = if grade < 0 { 0 } else if grade > 5 { 5 } else { grade }
  if g <= 2 {
    1
  } else if g == 3 {
    2
  } else if g == 4 {
    3
  } else {
    4
  }
}

///|
/// 可提取性：距上次复习 `elapsed` 天后仍记得的概率（0-1）。
pub fn retrievability(elapsed : Double, stability : Double) -> Double {
  if stability <= 0.0 {
    return 0.0
  }
  if elapsed <= 0.0 {
    return 1.0
  }
  @math.pow(1.0 + 19.0 / 81.0 * elapsed / stability, -0.5)
}

///|
/// 目标保持率下由稳定性换算复习间隔（天，至少 1 天、上限 365 天）。
/// 上限防止稳定性极大时一次排到几十年后（期末复习场景无意义）。
pub fn fsrs_interval(stability : Double, retention : Double) -> Int32 {
  let r = clamp_double(retention, 0.7, 0.97)
  let days = stability * 81.0 / 19.0 * (@math.pow(r, -2.0) - 1.0)
  let rounded = (days + 0.5).to_int()
  if rounded < 1 {
    1
  } else if rounded > 365 {
    365
  } else {
    rounded
  }
}

///|
/// FSRS-4.5 初始难度 D0(G) = w4 - (G - 3) * w5，clamp 到 [1, 10]。
/// 默认权重下 Good(G=3) 为 w4 = 5.1618；Again/Hard/Easy 分别为
/// 7.6214 / 6.3916 / 3.9320。注意不要用 FSRS-5 的 exp 形式配 4.5 权重，
/// 那会把 Good 初始难度算成负数并 clamp 为 1。
fn fsrs_initial_difficulty(rating : Int32) -> Double {
  let w = fsrs_weights()
  clamp_double(w[4] - (rating - 3).to_double() * w[5], 1.0, 10.0)
}

///|
/// 用 FSRS 复习一张卡片：更新稳定性/难度并排下次到期日。
/// `retention` 为目标保持率（默认建议 0.9）。
pub fn Card::review_fsrs(
  self : Card,
  grade : Int32,
  today : Int32,
  retention : Double,
) -> Unit {
  let w = fsrs_weights()
  let rating = fsrs_rating(grade)
  self.last_grade = if grade < 0 { 0 } else if grade > 5 { 5 } else { grade }
  if self.stability <= 0.0 {
    // 首次复习：初始稳定性与难度
    self.stability = w[rating - 1]
    self.difficulty = fsrs_initial_difficulty(rating)
    if rating == 1 {
      self.lapses = self.lapses + 1
      self.repetitions = 0
    } else {
      // 首次成功复习也计一次连续答对，与 SM-2 口径一致
      self.repetitions = self.repetitions + 1
    }
  } else {
    let elapsed = if self.last_review_day < 0 {
      0.0
    } else {
      (today - self.last_review_day).to_double()
    }
    let r = retrievability(elapsed, self.stability)
    // FSRS-4.5 难度更新：D' = w7*D0(3) + (1-w7)*(D - w6*(G-3))。
    // 均值回归目标是 D0(3)（FSRS-5 改为 D0(4)）；4.5 无 (10-D)/9
    // 阻尼因子，该阻尼是 FSRS-5 的改动，不要混用。
    let mean_target = fsrs_initial_difficulty(3)
    self.difficulty = clamp_double(
      w[7] * mean_target +
      (1.0 - w[7]) * (self.difficulty - w[6] * (rating - 3).to_double()),
      1.0,
      10.0,
    )
    if rating == 1 {
      // 遗忘后稳定性
      let s_fail = w[11] *
        @math.pow(self.difficulty, -w[12]) *
        (@math.pow(self.stability + 1.0, w[13]) - 1.0) *
        @math.exp(w[14] * (1.0 - r))
      self.stability = if s_fail < self.stability {
        s_fail
      } else {
        self.stability
      }
      if self.stability < 0.1 {
        self.stability = 0.1
      }
      self.lapses = self.lapses + 1
      self.repetitions = 0
    } else {
      // 成功回忆后稳定性增长；Hard 有惩罚系数，Easy 有奖励系数
      let hard_penalty = if rating == 2 { w[15] } else { 1.0 }
      let easy_bonus = if rating == 4 { w[16] } else { 1.0 }
      let growth = @math.exp(w[8]) *
        (11.0 - self.difficulty) *
        @math.pow(self.stability, -w[9]) *
        (@math.exp(w[10] * (1.0 - r)) - 1.0) *
        hard_penalty *
        easy_bonus
      self.stability = self.stability * (1.0 + growth)
      self.repetitions = self.repetitions + 1
    }
  }
  self.interval = fsrs_interval(self.stability, retention)
  self.due_day = today + self.interval
  self.last_review_day = today
}

///|
/// 卡片在 `today` 的可提取性（记得概率）。
/// 未用 FSRS 复习过的卡片用 SM-2 间隔近似稳定性；从未复习返回 0。
pub fn Card::retrievability(self : Card, today : Int32) -> Double {
  if self.last_review_day < 0 {
    return 0.0
  }
  let elapsed = (today - self.last_review_day).to_double()
  let s = if self.stability > 0.0 {
    self.stability
  } else if self.interval > 0 {
    self.interval.to_double()
  } else {
    1.0
  }
  retrievability(elapsed, s)
}
