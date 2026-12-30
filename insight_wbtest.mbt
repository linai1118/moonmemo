///|
/// 功能包 B（retention/leech/health/streak/grades）配套测试。
/// 浮点断言统一用 insight_approx（容差 1e-3），期望值均可手算复核，
/// 推导写在各测试注释里。

///|
fn insight_approx(x : Double, y : Double) -> Bool {
  x - y < 0.001 && y - x < 0.001
}

///|
/// 造一张已复习卡：稳定性 stability、上次复习日 last_day，
/// 其余字段给中性值，个别测试再改。
fn insight_card(stability : Double, last_day : Int32) -> Card {
  insight_named_card("q", stability, last_day)
}

///|
/// 同 insight_card，但可指定题面（question 字段不可变，排序断言靠它辨认）。
fn insight_named_card(
  question : String,
  stability : Double,
  last_day : Int32,
) -> Card {
  let card = Card::new(question, "a")
  card.stability = stability
  card.difficulty = 5.0
  card.last_review_day = last_day
  card.interval = 10
  card.repetitions = 2
  card.last_grade = 4
  card.due_day = last_day + 10
  card
}

///|
test "retention: forgetting curve sampling hits definition points" {
  // R(0,S)=1；R(S,S)=0.9（稳定性定义）；之后继续衰减。
  let pts = forgetting_curve(10.0, [0.0, 10.0, 40.0])
  assert_eq(pts.length(), 3)
  assert_true(insight_approx(pts[0].retrievability, 1.0))
  assert_true(insight_approx(pts[1].retrievability, 0.9))
  // R(40,10) = (1 + 19/81*4)^(-1/2) ≈ 0.718
  assert_true(insight_approx(pts[2].retrievability, 0.718))
  assert_true(pts[2].retrievability < pts[1].retrievability)
  // 未建立记忆（S<=0）恒为 0
  let zero = forgetting_curve(0.0, [0.0, 5.0])
  assert_true(zero[0].retrievability == 0.0)
  assert_true(zero[1].retrievability == 0.0)
}

///|
test "retention: even curve includes both endpoints" {
  let pts = forgetting_curve_even(10.0, 20.0, 5)
  assert_eq(pts.length(), 5)
  assert_true(insight_approx(pts[0].day, 0.0))
  assert_true(insight_approx(pts[4].day, 20.0))
  assert_true(insight_approx(pts[2].day, 10.0))
  assert_true(insight_approx(pts[2].retrievability, 0.9))
  // samples<=1 只给第 0 天
  assert_eq(forgetting_curve_even(10.0, 20.0, 1).length(), 1)
  assert_eq(forgetting_curve_even(10.0, 20.0, 0).length(), 1)
  // 负 horizon 按 0 处理
  let flat = forgetting_curve_even(10.0, -5.0, 3)
  assert_true(insight_approx(flat[2].day, 0.0))
}

///|
test "retention: days_to_retention inverts the FSRS curve" {
  // target=0.9 时 t=S（定义校验）
  assert_true(insight_approx(days_to_retention(10.0, 0.9), 10.0))
  // t = 10 * 81/19 * (0.8^-2 - 1) = 42.6316 * 0.5625 ≈ 23.980
  assert_true(insight_approx(days_to_retention(10.0, 0.8), 23.980))
  // 与正向公式互逆：R(days_to_retention(S, r), S) == r
  let t = days_to_retention(7.5, 0.85)
  assert_true(insight_approx(retrievability(t, 7.5), 0.85))
  // 目标越低，需要的时间越长
  assert_true(days_to_retention(10.0, 0.7) > days_to_retention(10.0, 0.9))
}

///|
test "retention: days_to_retention boundary conventions" {
  assert_true(days_to_retention(0.0, 0.9) == -1.0)
  assert_true(days_to_retention(-3.0, 0.9) == -1.0)
  assert_true(days_to_retention(10.0, 0.0) == -1.0)
  assert_true(days_to_retention(10.0, -0.5) == -1.0)
  assert_true(days_to_retention(10.0, 1.0) == 0.0)
  assert_true(days_to_retention(10.0, 1.5) == 0.0)
}

