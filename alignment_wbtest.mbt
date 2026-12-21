///|
/// 初审驳回对齐证据测试：
/// 1. 考前掌握预测与复习排期同源——预测数可由「按 daily_schedule 逐日
///    调用真实 FSRS 复习」独立复算得到，且配额单调、保守估计不高于乐观估计；
/// 2. 知识点联动收益可对账——等于共享未掌握卡对邻居掌握度的实际增量，
///    共享卡已掌握时联动收益为 0（不是数共现标签个数）。

///|
test "alignment: exam projection is reproduced by replaying the schedule" {
  let deck = Deck::from_text(
    "Q: a\nA: 1\n---\nQ: b\nA: 2\n---\nQ: c\nA: 3\n---\nQ: d\nA: 4\n---\nQ: e\nA: 5\n---\nQ: f\nA: 6\n",
  )
  deck.cards[0].review_fsrs(4, 0, 0.9)
  deck.cards[1].review_fsrs(1, 0, 0.9)
  let plan = deck.exam_plan(0, 14, 3)
  assert_eq(plan.daily_schedule.length(), 14)
  // 独立复算：克隆卡组，逐日按相同优先级复习 schedule[day] 张到期卡
  let cards : Array[Card] = []
  for c in deck.cards {
    cards.push(exam_clone(c))
  }
  for day in 0..<14 {
    let due : Array[Int32] = []
    for i, c in cards {
      if c.due_day <= day {
        due.push(i)
      }
    }
    due.sort_by((a, b) => {
      let ca = cards[a]
      let cb = cards[b]
      if ca.is_wrong() != cb.is_wrong() {
        if ca.is_wrong() {
          -1
        } else {
          1
        }
      } else {
        let ra = ca.retrievability(day)
        let rb = cb.retrievability(day)
        if ra != rb {
          ra.compare(rb)
        } else {
          ca.due_day.compare(cb.due_day)
        }
      }
    })
    assert_true(plan.daily_schedule[day] <= due.length())
    assert_true(plan.daily_schedule[day] <= 3)
    for k in 0..<plan.daily_schedule[day] {
      cards[due[k]].review_fsrs(4, day, 0.9)
    }
  }
  let mut mastered_at_exam = 0
  for c in cards {
    if c.retrievability(14) >= 0.9 {
      mastered_at_exam = mastered_at_exam + 1
    }
  }
  assert_eq(mastered_at_exam, plan.projected_mastered)
  assert_true(plan.projected_conservative <= plan.projected_mastered)
  assert_true(plan.avg_retrievability_at_exam > 0.0)
  assert_true(plan.avg_retrievability_at_exam <= 1.0)
}

///|
test "alignment: quota is minimal and projection is monotone in daily limit" {
  let deck = Deck::from_text(
    "Q: a\nA: 1\n---\nQ: b\nA: 2\n---\nQ: c\nA: 3\n---\nQ: d\nA: 4\n",
  )
  let p0 = deck.exam_plan(0, 6, 0)
  let p1 = deck.exam_plan(0, 6, 1)
  let p2 = deck.exam_plan(0, 6, 2)
  let p9 = deck.exam_plan(0, 6, 99)
  assert_eq(p0.projected_mastered, 0)
  assert_true(p1.projected_mastered < p2.projected_mastered)
  assert_eq(p2.projected_mastered, p9.projected_mastered)
  assert_eq(p2.daily_quota, 2)
  assert_true(p2.feasible)
  assert_true(!p1.feasible)
  // 不限量总复习量 = 排期模拟的实际复习次数（每张 2 次）
  assert_eq(p9.required_reviews, 8)
  let mut scheduled = 0
  for n in p2.daily_schedule {
    scheduled = scheduled + n
  }
  assert_eq(scheduled, 8)
}

///|
test "alignment: spillover equals shared-card gain and vanishes when mastered" {
  // A(2卡) 与 C(1卡) 共享 1 张学习中卡：补 A 后 C 掌握度 50% -> 100%，
  // 联动收益应恰为 0.5；共享卡改为已掌握后联动收益应为 0。
  let deck = Deck::from_text("Q: a\nA: 1\n---\nQ: b\nA: 2\n---\nQ: c\nA: 3\n")
  deck.cards[0].tags = "A"
  deck.cards[0].repetitions = 4
  deck.cards[0].interval = 25
  deck.cards[0].last_review_day = 0
  deck.cards[1].tags = "A C"
  deck.cards[1].review(4, 0)
  deck.cards[2].tags = "B"
  deck.cards[2].review(4, 0)
  let km = deck.knowledge_map(0)
  assert_true(km.nodes[0].spillover > 0.49 && km.nodes[0].spillover < 0.51)
  assert_eq(km.nodes[0].shared_weak_cards, 1)
  assert_true(km.nodes[2].spillover == 0.0)
  // 把共享卡学到已掌握：共现关系还在，但联动收益归零
  deck.cards[1].repetitions = 4
  deck.cards[1].interval = 25
  let km2 = deck.knowledge_map(0)
  assert_eq(km2.link_count, 1)
  assert_true(km2.nodes[0].spillover == 0.0)
  assert_eq(km2.nodes[0].shared_weak_cards, 0)
}
