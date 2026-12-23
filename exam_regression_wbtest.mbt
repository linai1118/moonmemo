///|
/// 复审驳回回归测试（2026-12-22）：冲刺计划曾在卡片尚未达标时
/// 建议每天复习 0 张，并显示「按上限来得及」。根因是二分目标为
/// 「不限量能达到的掌握数」而非全部达标：不限量也达不到时配额
/// 归零、feasible 误判为 true。修复后未达标建议量必 > 0、
/// feasible=false、文案明说仍不达标；已达标才可建议 0 张。

///|
test "regression: not mastered yet never suggests zero per day" {
  // 卡片考试前未到期、稳定性低，考试日 R<0.9，模拟从不复习：
  // 旧版 quota=0、feasible=true、文案「建议每天 0 张，按上限来得及」
  let deck = Deck::from_text("Q: a\nA: 1\n---\nQ: b\nA: 2\n")
  for c in deck.cards {
    c.review_fsrs(4, 0, 0.9)
    c.due_day = 30
  }
  let plan = deck.exam_plan(1, 14, 20)
  assert_eq(plan.mastered, 0)
  assert_true(plan.projected_mastered < plan.total)
  assert_true(plan.daily_quota > 0)
  // 达不到全部达标时建议用满上限（不超过总卡数）
  assert_eq(plan.daily_quota, 2)
  assert_true(!plan.feasible)
  assert_true(plan.to_text().contains("仍不达标"))
  assert_true(plan.to_text().contains("预计掌握率 0%"))
  assert_true(!plan.to_text().contains("来得及"))
}

///|
test "regression: exam today with unmastered cards is not feasible" {
  let deck = Deck::from_text(
    "Q: a\nA: 1\n---\nQ: b\nA: 2\n---\nQ: c\nA: 3\n---\nQ: d\nA: 4\n",
  )
  let plan = deck.exam_plan(0, 0, 20)
  assert_eq(plan.projected_mastered, 0)
  assert_true(plan.daily_quota > 0)
  assert_true(!plan.feasible)
  assert_true(plan.to_text().contains("仍不达标"))
  assert_true(!plan.to_text().contains("来得及"))
}

///|
test "regression: zero daily limit with unmastered cards suggests >0" {
  let deck = Deck::from_text("Q: a\nA: 1\n---\nQ: b\nA: 2\n")
  for c in deck.cards {
    c.review_fsrs(4, 0, 0.9)
    c.due_day = 30
  }
  let plan = deck.exam_plan(1, 14, 0)
  assert_true(plan.daily_quota > 0)
  assert_true(!plan.feasible)
  assert_true(!plan.to_text().contains("来得及"))
}

///|
test "regression: tight limit says not yet at target with rate" {
  // 不限量可全部达标，但每日上限 1 张不够：建议量为二分所需量 2，
  // 文案不得说来得及，须给出按上限的预计掌握率
  let deck = Deck::from_text(
    "Q: a\nA: 1\n---\nQ: b\nA: 2\n---\nQ: c\nA: 3\n---\nQ: d\nA: 4\n",
  )
  let plan = deck.exam_plan(0, 6, 1)
  assert_eq(plan.daily_quota, 2)
  assert_true(!plan.feasible)
  assert_true(plan.projected_mastered < plan.total)
  assert_true(plan.to_text().contains("仍不达标"))
  assert_true(plan.to_text().contains("预计掌握率"))
  assert_true(!plan.to_text().contains("来得及"))
}

///|
test "regression: zero per day only when already at exam standard" {
  // 已复习、考试日 R>=0.9 全部达标：才可建议 0 张，且文案说明
  // 已达考前掌握标准（与长期「已掌握」口径区分）
  let deck = Deck::from_text("Q: a\nA: 1\n---\nQ: b\nA: 2\n")
  for c in deck.cards {
    c.review_fsrs(4, 0, 0.9)
  }
  let plan = deck.exam_plan(0, 3, 20)
  assert_eq(plan.projected_mastered, plan.total)
  assert_eq(plan.daily_quota, 0)
  assert_true(plan.feasible)
  assert_true(plan.to_text().contains("已达考前掌握标准"))
}