///|
test "retention: half life is about 12.8x stability" {
  // S=19 时半衰期 = 19 * 243/19 = 243 天整
  assert_true(insight_approx(retention_half_life(19.0), 243.0))
  assert_true(insight_approx(retrievability(243.0, 19.0), 0.5))
  assert_true(retention_half_life(0.0) == -1.0)
}

///|
test "retention: effective stability fallbacks" {
  let fresh = Card::new("q", "a")
  assert_true(fresh.effective_stability() == 0.0)
  // FSRS 卡用 stability
  let fsrs_card = insight_card(3.7, 0)
  assert_true(insight_approx(fsrs_card.effective_stability(), 3.7))
  // SM-2 卡（stability=0）用间隔近似
  let sm2_card = insight_card(0.0, 0)
  sm2_card.interval = 6
  assert_true(insight_approx(sm2_card.effective_stability(), 6.0))
  // 已复习但间隔也为 0 时兜底 1 天
  let odd = insight_card(0.0, 0)
  odd.interval = 0
  assert_true(insight_approx(odd.effective_stability(), 1.0))
}

///|
test "retention: days_until_retention counts down and goes negative" {
  let card = insight_card(10.0, 0)
  // 今天第 0 天，降到 0.9 还需 10 天
  match card.days_until_retention(0, 0.9) {
    Some(v) => assert_true(insight_approx(v, 10.0))
    None => assert_true(false)
  }
  // 第 15 天已跌破 5 天
  match card.days_until_retention(15, 0.9) {
    Some(v) => assert_true(insight_approx(v, -5.0))
    None => assert_true(false)
  }
  // 未复习 / 目标无解返回 None
  assert_true(Card::new("q", "a").days_until_retention(0, 0.9) is None)
  assert_true(card.days_until_retention(0, 0.0) is None)
}

///|
test "retention: optimal review day rounds up to whole day" {
  let card = insight_card(10.0, 5)
  // 降到 0.9 需 10 天整 -> 第 15 天
  match card.optimal_review_day(0.9) {
    Some(d) => assert_eq(d, 15)
    None => assert_true(false)
  }
  // 降到 0.8 需 23.98 天 -> 向上取整 24 -> 第 29 天
  match card.optimal_review_day(0.8) {
    Some(d) => assert_eq(d, 29)
    None => assert_true(false)
  }
  assert_true(Card::new("q", "a").optimal_review_day(0.9) is None)
}

///|
test "retention: deck average curve and expected recall" {
  let deck = Deck::new([
    insight_card(10.0, 0),
    insight_card(10.0, 0),
    Card::new("new", "a"),
  ])
  // 新卡不计入平均：第 0 天平均 R=1，10 天后平均 R=0.9
  let curve = deck.average_retention_curve(0, [0, 10])
  assert_true(insight_approx(curve[0].retrievability, 1.0))
  assert_true(insight_approx(curve[1].retrievability, 0.9))
  // 期望记住张数 = 0.9 + 0.9 = 1.8
  assert_true(insight_approx(deck.expected_recall_count(10), 1.8))
  // 空卡组 / 全新卡组
  let empty = Deck::new([])
  assert_true(insight_approx(empty.expected_recall_count(0), 0.0))
  let blank = empty.average_retention_curve(0, [0, 7])
  assert_true(blank[1].retrievability == 0.0)
}

///|
test "retention: median retrievability resists outliers" {
  // 三张卡在第 40 天的 R 分别为 0.9（elapsed=S=10）、1.0（刚复习）、
  // 0.718（elapsed=40, S=10），中位 0.9，平均约 0.873
  // （注意 last_review_day<0 表示未复习，不能用负天数造已复习卡）
  let deck = Deck::new([
    insight_card(10.0, 30),
    insight_card(10.0, 40),
    insight_card(10.0, 0),
  ])
  assert_true(insight_approx(deck.median_retrievability(40), 0.9))
  // 偶数张取中间两数平均
  let pair = Deck::new([insight_card(10.0, 10), insight_card(10.0, 0)])
  assert_true(insight_approx(pair.median_retrievability(10), 0.95))
  assert_true(Deck::new([]).median_retrievability(0) == 0.0)
}

