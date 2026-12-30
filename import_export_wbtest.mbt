///|
test "csv: export quotes commas quotes newlines and round trips" {
  let deck = Deck::new([
    Card::new("什么是主键？", "唯一标识, 不可为空"),
    Card::new("他说\"你好\"是什么意思？", "第一行\n第二行"),
    Card::new(" leading space", "trailing space "),
  ])
  deck.cards[0].tags = "数据库 期末"
  let csv = deck.export_csv()
  assert_true(csv.has_prefix("question,answer,tags\n"))
  assert_true(csv.contains("\"唯一标识, 不可为空\""))
  assert_true(csv.contains("\"\"你好\"\""))
  let back = Deck::from_csv(csv)
  assert_eq(back.size(), 3)
  assert_eq(back.cards[0].answer, "唯一标识, 不可为空")
  assert_eq(back.cards[0].tags, "数据库 期末")
  assert_eq(back.cards[1].question, "他说\"你好\"是什么意思？")
  assert_eq(back.cards[1].answer, "第一行\n第二行")
  assert_eq(back.cards[2].question, " leading space")
  assert_eq(back.cards[2].answer, "trailing space ")
}

///|
test "csv: import without header, CRLF, BOM, semicolon tags, bad rows" {
  let text = "\u{feff}什么是数据库？,数据集合,数据库;期末\r\n" +
    "只有一列\r\n" +
    ",没有问题,tag\r\n" +
    "什么是主键？,唯一标识\r\n"
  let cards = parse_csv(text)
  assert_eq(cards.length(), 2)
  assert_eq(cards[0].question, "什么是数据库？")
  assert_eq(cards[0].tags, "数据库 期末")
  assert_eq(cards[1].question, "什么是主键？")
  assert_eq(cards[1].tags, "")
}

///|
test "csv: quoted field keeps embedded newline and doubled quotes" {
  let text = "question,answer,tags\n" +
    "\"多行\n问题\",\"答案里有\"\"引号\"\"和,逗号\",a b\n"
  let cards = parse_csv(text)
  assert_eq(cards.length(), 1)
  assert_eq(cards[0].question, "多行\n问题")
  assert_eq(cards[0].answer, "答案里有\"引号\"和,逗号")
  assert_eq(cards[0].tags, "a b")
}

///|
test "csv: front/back header, extra columns ignored, unquoted trimmed" {
  let text = "front,back,tags,extra\n  问题  ,  答案  ,标签1,忽略我\n"
  let cards = parse_csv(text)
  assert_eq(cards.length(), 1)
  assert_eq(cards[0].question, "问题")
  assert_eq(cards[0].answer, "答案")
  assert_eq(cards[0].tags, "标签1")
}

///|
test "csv: empty deck and empty text" {
  let empty = Deck::new([])
  assert_eq(empty.export_csv(), "question,answer,tags\n")
  assert_eq(parse_csv(empty.export_csv()).length(), 0)
  // 表头前的空行不影响表头判定
  assert_eq(parse_csv("\n\nquestion,answer\nq,a\n").length(), 1)
  assert_eq(parse_csv("").length(), 0)
  assert_eq(parse_csv("\n\n").length(), 0)
}

///|
test "json: export import round trip preserves full review state" {
  let deck = Deck::from_text(
    "Q: 什么是主键？\nA: 唯一标识。\n---\nQ: ACID？\nA: 原子性。\n",
  )
  deck.cards[0].tags = "数据库 期末"
  deck.cards[0].review_fsrs(4, 0, 0.9)
  deck.cards[1].review(5, 0)
  deck.cards[1].review(1, 1)
  let json = deck.export_json()
  assert_true(json.contains("\"format\": \"moonmemo\""))
  assert_true(json.contains("\"tags\": [\"数据库\", \"期末\"]"))
  let back = Deck::from_json(json)
  assert_eq(back.size(), 2)
  assert_eq(back.cards[0].question, "什么是主键？")
  assert_eq(back.cards[0].tags, "数据库 期末")
  assert_true(back.cards[0].stability > 3.0 && back.cards[0].stability < 4.5)
  assert_true(
    back.cards[0].difficulty > 5.16 && back.cards[0].difficulty < 5.17,
  )
  assert_eq(back.cards[0].due_day, deck.cards[0].due_day)
  assert_eq(back.cards[0].last_review_day, 0)
  assert_eq(back.cards[1].lapses, 1)
  assert_eq(back.cards[1].last_grade, 1)
  assert_eq(back.cards[1].interval, deck.cards[1].interval)
  assert_true(back.cards[1].is_wrong())
}

///|
test "json: bare array with front/back aliases and string tags" {
  let text = "[{\"front\": \"Q1\", \"back\": \"A1\", \"tags\": \"x;y\"}," +
    " {\"q\": \"Q2\", \"a\": \"A2\"}]"
  let cards = parse_json_cards(text)
  assert_eq(cards.length(), 2)
  assert_eq(cards[0].question, "Q1")
  assert_eq(cards[0].tags, "x y")
  assert_eq(cards[1].answer, "A2")
  assert_eq(cards[1].ease, 2.5)
}

