///|
/// 遗忘曲线分析：把 FSRS 的可提取性公式反过来用，回答「什么时候复习最划算」。
///
/// 背景公式（fsrs.mbt，与 FSRS-4.5 一致，本文件不改任何核心参数）：
/// 可提取性 `R(t, S) = (1 + 19/81 * t/S)^(-1/2)`，其中 `t` 为距上次复习的
/// 天数，`S` 为稳定性（回忆概率衰减到 90% 所需天数，即 `R(S, S) = 0.9`）。
///
/// 本文件做三件事，均为已有 API 没有的：
/// - 曲线采样：给定稳定性，在任意一组天数上取 R 值（画遗忘曲线用）；
/// - 反解时机：R 降到目标保持率需要多少天（`fsrs_interval` 给的是取整、
///   钳制到 [1, 365] 的排期整数，这里给未取整的精确天数，且支持
///   「从今天起还剩几天」「哪一天是最佳复习日」）；
/// - 卡组级汇总：平均遗忘曲线、期望记住张数、中位数可提取性、
///   以及「还没跌破目标、但即将跌破」的预警名单（`Deck::at_risk`
///   只列已经跌破阈值的卡，这里补上跌破之前的那一段）。

///|
/// 遗忘曲线上的一个采样点：距上次复习 `day` 天时，可提取性为
/// `retrievability`（0-1）。`day` 用 Double 是为了支持半天级采样。
pub struct CurvePoint {
  day : Double
  retrievability : Double
}

///|
/// 遗忘曲线采样：对 `days` 中每个天数计算 `R(day, stability)`，
/// 结果与输入同序、同长。`stability <= 0`（未建立记忆）时每点 R 均为 0；
/// `day <= 0` 时 R 为 1（刚复习完）。公式见文件头。
pub fn forgetting_curve(
  stability : Double,
  days : Array[Double],
) -> Array[CurvePoint] {
  let points : Array[CurvePoint] = []
  for day in days {
    points.push({ day, retrievability: retrievability(day, stability), })
  }
  points
}

///|
/// 等距遗忘曲线采样：在 `[0, horizon_days]` 上均匀取 `samples` 个点
/// （含两端），适合直接喂给绘图。`samples <= 1` 时只返回第 0 天一个点；
/// `horizon_days < 0` 按 0 处理。
pub fn forgetting_curve_even(
  stability : Double,
  horizon_days : Double,
  samples : Int32,
) -> Array[CurvePoint] {
  let horizon = if horizon_days < 0.0 { 0.0 } else { horizon_days }
  if samples <= 1 {
    return [{ day: 0.0, retrievability: retrievability(0.0, stability), }]
  }
  let points : Array[CurvePoint] = []
  for i in 0..<samples {
    let day = horizon * i.to_double() / (samples - 1).to_double()
    points.push({ day, retrievability: retrievability(day, stability), })
  }
  points
}

///|
/// 反解遗忘曲线：稳定性为 `stability` 时，可提取性降到 `target`
/// 需要多少天（未取整的精确值）。
///
/// 由 `R = (1 + 19/81 * t/S)^(-1/2)` 解出
/// `t = S * 81/19 * (target^(-2) - 1)`。校验：`target = 0.9` 时
/// `t = S * 81/19 * (100/81 - 1) = S`，与稳定性的定义一致。
///
/// 边界约定：`stability <= 0` 或 `target <= 0`（R 只能渐近 0，
/// 有限天内永不达到）返回 -1.0 表示无解；`target >= 1` 返回 0.0
/// （复习完当下 R 即为 1）。与 `fsrs_interval` 的区别：那个函数面向
/// 排期，目标保持率钳制在 [0.7, 0.97]、结果取整并钳制在 [1, 365] 天；
/// 这里面向分析，不钳制、不取整。
pub fn days_to_retention(stability : Double, target : Double) -> Double {
  if stability <= 0.0 || target <= 0.0 {
    return -1.0
  }
  if target >= 1.0 {
    return 0.0
  }
  stability * 81.0 / 19.0 * (@math.pow(target, -2.0) - 1.0)
}

