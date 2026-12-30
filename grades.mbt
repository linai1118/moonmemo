///|
/// 评分分布与通过率统计：最近一次自评的分布长什么样。
///
/// 数据口径（重要）：Card 只存 `last_grade`（最近一次自评，0-5，
/// -1 为从未复习），不存评分历史。因此本文件的分布是
/// 「每张卡最近一次评分」的截面分布，不是全部历史评分的分布；
/// `pass_rate` 是「最近一次答对（>= 3）的卡占比」，
/// 可作实测保留率的代理指标，但与 FSRS 文献中
/// 「到期复习的答对率」不是同一口径，引用时须注明。
/// 模型预测侧的保留率分布见 retention.mbt 的 `RetentionStats`。
///
/// 评分语义（sm2.mbt）：5 完全记住、4 记住稍犹豫、3 勉强记住、
/// 2 没记住但眼熟、1 没记住不眼熟、0 完全没印象；
/// >= 3 视为答对，<= 1 对应 FSRS 的 Again。

///|
/// 最近一次评分的分布统计。各档计数之和加未复习数恒等于总卡数。
pub struct GradeDistribution {
  total : Int32
  unreviewed : Int32
  grade0 : Int32
  grade1 : Int32
  grade2 : Int32
  grade3 : Int32
  grade4 : Int32
  grade5 : Int32
  /// 已复习卡数（total - unreviewed）。
  reviewed : Int32
  /// 已复习卡的平均最近评分，0-5；无已复习卡为 0。
  mean_grade : Double
  /// 最近一次答对（>= 3）的卡占已复习卡的比例，0-1。
  pass_rate : Double
  /// 最近一次完全没记住（<= 1，即 FSRS Again）的比例，0-1。
  again_rate : Double
  /// 最近一次毫不费力（= 5）的比例，0-1。
  easy_rate : Double
}

///|
/// 统计卡组的最近评分分布，口径见文件头。
/// 超出 0-5 的异常 last_grade 按未复习处理（防御性，不应发生）。
pub fn Deck::grade_distribution(self : Deck) -> GradeDistribution {
  let counts : Array[Int32] = [0, 0, 0, 0, 0, 0]
  let mut unreviewed = 0
  let mut grade_sum = 0
  for card in self.cards {
    if card.last_grade >= 0 && card.last_grade <= 5 {
      counts[card.last_grade] = counts[card.last_grade] + 1
      grade_sum = grade_sum + card.last_grade
    } else {
      unreviewed = unreviewed + 1
    }
  }
  let total = self.cards.length()
  let reviewed = total - unreviewed
  let rate = fn(n : Int32) -> Double {
    if reviewed == 0 {
      0.0
    } else {
      n.to_double() / reviewed.to_double()
    }
  }
  {
    total,
    unreviewed,
    grade0: counts[0],
    grade1: counts[1],
    grade2: counts[2],
    grade3: counts[3],
    grade4: counts[4],
    grade5: counts[5],
    reviewed,
    mean_grade: if reviewed == 0 {
      0.0
    } else {
      grade_sum.to_double() / reviewed.to_double()
    },
    pass_rate: rate(counts[3] + counts[4] + counts[5]),
    again_rate: rate(counts[0] + counts[1]),
    easy_rate: rate(counts[5]),
  }
}

///|
/// 取某一档的张数：grade 为 0-5 返回对应档，-1 返回未复习数，
/// 其余返回 0。便于调用方循环渲染直方图。
pub fn GradeDistribution::count_of(
  self : GradeDistribution,
  grade : Int32,
) -> Int32 {
  match grade {
    -1 => self.unreviewed
    0 => self.grade0
    1 => self.grade1
    2 => self.grade2
    3 => self.grade3
    4 => self.grade4
    5 => self.grade5
    _ => 0
  }
}

///|
/// 某一档占已复习卡的比例（0-1）；grade=-1 时为未复习占总卡比例。
/// 无已复习卡（或空卡组）返回 0。
pub fn GradeDistribution::share_of(
  self : GradeDistribution,
  grade : Int32,
) -> Double {
  if grade == -1 {
    if self.total == 0 {
      0.0
    } else {
      self.unreviewed.to_double() / self.total.to_double()
    }
  } else if self.reviewed == 0 {
    0.0
  } else {
    self.count_of(grade).to_double() / self.reviewed.to_double()
  }
}

///|
/// 把评分分布渲染成可读文本（平均分保留一位小数、百分比保留整数）。
pub fn GradeDistribution::to_text(self : GradeDistribution) -> String {
  let mean10 = (self.mean_grade * 10.0 + 0.5).to_int()
  "总卡 " +
  self.total.to_string() +
  "，未复习 " +
  self.unreviewed.to_string() +
  "，最近评分 0分 " +
  self.grade0.to_string() +
  "、1分 " +
  self.grade1.to_string() +
  "、2分 " +
  self.grade2.to_string() +
  "、3分 " +
  self.grade3.to_string() +
  "、4分 " +
  self.grade4.to_string() +
  "、5分 " +
  self.grade5.to_string() +
  "，平均 " +
  (mean10 / 10).to_string() +
  "." +
  (mean10 % 10).to_string() +
  " 分，通过率 " +
  percent_text(self.pass_rate) +
  "，Again率 " +
  percent_text(self.again_rate)
}