///|
test "json: string escapes and unicode surrogate pairs" {
  let text = "[{\"question\": \"emoji \\uD83D\\uDE00 与\\u6570\\u636e\"," +
    " \"answer\": \"第一行\\n第二行\\t制表 \\\"引号\\\" \\\\ 反斜杠\"}]"
  let cards = parse_json_cards(text)
  assert_eq(cards.length(), 1)
  assert_true(cards[0].question.contains("😀"))
  assert_true(cards[0].question.contains("数据"))
  assert_true(cards[0].answer.contains("第一行\n第二行"))
  assert_true(cards[0].answer.contains("\"引号\""))
  assert_true(cards[0].answer.contains("\\ 反斜杠"))
  // 导出再导入，emoji 与换行不丢
  let back = Deck::from_json(Deck::new(cards).export_json())
  assert_eq(back.cards[0].question, cards[0].question)
  assert_eq(back.cards[0].answer, cards[0].answer)
}

///|
test "json: strict parse distinguishes malformed from empty deck" {
  assert_true(parse_json_cards_strict("{\"cards\": []}") is Some(_))
  assert_eq(parse_json_cards_strict("{\"cards\": []}").unwrap().length(), 0)
  assert_true(parse_json_cards_strict("[{\"question\": \"q\",}]") is None)
  assert_true(parse_json_cards_strict("[{\"question\": \"未闭合}]") is None)
  assert_true(parse_json_cards_strict("[] 多余内容") is None)
  assert_true(parse_json_cards_strict("42") is None)
  assert_true(parse_json_cards_strict("") is None)
  assert_true(
    parse_json_cards_strict("{\"version\": 2, \"cards\": []}") is None,
  )
  assert_true(
    parse_json_cards_strict("{\"version\": 1, \"cards\": []}") is Some(_),
  )
  // 宽容版对损坏输入返回空数组
  assert_eq(parse_json_cards("不是 json").length(), 0)
  assert_eq(Deck::from_json("{坏了").size(), 0)
}

///|
test "json: out-of-range state clamped, bad cards skipped" {
  let text = "[null, true, 42, \"字符串\"," +
    " {\"answer\": \"没问题\"}," +
    " {\"question\": \"q\", \"answer\": \"a\", \"ease\": 0.5," +
    "  \"difficulty\": 99, \"last_grade\": 99, \"repetitions\": -3," +
    "  \"stability\": -1, \"due_day\": -5}]"
  let cards = parse_json_cards(text)
  assert_eq(cards.length(), 1)
  assert_eq(cards[0].ease, 1.3)
  assert_eq(cards[0].difficulty, 10.0)
  assert_eq(cards[0].last_grade, 5)
  assert_eq(cards[0].repetitions, 0)
  assert_eq(cards[0].stability, 0.0)
  assert_eq(cards[0].due_day, -5)
}

///|
test "json: exponent numbers and unknown nested fields ignored" {
  let text = "[{\"question\": \"q\", \"answer\": \"a\"," +
    " \"stability\": 1.5e1, \"ease\": 2.5e0," +
    " \"extra\": {\"nested\": [1, true, null, {\"deep\": \"x\"}]}}]"
  let cards = parse_json_cards(text)
  assert_eq(cards.length(), 1)
  assert_eq(cards[0].stability, 15.0)
  assert_eq(cards[0].ease, 2.5)
}

///|
test "json: empty deck export and deep nesting rejected" {
  let empty = Deck::new([])
  let json = empty.export_json()
  assert_true(json.contains("\"cards\": []"))
  assert_eq(Deck::from_json(json).size(), 0)
  // 100 层嵌套数组超过深度上限，严格解析返回 None 而不是栈溢出
  let mut deep = ""
  for _ in 0..<100 {
    deep = deep + "["
  }
  for _ in 0..<100 {
    deep = deep + "]"
  }
  assert_true(parse_json_cards_strict(deep) is None)
}

///|
test "detect: format detection for all supported inputs" {
  assert_eq(detect_import_format("[{\"question\": \"q\"}]"), "json")
  assert_eq(detect_import_format("  {\"cards\": []}"), "json")
  assert_eq(detect_import_format("question,answer,tags\nq,a,t\n"), "csv")
  assert_eq(detect_import_format("q1,a1\nq2,a2\n"), "csv")
  assert_eq(
    detect_import_format("#separator:tab\n#html:true\nq\ta\tt\n"),
    "anki-tsv",
  )
  assert_eq(detect_import_format("正面\t背面\t标签\n"), "anki-tsv")
  assert_eq(detect_import_format("Q: 问题\nA: 答案\n"), "qa-text")
  assert_eq(detect_import_format("问：问题\n答：答案\n"), "qa-text")
  assert_eq(detect_import_format(""), "unknown")
  assert_eq(detect_import_format("随便一句话"), "unknown")
}

///|
test "detect: from_any imports every format" {
  let from_json = Deck::from_any("[{\"question\": \"jq\", \"answer\": \"ja\"}]")
  assert_eq(from_json.size(), 1)
  assert_eq(from_json.cards[0].question, "jq")
  let from_csv = Deck::from_any("question,answer\ncq,ca\n")
  assert_eq(from_csv.cards[0].question, "cq")
  let from_tsv = Deck::from_any("#separator:tab\ntq\tta\ttag1\n")
  assert_eq(from_tsv.cards[0].question, "tq")
  assert_eq(from_tsv.cards[0].tags, "tag1")
  let from_qa = Deck::from_any("Q: qq\nA: qa\n")
  assert_eq(from_qa.cards[0].answer, "qa")
  assert_eq(Deck::from_any("看不懂的文本").size(), 0)
  assert_eq(parse_any("").length(), 0)
}
