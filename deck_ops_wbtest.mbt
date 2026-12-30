///|
test "deck_ops: clone copies state and is independent" {
  let card = Card::new("q", "a")
  card.tags = "数据库"
  card.review_fsrs(4, 0, 0.9)
  let copy = card.clone()
  assert_eq(copy.question, "q")
  assert_eq(copy.tags, "数据库")
  assert_eq(copy.due_day, card.due_day)
  assert_true(copy.stability == card.stability)
  copy.review(0, 10)
  assert_eq(copy.lapses, 1)
  assert_eq(card.lapses, 0)
  assert_true(card.due_day != copy.due_day)
}

///|
test "deck_ops: cloned deck is independent of original" {
  let deck = Deck::from_text("Q: a\nA: 1\n---\nQ: b\nA: 2\n")
  let copy = deck.cloned()
  assert_eq(copy.size(), 2)
  copy.cards[0].review(1, 0)
  assert_eq(copy.wrong_cards().length(), 1)
  assert_eq(deck.wrong_cards().length(), 0)
}

///|
test "deck_ops: add_card and remove_card_at with bounds" {
  let deck = Deck::new([Card::new("a", "1")])
  deck.add_card(Card::new("b", "2"))
  assert_eq(deck.size(), 2)
  assert_true(deck.remove_card_at(2) is None)
  assert_true(deck.remove_card_at(-1) is None)
  assert_eq(deck.size(), 2)
  let removed = deck.remove_card_at(0)
  assert_eq(removed.unwrap().question, "a")
  assert_eq(deck.size(), 1)
  assert_eq(deck.cards[0].question, "b")
}

///|
test "deck_ops: merge concatenates and leaves originals alone" {
  let first = Deck::from_text("Q: a\nA: 1\n---\nQ: b\nA: 2\n")
  let second = Deck::from_text("Q: c\nA: 3\n")
  let merged = first.merge(second)
  assert_eq(merged.size(), 3)
  assert_eq(merged.cards[0].question, "a")
  assert_eq(merged.cards[2].question, "c")
  assert_eq(first.size(), 2)
  assert_eq(second.size(), 1)
  assert_eq(Deck::new([]).merge(second).size(), 1)
}

///|
test "deck_ops: normalize_front_key folds space and case" {
  assert_eq(normalize_front_key("  SQL  是什么\n"), "sql 是什么")
  assert_eq(normalize_front_key("什么是\t主键？"), "什么是 主键？")
  assert_eq(normalize_front_key(""), "")
  assert_eq(normalize_front_key("   "), "")
}

///|
test "deck_ops: dedup keeps first and duplicates lists dropped" {
  let deck = Deck::new([
    Card::new("什么是主键？", "唯一标识"),
    Card::new(" 什么是主键？ ", "重复的答案"),
    Card::new("SQL 是什么？", "查询语言"),
    Card::new("sql  是什么？", "又是重复"),
    Card::new("什么是外键？", "引用主键"),
  ])
  let deduped = deck.dedup()
  assert_eq(deduped.size(), 3)
  assert_eq(deduped.cards[0].answer, "唯一标识")
  assert_eq(deck.size(), 5)
  let dup = deck.duplicates()
  assert_eq(dup.length(), 2)
  assert_eq(dup[0].answer, "重复的答案")
  assert_eq(dup[1].answer, "又是重复")
  assert_eq(Deck::new([]).dedup().size(), 0)
}

///|
test "deck_ops: merge_dedup keeps earlier card with its state" {
  let existing = Deck::from_text("Q: 什么是主键？\nA: 唯一标识\n")
  existing.cards[0].review(5, 0)
  let incoming = Deck::from_text(
    "Q: 什么是主键？\nA: 新导入的答案\n---\nQ: 新题\nA: 新答案\n",
  )
  let merged = existing.merge_dedup(incoming)
  assert_eq(merged.size(), 2)
  // 已学过的卡保留，不被新导入的同题新卡覆盖
  assert_eq(merged.cards[0].answer, "唯一标识")
  assert_eq(merged.cards[0].repetitions, 1)
  assert_eq(merged.cards[1].question, "新题")
}

///|
test "deck_ops: filter take slice with clamping" {
  let deck = Deck::from_text(
    "Q: a\nA: 1\n---\nQ: b\nA: 2\n---\nQ: c\nA: 3\n---\nQ: d\nA: 4\n",
  )
  deck.cards[1].lapses = 2
  deck.cards[3].lapses = 1
  let lapsed = deck.filter(fn(card) { card.lapses > 0 })
  assert_eq(lapsed.size(), 2)
  assert_eq(lapsed.cards[0].question, "b")
  assert_eq(deck.take(2).size(), 2)
  assert_eq(deck.take(0).size(), 0)
  assert_eq(deck.take(-3).size(), 0)
  assert_eq(deck.take(99).size(), 4)
  let middle = deck.slice(1, 3)
  assert_eq(middle.size(), 2)
  assert_eq(middle.cards[0].question, "b")
  assert_eq(middle.cards[1].question, "c")
  assert_eq(deck.slice(-5, 99).size(), 4)
  assert_eq(deck.slice(3, 1).size(), 0)
  assert_eq(deck.size(), 4)
}

