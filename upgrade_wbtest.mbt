///|
/// 三个升级功能的白盒测试（与 features_wbtest.mbt 同包、同风格，可直接放进
/// 同一个 lib 包）。
///
/// 覆盖范围：
/// - exam_sim：标签配比与分值、题量不足兜底与缺口上报、组卷可复现、目标难度
///   取题、限时流程与超时自动跳过、自动评分与及格线、错题归因排序、交卷写回
///   错题本、考后补救计划（含不可行分支）、空卡组边界；
/// - knowledge_map：按标签聚合与一卡多标签、薄弱排序与并列打破、limit 边界、
///   关联推荐（薄弱枢纽优先于同等薄弱的孤岛）、热力图与未标签统计、
///   空卡组与单节点除零保护；
/// - card_quality：干净卡组全绿、重复卡、答案泄漏（整段 / 要点）、题干与答案
///   超长、缺标签、相同答案可合并、难度分布失衡与待观察、worst 排序与 limit、
///   空卡组边界。
///
/// 与现有模块的关系：全部用现有公开 API 构造卡组（Deck::from_text、Card::new、
/// Card::review）或直接给字段赋值（与 features_wbtest.mbt 的写法一致），
/// 只断言新功能的输出，不改动既有测试。

///|
test "exam sim: build paper honours tag quota and score total" {
  let deck = Deck::from_text(
    "Q: a\nA: 1\n---\nQ: b\nA: 2\n---\nQ: c\nA: 3\n---\nQ: d\nA: 4\n",
  )
  deck.cards[0].tags = "索引"
  deck.cards[1].tags = "索引 事务"
  deck.cards[2].tags = "事务"
  deck.cards[3].tags = "事务"
  let rules = [PaperRule::new("索引", 2, 10), PaperRule::new("事务", 1, 20)]
  let paper = deck.build_paper(PaperSpec::new(rules, 5.0, 2), 0, 42)
  assert_eq(paper.size(), 3)
  assert_eq(paper.full_score(), 40)
  assert_eq(paper.duration(), 6)
  assert_eq(paper.minutes_per_card, 2)
  assert_eq(paper.shortfall, 0)
}

///|
test "exam sim: tag shortage backfills by risk and reports shortfall" {
  let deck = Deck::from_text("Q: a\nA: 1\n---\nQ: b\nA: 2\n---\nQ: c\nA: 3\n")
  deck.cards[0].tags = "索引"
  deck.cards[1].tags = "事务"
  deck.cards[2].tags = "事务"
  // 索引只有 1 张，兜底从剩余卡片按风险补 2 张（兜底题按 1 分计）
  let one = PaperRule::new("索引", 3, 5)
  let fill = deck.build_paper(PaperSpec::new([one], 5.0, 1), 0, 3)
  assert_eq(fill.size(), 3)
  assert_eq(fill.full_score(), 7)
  assert_eq(fill.shortfall, 0)
  // 卡组本身不够大，补不出来就如实报告缺口
  let big = PaperRule::new("索引", 10, 5)
  let short = deck.build_paper(PaperSpec::new([big], 5.0, 1), 0, 3)
  assert_eq(short.size(), 3)
  assert_eq(short.shortfall, 7)
}

///|
test "exam sim: build paper is reproducible for the same seed" {
  let deck = Deck::from_text(
    "Q: q1\nA: 1\n---\nQ: q2\nA: 2\n---\nQ: q3\nA: 3\n---\nQ: q4\nA: 4\n---\nQ: q5\nA: 5\n---\nQ: q6\nA: 6\n",
  )
  for i in 0..<6 {
    deck.cards[i].tags = "章节"
  }
  let spec = PaperSpec::new([PaperRule::new("章节", 4, 5)], 5.0, 2)
  let one = deck.build_paper(spec, 0, 7)
  let two = deck.build_paper(spec, 0, 7)
  let mut s1 = ""
  for c in one.questions {
    s1 = s1 + c.question
  }
  let mut s2 = ""
  for c in two.questions {
    s2 = s2 + c.question
  }
  assert_eq(s1, s2)
  assert_eq(s1.length(), 8)
  assert_eq(one.size(), 4)
  assert_eq(one.full_score(), 20)
}

