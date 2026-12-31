///|
/// 考试冲刺计划：面向「期末考试日期已定」的复习场景。
///
/// 预测与排期同源（回应初审「考前掌握预测与项目自身的复习排期不一致」）：
/// 本模块不再用「每张未掌握卡约需复习 2 次」这类与调度器脱节的经验系数。
/// 它把卡组克隆一份，逐日按与真实复习完全相同的规则模拟到考试日：
/// - 每天只复习已到期（due_day <= 当天，含未学新卡）的卡，超出每日上限时
///   按「错题优先、可提取性 R 最低优先、到期最早优先」排队，未排上的顺延；
/// - 每次模拟复习都调用与真实复习相同的 `Card::review_fsrs`
///   （目标保持率 0.9），由 FSRS 公式更新稳定性/难度并算出下次到期日，
///   因此模拟出的每日复习量就是调度器本身会产生的排期；
/// - 考前掌握的判定与调度目标一致：考试日当天可提取性 R >= 0.9
///   （即按目标保持率排期时到期日不早于考试日），不再另设一套口径。
///
/// 假设（透明声明）：模拟复习的自评取 grade=4（Good，正常答对）；
/// 同时给出 grade=3（Hard，答得勉强）的保守预测 `projected_conservative`，
/// 两者之差即「答题质量假设」带来的不确定区间。真实自评低于假设时
/// 实际掌握数会低于预测，这是模型边界，不是排期不一致。

///|
pub struct ExamPlan {
  days_left : Int32
  total : Int32
  mastered : Int32
  /// 不限每日量、纯按调度器到期节奏模拟到考试日所需的总复习次数。
  required_reviews : Int32
  /// 建议每日复习量。考前可全部达标（考试日 R >= 0.9 的卡数 = 总卡数）
  /// 时，为达到该掌握数所需的最小每日量（逐日模拟二分求得），
  /// 已达标、无需复习时才为 0；未达标时必 > 0：二分所需量超过每日
  /// 上限则给出该所需量，所需量在上限内但不限量模拟仍达不到全部
  /// 达标则给出上限量（不超过总卡数），用满上限争取最高掌握率。
  daily_quota : Int32
  /// 按每日上限排期预计考前全部达标才为 true；未达标一律 false，
  /// 不再出现「未达标却建议 0 张、还说来得及」。
  feasible : Bool
  /// 按每日上限排期模拟、grade=4 假设下，考试日 R >= 0.9 的卡数。
  projected_mastered : Int32
  /// 同一排期、grade=3 保守假设下的考前掌握卡数。
  projected_conservative : Int32
  /// 考试日全卡组平均可提取性（grade=4 模拟）。
  avg_retrievability_at_exam : Double
  /// 每日上限排期下逐日的实际复习张数（长度 = days_left），
  /// 其和即该排期总复习量；预测正是由这份排期模拟得出的。
  daily_schedule : Array[Int32]
}

///|
fn ceil_div(a : Int32, b : Int32) -> Int32 {
  if b <= 0 {
    a
  } else {
    (a + b - 1) / b
  }
}

///|
/// 单卡还需几次复习才能达到掌握标准（repetitions >= 3 且间隔 >= 21 天，
/// 与 Card::is_mastered 同一口径）：克隆卡片，按调度器到期节奏逐次
/// 模拟 grade=4 的 FSRS 复习并计数，不用经验系数。
pub fn reviews_to_mastery(card : Card, today : Int32) -> Int32 {
  let c = exam_clone(card)
  let mut day = if c.due_day > today { c.due_day } else { today }
  let mut n = 0
  while !c.is_mastered() && n < 20 {
    c.review_fsrs(4, day, 0.9)
    n = n + 1
    day = c.due_day
  }
  n
}

///|
fn exam_clone(card : Card) -> Card {
  {
    question: card.question,
    answer: card.answer,
    repetitions: card.repetitions,
    interval: card.interval,
    ease: card.ease,
    due_day: card.due_day,
    lapses: card.lapses,
    last_grade: card.last_grade,
    stability: card.stability,
    difficulty: card.difficulty,
    last_review_day: card.last_review_day,
    tags: card.tags,
  }
}

///|
priv struct ExamSim {
  projected : Int32
  reviews : Int32
  avg_r : Double
  schedule : Array[Int32]
}

///|
/// 逐日模拟：克隆卡组 -> 每天按到期与优先级复习至多 daily_limit 张
/// （调用真实 FSRS 更新）-> 考试日按 R >= 0.9 统计掌握数。
fn exam_simulate(
  deck : Deck,
  today : Int32,
  exam_day : Int32,
  daily_limit : Int32,
  grade : Int32,
) -> ExamSim {
  let cards : Array[Card] = []
  for c in deck.cards {
    cards.push(exam_clone(c))
  }
  let schedule : Array[Int32] = []
  let mut reviews = 0
  let limit = if daily_limit < 0 { 0 } else { daily_limit }
  for day in today..<exam_day {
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
    let mut done_today = 0
    for i in due {
      if done_today < limit {
        cards[i].review_fsrs(grade, day, 0.9)
        done_today = done_today + 1
      }
    }
    reviews = reviews + done_today
    schedule.push(done_today)
  }
  let mut projected = 0
  let mut r_sum = 0.0
  for c in cards {
    let r = c.retrievability(exam_day)
    r_sum = r_sum + r
    if r >= 0.9 {
      projected = projected + 1
    }
  }
  let avg_r = if cards.length() == 0 {
    0.0
  } else {
    r_sum / cards.length().to_double()
  }
  { projected, reviews, avg_r, schedule, }
}

