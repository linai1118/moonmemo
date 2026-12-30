///|
/// Leech 卡检测：识别反复遗忘、怎么复习都记不住的卡。
///
/// 「Leech」（水蛭卡）是 Anki 社区的概念：一张卡反复答错、不断吞噬
/// 复习时间，却始终记不住，通常说明卡片本身有问题（问法含糊、
/// 一张卡塞了多个知识点、缺少助记线索），继续硬刷收益极低，
/// 正确处理是改写、拆分或暂停，而不是加量。
///
/// 判定依据：`Card.lapses`（遗忘次数）。本引擎中 lapses 的口径是
/// SM-2 自评 < 3、或 FSRS 评为 Again 的累计次数，即「低分次数」本身，
/// 因此不需要另存低分计数。需要说明的局限：Card 只存最近一次评分与
/// 累计 lapses，不存完整复习历史，所以无法算「遗忘率」
/// （lapses / 总复习次数），本文件只用绝对次数判定，与 Anki 的
/// leech threshold 机制一致（Anki 默认阈值 8 次）。
///
/// 分级定义（threshold 为调用方给定的阈值，<= 0 时用默认 8）：
/// - `LeechNone`：lapses < threshold/2，正常；
/// - `LeechWatch`：threshold/2 <= lapses < threshold，观察名单；
/// - `LeechConfirmed`：threshold <= lapses < 2*threshold，确诊水蛭卡；
/// - `LeechSevere`：lapses >= 2*threshold，严重，建议暂停或重写。

///|
/// Leech 严重程度分级，定义见文件头。
#derive(Eq, Debug)
pub enum LeechSeverity {
  LeechNone
  LeechWatch
  LeechConfirmed
  LeechSevere
}

///|
/// 默认 leech 阈值（遗忘次数），与 Anki 默认值一致。
pub fn default_leech_threshold() -> Int32 {
  8
}

///|
/// 归一化阈值：调用方传 <= 0 时用默认 8。
fn leech_threshold_or_default(threshold : Int32) -> Int32 {
  if threshold <= 0 {
    default_leech_threshold()
  } else {
    threshold
  }
}

///|
/// 卡片的 leech 严重程度，`threshold` 为确诊阈值（<= 0 用默认 8），
/// 分级边界见文件头。观察线取 threshold/2 向上取整，
/// 使小阈值（如 3）时观察线为 2 而不是 1。
pub fn Card::leech_severity(self : Card, threshold : Int32) -> LeechSeverity {
  let t = leech_threshold_or_default(threshold)
  let watch_line = (t + 1) / 2
  if self.lapses >= 2 * t {
    LeechSevere
  } else if self.lapses >= t {
    LeechConfirmed
  } else if self.lapses >= watch_line {
    LeechWatch
  } else {
    LeechNone
  }
}

///|
/// 是否确诊为 leech 卡（严重程度达到 Confirmed 或 Severe）。
pub fn Card::is_leech(self : Card, threshold : Int32) -> Bool {
  match self.leech_severity(threshold) {
    LeechConfirmed | LeechSevere => true
    LeechNone | LeechWatch => false
  }
}

///|
/// Leech 指数：`lapses / threshold`。>= 1.0 即确诊，>= 2.0 为严重，
/// 0.5 附近进入观察。无量纲，便于跨阈值比较与排序展示。
pub fn Card::leech_score(self : Card, threshold : Int32) -> Double {
  let t = leech_threshold_or_default(threshold)
  self.lapses.to_double() / t.to_double()
}

///|
/// 针对这张卡的处理建议（按严重程度分级给出可执行动作）。
/// 建议的依据是 leech 的常见成因：问法含糊、一卡多点、缺助记线索、
/// 前置知识缺失——对应改写、拆分、加线索、补前置，而不是加量硬刷。
pub fn Card::leech_advice(self : Card, threshold : Int32) -> String {
  match self.leech_severity(threshold) {
    LeechNone => "正常，按计划复习即可"
    LeechWatch =>
      "进入观察：检查问法是否含糊，下次答错就改写或补助记线索"
    LeechConfirmed =>
      "确诊水蛭卡：暂停硬刷，先改写问法、拆成一卡一知识点，或补例子与助记"
    LeechSevere =>
      "严重水蛭卡：建议暂停（suspend）或整卡重写，并检查是否缺前置知识"
  }
}

///|
/// 严重程度的中文标签，用于报告渲染。
pub fn LeechSeverity::label(self : LeechSeverity) -> String {
  match self {
    LeechNone => "正常"
    LeechWatch => "观察"
    LeechConfirmed => "水蛭卡"
    LeechSevere => "严重水蛭卡"
  }
}

///|
/// 卡组 leech 报告：各分级张数、确诊率与最惨一张的遗忘次数。
pub struct LeechReport {
  total : Int32
  watch : Int32
  confirmed : Int32
  severe : Int32
  /// 确诊（含严重）占总卡数的比例，0-1；空卡组为 0。
  leech_rate : Double
  max_lapses : Int32
}

///|
/// 统计卡组在给定阈值下的 leech 分布（`threshold <= 0` 用默认 8）。
pub fn Deck::leech_report(self : Deck, threshold : Int32) -> LeechReport {
  let mut watch = 0
  let mut confirmed = 0
  let mut severe = 0
  let mut max_lapses = 0
  for card in self.cards {
    match card.leech_severity(threshold) {
      LeechWatch => watch = watch + 1
      LeechConfirmed => confirmed = confirmed + 1
      LeechSevere => severe = severe + 1
      LeechNone => ()
    }
    if card.lapses > max_lapses {
      max_lapses = card.lapses
    }
  }
  let total = self.cards.length()
  {
    total,
    watch,
    confirmed,
    severe,
    leech_rate: if total == 0 {
      0.0
    } else {
      (confirmed + severe).to_double() / total.to_double()
    },
    max_lapses,
  }
}

///|
/// 确诊 leech 名单（含严重），按遗忘次数从多到少排序；
/// 次数相同时难度（FSRS difficulty）高者靠前，未用 FSRS 的卡难度为 0
/// 自然靠后。处理顺序建议从名单头部开始改写/暂停。
pub fn Deck::leeches(self : Deck, threshold : Int32) -> Array[Card] {
  let found : Array[Card] = []
  for card in self.cards {
    if card.is_leech(threshold) {
      found.push(card)
    }
  }
  found.sort_by((a, b) => {
    let by_lapses = b.lapses.compare(a.lapses)
    if by_lapses != 0 {
      by_lapses
    } else {
      b.difficulty.compare(a.difficulty)
    }
  })
  found
}

///|
/// 观察名单：还没确诊、但遗忘次数已过半程的卡，按遗忘次数从多到少排序。
/// 提前改写这批卡，成本远低于等它们确诊后再处理。
pub fn Deck::leech_watchlist(self : Deck, threshold : Int32) -> Array[Card] {
  let found : Array[Card] = []
  for card in self.cards {
    if card.leech_severity(threshold) == LeechWatch {
      found.push(card)
    }
  }
  found.sort_by((a, b) => b.lapses.compare(a.lapses))
  found
}

///|
/// 把 leech 报告渲染成可读文本（百分比保留整数）。
pub fn LeechReport::to_text(self : LeechReport) -> String {
  "总卡 " +
  self.total.to_string() +
  "，观察 " +
  self.watch.to_string() +
  " 张，水蛭卡 " +
  self.confirmed.to_string() +
  " 张，严重 " +
  self.severe.to_string() +
  " 张，确诊率 " +
  percent_text(self.leech_rate) +
  "，最高遗忘 " +
  self.max_lapses.to_string() +
  " 次"
}
