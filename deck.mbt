///|
/// 卡组：一组卡片的集合，提供抽卡、错题本、统计与导出。
pub struct Deck {
  cards : Array[Card]
}

///|
pub fn Deck::new(cards : Array[Card]) -> Deck {
  { cards, }
}

///|
/// 从问答文本导入卡组。
pub fn Deck::from_text(text : String) -> Deck {
  Deck::new(parse_cards(text))
}

///|
pub fn Deck::size(self : Deck) -> Int32 {
  self.cards.length()
}

///|
/// 今天到期的卡片（待复习队列），按到期日从早到晚排序。
pub fn Deck::due_cards(self : Deck, today : Int32) -> Array[Card] {
  let due : Array[Card] = []
  for card in self.cards {
    if card.is_due(today) {
      due.push(card)
    }
  }
  due.sort_by((a, b) => a.due_day.compare(b.due_day))
  due
}

///|
/// 抽卡：从到期卡片中按种子伪随机抽取一张。
/// 使用线性同余发生器，保证相同种子结果可复现（便于测试与演示）。
/// 没有到期卡片时返回 None。
pub fn Deck::draw(self : Deck, today : Int32, seed : Int32) -> Card? {
  let due = self.due_cards(today)
  if due.length() == 0 {
    return None
  }
  let mixed = (seed * 1103515245 + 12345) % 2147483647
  let index = (if mixed < 0 { -mixed } else { mixed }) % due.length()
  Some(due[index])
}

///|
/// 错题本：所有遗忘过且最近一次自评仍低于 3 分的卡片。
pub fn Deck::wrong_cards(self : Deck) -> Array[Card] {
  let wrong : Array[Card] = []
  for card in self.cards {
    if card.is_wrong() {
      wrong.push(card)
    }
  }
  wrong
}