///|
test "exam sim: target difficulty steers the paper hard or easy" {
  let deck = Deck::from_text("Q: 易\nA: x\n---\nQ: 难\nA: y\n")
  deck.cards[0].tags = "T"
  deck.cards[1].tags = "T"
  // 第二张卡有 FSRS 状态：难度 9、稳定性 1 天，30 天后既难又快忘了
  deck.cards[1].difficulty = 9.0
  deck.cards[1].stability = 1.0
  deck.cards[1].last_review_day = 0
  deck.cards[1].interval = 1
  let hard_rule = PaperRule::new("T", 1, 10)
  let hard_spec = PaperSpec::new([hard_rule], 9.0, 2)
  let hard = deck.build_paper(hard_spec, 30, 11)
  assert_eq(hard.questions[0].question, "难")
  let soft_rule = PaperRule::new("T", 1, 10)
  let soft_spec = PaperSpec::new([soft_rule], 1.0, 2)
  let easy = deck.build_paper(soft_spec, 30, 11)
  assert_eq(easy.questions[0].question, "易")
}

///|
test "exam sim: timed session auto-skips on timeout" {
  let deck = Deck::from_text(
    "Q: a\nA: 1\n---\nQ: b\nA: 2\n---\nQ: c\nA: 3\n---\nQ: d\nA: 4\n",
  )
  for i in 0..<4 {
    deck.cards[i].tags = "期末"
  }
  let rule = PaperRule::new("期末", 4, 10)
  let paper = deck.build_paper(PaperSpec::new([rule], 5.0, 1), 0, 5)
  assert_eq(paper.duration(), 4)
  let s = paper.start()
  assert_eq(s.total(), 4)
  assert_eq(s.time_left(), 4)
  assert_true(!s.is_over())
  assert_true(s.current() is Some(_))
  assert_true(s.answer(5, 1))
  assert_true(s.answer(5, 1))
  assert_true(s.answer(5, 1))
  assert_eq(s.answered(), 3)
  assert_eq(s.unanswered(), 1)
  assert_eq(s.time_left(), 1)
  // 在最后一题上纠结 2 分钟 -> 超时，剩下的题自动按未作答处理
  assert_true(!s.tick(2))
  assert_true(s.is_over())
  assert_true(s.current() is None)
  assert_eq(s.time_left(), 0)
  assert_true(!s.answer(5, 1))
  let r = s.finish(10)
  assert_eq(r.earned, 30)
  assert_eq(r.full_score, 40)
  assert_eq(r.answered, 3)
  assert_eq(r.unanswered, 1)
  assert_eq(r.minutes_used, 5)
  assert_eq(r.overtime, 1)
  assert_true(r.passed)
  assert_eq(r.weak_cards.length(), 1)
  // 交卷后未作答的那题自动进错题本，下次复习是明天
  assert_eq(deck.wrong_cards().length(), 1)
  assert_eq(deck.wrong_cards()[0].due_day, 11)
  assert_true(r.to_text().contains("超时 1 分钟"))
}

