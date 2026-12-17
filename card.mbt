///|
/// MoonMemo 卡片模型。
///
/// 一张卡片包含问题、答案，以及 SM-2 排期所需的复习状态：
/// - `repetitions`：连续答对（自评 >= 3）的次数
/// - `interval`：当前复习间隔（天）
/// - `ease`：难度系数（ease factor），初始 2.5，最低 1.3
/// - `due_day`：下次复习的到期日（以天为单位的序号，由调用方定义起点）
/// - `lapses`：遗忘次数（自评 < 3 的次数），用于错题本判定
pub struct Card {
  question : String
  answer : String
  mut repetitions : Int32
  mut interval : Int32
  mut ease : Double
  mut due_day : Int32
  mut lapses : Int32
  mut last_grade : Int32
  // FSRS 状态：稳定性（天）与难度（1-10），0 表示尚未用 FSRS 复习
  mut stability : Double
  mut difficulty : Double
  mut last_review_day : Int32
  mut tags : String
}

///|
/// 新建一张尚未复习过的卡片，默认今天（due_day = 0）到期。
pub fn Card::new(question : String, answer : String) -> Card {
  {
    question,
    answer,
    repetitions: 0,
    interval: 0,
    ease: 2.5,
    due_day: 0,
    lapses: 0,
    last_grade: -1,
    stability: 0.0,
    difficulty: 0.0,
    last_review_day: -1,
    tags: "",
  }
}

///|
/// 卡片在 `today` 是否到期需要复习。
pub fn Card::is_due(self : Card, today : Int32) -> Bool {
  self.due_day <= today
}

///|
/// 是否为错题：曾经遗忘过，且最近一次自评仍低于 3 分。
pub fn Card::is_wrong(self : Card) -> Bool {
  self.lapses > 0 && self.last_grade >= 0 && self.last_grade < 3
}

///|
/// 是否已掌握：连续答对至少 3 次且间隔达到 21 天以上。
pub fn Card::is_mastered(self : Card) -> Bool {
  self.repetitions >= 3 && self.interval >= 21
}

///|
/// 设置卡片标签（空格分隔，可多个）。跨包调用方用此方法打标签。
pub fn Card::set_tags(self : Card, tags : String) -> Unit {
  self.tags = tags
}