///|
test "retention: crossing list warns before dropping below target" {
  // 今天第 5 天、目标 0.9、窗口 5 天：
  // S=3 的卡第 3 天跌破（入选），S=1 的卡第 1 天跌破（入选且更靠前），
  // S=10 的卡第 10 天才跌破（窗口外），S=1 且第 0 天复习、
  // 今天第 5 天看的已跌破（不入选）
  let soon = insight_named_card("soon", 3.0, 5)
  let sooner = insight_named_card("sooner", 1.0, 5)
  let later = insight_named_card("later", 10.0, 5)
  let gone = insight_named_card("gone", 1.0, 0)
  let deck = Deck::new([soon, later, gone, sooner, Card::new("new", "a")])
  let crossing = deck.cards_crossing_retention(5, 5.0, 0.9)
  assert_eq(crossing.length(), 2)
  assert_eq(crossing[0].question, "sooner")
  assert_eq(crossing[1].question, "soon")
  assert_eq(deck.cards_crossing_retention(5, -1.0, 0.9).length(), 0)
}

///|
test "retention: retention stats counts below target lines" {
  // 第 100 天：A 刚复习 R=1；B elapsed=S=10，R=0.9 整（不算跌破）；
  // C S=1、elapsed=100，R≈0.202，三条线全跌破
  let deck = Deck::new([
    insight_card(10.0, 100),
    insight_card(10.0, 90),
    insight_card(1.0, 0),
  ])
  let stats = deck.retention_stats(100)
  assert_eq(stats.reviewed, 3)
  assert_eq(stats.below_90, 1)
  assert_eq(stats.below_80, 1)
  assert_eq(stats.below_70, 1)
  assert_true(insight_approx(stats.median_retrievability, 0.9))
  assert_true(insight_approx(stats.below_90_rate(), 1.0 / 3.0))
  // 平均 (1 + 0.9 + 0.202)/3 ≈ 0.701 -> 70%
  assert_eq(
    stats.to_text(),
    "已复习 3 张，平均记得概率 70%，中位 90%，跌破90% 1 张，跌破80% 1 张，跌破70% 1 张",
  )
  let empty_stats = Deck::new([]).retention_stats(0)
  assert_eq(empty_stats.reviewed, 0)
  assert_true(empty_stats.below_90_rate() == 0.0)
}

///|
test "leech: severity boundaries at default threshold 8" {
  let card = insight_card(5.0, 0)
  card.lapses = 3
  assert_true(card.leech_severity(8) == LeechNone)
  card.lapses = 4
  assert_true(card.leech_severity(8) == LeechWatch)
  card.lapses = 7
  assert_true(card.leech_severity(8) == LeechWatch)
  card.lapses = 8
  assert_true(card.leech_severity(8) == LeechConfirmed)
  card.lapses = 15
  assert_true(card.leech_severity(8) == LeechConfirmed)
  card.lapses = 16
  assert_true(card.leech_severity(8) == LeechSevere)
}

///|
test "leech: custom threshold and default fallback" {
  let card = insight_card(5.0, 0)
  // 阈值 3：观察线向上取整为 2
  card.lapses = 1
  assert_true(card.leech_severity(3) == LeechNone)
  card.lapses = 2
  assert_true(card.leech_severity(3) == LeechWatch)
  card.lapses = 3
  assert_true(card.leech_severity(3) == LeechConfirmed)
  card.lapses = 6
  assert_true(card.leech_severity(3) == LeechSevere)
  // threshold<=0 用默认 8
  card.lapses = 8
  assert_true(card.leech_severity(0) == LeechConfirmed)
  assert_true(card.leech_severity(-1) == LeechConfirmed)
  assert_eq(default_leech_threshold(), 8)
}

///|
test "leech: is_leech and leech_score" {
  let card = insight_card(5.0, 0)
  card.lapses = 7
  assert_true(!card.is_leech(8))
  card.lapses = 12
  assert_true(card.is_leech(8))
  // 指数 = 12/8 = 1.5
  assert_true(insight_approx(card.leech_score(8), 1.5))
  card.lapses = 0
  assert_true(card.leech_score(8) == 0.0)
}