///|
test "exam sim: scoring pass line and wrong answer attribution" {
  let deck = Deck::from_text(
    "Q: a\nA: 1\n---\nQ: b\nA: 2\n---\nQ: c\nA: 3\n---\nQ: d\nA: 4\n",
  )
  deck.cards[0].tags = "索引"
  deck.cards[1].tags = "索引"
  deck.cards[2].tags = "事务"
  deck.cards[3].tags = "事务"
  let rules = [PaperRule::new("索引", 2, 10), PaperRule::new("事务", 2, 10)]
  let s = deck.build_paper(PaperSpec::new(rules, 5.0, 1), 0, 9).start()
  // 前两题（索引）答得好，后两题（事务）崩了
  ignore(s.answer(5, 1))
  ignore(s.answer(4, 1))
  ignore(s.answer(0, 1))
  ignore(s.answer(1, 1))
  assert_true(s.is_over())
  let r = s.finish(0)
  assert_eq(r.earned, 20)
  assert_eq(r.full_score, 40)
  assert_true(!r.passed)
  assert_true(r.score_rate() > 0.49 && r.score_rate() < 0.51)
  assert_eq(r.tag_losses.length(), 2)
  assert_eq(r.top_loss_tag(), "事务")
  assert_eq(r.tag_loss_of("事务").unwrap().lost, 18)
  assert_eq(r.tag_loss_of("索引").unwrap().lost, 2)
  assert_true(r.tag_loss_of("不存在的标签") is None)
  assert_eq(r.weak_cards.length(), 2)
  assert_eq(deck.wrong_cards().length(), 2)
  assert_true(r.to_text().contains("事务"))
  assert_true(r.to_text().contains("未达 60% 及格线"))
}

///|
test "exam sim: remedial plan ranks the leakiest point first" {
  let deck = Deck::from_text(
    "Q: a\nA: 1\n---\nQ: b\nA: 2\n---\nQ: c\nA: 3\n---\nQ: d\nA: 4\n",
  )
  deck.cards[0].tags = "索引"
  deck.cards[1].tags = "索引"
  deck.cards[2].tags = "事务"
  deck.cards[3].tags = "事务"
  let rules = [PaperRule::new("索引", 2, 10), PaperRule::new("事务", 2, 10)]
  let s = deck.build_paper(PaperSpec::new(rules, 5.0, 1), 0, 9).start()
  ignore(s.answer(5, 1))
  ignore(s.answer(4, 1))
  ignore(s.answer(0, 1))
  ignore(s.answer(1, 1))
  let r = s.finish(0)
  // 事务 2 张失分卡：按 FSRS 排期模拟到掌握标准每张需 3 次，共 6 次
  // （首次成功复习计入 repetitions 后，3 次即 reps=3 且间隔 49 天）。
  // 平均每天 1 次不超上限，但每张卡的 3 次复习按间隔排在第
  // 1、5、20 天，6 天后考试根本排不完，必须判不来得及
  // （复审驳回场景，详见 exam_regression_wbtest）
  let plan = r.remedial_plan(0, 6, 2)
  assert_eq(plan.days_left, 6)
  assert_eq(plan.focus_cards, 2)
  assert_eq(plan.required_reviews, 6)
  assert_eq(plan.daily_load, 1)
  assert_true(!plan.feasible)
  assert_eq(plan.completable_cards, 0)
  // 只列有失分卡需要补的知识点，不列 0 张卡的空步骤
  assert_eq(plan.steps.length(), 1)
  assert_eq(plan.steps[0].tag, "事务")
  assert_eq(plan.steps[0].focus_cards, 2)
  assert_eq(plan.steps[0].required_reviews, 6)
  assert_true(plan.to_text().contains("先补 事务"))
  // 只剩 2 天、每天只能复习 1 次 -> 不可行
  let tight = r.remedial_plan(0, 2, 1)
  assert_eq(tight.days_left, 2)
  assert_eq(tight.daily_load, 3)
  assert_true(!tight.feasible)
}