///|
/// 记忆半衰期：可提取性降到 50% 所需天数。
/// 由反解公式得 `S * 81/19 * (0.5^(-2) - 1) = S * 243/19 ≈ 12.79 * S`，
/// 即半衰期约为稳定性的 12.8 倍——FSRS 的幂律遗忘曲线尾巴很长，
/// 降到 90% 只要 S 天，降到 50% 却要近 13 倍时间。
/// `stability <= 0` 返回 -1.0。
pub fn retention_half_life(stability : Double) -> Double {
  days_to_retention(stability, 0.5)
}

///|
/// 卡片的有效稳定性（天）：FSRS 复习过的卡用其 `stability`；
/// 只用 SM-2 复习过的卡没有稳定性，用当前间隔近似（与
/// `Card::retrievability` 内部的回退口径完全一致，抽出来供分析复用）；
/// 从未复习过的卡返回 0.0，表示尚无记忆痕迹。
pub fn Card::effective_stability(self : Card) -> Double {
  if self.last_review_day < 0 {
    0.0
  } else if self.stability > 0.0 {
    self.stability
  } else if self.interval > 0 {
    self.interval.to_double()
  } else {
    1.0
  }
}

///|
/// 从 `today` 起再过多少天，这张卡的可提取性会降到 `target`。
/// 结果为负表示已经跌破目标（绝对值是跌破了多少天）；
/// 从未复习过、或 `target <= 0`（无解）时返回 None。
/// 定义：`days_to_retention(有效稳定性, target) - (today - 上次复习日)`。
pub fn Card::days_until_retention(
  self : Card,
  today : Int32,
  target : Double,
) -> Double? {
  if self.last_review_day < 0 {
    return None
  }
  let total = days_to_retention(self.effective_stability(), target)
  if total < 0.0 {
    return None
  }
  Some(total - (today - self.last_review_day).to_double())
}

///|
/// 最佳复习日：可提取性恰好降到 `target` 的那一天（向上取整到整天，
/// 保证到那天复习时 R 不高于目标太多、又不至于提前浪费）。
/// 返回的是与 `due_day` 同一坐标系的天序号；从未复习过或
/// `target <= 0` 时返回 None。注意这与调度器排的 `due_day` 可能不同：
/// `due_day` 是上次复习时按当时的目标保持率排的，这里是按现在给定的
/// `target` 重新反解的分析值，不改动卡片状态。
pub fn Card::optimal_review_day(self : Card, target : Double) -> Int32? {
  if self.last_review_day < 0 {
    return None
  }
  let total = days_to_retention(self.effective_stability(), target)
  if total < 0.0 {
    return None
  }
  let whole = total.to_int()
  let ceil_days = if total > whole.to_double() { whole + 1 } else { whole }
  Some(self.last_review_day + ceil_days)
}

///|
/// 卡组平均遗忘曲线：对每个偏移天数 `offset`，计算全部已复习卡片在
/// `today + offset` 的平均可提取性。未复习的卡不计入平均（它们没有
/// 记忆曲线，计入会把曲线整体拉低且与 `mastery_report` 的
/// `avg_retrievability` 口径不一致）；一张已复习卡都没有时每点为 0。
/// `offset` 可以为负（回看过去的平均记得概率）。
pub fn Deck::average_retention_curve(
  self : Deck,
  today : Int32,
  offsets : Array[Int32],
) -> Array[CurvePoint] {
  let points : Array[CurvePoint] = []
  for offset in offsets {
    let mut sum = 0.0
    let mut count = 0
    for card in self.cards {
      if card.last_review_day >= 0 {
        sum = sum + card.retrievability(today + offset)
        count = count + 1
      }
    }
    points.push({
      day: offset.to_double(),
      retrievability: if count == 0 {
        0.0
      } else {
        sum / count.to_double()
      },
    })
  }
  points
}

///|
/// 期望记住张数：全部已复习卡片可提取性之和。
/// 每张卡的 R 是「记得的概率」，求和即期望意义下现在能想起来的张数
/// （期望的线性性，不要求各卡独立）。未复习的卡贡献 0。
/// 例：100 张卡平均 R 为 0.85，则期望记住 85 张。
pub fn Deck::expected_recall_count(self : Deck, today : Int32) -> Double {
  let mut sum = 0.0
  for card in self.cards {
    if card.last_review_day >= 0 {
      sum = sum + card.retrievability(today)
    }
  }
  sum
}

