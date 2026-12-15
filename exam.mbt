///|
/// 考试冲刺计划：面向「期末考试日期已定」的复习场景。
///
/// 纯调度引擎只回答「这张卡何时到期」；冲刺计划回答学生真正的问题：
/// 「离考试还有 N 天，每天要复习多少张才来得及？按现在的速度考前能掌握多少？」
///
/// 估算模型（透明、可解释）：
/// - 未掌握卡片每张约需再复习 2 次（一次学习/纠错 + 一次巩固）；
/// - 错题额外 +1 次；未学新卡额外 +1 次（首次学习）；
/// - 所需总复习量 / 剩余天数 = 每日配额（向上取整）；
/// - 给定每日上限，推算考前可完成的复习量与预计掌握卡数。

///|
pub struct ExamPlan {
  days_left : Int32
  total : Int32
  mastered : Int32
  required_reviews : Int32
  daily_quota : Int32
  feasible : Bool
  projected_mastered : Int32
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
/// 生成冲刺计划。`daily_limit` 为每天最多能复习的卡数。
pub fn Deck::exam_plan(
  self : Deck,
  today : Int32,
  exam_day : Int32,
  daily_limit : Int32,
) -> ExamPlan {
  let days_left = if exam_day > today { exam_day - today } else { 0 }
  let mut mastered = 0
  let mut required = 0
  for card in self.cards {
    if card.is_mastered() {
      mastered = mastered + 1
    } else {
      required = required + 2
      if card.is_wrong() {
        required = required + 1
      }
      if card.last_review_day < 0 {
        required = required + 1
      }
    }
  }
  let quota = if days_left == 0 {
    required
  } else {
    ceil_div(required, days_left)
  }
  let capacity = daily_limit * days_left
  let done = if capacity < required { capacity } else { required }
  let unmastered = self.cards.length() - mastered
  // 完成比例映射到预计新掌握卡数（保守取整）
  let newly = if required == 0 { 0 } else { unmastered * done / required }
  {
    days_left,
    total: self.cards.length(),
    mastered,
    required_reviews: required,
    daily_quota: quota,
    feasible: quota <= daily_limit,
    projected_mastered: mastered + newly,
  }
}

///|
pub fn ExamPlan::to_text(self : ExamPlan) -> String {
  "距考试 " +
  self.days_left.to_string() +
  " 天，总卡 " +
  self.total.to_string() +
  "，已掌握 " +
  self.mastered.to_string() +
  "，还需复习约 " +
  self.required_reviews.to_string() +
  " 次，建议每天 " +
  self.daily_quota.to_string() +
  " 张，" +
  (if self.feasible {
    "按上限来得及"
  } else {
    "超过每日上限，需提前或加量"
  }) +
  "，考前预计掌握 " +
  self.projected_mastered.to_string() +
  " 张"
}