///|
test "exam sim: empty deck session is over immediately" {
  let deck = Deck::from_text("")
  let spec = PaperSpec::new([PaperRule::new("期末", 5, 10)], 5.0, 3)
  let paper = deck.build_paper(spec, 0, 1)
  assert_eq(paper.size(), 0)
  assert_eq(paper.full_score(), 0)
  assert_eq(paper.duration(), 0)
  assert_eq(paper.shortfall, 5)
  let s = paper.start()
  assert_true(s.is_over())
  assert_true(s.current() is None)
  assert_true(!s.answer(5, 1))
  assert_eq(s.total(), 0)
  assert_eq(s.answered(), 0)
  let r = s.finish(0)
  assert_eq(r.total_questions, 0)
  assert_eq(r.full_score, 0)
  assert_true(r.score_rate() == 0.0)
  assert_true(!r.passed)
  assert_eq(r.top_loss_tag(), "")
  assert_true(r.to_text().contains("卡组为空"))
  let plan = r.remedial_plan(0, 7, 10)
  assert_eq(plan.steps.length(), 0)
  assert_eq(plan.daily_load, 0)
  assert_true(plan.to_text().contains("没有需要补救的知识点"))
}

///|
test "knowledge map: aggregates per-tag state and multi-tag cards" {
  let deck = Deck::from_text(
    "Q: a\nA: 1\n---\nQ: b\nA: 2\n---\nQ: c\nA: 3\n---\nQ: d\nA: 4\n",
  )
  deck.cards[0].tags = "索引 事务"
  deck.cards[0].repetitions = 4
  deck.cards[0].interval = 25
  deck.cards[0].last_review_day = 0
  deck.cards[1].tags = "索引"
  deck.cards[1].review(1, 0)
  deck.cards[2].tags = "事务"
  deck.cards[2].review(4, 0)
  let km = deck.knowledge_map(0)
  assert_eq(km.total_cards, 4)
  assert_eq(km.tagged_cards, 3)
  assert_eq(km.untagged_cards, 1)
  assert_eq(km.node_count(), 2)
  assert_eq(km.link_count, 1)
  assert_eq(km.nodes[0].tag, "索引")
  assert_eq(km.nodes[0].total, 2)
  assert_eq(km.nodes[0].mastered, 1)
  assert_eq(km.nodes[0].learning, 1)
  assert_eq(km.nodes[0].wrong, 1)
  assert_eq(km.nodes[0].fresh, 0)
  assert_eq(km.nodes[0].links, 1)
  assert_true(km.nodes[0].mastery > 0.74 && km.nodes[0].mastery < 0.76)
  assert_true(km.nodes[0].avg_retrievability > 0.99)
  assert_eq(km.nodes[1].tag, "事务")
  assert_eq(km.nodes[1].wrong, 0)
  assert_true(km.nodes[1].mastery > 0.74 && km.nodes[1].mastery < 0.76)
}

///|
test "knowledge map: weakest order, tie break and limit bounds" {
  let deck = Deck::from_text(
    "Q: a\nA: 1\n---\nQ: b\nA: 2\n---\nQ: c\nA: 3\n---\nQ: d\nA: 4\n",
  )
  deck.cards[0].tags = "索引"
  deck.cards[1].tags = "索引"
  deck.cards[2].tags = "事务"
  deck.cards[2].repetitions = 4
  deck.cards[2].interval = 25
  deck.cards[2].last_review_day = 0
  deck.cards[3].tags = "事务"
  deck.cards[3].repetitions = 4
  deck.cards[3].interval = 25
  deck.cards[3].last_review_day = 0
  let km = deck.knowledge_map(0)
  // 索引全未学（0%），事务全掌握（100%）
  assert_eq(km.weakest(1).length(), 1)
  assert_eq(km.weakest(1)[0].tag, "索引")
  assert_true(km.overall_mastery() > 0.49 && km.overall_mastery() < 0.51)
  assert_eq(km.weakest(0).length(), 0)
  assert_eq(km.weakest(9).length(), 2)
  // 排序接口不得原地改写图谱本身
  assert_eq(km.nodes[0].tag, "索引")
  // 掌握度并列时，卡多的知识点在前
  let tie = Deck::from_text("Q: a\nA: 1\n---\nQ: b\nA: 2\n---\nQ: c\nA: 3\n")
  tie.cards[0].tags = "A"
  tie.cards[1].tags = "A"
  tie.cards[2].tags = "B"
  assert_eq(tie.knowledge_map(0).weakest(1)[0].tag, "A")
}

