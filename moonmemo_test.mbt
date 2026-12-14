///|
test "public api: import, review and stats" {
  let deck = @moonmemo.Deck::from_text(
    "Q: 什么是数据库？\nA: 数据集合。\n",
  )
  assert_eq(deck.size(), 1)
  let stats = deck.stats(0)
  assert_eq(stats.total, 1)
  assert_eq(stats.due, 1)
}
