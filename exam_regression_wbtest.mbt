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