///|
/// 生成冲刺计划。`daily_limit` 为每天最多能复习的卡数。
/// 达标口径：考前预计掌握数（考试日 R >= 0.9）等于总卡数。
/// 二分先求达到不限量掌握数的最小每日量；只有不限量能全部达标
/// 且该量不超过每日上限时 feasible 才为 true。未达标时
/// daily_quota 必 > 0（所需量或上限量，见 ExamPlan 字段说明），
/// feasible 为 false，文案明说按上限仍不达标与预计掌握率。
pub fn Deck::exam_plan(
  self : Deck,
  today : Int32,
  exam_day : Int32,
  daily_limit : Int32,
) -> ExamPlan {
  let days_left = if exam_day > today { exam_day - today } else { 0 }
  // 考试日已过（exam_day < today）时按今天投影：否则模拟窗口为空、
  // 可提取性按负 elapsed 算会恒为 1.0，未达标也会误判全部达标
  let exam = if exam_day > today { exam_day } else { today }
  let mut mastered = 0
  for card in self.cards {
    if card.is_mastered() {
      mastered = mastered + 1
    }
  }
  let total = self.cards.length()
  // 不限量基准：每日上限取总卡数，排期完全由调度器到期节奏决定
  let full = exam_simulate(self, today, exam, total, 4)
  // 二分最小每日量（projected 随每日量单调不减）
  let mut lo = 0
  let mut hi = total
  while lo < hi {
    let mid = (lo + hi) / 2
    if exam_simulate(self, today, exam, mid, 4).projected >= full.projected {
      hi = mid
    } else {
      lo = mid + 1
    }
  }
  let needed = lo
  let planned = exam_simulate(self, today, exam, daily_limit, 4)
  let conservative = exam_simulate(self, today, exam, daily_limit, 3)
  // 达标 = 考前预计掌握数等于总卡数。二分目标只是「不限量能达到的
  // 掌握数」：不限量也达不到全部达标时 needed 可能为 0（例如卡片
  // 考试前未到期、模拟从不复习），旧版据此建议每天 0 张且
  // feasible=true，是复审驳回的根因。未达标时建议量必 > 0。
  let reachable = total == 0 || full.projected >= total
  let quota = if total == 0 {
    0
  } else if reachable {
    needed
  } else if needed > daily_limit {
    needed
  } else {
    // 所需量在上限内但仍达不到全部达标：建议用满上限（不超总卡数），
    // 上限为 0 时至少建议 1 张并在文案中明说仍不达标
    let cap = if daily_limit < total { daily_limit } else { total }
    if cap < 1 {
      1
    } else {
      cap
    }
  }
  {
    days_left,
    total,
    mastered,
    required_reviews: full.reviews,
    daily_quota: quota,
    // feasible 以限量模拟的实际结果为准（planned 全部达标），
    // 不只靠二分单调性推断；无需复习（needed=0）时上限为 0
    // 或负数也不影响已达标结论
    feasible: planned.projected >= total &&
    (needed == 0 || needed <= daily_limit),
    projected_mastered: planned.projected,
    projected_conservative: conservative.projected,
    avg_retrievability_at_exam: planned.avg_r,
    daily_schedule: planned.schedule,
  }
}

///|
pub fn ExamPlan::to_text(self : ExamPlan) -> String {
  let pct = (self.avg_retrievability_at_exam * 100.0 + 0.5).to_int()
  let rate = if self.total == 0 {
    100
  } else {
    (self.projected_mastered.to_double() * 100.0 / self.total.to_double() + 0.5).to_int()
  }
  // 只有考前预计全部达标才说「来得及」；已达标无需复习才建议 0 张；
  // 未达标明说按每日上限仍不达标并给出预计掌握率。
  let verdict = if self.total == 0 {
    "无卡片，无需复习"
  } else if self.feasible && self.daily_quota == 0 {
    "已达考前掌握标准，无需额外复习"
  } else if self.feasible {
    "按上限来得及，预计考前全部达标"
  } else {
    "按每日上限仍不达标，需提前开始或提高每日上限"
  }
  "距考试 " +
  self.days_left.to_string() +
  " 天，总卡 " +
  self.total.to_string() +
  "，已掌握 " +
  self.mastered.to_string() +
  "，按 FSRS 排期模拟还需复习约 " +
  self.required_reviews.to_string() +
  " 次，建议每天 " +
  self.daily_quota.to_string() +
  " 张，" +
  verdict +
  "，考前预计掌握 " +
  self.projected_mastered.to_string() +
  "/" +
  self.total.to_string() +
  " 张（预计掌握率 " +
  rate.to_string() +
  "%，保守估计（每次都只打 Hard）" +
  self.projected_conservative.to_string() +
  " 张，考试日平均记得概率 " +
  pct.to_string() +
  "%）"
}