///|
test "leech: advice and labels differ by severity" {
  let card = insight_card(5.0, 0)
  card.lapses = 0
  let a0 = card.leech_advice(8)
  card.lapses = 5
  let a1 = card.leech_advice(8)
  card.lapses = 9
  let a2 = card.leech_advice(8)
  card.lapses = 20
  let a3 = card.leech_advice(8)
  assert_true(a0 != a1 && a1 != a2 && a2 != a3)
  assert_eq(LeechNone.label(), "正常")
  assert_eq(LeechWatch.label(), "观察")
  assert_eq(LeechConfirmed.label(), "水蛭卡")
  assert_eq(LeechSevere.label(), "严重水蛭卡")
}

///|
test "leech: report counts, rate and max" {
  let mk = fn(lapses : Int32) -> Card {
    let c = insight_card(5.0, 0)
    c.lapses = lapses
    c
  }
  let deck = Deck::new([mk(0), mk(5), mk(8), mk(20)])
  let report = deck.leech_report(8)
  assert_eq(report.total, 4)
  assert_eq(report.watch, 1)
  assert_eq(report.confirmed, 1)
  assert_eq(report.severe, 1)
  assert_eq(report.max_lapses, 20)
  assert_true(insight_approx(report.leech_rate, 0.5))
  assert_eq(
    report.to_text(),
    "总卡 4，观察 1 张，水蛭卡 1 张，严重 1 张，确诊率 50%，最高遗忘 20 次",
  )
  let empty = Deck::new([]).leech_report(8)
  assert_true(empty.leech_rate == 0.0)
  assert_eq(empty.max_lapses, 0)
}

///|
test "leech: leeches sorted by lapses then difficulty, watchlist separate" {
  let mk = fn(q : String, lapses : Int32, difficulty : Double) -> Card {
    let c = insight_named_card(q, 5.0, 0)
    c.lapses = lapses
    c.difficulty = difficulty
    c
  }
  let deck = Deck::new([
    mk("a", 8, 9.0),
    mk("b", 20, 3.0),
    mk("c", 8, 4.0),
    mk("d", 6, 9.0),
    mk("e", 1, 9.0),
  ])
  let leeches = deck.leeches(8)
  assert_eq(leeches.length(), 3)
  assert_eq(leeches[0].question, "b")
  // lapses 相同（8）时难度高者靠前
  assert_eq(leeches[1].question, "a")
  assert_eq(leeches[2].question, "c")
  let watch = deck.leech_watchlist(8)
  assert_eq(watch.length(), 1)
  assert_eq(watch[0].question, "d")
}

///|
test "health: stage classification covers four stages" {
  assert_true(Card::new("q", "a").stage() == StageNew)
  // 刚学：连对 1 次、间隔 1 天
  let learning = insight_card(1.0, 0)
  learning.repetitions = 1
  learning.interval = 1
  assert_true(learning.stage() == StageLearning)
  // 刚遗忘被打回：连对清零
  let lapsed = insight_card(1.0, 0)
  lapsed.repetitions = 0
  lapsed.interval = 1
  assert_true(lapsed.stage() == StageLearning)
  // 复习中：连对 2 次、间隔 6 天
  let reviewing = insight_card(6.0, 0)
  reviewing.repetitions = 2
  reviewing.interval = 6
  assert_true(reviewing.stage() == StageReviewing)
  // 已掌握：连对 3 次、间隔 21 天
  let mastered = insight_card(30.0, 0)
  mastered.repetitions = 3
  mastered.interval = 21
  assert_true(mastered.stage() == StageMastered)
  assert_eq(StageNew.label(), "新卡")
  assert_eq(StageMastered.label(), "已掌握")
}

///|
test "health: stage distribution is exhaustive and shares sum to one" {
  let learning = insight_card(1.0, 0)
  learning.repetitions = 1
  learning.interval = 1
  let reviewing = insight_card(6.0, 0)
  reviewing.repetitions = 2
  reviewing.interval = 6
  let mastered = insight_card(30.0, 0)
  mastered.repetitions = 4
  mastered.interval = 30
  let deck = Deck::new([Card::new("n", "a"), learning, reviewing, mastered])
  let dist = deck.stage_distribution()
  assert_eq(dist.total, 4)
  assert_eq(dist.new_cards + dist.learning + dist.reviewing + dist.mastered, 4)
  let share_sum = dist.share(StageNew) +
    dist.share(StageLearning) +
    dist.share(StageReviewing) +
    dist.share(StageMastered)
  assert_true(insight_approx(share_sum, 1.0))
  assert_true(insight_approx(dist.share(StageMastered), 0.25))
  assert_true(Deck::new([]).stage_distribution().share(StageNew) == 0.0)
}