///|
test "knowledge map: recommend prefers a weak hub over an island" {
  let deck = Deck::from_text(
    "Q: a\nA: 1\n---\nQ: b\nA: 2\n---\nQ: c\nA: 3\n---\nQ: d\nA: 4\n",
  )
  // A 与 B 掌握度（75%）、卡数相同；区别只在 A 有一张与 C 共享的学习中卡，
  // B 是孤岛。联动收益按共享卡实际增量算：补 A 复习共享卡后 C（共 1 张卡）
  // 掌握度预计 +50 个百分点，B 的联动收益为 0。
  deck.cards[0].tags = "A"
  deck.cards[0].repetitions = 4
  deck.cards[0].interval = 25
  deck.cards[0].last_review_day = 0
  deck.cards[1].tags = "A C"
  deck.cards[1].review(4, 0)
  deck.cards[2].tags = "B"
  deck.cards[2].repetitions = 4
  deck.cards[2].interval = 25
  deck.cards[2].last_review_day = 0
  deck.cards[3].tags = "B"
  deck.cards[3].review(4, 0)
  let km = deck.knowledge_map(0)
  assert_eq(km.node_count(), 3)
  let recs = km.recommend(3)
  assert_eq(recs.length(), 3)
  assert_eq(recs[0].tag, "A")
  assert_eq(km.next_best(), "A")
  assert_true(recs[0].spillover_gain > 0.49 && recs[0].spillover_gain < 0.51)
  assert_true(recs[0].value > recs[1].value)
  assert_eq(km.recommend(0).length(), 0)
  assert_true(recs[0].reason.contains("共享 1 张未掌握卡"))
}

///|
test "knowledge map: heatmap rendering and untagged accounting" {
  let deck = Deck::from_text("Q: a\nA: 1\n---\nQ: b\nA: 2\n---\nQ: c\nA: 3\n")
  deck.cards[0].tags = "索引"
  deck.cards[0].repetitions = 4
  deck.cards[0].interval = 25
  deck.cards[0].last_review_day = 0
  deck.cards[1].tags = "索引"
  deck.cards[1].review(4, 0)
  let km = deck.knowledge_map(0)
  assert_eq(km.node_count(), 1)
  let heat = km.to_heatmap()
  assert_true(heat.contains("█"))
  assert_true(heat.contains("░"))
  assert_true(heat.contains("索引"))
  assert_true(heat.contains("掌握 1 / 学习中 1"))
  assert_true(heat.contains("未打标签 1 张"))
  let text = km.to_text()
  assert_true(text.contains("知识点图谱"))
  assert_true(text.contains("最该先补：索引"))
  assert_true(text.contains("热力图"))
}

///|
test "knowledge map: empty deck and single node guards" {
  let empty = Deck::from_text("")
  let km = empty.knowledge_map(0)
  assert_eq(km.node_count(), 0)
  assert_eq(km.total_cards, 0)
  assert_true(km.overall_mastery() == 0.0)
  assert_eq(km.next_best(), "")
  assert_eq(km.weakest(5).length(), 0)
  assert_eq(km.recommend(5).length(), 0)
  assert_true(km.to_heatmap().contains("空卡组"))
  assert_true(km.to_text().contains("空卡组"))
  // 只有一个知识点时无共享卡，联动收益为 0 且不炸
  let one = Deck::from_text("Q: a\nA: 1\n")
  one.cards[0].tags = "A"
  let km1 = one.knowledge_map(0)
  assert_eq(km1.node_count(), 1)
  let rec = km1.recommend(1)
  assert_eq(rec.length(), 1)
  assert_true(rec[0].value > 0.99 && rec[0].value <= 1.0)
  assert_eq(km1.nodes[0].links, 0)
  assert_true(rec[0].reason.contains("共享 0 张未掌握卡"))
}

