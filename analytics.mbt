///|
/// 学习分析：基于每张卡片的稳定性/间隔，预测遗忘与未来复习量。
///
/// 与纯调度引擎不同，这里分析的是「内容卡组」整体：
/// 哪些题快忘了、未来一周/一月每天要复习多少、掌握度如何。

///|
/// 未来 `days` 天每天到期卡数（第 0 项为今天，含已逾期积压）。
pub fn Deck::forecast(self : Deck, today : Int32, days : Int32) -> Array[Int32] {
  let n = if days < 1 { 1 } else { days }
  let counts : Array[Int32] = []
  for _ in 0..<n {
    counts.push(0)
  }
  for card in self.cards {
    let offset = card.due_day - today
    if offset < 0 {
      counts[0] = counts[0] + 1
    } else if offset < n {
      counts[offset] = counts[offset] + 1
    }
  }
  counts
}

///|
/// 未来 `days` 天到期总数。
pub fn Deck::forecast_total(self : Deck, today : Int32, days : Int32) -> Int32 {
  let mut total = 0
  for c in self.forecast(today, days) {
    total = total + c
  }
  total
}

///|
/// 高风险卡片：已复习过但可提取性低于 `threshold`（快忘了），
/// 按可提取性从低到高排序，优先抢救。
pub fn Deck::at_risk(
  self : Deck,
  today : Int32,
  threshold : Double,
) -> Array[Card] {
  let risk : Array[Card] = []
  for card in self.cards {
    if card.last_review_day >= 0 && card.retrievability(today) < threshold {
      risk.push(card)
    }
  }
  risk.sort_by((a, b) => {
    a.retrievability(today).compare(b.retrievability(today))
  })
  risk
}

///|
/// 掌握度报告。
pub struct MasteryReport {
  total : Int32
  mastered : Int32
  learning : Int32
  wrong : Int32
  fresh : Int32
  avg_retrievability : Double
  due_next_7 : Int32
  due_next_30 : Int32
}

///|
pub fn Deck::mastery_report(self : Deck, today : Int32) -> MasteryReport {
  let mut mastered = 0
  let mut wrong = 0
  let mut fresh = 0
  let mut r_sum = 0.0
  let mut r_count = 0
  for card in self.cards {
    if card.is_mastered() {
      mastered = mastered + 1
    }
    if card.is_wrong() {
      wrong = wrong + 1
    }
    if card.last_review_day < 0 {
      fresh = fresh + 1
    } else {
      r_sum = r_sum + card.retrievability(today)
      r_count = r_count + 1
    }
  }
  {
    total: self.cards.length(),
    mastered,
    learning: self.cards.length() - mastered - fresh,
    wrong,
    fresh,
    avg_retrievability: if r_count == 0 {
      0.0
    } else {
      r_sum / r_count.to_double()
    },
    due_next_7: self.forecast_total(today, 7),
    due_next_30: self.forecast_total(today, 30),
  }
}

///|
/// 把掌握度报告渲染成可读文本（百分比保留整数）。
pub fn MasteryReport::to_text(self : MasteryReport) -> String {
  let pct = (self.avg_retrievability * 100.0 + 0.5).to_int()
  "总卡 " +
  self.total.to_string() +
  "，已掌握 " +
  self.mastered.to_string() +
  "，学习中 " +
  self.learning.to_string() +
  "，错题 " +
  self.wrong.to_string() +
  "，未学 " +
  self.fresh.to_string() +
  "，平均记得概率 " +
  pct.to_string() +
  "%，未来7天到期 " +
  self.due_next_7.to_string() +
  " 张，未来30天到期 " +
  self.due_next_30.to_string() +
  " 张"
}