///|
test "health: distribution stats with linear-interpolation quartiles" {
  // [1,2,3,4]：均值 2.5，中位 2.5，p25 位置 0.75 -> 1.75，
  // p75 位置 2.25 -> 3.25，IQR 1.5
  let stats = distribution_stats([4.0, 1.0, 3.0, 2.0])
  assert_eq(stats.count, 4)
  assert_true(insight_approx(stats.mean, 2.5))
  assert_true(insight_approx(stats.median, 2.5))
  assert_true(insight_approx(stats.p25, 1.75))
  assert_true(insight_approx(stats.p75, 3.25))
  assert_true(insight_approx(stats.iqr(), 1.5))
  assert_true(insight_approx(stats.min, 1.0))
  assert_true(insight_approx(stats.max, 4.0))
  // 不修改输入顺序
  let input = [4.0, 1.0, 3.0, 2.0]
  let _ = distribution_stats(input)
  assert_true(input[0] == 4.0)
  // 空与单元素
  assert_eq(distribution_stats([]).count, 0)
  let single = distribution_stats([7.0])
  assert_true(insight_approx(single.median, 7.0))
  assert_true(insight_approx(single.p25, 7.0))
}

///|
test "health: stability difficulty interval distributions respect sources" {
  let a = insight_card(10.0, 0)
  a.difficulty = 8.0
  a.interval = 10
  let b = insight_card(20.0, 0)
  b.difficulty = 4.0
  b.interval = 20
  // SM-2 卡：无 FSRS 难度，稳定性用间隔近似
  let sm2 = insight_card(0.0, 0)
  sm2.difficulty = 0.0
  sm2.interval = 6
  let deck = Deck::new([a, b, sm2, Card::new("new", "a")])
  let stab = deck.stability_distribution()
  assert_eq(stab.count, 3)
  assert_true(insight_approx(stab.median, 10.0))
  let diff = deck.difficulty_distribution()
  assert_eq(diff.count, 2)
  assert_true(insight_approx(diff.mean, 6.0))
  let intv = deck.interval_distribution()
  assert_eq(intv.count, 3)
  assert_true(insight_approx(intv.max, 20.0))
}

///|
test "health: retrievability distribution at a moment" {
  // 第 10 天两张已复习卡 R 为 1.0 与 0.9，新卡不计
  let deck = Deck::new([
    insight_card(10.0, 10),
    insight_card(10.0, 0),
    Card::new("new", "a"),
  ])
  let dist = deck.retrievability_distribution(10)
  assert_eq(dist.count, 2)
  assert_true(insight_approx(dist.mean, 0.95))
  assert_true(insight_approx(dist.min, 0.9))
  assert_true(insight_approx(dist.max, 1.0))
}

///|
test "health: perfect deck scores 100, empty deck scores 0" {
  let mastered = insight_card(30.0, 10)
  mastered.repetitions = 5
  mastered.interval = 60
  let report = Deck::new([mastered]).health_report(10)
  // 阶段分 1.0、全组平均 R 1.0 -> 100 分
  assert_true(insight_approx(report.health_score, 100.0))
  assert_eq(report.grade(), "A")
  assert_eq(report.leech_count, 0)
  let empty = Deck::new([]).health_report(0)
  assert_true(empty.health_score == 0.0)
  assert_eq(empty.grade(), "E")
}

///|
test "health: mixed deck score follows published formula" {
  // 一张已掌握且刚复习（R=1）、一张新卡：
  // 阶段分 = 1/2 = 0.5，全组平均 R = 1/2 = 0.5
  // score = 100 * (0.6*0.5 + 0.4*0.5) = 50 -> D 级
  let mastered = insight_card(30.0, 10)
  mastered.repetitions = 5
  mastered.interval = 60
  mastered.lapses = 9
  let deck = Deck::new([mastered, Card::new("new", "a")])
  let report = deck.health_report(10)
  assert_true(insight_approx(report.health_score, 50.0))
  assert_eq(report.grade(), "D")
  assert_eq(report.mastered, 1)
  assert_eq(report.new_cards, 1)
  assert_eq(report.leech_count, 1)
  assert_true(insight_approx(report.avg_retrievability, 1.0))
}