///|
/// 中位数可提取性：已复习卡片 R 的中位数（偶数张取中间两数平均）。
/// 与 `mastery_report` 的平均值互补：少数烂卡会把平均拉得很低，
/// 中位数反映「典型一张卡」的记得概率。无已复习卡时返回 0.0。
pub fn Deck::median_retrievability(self : Deck, today : Int32) -> Double {
  let values : Array[Double] = []
  for card in self.cards {
    if card.last_review_day >= 0 {
      values.push(card.retrievability(today))
    }
  }
  if values.length() == 0 {
    return 0.0
  }
  values.sort_by((a, b) => a.compare(b))
  let mid = values.length() / 2
  if values.length() % 2 == 1 {
    values[mid]
  } else {
    (values[mid - 1] + values[mid]) / 2.0
  }
}

///|
/// 即将跌破目标的预警名单：今天 R 还不低于 `target`、但会在
/// `within_days` 天内跌破的卡，按跌破时刻从早到晚排序。
/// 与 `Deck::at_risk`（已经跌破阈值的抢救名单）互补：
/// 这里是「这几天内排进复习计划还来得及」的那批。
/// `within_days < 0` 时返回空数组。
pub fn Deck::cards_crossing_retention(
  self : Deck,
  today : Int32,
  within_days : Double,
  target : Double,
) -> Array[Card] {
  let crossing : Array[Card] = []
  if within_days < 0.0 {
    return crossing
  }
  for card in self.cards {
    match card.days_until_retention(today, target) {
      Some(remaining) =>
        if remaining >= 0.0 && remaining <= within_days {
          crossing.push(card)
        }
      None => ()
    }
  }
  crossing.sort_by((a, b) => {
    let ra = match a.days_until_retention(today, target) {
      Some(v) => v
      None => 0.0
    }
    let rb = match b.days_until_retention(today, target) {
      Some(v) => v
      None => 0.0
    }
    ra.compare(rb)
  })
  crossing
}

///|
/// 卡组保留率统计（某一时刻的截面）：已复习卡数、平均/中位可提取性，
/// 以及跌破 90% / 80% / 70% 三条常用目标线的张数。
/// 注意这是「模型预测的记得概率」分布，不是实测保留率——
/// 实测保留率需要完整的复习历史日志，当前 Card 只存最近一次评分，
/// 代理指标见 grades.mbt 的 `GradeDistribution::pass_rate`。
pub struct RetentionStats {
  reviewed : Int32
  avg_retrievability : Double
  median_retrievability : Double
  below_90 : Int32
  below_80 : Int32
  below_70 : Int32
}

///|
/// 计算卡组在 `today` 的保留率统计，口径见 `RetentionStats`。
pub fn Deck::retention_stats(self : Deck, today : Int32) -> RetentionStats {
  let mut reviewed = 0
  let mut sum = 0.0
  let mut below_90 = 0
  let mut below_80 = 0
  let mut below_70 = 0
  for card in self.cards {
    if card.last_review_day >= 0 {
      let r = card.retrievability(today)
      reviewed = reviewed + 1
      sum = sum + r
      if r < 0.9 {
        below_90 = below_90 + 1
      }
      if r < 0.8 {
        below_80 = below_80 + 1
      }
      if r < 0.7 {
        below_70 = below_70 + 1
      }
    }
  }
  {
    reviewed,
    avg_retrievability: if reviewed == 0 {
      0.0
    } else {
      sum / reviewed.to_double()
    },
    median_retrievability: self.median_retrievability(today),
    below_90,
    below_80,
    below_70,
  }
}

///|
/// 跌破 90% 目标线的卡占已复习卡的比例（0-1），无已复习卡返回 0。
/// 90% 是 FSRS 默认目标保持率，这个比例高说明积压复习严重。
pub fn RetentionStats::below_90_rate(self : RetentionStats) -> Double {
  if self.reviewed == 0 {
    0.0
  } else {
    self.below_90.to_double() / self.reviewed.to_double()
  }
}

///|
/// 把保留率统计渲染成可读文本（百分比保留整数）。
pub fn RetentionStats::to_text(self : RetentionStats) -> String {
  "已复习 " +
  self.reviewed.to_string() +
  " 张，平均记得概率 " +
  percent_text(self.avg_retrievability) +
  "，中位 " +
  percent_text(self.median_retrievability) +
  "，跌破90% " +
  self.below_90.to_string() +
  " 张，跌破80% " +
  self.below_80.to_string() +
  " 张，跌破70% " +
  self.below_70.to_string() +
  " 张"
}
