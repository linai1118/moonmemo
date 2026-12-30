///|
/// 牌组健康度与掌握度分层：卡片处于哪个学习阶段、难度/稳定性如何分布、
/// 整个牌组用一个 0-100 分概括有多健康。
///
/// 与已有统计的分工：stats.mbt 的 `Deck::stats` 是基础计数
/// （总卡/掌握/到期/错题/已复习），analytics.mbt 的 `mastery_report`
/// 是掌握概览（掌握/学习/错题/未学/平均记得概率/未来到期）。
/// 本文件补三件它们没有的：
/// - 四阶段分层（新卡/学习中/复习中/已掌握，互斥且完备，
///   mastery_report 的 learning 把「刚学」和「稳步复习」混在一起）；
/// - 数值分布统计（均值/中位/四分位/极值），用于难度、稳定性、
///   间隔、可提取性，而不是只有一个平均数；
/// - 健康度评分（透明公式的启发式指数，不是 FSRS 量，定义见下）。
///
/// 健康度评分定义（0-100，越高越健康）：
/// `score = 100 * (0.6 * 阶段分 + 0.4 * 全组平均可提取性)`，其中
/// 阶段分 = (已掌握*1.0 + 复习中*0.7 + 学习中*0.35 + 新卡*0) / 总卡数，
/// 全组平均可提取性 = 已复习卡 R 之和 / 总卡数（新卡按 0 计，
/// 与 retention.mbt 的期望记住张数同源）。权重是经验选择：
/// 阶段结构占大头、当前记得概率占小头，公式完全公开可复算，
/// 不冒充任何记忆模型参数。空卡组评分为 0。

///|
/// 卡片学习阶段（互斥分层，判定顺序即优先级）：
/// - `StageNew`：从未复习（last_review_day < 0）；
/// - `StageMastered`：满足 `Card::is_mastered`（连对 >= 3 且间隔 >= 21 天）；
/// - `StageReviewing`：连对 >= 2 且间隔 >= 6 天，已进入稳定复习节奏
///   （6 天是 SM-2 第二次答对的间隔，FSRS 下亦为数日量级）；
/// - `StageLearning`：其余已复习卡（刚学、或刚遗忘被打回）。
#derive(Eq, Debug)
pub enum CardStage {
  StageNew
  StageLearning
  StageReviewing
  StageMastered
}

///|
/// 卡片当前所处阶段，定义见 `CardStage`。
/// 两个调度器共用同一口径：SM-2 与 FSRS 都维护 repetitions 与 interval，
/// FSRS 遗忘时 repetitions 清零，卡会自然从复习中跌回学习中。
pub fn Card::stage(self : Card) -> CardStage {
  if self.last_review_day < 0 {
    StageNew
  } else if self.is_mastered() {
    StageMastered
  } else if self.repetitions >= 2 && self.interval >= 6 {
    StageReviewing
  } else {
    StageLearning
  }
}

///|
/// 阶段的中文标签，用于报告渲染。
pub fn CardStage::label(self : CardStage) -> String {
  match self {
    StageNew => "新卡"
    StageLearning => "学习中"
    StageReviewing => "复习中"
    StageMastered => "已掌握"
  }
}

///|
/// 四阶段分布：各阶段张数与总卡数（四者之和恒等于 total）。
pub struct StageDistribution {
  total : Int32
  new_cards : Int32
  learning : Int32
  reviewing : Int32
  mastered : Int32
}

///|
/// 统计卡组的四阶段分布。
pub fn Deck::stage_distribution(self : Deck) -> StageDistribution {
  let mut new_cards = 0
  let mut learning = 0
  let mut reviewing = 0
  let mut mastered = 0
  for card in self.cards {
    match card.stage() {
      StageNew => new_cards = new_cards + 1
      StageLearning => learning = learning + 1
      StageReviewing => reviewing = reviewing + 1
      StageMastered => mastered = mastered + 1
    }
  }
  { total: self.cards.length(), new_cards, learning, reviewing, mastered, }
}

