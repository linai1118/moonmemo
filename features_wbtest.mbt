///|
test "fsrs: rating mapping and retrievability curve" {
  assert_eq(fsrs_rating(0), 1)
  assert_eq(fsrs_rating(2), 1)
  assert_eq(fsrs_rating(3), 2)
  assert_eq(fsrs_rating(4), 3)
  assert_eq(fsrs_rating(5), 4)
  // t = S 时 R 约 0.9（FSRS 稳定性定义）
  let r = retrievability(10.0, 10.0)
  assert_true(r > 0.89 && r < 0.91)
  assert_true(retrievability(0.0, 10.0) == 1.0)
  assert_true(retrievability(20.0, 10.0) < r)
}

///|
test "fsrs: first review sets stability difficulty and due day" {
  let card = Card::new("q", "a")
  card.review_fsrs(4, 0, 0.9)
  assert_true(card.stability > 3.0 && card.stability < 4.5)
  assert_true(card.difficulty >= 1.0 && card.difficulty <= 10.0)
  assert_true(card.interval >= 3)
  assert_eq(card.due_day, card.interval)
}

///|
test "fsrs: initial difficulty follows FSRS-4.5 D0(G)=w4-(G-3)*w5" {
  // 回归：曾误用 FSRS-5 exp 公式配 4.5 权重，Good 初始难度 clamp 为 1。
  // 默认权重 w4=5.1618, w5=1.2298，四档初始难度应为：
  // Again 7.6214 / Hard 6.3916 / Good 5.1618 / Easy 3.9320。
  let approx = fn(x : Double, y : Double) -> Bool {
    x - y < 0.0001 && y - x < 0.0001
  }
  assert_true(approx(fsrs_initial_difficulty(1), 7.6214))
  assert_true(approx(fsrs_initial_difficulty(2), 6.3916))
  assert_true(approx(fsrs_initial_difficulty(3), 5.1618))
  assert_true(approx(fsrs_initial_difficulty(4), 3.9320))
  // 经真实首次复习入口同样成立（grade 4 -> Good）
  let card = Card::new("q", "a")
  card.review_fsrs(4, 0, 0.9)
  assert_true(approx(card.difficulty, 5.1618))
}

///|
test "fsrs: difficulty update follows FSRS-4.5 without damping" {
  // 回归：4.5 难度更新 D' = w7*D0(3)+(1-w7)*(D-w6*(G-3))，
  // 无 FSRS-5 的 (10-D)/9 阻尼，均值回归目标 D0(3)=5.1618。
  // 从 Good 首次复习 D=5.1618 出发，第二次四档应为：
  // Again 6.9012 / Hard 6.0315 / Good 5.1618 / Easy 4.2921。
  let approx = fn(x : Double, y : Double) -> Bool {
    x - y < 0.0001 && y - x < 0.0001
  }
  let grades = [0, 3, 4, 5]
  let expected = [6.9012, 6.0315, 5.1618, 4.2921]
  for i in 0..<4 {
    let card = Card::new("q", "a")
    card.review_fsrs(4, 0, 0.9)
    card.review_fsrs(grades[i], card.due_day, 0.9)
    assert_true(approx(card.difficulty, expected[i]))
  }
}

///|
test "fsrs: success grows stability, forgetting shrinks it" {
  let card = Card::new("q", "a")
  card.review_fsrs(4, 0, 0.9)
  let s1 = card.stability
  card.review_fsrs(5, card.due_day, 0.9)
  assert_true(card.stability > s1)
  let s2 = card.stability
  card.review_fsrs(0, card.due_day, 0.9)
  assert_true(card.stability < s2)
  assert_eq(card.lapses, 1)
  assert_true(card.is_wrong())
}

///|
test "fsrs: easy first review gets longer interval than again" {
  let easy = Card::new("q", "a")
  let again = Card::new("q", "a")
  easy.review_fsrs(5, 0, 0.9)
  again.review_fsrs(0, 0, 0.9)
  assert_true(easy.interval > again.interval)
}

///|
test "analytics: forecast buckets and totals" {
  let deck = Deck::from_text("Q: a\nA: 1\n---\nQ: b\nA: 2\n---\nQ: c\nA: 3\n")
  deck.cards[0].due_day = -2
  deck.cards[1].due_day = 3
  deck.cards[2].due_day = 20
  let f = deck.forecast(0, 7)
  assert_eq(f.length(), 7)
  assert_eq(f[0], 1)
  assert_eq(f[3], 1)
  assert_eq(deck.forecast_total(0, 7), 2)
  assert_eq(deck.forecast_total(0, 30), 3)
}

///|
test "analytics: at-risk and mastery report" {
  let deck = Deck::from_text("Q: a\nA: 1\n---\nQ: b\nA: 2\n")
  deck.cards[0].review_fsrs(4, 0, 0.9)
  let risk = deck.at_risk(60, 0.8)
  assert_eq(risk.length(), 1)
  assert_eq(risk[0].question, "a")
  let report = deck.mastery_report(0)
  assert_eq(report.total, 2)
  assert_eq(report.fresh, 1)
  assert_true(report.avg_retrievability > 0.9)
  assert_true(report.to_text().contains("未来7天"))
}