///|
/// 复审驳回回归测试（2026-12-23）：考后补救计划曾只比较平均每日
/// 次数与上限，把无法按复习间隔在考前完成的安排判为「来得及」。
/// 失分卡每张需 4 次复习，按 FSRS 间隔排在第 1、5、28、137 天；
/// 距考 6 天、平均每天 2 次不超上限，旧版 feasible=true。
/// 修复后逐卡逐日核对到期日：排不完一律 feasible=false 并明说
/// 卡在间隔还是每日上限；排得完才可说来得及。

///|
fn remedial_fixture() -> ExamResult {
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
  s.finish(0)
}

///|
test "regression: remedial average within limit but intervals overrun exam" {
  let r = remedial_fixture()
  // 平均每天 2 次恰等于上限，旧版判来得及；实际到期日排到第 137 天
  let plan = r.remedial_plan(0, 6, 2)
  assert_eq(plan.daily_load, 2)
  assert_true(!plan.feasible)
  assert_eq(plan.completable_cards, 0)
  assert_true(plan.to_text().contains("按复习间隔排不完"))
  assert_true(!plan.to_text().contains("来得及"))
  // 提高每日上限也救不了间隔：上限 99 仍不来得及
  let rich = r.remedial_plan(0, 6, 99)
  assert_true(!rich.feasible)
  assert_eq(rich.completable_cards, 0)
  // 考试前一天（第 137 天）完成最后一次复习才排得完
  let just = r.remedial_plan(0, 138, 2)
  assert_eq(just.completable_cards, 2)
  assert_true(just.feasible)
  assert_true(just.to_text().contains("来得及"))
  // 考试恰在最后一次复习当天（第 137 天）：复习须在考前完成，
  // 当天来不及，判不来得及
  let same_day = r.remedial_plan(0, 137, 99)
  assert_true(!same_day.feasible)
  assert_eq(same_day.completable_cards, 0)
}

///|
test "regression: remedial blocked by daily limit not intervals" {
  let r = remedial_fixture()
  // 不限量时两张卡第 137 天排完；每天只复习 1 次，第二张被
  // 顺延到考试日之后，卡在上限而非间隔
  let plan = r.remedial_plan(0, 138, 1)
  assert_eq(plan.completable_cards, 2)
  assert_true(!plan.feasible)
  assert_true(plan.to_text().contains("超过每日上限"))
  assert_true(!plan.to_text().contains("来得及"))
  // 每日上限为 0：不再擅自按 1 次算，排不完
  let zero = r.remedial_plan(0, 200, 0)
  assert_eq(zero.completable_cards, 2)
  assert_true(!zero.feasible)
  assert_true(!zero.to_text().contains("来得及"))
}

///|
test "regression: remedial exam today or past is not feasible" {
  let r = remedial_fixture()
  let today_plan = r.remedial_plan(0, 0, 99)
  assert_eq(today_plan.days_left, 0)
  assert_true(!today_plan.feasible)
  assert_true(!today_plan.to_text().contains("来得及"))
  let past = r.remedial_plan(5, 3, 99)
  assert_true(!past.feasible)
  assert_true(!past.to_text().contains("来得及"))
}

///|
test "regression: remedial overdue cards and long horizon feasible" {
  let r = remedial_fixture()
  // 计划晚 3 天才生成：失分卡已逾期（due_day=1），模拟从今天
  // 立即复习，间隔依次排开，200 天后考试排得完
  let plan = r.remedial_plan(3, 200, 2)
  assert_true(plan.feasible)
  assert_eq(plan.completable_cards, 2)
  // 同样逾期状态但只剩 7 天：间隔排不完
  let tight = r.remedial_plan(3, 10, 99)
  assert_true(!tight.feasible)
  assert_eq(tight.completable_cards, 0)
}