///|
/// 某阶段占总卡数的比例（0-1），空卡组返回 0。
pub fn StageDistribution::share(
  self : StageDistribution,
  stage : CardStage,
) -> Double {
  if self.total == 0 {
    return 0.0
  }
  let count = match stage {
    StageNew => self.new_cards
    StageLearning => self.learning
    StageReviewing => self.reviewing
    StageMastered => self.mastered
  }
  count.to_double() / self.total.to_double()
}

///|
/// 把阶段分布渲染成可读文本（百分比保留整数）。
pub fn StageDistribution::to_text(self : StageDistribution) -> String {
  "总卡 " +
  self.total.to_string() +
  "，新卡 " +
  self.new_cards.to_string() +
  "（" +
  percent_text(self.share(StageNew)) +
  "），学习中 " +
  self.learning.to_string() +
  "（" +
  percent_text(self.share(StageLearning)) +
  "），复习中 " +
  self.reviewing.to_string() +
  "（" +
  percent_text(self.share(StageReviewing)) +
  "），已掌握 " +
  self.mastered.to_string() +
  "（" +
  percent_text(self.share(StageMastered)) +
  "）"
}

///|
/// 一组数值的分布统计：个数、均值、中位、最小、最大与上下四分位。
/// 四分位采用线性插值法（与 NumPy 默认的 type-7 一致）：
/// 排序后位置 `p * (n - 1)`，落在两数之间时按比例插值。
pub struct DistributionStats {
  count : Int32
  mean : Double
  median : Double
  min : Double
  max : Double
  p25 : Double
  p75 : Double
}

///|
/// 排序后数组在分位 p（0-1）处的线性插值值，定义见 `DistributionStats`。
fn percentile_sorted(sorted : Array[Double], p : Double) -> Double {
  let n = sorted.length()
  if n == 0 {
    return 0.0
  }
  if n == 1 {
    return sorted[0]
  }
  let pos = p * (n - 1).to_double()
  let lo = pos.to_int()
  let frac = pos - lo.to_double()
  if lo + 1 >= n {
    sorted[n - 1]
  } else {
    sorted[lo] + frac * (sorted[lo + 1] - sorted[lo])
  }
}

///|
/// 计算一组数值的分布统计。空数组返回 count 为 0、其余全 0。
/// 不修改传入数组（内部复制后排序）。
pub fn distribution_stats(values : Array[Double]) -> DistributionStats {
  if values.length() == 0 {
    return {
      count: 0,
      mean: 0.0,
      median: 0.0,
      min: 0.0,
      max: 0.0,
      p25: 0.0,
      p75: 0.0,
    }
  }
  let sorted : Array[Double] = []
  let mut sum = 0.0
  for v in values {
    sorted.push(v)
    sum = sum + v
  }
  sorted.sort_by((a, b) => a.compare(b))
  {
    count: sorted.length(),
    mean: sum / sorted.length().to_double(),
    median: percentile_sorted(sorted, 0.5),
    min: sorted[0],
    max: sorted[sorted.length() - 1],
    p25: percentile_sorted(sorted, 0.25),
    p75: percentile_sorted(sorted, 0.75),
  }
}

///|
/// 四分位距（p75 - p25）：中间一半数据的跨度，反映分布离散程度，
/// 对极端值不敏感（比 max-min 稳健）。
pub fn DistributionStats::iqr(self : DistributionStats) -> Double {
  self.p75 - self.p25
}

///|
/// 稳定性分布：已复习卡的有效稳定性（天，口径见
/// `Card::effective_stability`，SM-2 卡用间隔近似）。
/// 中位稳定性可粗读为「典型一张卡多久后记得概率降到 90%」。
pub fn Deck::stability_distribution(self : Deck) -> DistributionStats {
  let values : Array[Double] = []
  for card in self.cards {
    if card.last_review_day >= 0 {
      values.push(card.effective_stability())
    }
  }
  distribution_stats(values)
}

///|
/// 难度分布：仅统计有 FSRS 难度的卡（difficulty > 0，量程 1-10）。
/// 只用 SM-2 复习的卡没有 FSRS 难度，不计入，count 会小于已复习数，
/// 这是刻意的——把 SM-2 的 ease 混进来会让量纲不可比。
pub fn Deck::difficulty_distribution(self : Deck) -> DistributionStats {
  let values : Array[Double] = []
  for card in self.cards {
    if card.difficulty > 0.0 {
      values.push(card.difficulty)
    }
  }
  distribution_stats(values)
}