///|
test "deck_ops: shuffled is deterministic permutation, sample no repeats" {
  let deck = Deck::from_text(
    "Q: a\nA: 1\n---\nQ: b\nA: 2\n---\nQ: c\nA: 3\n---\n" +
    "Q: d\nA: 4\n---\nQ: e\nA: 5\n---\nQ: f\nA: 6\n",
  )
  let first = deck.shuffled(42)
  let second = deck.shuffled(42)
  assert_eq(first.size(), 6)
  for i in 0..<6 {
    assert_eq(first.cards[i].question, second.cards[i].question)
  }
  // 是原牌组的一个排列：每张卡恰好出现一次
  for card in deck.cards {
    let mut seen = 0
    for shuffled_card in first.cards {
      if shuffled_card.question == card.question {
        seen = seen + 1
      }
    }
    assert_eq(seen, 1)
  }
  // 原牌组顺序不变
  assert_eq(deck.cards[0].question, "a")
  let sample = deck.sample(3, 7)
  assert_eq(sample.size(), 3)
  assert_true(sample.cards[0].question != sample.cards[1].question)
  assert_true(sample.cards[0].question != sample.cards[2].question)
  assert_true(sample.cards[1].question != sample.cards[2].question)
  assert_eq(deck.sample(99, 7).size(), 6)
  assert_eq(deck.sample(0, 7).size(), 0)
  assert_eq(deck.sample(-1, 7).size(), 0)
}

///|
test "deck_ops: reversed and sorted_by_due" {
  let deck = Deck::from_text("Q: b\nA: 2\n---\nQ: a\nA: 1\n---\nQ: c\nA: 3\n")
  deck.cards[0].due_day = 5
  deck.cards[1].due_day = 5
  deck.cards[2].due_day = 1
  let reversed = deck.reversed()
  assert_eq(reversed.cards[0].question, "c")
  assert_eq(reversed.cards[2].question, "b")
  let sorted = deck.sorted_by_due()
  assert_eq(sorted.cards[0].question, "c")
  // 到期日相同按问题字符串序，保证结果确定
  assert_eq(sorted.cards[1].question, "a")
  assert_eq(sorted.cards[2].question, "b")
  assert_eq(deck.cards[0].question, "b")
}

///|
test "deck_ops: collection add get remove rename guards" {
  let collection = DeckCollection::new()
  assert_eq(collection.size(), 0)
  assert_true(collection.add("数据库", Deck::from_text("Q: a\nA: 1\n")))
  assert_true(collection.add(" 电磁学 ", Deck::from_text("Q: b\nA: 2\n")))
  assert_true(!collection.add("数据库", Deck::new([])))
  assert_true(!collection.add("   ", Deck::new([])))
  assert_eq(collection.size(), 2)
  assert_eq(collection.names().join(","), "数据库,电磁学")
  assert_eq(collection.get("数据库").unwrap().size(), 1)
  assert_true(collection.get("不存在") is None)
  assert_true(!collection.rename("数据库", "电磁学"))
  assert_true(!collection.rename("不存在", "新名"))
  assert_true(!collection.rename("数据库", "  "))
  assert_true(collection.rename("数据库", "数据库系统"))
  assert_eq(collection.names().join(","), "数据库系统,电磁学")
  assert_true(collection.remove("电磁学"))
  assert_true(!collection.remove("电磁学"))
  assert_eq(collection.size(), 1)
}

///|
test "deck_ops: collection merge total and search across decks" {
  let collection = DeckCollection::new()
  let db = Deck::from_text(
    "Q: 什么是主键？\nA: 唯一标识\n---\nQ: 事务？\nA: ACID\n",
  )
  let em = Deck::from_text(
    "Q: 什么是主键？\nA: 重复题\n---\nQ: 电场强度？\nA: E=F/q\n",
  )
  assert_true(collection.add("数据库", db))
  assert_true(collection.add("电磁学", em))
  assert_eq(collection.total_cards(), 4)
  assert_eq(collection.merge_all().size(), 4)
  let merged = collection.merge_all_dedup()
  assert_eq(merged.size(), 3)
  assert_eq(merged.cards[0].answer, "唯一标识")
  assert_eq(collection.search("主键").length(), 2)
  assert_eq(collection.search("acid").length(), 1)
  assert_eq(collection.search("").length(), 4)
  assert_eq(collection.search("不存在").length(), 0)
}