///|
test "regression: remedial multi-tag cards counted once in totals" {
  let deck = Deck::from_text("Q: a\nA: 1\n---\nQ: b\nA: 2\n")
  deck.cards[0].tags = "事务 索引"
  deck.cards[1].tags = "事务 索引"
  let rules = [PaperRule::new("事务", 2, 10)]
  let s = deck.build_paper(PaperSpec::new(rules, 5.0, 1), 0, 9).start()
  ignore(s.answer(0, 1))
  ignore(s.answer(1, 1))
  let r = s.finish(0)
  let plan = r.remedial_plan(0, 200, 2)
  // 两个知识点步骤各含 2 张卡，但总量按卡去重：2 张、8 次
  assert_eq(plan.steps.length(), 2)
  assert_eq(plan.focus_cards, 2)
  assert_eq(plan.required_reviews, 8)
  assert_true(plan.feasible)
}

///|
test "regression: remedial nothing to fix stays feasible and honest" {
  let deck = Deck::from_text("Q: a\nA: 1\n---\nQ: b\nA: 2\n")
  deck.cards[0].tags = "事务"
  deck.cards[1].tags = "事务"
  let rules = [PaperRule::new("事务", 2, 10)]
  let s = deck.build_paper(PaperSpec::new(rules, 5.0, 1), 0, 9).start()
  ignore(s.answer(5, 1))
  ignore(s.answer(5, 1))
  let r = s.finish(0)
  let plan = r.remedial_plan(0, 6, 0)
  assert_eq(plan.focus_cards, 0)
  assert_eq(plan.required_reviews, 0)
  assert_true(plan.feasible)
  assert_true(plan.to_text().contains("没有需要补救的知识点"))
}

///|
test "regression: exam plan with exam day in the past is not feasible" {
  // 考试日已过：旧版模拟窗口为空且可提取性按负天数算恒为 1.0，
  // 未达标也会误判全部达标、建议 0 张
  let deck = Deck::from_text("Q: a\nA: 1\n---\nQ: b\nA: 2\n")
  for c in deck.cards {
    c.review_fsrs(4, 0, 0.9)
    c.due_day = 30
  }
  let plan = deck.exam_plan(10, 5, 20)
  assert_eq(plan.days_left, 0)
  assert_true(plan.projected_mastered < plan.total)
  assert_true(plan.daily_quota > 0)
  assert_true(!plan.feasible)
  assert_true(!plan.to_text().contains("来得及"))
}

///|
test "regression: remedial needed limit quantified and peak reported" {
  let r = remedial_fixture()
  // 间隔排不完：所需上限无意义，记 -1
  let impossible = r.remedial_plan(0, 6, 99)
  assert_eq(impossible.needed_daily_limit, -1)
  // 卡在上限：所需最小上限恰为 2，文案给出该数字
  let tight = r.remedial_plan(0, 138, 1)
  assert_eq(tight.needed_daily_limit, 2)
  assert_true(tight.to_text().contains("提高到至少 2 次"))
  // 两张卡同日到期扎堆：考前单日峰值 2 次
  let plan = r.remedial_plan(0, 200, 2)
  assert_eq(plan.peak_daily_load, 2)
  // 窗口足够长时每天 1 次顺延也排得完，所需上限为 1
  assert_eq(plan.needed_daily_limit, 1)
}

///|
test "regression: remedial mastered cards still need maintenance reviews" {
  let r = remedial_fixture()
  // 把失分卡改到已掌握但即将到期：距考 100 天不做保持性复习，
  // 考试日 R 会衰减到 0.9 以下，不能算排完
  for c in r.weak_cards {
    c.repetitions = 3
    c.interval = 25
    c.stability = 25.0
    c.difficulty = 5.0
    c.last_review_day = -24
    c.due_day = 1
  }
  let no_limit = r.remedial_plan(0, 100, 0)
  assert_eq(no_limit.completable_cards, 2)
  assert_true(!no_limit.feasible)
  assert_true(!no_limit.to_text().contains("来得及"))
  // 允许复习时保持性复习被排入，总次数大于 0 且来得及
  let plan = r.remedial_plan(0, 100, 10)
  assert_true(plan.required_reviews > 0)
  assert_true(plan.feasible)
}