///|
/// 间隔分布：已复习卡的当前复习间隔（天）。
/// 间隔中位越长，说明牌组整体越成熟、日常复习量越低。
pub fn Deck::interval_distribution(self : Deck) -> DistributionStats {
  let values : Array[Double] = []
  for card in self.cards {
    if card.last_review_day >= 0 {
      values.push(card.interval.to_double())
    }
  }
  distribution_stats(values)
}

///|
/// 可提取性分布：已复习卡在 `today` 的记得概率分布。
/// 与 retention.mbt 的 `RetentionStats`（跌破目标线计数）互补：
/// 这里看分布形状，那里看目标线。
pub fn Deck::retrievability_distribution(
  self : Deck,
  today : Int32,
) -> DistributionStats {
  let values : Array[Double] = []
  for card in self.cards {
    if card.last_review_day >= 0 {
      values.push(card.retrievability(today))
    }
  }
  distribution_stats(values)
}

///|
/// 牌组健康报告：阶段分布 + 健康度评分 + leech 张数，一页看全。
pub struct HealthReport {
  total : Int32
  new_cards : Int32
  learning : Int32
  reviewing : Int32
  mastered : Int32
  /// 已复习卡的平均可提取性（与 mastery_report 同口径），无已复习卡为 0。
  avg_retrievability : Double
  /// 健康度评分 0-100，公式见文件头。
  health_score : Double
  /// 默认阈值（8 次遗忘）下的确诊 leech 张数，细查见 leech.mbt。
  leech_count : Int32
}

///|
/// 计算牌组在 `today` 的健康报告，评分公式见文件头。
pub fn Deck::health_report(self : Deck, today : Int32) -> HealthReport {
  let stages = self.stage_distribution()
  let total = stages.total
  let mut r_sum = 0.0
  let mut reviewed = 0
  let mut leech_count = 0
  for card in self.cards {
    if card.last_review_day >= 0 {
      r_sum = r_sum + card.retrievability(today)
      reviewed = reviewed + 1
    }
    if card.is_leech(default_leech_threshold()) {
      leech_count = leech_count + 1
    }
  }
  let score = if total == 0 {
    0.0
  } else {
    let stage_score = (
        stages.mastered.to_double() * 1.0 +
        stages.reviewing.to_double() * 0.7 +
        stages.learning.to_double() * 0.35
      ) /
      total.to_double()
    let recall_share = r_sum / total.to_double()
    100.0 * (0.6 * stage_score + 0.4 * recall_share)
  }
  {
    total,
    new_cards: stages.new_cards,
    learning: stages.learning,
    reviewing: stages.reviewing,
    mastered: stages.mastered,
    avg_retrievability: if reviewed == 0 {
      0.0
    } else {
      r_sum / reviewed.to_double()
    },
    health_score: clamp_double(score, 0.0, 100.0),
    leech_count,
  }
}

///|
/// 健康度等级：A >= 85，B >= 70，C >= 55，D >= 40，其余 E。
/// 阈值是经验分档，与评分公式一样公开透明，可按需在调用方另行分档。
pub fn HealthReport::grade(self : HealthReport) -> String {
  if self.health_score >= 85.0 {
    "A"
  } else if self.health_score >= 70.0 {
    "B"
  } else if self.health_score >= 55.0 {
    "C"
  } else if self.health_score >= 40.0 {
    "D"
  } else {
    "E"
  }
}

///|
/// 把健康报告渲染成可读文本（评分取整、百分比保留整数）。
pub fn HealthReport::to_text(self : HealthReport) -> String {
  "健康度 " +
  (self.health_score + 0.5).to_int().to_string() +
  " 分（" +
  self.grade() +
  "），总卡 " +
  self.total.to_string() +
  "，新卡 " +
  self.new_cards.to_string() +
  "，学习中 " +
  self.learning.to_string() +
  "，复习中 " +
  self.reviewing.to_string() +
  "，已掌握 " +
  self.mastered.to_string() +
  "，平均记得概率 " +
  percent_text(self.avg_retrievability) +
  "，水蛭卡 " +
  self.leech_count.to_string() +
  " 张"
}