///|
test "health: grade thresholds" {
  let mk = fn(score : Double) -> HealthReport {
    {
      total: 1,
      new_cards: 0,
      learning: 0,
      reviewing: 0,
      mastered: 1,
      avg_retrievability: 1.0,
      health_score: score,
      leech_count: 0,
    }
  }
  assert_eq(mk(85.0).grade(), "A")
  assert_eq(mk(84.9).grade(), "B")
  assert_eq(mk(70.0).grade(), "B")
  assert_eq(mk(55.0).grade(), "C")
  assert_eq(mk(40.0).grade(), "D")
  assert_eq(mk(39.9).grade(), "E")
}

///|
test "streak: normalize sorts, dedups and drops negatives" {
  let days = normalize_study_days([5, 3, 5, -1, 4, 3])
  assert_eq(days.length(), 3)
  assert_eq(days[0], 3)
  assert_eq(days[1], 4)
  assert_eq(days[2], 5)
  assert_eq(normalize_study_days([]).length(), 0)
}

///|
test "streak: current streak with one-day grace" {
  // 今天第 12 天学了：10、11、12 连续 -> 3
  assert_eq(current_streak([10, 11, 12], 12), 3)
  // 今天没学、昨天学了：streak 存活，仍为 3
  assert_eq(current_streak([10, 11, 12], 13), 3)
  // 两天没学：清零
  assert_eq(current_streak([10, 11, 12], 14), 0)
  // 中间断过：只数最近一段
  assert_eq(current_streak([1, 2, 3, 10, 11], 11), 2)
  // 未来的记录不影响今天的 streak
  assert_eq(current_streak([10, 11, 99], 11), 2)
  assert_eq(current_streak([], 11), 0)
}

///|
test "streak: longest streak finds best run anywhere" {
  assert_eq(longest_streak([1, 2, 3, 7, 8, 9, 10, 20]), 4)
  assert_eq(longest_streak([5]), 1)
  assert_eq(longest_streak([]), 0)
  // 重复与乱序不影响
  assert_eq(longest_streak([3, 1, 2, 2]), 3)
}

///|
test "streak: day count and consistency over window" {
  let days = [1, 2, 4, 7, 8, 9, 10]
  assert_eq(study_day_count(days, 4, 9), 4)
  assert_eq(study_day_count(days, 9, 4), 0)
  // 近 10 天（第 1-10 天）学了 7 天 -> 0.7
  assert_true(insight_approx(study_consistency(days, 10, 10), 0.7))
  // 近 7 天（第 4-10 天）学了 5 天 -> 5/7
  assert_true(insight_approx(study_consistency(days, 10, 7), 5.0 / 7.0))
  assert_true(study_consistency(days, 10, 0) == 0.0)
}

///|
test "streak: days since last study" {
  match days_since_last_study([1, 5, 9], 12) {
    Some(d) => assert_eq(d, 3)
    None => assert_true(false)
  }
  match days_since_last_study([12], 12) {
    Some(d) => assert_eq(d, 0)
    None => assert_true(false)
  }
  assert_true(days_since_last_study([], 12) is None)
  assert_true(days_since_last_study([99], 12) is None)
}

///|
test "streak: report aggregates and renders" {
  // 第 1-3 天、5-10 天学习，今天第 10 天
  let report = streak_report([1, 2, 3, 5, 6, 7, 8, 9, 10], 10)
  assert_eq(report.current, 6)
  assert_eq(report.longest, 6)
  assert_eq(report.total_days, 9)
  assert_eq(report.last_study_day, 10)
  // 近 30 天学了 9 天 -> 30%
  assert_true(insight_approx(report.consistency_30, 0.3))
  assert_eq(
    report.to_text(),
    "连续学习 6 天，最长纪录 6 天，累计学习 9 天，近30天坚持率 30%",
  )
  let empty = streak_report([], 10)
  assert_eq(empty.current, 0)
  assert_eq(empty.last_study_day, -1)
}

