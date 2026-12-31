///|
/// 学习 streak 与进度：连续学习天数、最长纪录、近期坚持率。
///
/// 数据来源的诚实说明：Card 只存每张卡的 `last_review_day`，
/// 不存完整复习历史，所以「哪天学过」无法从牌组精确还原——
/// 一张卡昨天复习、今天又复习，昨天那次就被覆盖了。
/// 因此本文件的核心 API 接收调用方维护的学习日列表
/// `Array[Int32]`（天序号，与 due_day 同一坐标系，起点由调用方定义），
/// 这是 streak 的准确口径；同时提供 `Deck::active_days` 从牌组
/// 快照近似提取活跃日（下界估计：只会少算、不会多算），
/// 适合没有外部日志时的粗略展示，文档中明确标注。
///
/// 当前 streak 的宽限规则：今天还没学、但昨天学了，streak 仍算存活
/// （一天还没结束，不应清零）；昨天也没学则 streak 为 0。
/// 这与 Duolingo 等应用的通行口径一致。

///|
/// 归一化学习日列表：剔除负数（无效天序号）、去重、升序排序。
/// 所有 streak 函数内部都会先归一化，调用方传原始日志即可；
/// 单独暴露是为了让调用方也能拿到干净列表做自己的统计。
pub fn normalize_study_days(days : Array[Int32]) -> Array[Int32] {
  let sorted : Array[Int32] = []
  for day in days {
    if day >= 0 {
      sorted.push(day)
    }
  }
  sorted.sort_by((a, b) => a.compare(b))
  let unique : Array[Int32] = []
  for day in sorted {
    if unique.length() == 0 || unique[unique.length() - 1] != day {
      unique.push(day)
    }
  }
  unique
}

///|
/// 归一化列表中是否包含某天（内部二分查找，列表已升序）。
fn study_days_contains(sorted : Array[Int32], day : Int32) -> Bool {
  let mut lo = 0
  let mut hi = sorted.length() - 1
  while lo <= hi {
    let mid = (lo + hi) / 2
    if sorted[mid] == day {
      return true
    } else if sorted[mid] < day {
      lo = mid + 1
    } else {
      hi = mid - 1
    }
  }
  false
}

///|
/// 当前连续学习天数：从今天（或宽限下的昨天）往回数连续有学习记录的天数。
/// 今天学了则从今天起数；今天没学但昨天学了则从昨天起数（streak 存活）；
/// 两天都没学返回 0。未来的天序号（> today）忽略。
pub fn current_streak(days : Array[Int32], today : Int32) -> Int32 {
  let sorted = normalize_study_days(days)
  let start = if study_days_contains(sorted, today) {
    today
  } else if study_days_contains(sorted, today - 1) {
    today - 1
  } else {
    return 0
  }
  let mut streak = 0
  let mut day = start
  while study_days_contains(sorted, day) {
    streak = streak + 1
    day = day - 1
  }
  streak
}

///|
/// 历史最长连续学习天数（任意时段）。空列表返回 0。
pub fn longest_streak(days : Array[Int32]) -> Int32 {
  let sorted = normalize_study_days(days)
  let mut best = 0
  let mut run = 0
  let mut prev = -2
  for day in sorted {
    run = if day == prev + 1 { run + 1 } else { 1 }
    if run > best {
      best = run
    }
    prev = day
  }
  best
}

///|
/// 区间 `[from_day, to_day]`（含两端）内的学习天数（去重后）。
/// `from_day > to_day` 返回 0。
pub fn study_day_count(
  days : Array[Int32],
  from_day : Int32,
  to_day : Int32,
) -> Int32 {
  if from_day > to_day {
    return 0
  }
  let mut count = 0
  for day in normalize_study_days(days) {
    if day >= from_day && day <= to_day {
      count = count + 1
    }
  }
  count
}

///|
/// 近期坚持率：最近 `window` 天（含今天，即 `[today-window+1, today]`）
/// 中有学习记录的天数占比，0-1。`window <= 0` 返回 0。
/// 例：window=30、坚持率 0.8 表示近一个月学了 24 天。
pub fn study_consistency(
  days : Array[Int32],
  today : Int32,
  window : Int32,
) -> Double {
  if window <= 0 {
    return 0.0
  }
  let count = study_day_count(days, today - window + 1, today)
  clamp_double(count.to_double() / window.to_double(), 0.0, 1.0)
}

///|
/// 距上次学习多少天：`today - 最近一次 <= today 的学习日`，
/// 今天学过为 0。从未学过（或记录全在未来）返回 None。
pub fn days_since_last_study(days : Array[Int32], today : Int32) -> Int32? {
  let sorted = normalize_study_days(days)
  let mut last = -1
  for day in sorted {
    if day <= today && day > last {
      last = day
    }
  }
  if last < 0 {
    None
  } else {
    Some(today - last)
  }
}

///|
/// Streak 报告：当前连续、最长纪录、累计学习天数、最近学习日、
/// 近 30 天坚持率，一页看全。
pub struct StreakReport {
  current : Int32
  longest : Int32
  total_days : Int32
  /// 最近一次学习日（<= today），从未学过为 -1。
  last_study_day : Int32
  /// 近 30 天坚持率，0-1，定义见 `study_consistency`。
  consistency_30 : Double
}

///|
/// 由学习日列表生成 streak 报告，口径见文件头与各字段注释。
pub fn streak_report(days : Array[Int32], today : Int32) -> StreakReport {
  let sorted = normalize_study_days(days)
  let mut last = -1
  let mut total = 0
  for day in sorted {
    if day <= today {
      total = total + 1
      if day > last {
        last = day
      }
    }
  }
  {
    current: current_streak(days, today),
    longest: longest_streak(days.filter(fn(day) { day <= today })),
    total_days: total,
    last_study_day: last,
    consistency_30: study_consistency(days, today, 30),
  }
}

///|
/// 把 streak 报告渲染成可读文本（百分比保留整数）。
pub fn StreakReport::to_text(self : StreakReport) -> String {
  "连续学习 " +
  self.current.to_string() +
  " 天，最长纪录 " +
  self.longest.to_string() +
  " 天，累计学习 " +
  self.total_days.to_string() +
  " 天，近30天坚持率 " +
  percent_text(self.consistency_30)
}

///|
/// 从牌组快照近似提取活跃日：全部卡片 `last_review_day` 的去重升序列表。
/// 这是下界估计——同一张卡多次复习只留下最近一次，
/// 因此真实学习天数只会比这里多、不会少。没有外部学习日志时
/// 可用它粗算 streak，有日志时应优先用日志版 API。
pub fn Deck::active_days(self : Deck) -> Array[Int32] {
  let days : Array[Int32] = []
  for card in self.cards {
    if card.last_review_day >= 0 {
      days.push(card.last_review_day)
    }
  }
  normalize_study_days(days)
}

///|
/// 用牌组快照近似的当前 streak（下界估计，口径见 `Deck::active_days`）。
/// 宽限规则与日志版 `current_streak` 相同。
pub fn Deck::current_streak(self : Deck, today : Int32) -> Int32 {
  current_streak(self.active_days(), today)
}
