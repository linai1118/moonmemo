///|
test "parser: Q/A format with separator" {
  let text =
    #|Q: 什么是数据库？
    #|A: 长期存储在计算机内、有组织、可共享的数据集合。
    #|---
    #|Q: 什么是主键？
    #|A: 能唯一标识一条记录的属性或属性组。
  let cards = parse_cards(text)
  assert_eq(cards.length(), 2)
  assert_eq(cards[0].question, "什么是数据库？")
  assert_eq(
    cards[1].answer,
    "能唯一标识一条记录的属性或属性组。",
  )
}

///|
test "parser: Chinese markers and multi-line answer" {
  let text =
    #|问：事务的四个特性是什么？
    #|答：原子性、一致性、
    #|隔离性、持久性。
  let cards = parse_cards(text)
  assert_eq(cards.length(), 1)
  assert_true(cards[0].answer.contains("原子性"))
  assert_true(cards[0].answer.contains("持久性"))
}

///|
test "parser: card without answer is dropped" {
  let text =
    #|Q: 只有问题没有答案
    #|---
    #|Q: 完整卡片
    #|A: 有答案
  let cards = parse_cards(text)
  assert_eq(cards.length(), 1)
  assert_eq(cards[0].question, "完整卡片")
}

///|
test "sm2: first correct reviews give 1 then 6 day intervals" {
  let card = Card::new("q", "a")
  card.review(5, 0)
  assert_eq(card.repetitions, 1)
  assert_eq(card.interval, 1)
  assert_eq(card.due_day, 1)
  card.review(5, 1)
  assert_eq(card.repetitions, 2)
  assert_eq(card.interval, 6)
  assert_eq(card.due_day, 7)
}

///|
test "sm2: third interval multiplies by ease factor" {
  let card = Card::new("q", "a")
  card.review(4, 0)
  card.review(4, 1)
  card.review(4, 7)
  assert_eq(card.interval, 15)
  assert_eq(card.due_day, 22)
}

///|
test "sm2: forgetting resets repetitions and counts a lapse" {
  let card = Card::new("q", "a")
  card.review(5, 0)
  card.review(5, 1)
  card.review(1, 7)
  assert_eq(card.repetitions, 0)
  assert_eq(card.interval, 1)
  assert_eq(card.lapses, 1)
  assert_true(card.is_wrong())
}

///|
test "sm2: ease factor never drops below 1.3" {
  let card = Card::new("q", "a")
  for day in 0..<20 {
    card.review(0, day)
  }
  assert_true(card.ease >= 1.3)
  assert_true(card.ease < 1.31)
}

///|
test "sm2: grade is clamped to 0..5" {
  let card = Card::new("q", "a")
  card.review(99, 0)
  assert_eq(card.last_grade, 5)
  card.review(-3, 1)
  assert_eq(card.last_grade, 0)
}

///|
test "deck: due queue, draw and wrong book" {
  let deck = Deck::from_text("Q: a\nA: 1\n---\nQ: b\nA: 2\n---\nQ: c\nA: 3\n")
  assert_eq(deck.size(), 3)
  assert_eq(deck.due_cards(0).length(), 3)
  let first = deck.draw(0, 42)
  let second = deck.draw(0, 42)
  assert_true(first is Some(_))
  assert_eq(first.unwrap().question, second.unwrap().question)
  deck.cards[0].review(1, 0)
  assert_eq(deck.wrong_cards().length(), 1)
  assert_eq(deck.due_cards(0).length(), 2)
  deck.cards[0].review(5, 1)
  assert_eq(deck.wrong_cards().length(), 0)
}

///|
test "deck: stats and wrong-card export round trip" {
  let deck = Deck::from_text("Q: a\nA: 1\n---\nQ: b\nA: 2\n")
  deck.cards[0].review(2, 0)
  let stats = deck.stats(0)
  assert_eq(stats.total, 2)
  assert_eq(stats.wrong, 1)
  assert_eq(stats.reviewed, 1)
  assert_eq(stats.due, 1)
  let exported = deck.export_wrong()
  let reimported = parse_cards(exported)
  assert_eq(reimported.length(), 1)
  assert_eq(reimported[0].question, "a")
}