///|
test "streak: deck snapshot active days are a lower bound" {
  let deck = Deck::new([
    insight_card(5.0, 8),
    insight_card(5.0, 9),
    insight_card(5.0, 9),
    insight_card(5.0, 10),
    Card::new("new", "a"),
  ])
  let days = deck.active_days()
  assert_eq(days.length(), 3)
  assert_eq(days[0], 8)
  assert_eq(deck.current_streak(10), 3)
  // 宽限：今天第 11 天还没学，streak 仍存活
  assert_eq(deck.current_streak(11), 3)
  assert_eq(deck.current_streak(12), 0)
}

///|
test "grades: distribution counts, rates and mean" {
  let mk = fn(grade : Int32) -> Card {
    let c = insight_card(5.0, 0)
    c.last_grade = grade
    c
  }
  // 评分 0,1,2,3,4,5,5 加一张新卡
  let deck = Deck::new([
    mk(0),
    mk(1),
    mk(2),
    mk(3),
    mk(4),
    mk(5),
    mk(5),
    Card::new("new", "a"),
  ])
  let dist = deck.grade_distribution()
  assert_eq(dist.total, 8)
  assert_eq(dist.unreviewed, 1)
  assert_eq(dist.reviewed, 7)
  assert_eq(dist.grade5, 2)
  assert_eq(dist.grade0, 1)
  // 平均 (0+1+2+3+4+5+5)/7 = 20/7 ≈ 2.857
  assert_true(insight_approx(dist.mean_grade, 20.0 / 7.0))
  // 通过率 4/7，Again 率 2/7，Easy 率 2/7
  assert_true(insight_approx(dist.pass_rate, 4.0 / 7.0))
  assert_true(insight_approx(dist.again_rate, 2.0 / 7.0))
  assert_true(insight_approx(dist.easy_rate, 2.0 / 7.0))
}

///|
test "grades: count_of and share_of including unreviewed" {
  let mk = fn(grade : Int32) -> Card {
    let c = insight_card(5.0, 0)
    c.last_grade = grade
    c
  }
  let deck = Deck::new([mk(5), mk(5), mk(3), Card::new("new", "a")])
  let dist = deck.grade_distribution()
  assert_eq(dist.count_of(5), 2)
  assert_eq(dist.count_of(-1), 1)
  assert_eq(dist.count_of(9), 0)
  assert_true(insight_approx(dist.share_of(5), 2.0 / 3.0))
  // 未复习占比以总卡为分母
  assert_true(insight_approx(dist.share_of(-1), 0.25))
}

///|
test "grades: empty deck and text rendering" {
  let empty = Deck::new([]).grade_distribution()
  assert_eq(empty.total, 0)
  assert_true(empty.pass_rate == 0.0)
  assert_true(empty.mean_grade == 0.0)
  assert_true(empty.share_of(5) == 0.0)
  assert_true(empty.share_of(-1) == 0.0)
  // 两张 5 分、一张 4 分：平均 4.7，通过率 100%，Again 率 0%
  let mk = fn(grade : Int32) -> Card {
    let c = insight_card(5.0, 0)
    c.last_grade = grade
    c
  }
  let dist = Deck::new([mk(5), mk(5), mk(4)]).grade_distribution()
  assert_eq(
    dist.to_text(),
    "总卡 3，未复习 0，最近评分 0分 0、1分 0、2分 0、3分 0、4分 1、5分 2，平均 4.7 分，通过率 100%，Again率 0%",
  )
}

///|
test "grades: distribution reflects real SM-2 reviews" {
  let a = Card::new("a", "x")
  let b = Card::new("b", "x")
  let c = Card::new("c", "x")
  a.review(5, 0)
  b.review(2, 0)
  // c 从未复习
  let dist = Deck::new([a, b, c]).grade_distribution()
  assert_eq(dist.grade5, 1)
  assert_eq(dist.grade2, 1)
  assert_eq(dist.unreviewed, 1)
  assert_true(insight_approx(dist.pass_rate, 0.5))
  // b 遗忘一次，离 leech 还远
  assert_true(!b.is_leech(8))
  assert_eq(b.lapses, 1)
}
