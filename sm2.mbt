///|
/// SM-2 间隔重复算法。
///
/// 出处：Piotr Wozniak 于 1987 年提出的 SuperMemo SM-2 算法，
/// 是 Anki 等间隔重复软件的理论基础。
///
/// 自评分数 grade 取值 0-5：
/// - 5：完全记住，毫不费力
/// - 4：记住，稍有犹豫
/// - 3：勉强记住，很吃力
/// - 2：没记住，但看到答案觉得眼熟
/// - 1：没记住，答案也不眼熟
/// - 0：完全没印象
///
/// 规则：
/// - grade < 3 视为遗忘：repetitions 清零，间隔重置为 1 天，lapses + 1；
/// - grade >= 3 视为答对：间隔依次为 1 天、6 天，之后乘以难度系数；
/// - 难度系数 ease 按公式更新，下限 1.3。
pub fn Card::review(self : Card, grade : Int32, today : Int32) -> Unit {
  let g = if grade < 0 { 0 } else if grade > 5 { 5 } else { grade }
  self.last_grade = g
  self.last_review_day = today
  if g < 3 {
    self.repetitions = 0
    self.interval = 1
    self.lapses = self.lapses + 1
  } else {
    self.repetitions = self.repetitions + 1
    self.interval = if self.repetitions == 1 {
      1
    } else if self.repetitions == 2 {
      6
    } else {
      (self.interval.to_double() * self.ease).to_int()
    }
    if self.interval < 1 {
      self.interval = 1
    }
    if self.interval > 365 {
      self.interval = 365
    }
  }
  // ease' = ease + (0.1 - (5 - grade) * (0.08 + (5 - grade) * 0.02))
  let q = (5 - g).to_double()
  let new_ease = self.ease + (0.1 - q * (0.08 + q * 0.02))
  self.ease = if new_ease < 1.3 { 1.3 } else { new_ease }
  self.due_day = today + self.interval
}