///|
test "card quality: clean deck passes with pending balance note" {
  let deck = Deck::from_text(
    "Q: 什么是主键？\nA: 唯一标识记录\n---\nQ: 什么是外键？\nA: 引用他表主键\n---\nQ: 什么是视图？\nA: 虚表\n---\nQ: 什么是索引？\nA: 加速查询的结构\n---\nQ: 什么是事务？\nA: 不可再分的工作单元\n---\nQ: 什么是范式？\nA: 规范化等级\n",
  )
  for i in 0..<6 {
    deck.cards[i].tags = "数据库"
  }
  let r = deck.quality_report()
  assert_eq(r.total, 6)
  assert_eq(r.average, 100)
  assert_eq(r.flagged, 0)
  assert_eq(r.duplicates, 0)
  assert_eq(r.overlong, 0)
  assert_eq(r.leaks, 0)
  assert_eq(r.untagged, 0)
  assert_true(!deck.needs_cleanup())
  assert_true(r.balance_note.contains("待观察"))
  assert_true(r.to_text().contains("全部卡片通过体检"))
}

///|
test "card quality: duplicate question flags the later card" {
  let deck = Deck::from_text(
    "Q: 什么是主键？\nA: 唯一标识\n---\nQ: 什么是主键？ \nA: 能唯一标识记录\n",
  )
  deck.cards[0].tags = "数据库"
  deck.cards[1].tags = "数据库"
  let r = deck.quality_report()
  assert_eq(r.duplicates, 1)
  assert_eq(r.flagged, 1)
  assert_eq(r.cards[0].score, 100)
  assert_eq(r.cards[1].score, 75)
  assert_eq(r.cards[1].issues[0].code, "duplicate")
  assert_true(r.cards[1].issues[0].message.contains("第 1 张"))
  assert_eq(r.average, 88)
  assert_true(deck.needs_cleanup())
  assert_true(r.to_text().contains("重复 1"))
}

///|
test "card quality: answer leaking into the question is flagged" {
  let deck = Deck::from_text(
    "Q: 什么是原子性？\nA: 原子性、一致性\n---\nQ: 数据库是长期存储在计算机内的数据集合\nA: 数据库是长期存储在计算机内的数据集合\n",
  )
  deck.cards[0].tags = "数据库"
  deck.cards[1].tags = "数据库"
  let r = deck.quality_report()
  assert_eq(r.leaks, 2)
  assert_eq(r.cards[0].score, 82)
  assert_eq(r.cards[0].issues[0].code, "leak_partial")
  assert_true(r.cards[0].issues[0].message.contains("原子性"))
  assert_eq(r.cards[1].score, 70)
  assert_eq(r.cards[1].issues[0].code, "leak_full")
  assert_eq(r.average, 76)
  assert_true(r.to_text().contains("答案泄漏 2"))
}

///|
test "card quality: overlong question and answer are penalised" {
  let mut long_q = ""
  for _ in 0..<50 {
    long_q = long_q + "概念"
  }
  let mut long_a = ""
  for _ in 0..<80 {
    long_a = long_a + "数据"
  }
  let c0 = Card::new(long_q, "略")
  c0.tags = "数据库"
  let c1 = Card::new("简述数据的定义", long_a)
  c1.tags = "数据库"
  let deck = Deck::new([c0, c1])
  let r = deck.quality_report()
  assert_eq(r.total, 2)
  assert_eq(r.overlong, 2)
  assert_eq(r.leaks, 0)
  assert_eq(r.cards[0].score, 88)
  assert_eq(r.cards[0].issues[0].code, "long_question")
  assert_eq(r.cards[1].score, 82)
  assert_eq(r.cards[1].issues[0].code, "long_answer")
  assert_true(r.to_text().contains("超长 2"))
}