///|
test "anki: tsv export import round trip with tags and multiline" {
  let deck = Deck::from_text(
    "Q: 什么是主键？\nA: 唯一标识。\n---\nQ: ACID？\nA: 原子性\n一致性\n",
  )
  deck.cards[0].tags = "数据库 期末"
  let tsv = deck.export_anki_tsv()
  assert_true(tsv.contains("#separator:tab"))
  let back = Deck::from_anki_tsv(tsv)
  assert_eq(back.size(), 2)
  assert_eq(back.cards[0].question, "什么是主键？")
  assert_eq(back.cards[0].tags, "数据库 期末")
  assert_true(back.cards[1].answer.contains("一致性"))
}

///|
test "anki: import skips directives and strips html" {
  let text = "#separator:tab\n#html:true\n<b>问题</b>\t答案<br>第二行\ttag1\n坏行\n"
  let cards = parse_anki_tsv(text)
  assert_eq(cards.length(), 1)
  assert_eq(cards[0].question, "问题")
  assert_true(cards[0].answer.contains("第二行"))
}

///|
test "exam: quota feasibility and projection" {
  let deck = Deck::from_text(
    "Q: a\nA: 1\n---\nQ: b\nA: 2\n---\nQ: c\nA: 3\n---\nQ: d\nA: 4\n",
  )
  // 4 张未学新卡按 FSRS 排期逐日模拟：首学后间隔 4 天，6 天内每张
  // 恰好复习 2 次，共 8 次；最小每日量 2 张（每天 1 张时有 1 张
  // 考试日 R<0.9，见 alignment_wbtest 的一致性测试）
  let plan = deck.exam_plan(0, 6, 2)
  assert_eq(plan.days_left, 6)
  assert_eq(plan.required_reviews, 8)
  assert_eq(plan.daily_quota, 2)
  assert_true(plan.feasible)
  assert_eq(plan.projected_mastered, 4)
  let tight = deck.exam_plan(0, 6, 1)
  assert_true(!tight.feasible)
  assert_true(tight.projected_mastered < 4)
  assert_true(plan.to_text().contains("距考试 6 天"))
}

///|
test "cloze: generate cards from markdown notes" {
  let notes = "# 数据库\n事务的特性是**原子性**和**一致性**。\n普通一行没有重点。\n主键能**唯一标识**一条记录。\n"
  let cards = generate_cloze(notes)
  assert_eq(cards.length(), 2)
  assert_true(cards[0].question.contains("____"))
  assert_eq(cards[0].answer, "原子性、一致性")
  assert_eq(cards[1].answer, "唯一标识")
  let deck = Deck::from_notes(notes)
  assert_eq(deck.size(), 2)
}

///|
test "regression: grade 2 is wrong under FSRS, first success counts reps" {
  // 2 分与 SM-2 同口径算答错：Again、计 lapse、进错题本
  let wrong = Card::new("q", "a")
  wrong.review_fsrs(2, 0, 0.9)
  assert_eq(wrong.lapses, 1)
  assert_eq(wrong.repetitions, 0)
  assert_true(wrong.is_wrong())
  // 3 分为 Hard，算答对
  let hard = Card::new("q", "a")
  hard.review_fsrs(3, 0, 0.9)
  assert_eq(hard.lapses, 0)
  assert_eq(hard.repetitions, 1)
  assert_true(!hard.is_wrong())
  // 连评 3 次 4 分：reps=3 且间隔 >= 21，判已掌握
  let card = Card::new("q", "a")
  card.review_fsrs(4, 0, 0.9)
  card.review_fsrs(4, card.due_day, 0.9)
  card.review_fsrs(4, card.due_day, 0.9)
  assert_eq(card.repetitions, 3)
  assert_true(card.interval >= 21)
  assert_true(card.is_mastered())
}

///|
test "regression: BOM json, strict json, anki angle brackets, streak future" {
  assert_eq(
    detect_import_format("\u{feff}[{\"question\":\"q\",\"answer\":\"a\"}]"),
    "json",
  )
  assert_eq(
    parse_any("\u{feff}[{\"question\":\"q\",\"answer\":\"a\"}]").length(),
    1,
  )
  // 字符串内裸换行与前导零数字应被严格解析拒绝
  assert_true(
    parse_json_cards_strict("[{\"question\":\"a\nb\",\"answer\":\"x\"}]")
    is None,
  )
  assert_true(
    parse_json_cards_strict(
      "[{\"question\":\"q\",\"answer\":\"a\",\"interval\":01}]",
    )
    is None,
  )
  // Anki 导入不破坏正文尖括号
  let deck = Deck::from_any("SQL\tWHERE a < b AND c > d\t数据库\n")
  assert_eq(deck.cards[0].answer, "WHERE a < b AND c > d")
  // streak 最长纪录不计未来日期
  let report = streak_report([1, 2, 100, 101, 102, 103, 104], 5)
  assert_eq(report.longest, 2)
  assert_eq(report.total_days, 2)
}
