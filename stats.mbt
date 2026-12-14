///|
/// 卡组统计信息。
pub struct Stats {
  total : Int32
  mastered : Int32
  due : Int32
  wrong : Int32
  reviewed : Int32
}

///|
/// 统计卡组在 `today` 的状态：
/// 总卡数、已掌握、待复习、错题数、已复习过的卡数。
pub fn Deck::stats(self : Deck, today : Int32) -> Stats {
  let mut mastered = 0
  let mut due = 0
  let mut wrong = 0
  let mut reviewed = 0
  for card in self.cards {
    if card.is_mastered() {
      mastered = mastered + 1
    }
    if card.is_due(today) {
      due = due + 1
    }
    if card.is_wrong() {
      wrong = wrong + 1
    }
    if card.last_grade >= 0 {
      reviewed = reviewed + 1
    }
  }
  { total: self.cards.length(), mastered, due, wrong, reviewed, }
}

///|
/// 掌握率（0.0 - 1.0），空卡组返回 0.0。
pub fn Stats::mastery_rate(self : Stats) -> Double {
  if self.total == 0 {
    0.0
  } else {
    self.mastered.to_double() / self.total.to_double()
  }
}

///|
/// 把错题本导出为 txt 文本，格式与导入格式一致，可再次导入复习。
pub fn Deck::export_wrong(self : Deck) -> String {
  let parts : Array[String] = []
  for card in self.wrong_cards() {
    parts.push("Q: " + card.question + "\nA: " + card.answer)
  }
  if parts.length() == 0 {
    ""
  } else {
    parts.join("\n---\n") + "\n"
  }
}

///|
/// 把全部卡片导出为 txt 文本（导入格式）。
pub fn Deck::export_all(self : Deck) -> String {
  let parts : Array[String] = []
  for card in self.cards {
    parts.push("Q: " + card.question + "\nA: " + card.answer)
  }
  if parts.length() == 0 {
    ""
  } else {
    parts.join("\n---\n") + "\n"
  }
}