///|
test "card quality: missing tags cost points, empty deck is safe" {
  let deck = Deck::from_text("Q: 什么是主键？\nA: 唯一标识记录\n")
  let r = deck.quality_report()
  assert_eq(r.untagged, 1)
  assert_eq(r.cards[0].score, 90)
  assert_eq(r.cards[0].issues[0].code, "untagged")
  assert_true(deck.needs_cleanup())
  assert_true(r.to_text().contains("缺标签 1"))
  let empty = Deck::from_text("")
  let e = empty.quality_report()
  assert_eq(e.total, 0)
  assert_eq(e.average, 0)
  assert_eq(e.flagged, 0)
  assert_eq(e.worst(3).length(), 0)
  assert_true(e.to_text().contains("空卡组"))
  assert_true(!empty.needs_cleanup())
}

///|
test "card quality: difficulty imbalance from reviewed cards only" {
  let deck = Deck::from_text(
    "Q: a1\nA: 1\n---\nQ: a2\nA: 2\n---\nQ: a3\nA: 3\n---\nQ: a4\nA: 4\n---\nQ: a5\nA: 5\n---\nQ: a6\nA: 6\n---\nQ: a7\nA: 7\n---\nQ: a8\nA: 8\n",
  )
  for i in 0..<8 {
    deck.cards[i].tags = "章节"
    deck.cards[i].difficulty = 2.0
    deck.cards[i].last_review_day = 0
  }
  let r = deck.quality_report()
  assert_true(r.balance_note.contains("失衡"))
  assert_true(r.balance_note.contains("易"))
  assert_true(r.to_text().contains("难度分布失衡"))
  // 未复习的卡片不参与难度分布判断，只报待观察
  let fresh = Deck::from_text("Q: b1\nA: one\n---\nQ: b2\nA: two\n")
  assert_true(fresh.quality_report().balance_note.contains("待观察"))
}

///|
test "card quality: same answer on different questions is mergeable" {
  let deck = Deck::from_text(
    "Q: 什么是主键？\nA: 唯一标识记录的属性组\n---\nQ: 主键的定义是什么？\nA: 唯一标识记录的属性组\n",
  )
  deck.cards[0].tags = "数据库"
  deck.cards[1].tags = "数据库"
  let r = deck.quality_report()
  assert_eq(r.duplicates, 0)
  assert_eq(r.flagged, 1)
  assert_eq(r.cards[0].score, 100)
  assert_eq(r.cards[1].score, 92)
  assert_eq(r.cards[1].issues[0].code, "same_answer")
}

///|
test "card quality: worst orders by score and respects limit" {
  let c0 = Card::new("甲", "一")
  c0.tags = "T"
  let c1 = Card::new("乙", "二")
  let c2 = Card::new("甲", "三")
  let deck = Deck::new([c0, c1, c2])
  let r = deck.quality_report()
  assert_eq(r.flagged, 2)
  assert_eq(r.duplicates, 1)
  assert_eq(r.untagged, 2)
  assert_eq(r.average, 85)
  let w = r.worst(2)
  assert_eq(w.length(), 2)
  assert_eq(w[0].score, 65)
  assert_eq(w[1].score, 90)
  assert_eq(w[0].index, 2)
  assert_eq(r.worst(0).length(), 0)
  assert_eq(r.worst(9).length(), 3)
  assert_true(r.to_text().contains("最需要改的卡片"))
}

///|
test "upgrade fixes: interval capped and cloze cards carry chapter tag" {
  assert_eq(fsrs_interval(100000.0, 0.9), 365)
  let deck = Deck::from_notes(
    "# 事务管理\n事务的特性包括**原子性**。\n# 索引\n主键能**唯一标识**记录。\n",
  )
  assert_eq(deck.size(), 2)
  assert_eq(deck.cards[0].tags, "事务管理")
  assert_eq(deck.cards[1].tags, "索引")
}
