///|
test "tags: normalize_tag trims and underscores inner spaces" {
  assert_eq(normalize_tag(" 数据库 基础 "), "数据库_基础")
  assert_eq(normalize_tag("SQL"), "SQL")
  assert_eq(normalize_tag("   "), "")
  assert_eq(normalize_tag(""), "")
}

///|
test "tags: add has remove clear on a card" {
  let card = Card::new("q", "a")
  assert_true(card.add_tag("数据库"))
  assert_true(card.add_tag("期末 重点"))
  assert_eq(card.tags, "数据库 期末_重点")
  assert_true(card.has_tag("数据库"))
  assert_true(card.has_tag("期末 重点"))
  assert_true(!card.has_tag("事务"))
  // 重复添加与空标签是无操作
  assert_true(!card.add_tag("数据库"))
  assert_true(!card.add_tag("  "))
  assert_eq(card.tag_list().length(), 2)
  assert_true(card.remove_tag("数据库"))
  assert_true(!card.remove_tag("数据库"))
  assert_eq(card.tags, "期末_重点")
  card.clear_tags()
  assert_eq(card.tags, "")
  assert_eq(card.tag_list().length(), 0)
}

///|
test "tags: tag_list dedups raw tags string keeping order" {
  let card = Card::new("q", "a")
  card.set_tags("事务 数据库 事务  期末 数据库")
  let tags = card.tag_list()
  assert_eq(tags.length(), 3)
  assert_eq(tags.join(","), "事务,数据库,期末")
}

///|
test "tags: all_tags sorted and tag_counts by frequency" {
  let deck = Deck::new([
    Card::new("q1", "a1"),
    Card::new("q2", "a2"),
    Card::new("q3", "a3"),
  ])
  deck.cards[0].tags = "事务 数据库"
  deck.cards[1].tags = "数据库 SQL"
  deck.cards[2].tags = "数据库"
  // MoonBit 字符串序先按长度：事务(2) < SQL(3) < 数据库(3, 字典序在后)
  assert_eq(deck.all_tags().join(","), "事务,SQL,数据库")
  let counts = deck.tag_counts()
  assert_eq(counts.length(), 3)
  assert_eq(counts[0].tag, "数据库")
  assert_eq(counts[0].count, 3)
  assert_eq(counts[1].count, 1)
  assert_eq(counts[2].count, 1)
  assert_eq(Deck::new([]).all_tags().length(), 0)
  assert_eq(Deck::new([]).tag_counts().length(), 0)
}

///|
test "tags: filter by tag any all and untagged" {
  let deck = Deck::new([
    Card::new("q1", "a1"),
    Card::new("q2", "a2"),
    Card::new("q3", "a3"),
    Card::new("q4", "a4"),
  ])
  deck.cards[0].tags = "数据库 事务"
  deck.cards[1].tags = "数据库"
  deck.cards[2].tags = "事务"
  assert_eq(deck.cards_with_tag("数据库").length(), 2)
  assert_eq(deck.cards_with_any_tag(["数据库", "事务"]).length(), 3)
  assert_eq(deck.cards_with_any_tag([]).length(), 0)
  assert_eq(deck.cards_with_all_tags(["数据库", "事务"]).length(), 1)
  assert_eq(deck.cards_with_all_tags([]).length(), 4)
  let untagged = deck.untagged_cards()
  assert_eq(untagged.length(), 1)
  assert_eq(untagged[0].question, "q4")
  let sub = deck.filter_by_tag("事务")
  assert_eq(sub.size(), 2)
  assert_eq(sub.cards[0].question, "q1")
  assert_eq(sub.cards[1].question, "q3")
}

///|
test "tags: search matches question answer tags case-insensitively" {
  let deck = Deck::new([
    Card::new("SQL 中 WHERE 和 HAVING 的区别？", "过滤行与分组"),
    Card::new("什么是事务？", "ACID 四个特性"),
    Card::new("什么是主键？", "唯一标识"),
  ])
  deck.cards[2].tags = "数据库基础"
  assert_eq(deck.search("sql").length(), 1)
  assert_eq(deck.search("acid").length(), 1)
  assert_eq(deck.search("事务").length(), 1)
  assert_eq(deck.search("数据库").length(), 1)
  assert_eq(deck.search("不存在的词").length(), 0)
  assert_eq(deck.search("").length(), 3)
  assert_eq(deck.search("  ").length(), 3)
}

///|
test "tags: search_all requires every keyword somewhere" {
  let deck = Deck::new([
    Card::new("数据库的主键是什么？", "唯一标识"),
    Card::new("数据库的事务是什么？", "ACID"),
    Card::new("电磁学的主键？", "没有这个概念"),
  ])
  let hits = deck.search_all(["数据库", "主键"])
  assert_eq(hits.length(), 1)
  assert_eq(hits[0].question, "数据库的主键是什么？")
  // 不同关键词可命中不同字段：问题里的「事务」+ 答案里的「acid」
  assert_eq(deck.search_all(["事务", "acid"]).length(), 1)
  assert_eq(deck.search_all([]).length(), 3)
  assert_eq(deck.search_all(["", "数据库"]).length(), 2)
}

///|
test "tags: rename_tag merges and remove_tag_everywhere" {
  let deck = Deck::new([
    Card::new("q1", "a1"),
    Card::new("q2", "a2"),
    Card::new("q3", "a3"),
  ])
  deck.cards[0].tags = "DB 事务"
  deck.cards[1].tags = "DB 数据库"
  deck.cards[2].tags = "事务"
  // q2 已有「数据库」，改名后只删 DB 不产生重复
  assert_eq(deck.rename_tag("DB", "数据库"), 2)
  assert_eq(deck.cards[0].tags, "事务 数据库")
  assert_eq(deck.cards[1].tags, "数据库")
  assert_eq(deck.cards_with_tag("数据库").length(), 2)
  // 无效改名不做改动
  assert_eq(deck.rename_tag("数据库", "数据库"), 0)
  assert_eq(deck.rename_tag("数据库", "  "), 0)
  assert_eq(deck.rename_tag("不存在", "新名"), 0)
  assert_eq(deck.remove_tag_everywhere("事务"), 2)
  assert_eq(deck.cards_with_tag("事务").length(), 0)
  assert_eq(deck.remove_tag_everywhere("事务"), 0)
}
