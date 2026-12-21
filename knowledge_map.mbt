///|
/// 知识点掌握图谱：按标签聚合每张卡片的掌握状态，排出最薄弱的知识点，用标签
/// 共现关系算「先补哪个最划算」，并渲染文本版掌握度热力图。
///
/// 公开函数清单：
/// - `Deck::knowledge_map`：按标签聚合出图谱
/// - `KnowledgeMap::node_count` / `KnowledgeMap::overall_mastery`
///   / `KnowledgeMap::weakest` / `KnowledgeMap::recommend`
///   / `KnowledgeMap::next_best` / `KnowledgeMap::to_heatmap`
///   / `KnowledgeMap::to_text`
///
/// 与现有模块的关系：
/// - 标签来自 `Card.tags`（card.mbt），写法与 anki.mbt 的 TSV 标签列一致
///   （空格分隔），因此 Anki 导入的卡组天然带图谱；
/// - 状态判定复用 `Card::is_mastered` / `Card::is_wrong`（card.mbt）与
///   `Card::retrievability`（fsrs.mbt），口径与 stats.mbt、analytics.mbt 相同；
/// - 只新增不改现有 API；没有标签的卡片计入 `untagged_cards`，
///   由 card_quality.mbt 的体检项提示补标签。
///
/// 掌握度定义（透明可解释）：
/// `mastery = (已掌握卡数 + 0.5 * 学习中卡数) / 该知识点卡数`，未学卡片不贡献
/// 分数；整体掌握度按各知识点卡数加权平均。
///
/// 联动收益定义（回应初审「联动只依据标签共现」）：
/// 共现只用来定位「共享卡」——同一张卡同时挂在知识点 A、B 上时，
/// 为补 A 而复习这张卡，必然同时复习了 B 的这张卡。若这张共享卡当前
/// 得分 score（已掌握 1 / 学习中 0.5 / 未学 0），复习到已掌握后
/// B 的掌握度增量恰为 `(1 - score) / B 的卡数`。`spillover` 即把 A 的
/// 全部共享卡对全部邻居知识点的这一增量求和，单位是「掌握度百分点
/// 合计」：它由共享卡的实际未掌握程度与邻居规模决定，共享卡都已掌握
/// 时为 0，与单纯数共现标签个数不同。

///|
/// 一个知识点（标签）节点。
pub struct TagNode {
  tag : String
  total : Int32
  mastered : Int32
  learning : Int32
  wrong : Int32
  fresh : Int32
  avg_retrievability : Double
  mastery : Double
  links : Int32
  /// 与其他知识点共享的未完全掌握卡数（联动收益的来源卡）。
  shared_weak_cards : Int32
  /// 补该知识点预计带动邻居知识点掌握度提升的合计（0-1 量纲求和）。
  spillover : Double
}

///|
/// 图谱构建过程中的内部累计器，不对外暴露。
priv struct TagAcc {
  tag : String
  mut total : Int32
  mut mastered : Int32
  mut learning : Int32
  mut wrong : Int32
  mut fresh : Int32
  mut r_sum : Double
  mut r_count : Int32
}

///|
/// 知识点图谱。`nodes` 按标签首次出现的顺序排列（与卡组顺序一致，便于对账）。
/// `link_count` 是标签共现次数（同一张卡片上的两个标签算一次共现）。
pub struct KnowledgeMap {
  nodes : Array[TagNode]
  total_cards : Int32
  tagged_cards : Int32
  untagged_cards : Int32
  link_count : Int32
}

///|
/// 一条「先补哪个最划算」的推荐。
pub struct Recommendation {
  tag : String
  value : Double
  /// 直接收益：本知识点缺口 x 覆盖权重。
  direct_gain : Double
  /// 联动收益：共享卡复习带动邻居掌握度的预计提升合计。
  spillover_gain : Double
  reason : String
}

///|
/// 拆分卡片标签，并对同一张卡片上的重复标签去重（空格分隔）。
fn km_card_tags(card : Card) -> Array[String] {
  let tags : Array[String] = []
  for t in card.tags.split(" ") {
    let tag = t.trim().to_owned()
    if tag != "" && km_str_pos(tags, tag) < 0 {
      tags.push(tag)
    }
  }
  tags
}

///|
/// 在累计器列表里找标签下标，找不到返回 -1。
fn km_acc_pos(accs : Array[TagAcc], tag : String) -> Int32 {
  let mut idx = -1
  for i, a in accs {
    if idx < 0 && a.tag == tag {
      idx = i
    }
  }
  idx
}

///|
/// 在字符串列表里找下标，找不到返回 -1。
fn km_str_pos(list : Array[String], item : String) -> Int32 {
  let mut idx = -1
  for i, x in list {
    if idx < 0 && x == item {
      idx = i
    }
  }
  idx
}

///|
/// 百分比文本（四舍五入到整数）。
fn km_pct(rate : Double) -> String {
  let p = (rate * 100.0 + 0.5).to_int().to_string()
  p + "%"
}

///|
/// 掌握度色条：`filled` 个实心格，其余空心格。
fn mastery_bar(mastery : Double, cells : Int32) -> String {
  let n = if cells < 1 { 1 } else { cells }
  let raw = (mastery * n.to_double() + 0.5).to_int()
  let filled = if raw < 0 { 0 } else if raw > n { n } else { raw }
  let mut bar = ""
  for i in 0..<n {
    let cell = if i < filled { "█" } else { "░" }
    bar = bar + cell
  }
  bar
}

///|
/// 复制节点数组：排序类接口不得原地改写图谱本身。
fn km_copy_nodes(nodes : Array[TagNode]) -> Array[TagNode] {
  let copy : Array[TagNode] = []
  for n in nodes {
    copy.push({
      tag: n.tag,
      total: n.total,
      mastered: n.mastered,
      learning: n.learning,
      wrong: n.wrong,
      fresh: n.fresh,
      avg_retrievability: n.avg_retrievability,
      mastery: n.mastery,
      links: n.links,
      shared_weak_cards: n.shared_weak_cards,
      spillover: n.spillover,
    })
  }
  copy
}

///|
/// 构建知识点掌握图谱：
/// 1. 每张卡片的每个标签都计入对应节点（一卡多标签会被多个知识点统计）；
/// 2. 卡片状态按已掌握 / 未学 / 学习中三档分类（错题单独计数，与三档正交），
///    分类优先级与 analytics.mbt 的掌握度报告一致；
/// 3. 同一张卡片上的标签两两记一次共现，用于后面的关联推荐。
pub fn Deck::knowledge_map(self : Deck, today : Int32) -> KnowledgeMap {
  let accs : Array[TagAcc] = []
  let link_a : Array[String] = []
  let link_b : Array[String] = []
  let mut tagged = 0
  let mut untagged = 0
  for card in self.cards {
    let keys = km_card_tags(card)
    if keys.length() == 0 {
      untagged = untagged + 1
    } else {
      tagged = tagged + 1
      for k in keys {
        let mut idx = km_acc_pos(accs, k)
        if idx < 0 {
          accs.push({
            tag: k,
            total: 0,
            mastered: 0,
            learning: 0,
            wrong: 0,
            fresh: 0,
            r_sum: 0.0,
            r_count: 0,
          })
          idx = accs.length() - 1
        }
        let acc = accs[idx]
        acc.total = acc.total + 1
        if card.is_mastered() {
          acc.mastered = acc.mastered + 1
        } else if card.last_review_day < 0 {
          acc.fresh = acc.fresh + 1
        } else {
          acc.learning = acc.learning + 1
        }
        if card.is_wrong() {
          acc.wrong = acc.wrong + 1
        }
        if card.last_review_day >= 0 {
          acc.r_sum = acc.r_sum + card.retrievability(today)
          acc.r_count = acc.r_count + 1
        }
      }
      for i in 0..<keys.length() {
        for j in 0..<keys.length() {
          if j > i {
            link_a.push(keys[i])
            link_b.push(keys[j])
          }
        }
      }
    }
  }
  let links : Array[Int32] = []
  for acc in accs {
    let partners : Array[String] = []
    for k in 0..<link_a.length() {
      let involves = link_a[k] == acc.tag || link_b[k] == acc.tag
      if involves {
        let other = if link_a[k] == acc.tag { link_b[k] } else { link_a[k] }
        if km_str_pos(partners, other) < 0 {
          partners.push(other)
        }
      }
    }
    links.push(partners.length())
  }
  // 联动收益第二遍：共享卡得分差 / 邻居卡数，逐邻居求和
  let spillovers : Array[Double] = []
  let shared_weak : Array[Int32] = []
  for acc in accs {
    let mut spill = 0.0
    let mut weak_shared = 0
    for card in self.cards {
      let keys = km_card_tags(card)
      if km_str_pos(keys, acc.tag) >= 0 && keys.length() > 1 {
        let score = if card.is_mastered() {
          1.0
        } else if card.last_review_day < 0 {
          0.0
        } else {
          0.5
        }
        if score < 1.0 {
          weak_shared = weak_shared + 1
          for k in keys {
            if k != acc.tag {
              let j = km_acc_pos(accs, k)
              if j >= 0 && accs[j].total > 0 {
                spill = spill + (1.0 - score) / accs[j].total.to_double()
              }
            }
          }
        }
      }
    }
    spillovers.push(spill)
    shared_weak.push(weak_shared)
  }
  let nodes : Array[TagNode] = []
  for i, acc in accs {
    let weighted = acc.mastered.to_double() + 0.5 * acc.learning.to_double()
    let mastery = if acc.total == 0 {
      0.0
    } else {
      weighted / acc.total.to_double()
    }
    let avg_r = if acc.r_count == 0 {
      0.0
    } else {
      acc.r_sum / acc.r_count.to_double()
    }
    nodes.push({
      tag: acc.tag,
      total: acc.total,
      mastered: acc.mastered,
      learning: acc.learning,
      wrong: acc.wrong,
      fresh: acc.fresh,
      avg_retrievability: avg_r,
      mastery,
      links: links[i],
      shared_weak_cards: shared_weak[i],
      spillover: spillovers[i],
    })
  }
  {
    nodes,
    total_cards: self.cards.length(),
    tagged_cards: tagged,
    untagged_cards: untagged,
    link_count: link_a.length(),
  }
}

///|
/// 知识点个数。
pub fn KnowledgeMap::node_count(self : KnowledgeMap) -> Int32 {
  self.nodes.length()
}

///|
/// 整体掌握度：各知识点掌握度按其卡数加权平均，空图谱返回 0。
pub fn KnowledgeMap::overall_mastery(self : KnowledgeMap) -> Double {
  let mut weighted = 0.0
  let mut cards = 0
  for n in self.nodes {
    weighted = weighted + n.mastery * n.total.to_double()
    cards = cards + n.total
  }
  if cards == 0 {
    0.0
  } else {
    weighted / cards.to_double()
  }
}

///|
/// 掌握度从低到高取前 limit 个知识点；掌握度相同则卡多的在前。
pub fn KnowledgeMap::weakest(
  self : KnowledgeMap,
  limit : Int32,
) -> Array[TagNode] {
  let empty : Array[TagNode] = []
  if limit <= 0 {
    return empty
  }
  let sorted = km_copy_nodes(self.nodes)
  sorted.sort_by((a, b) => {
    if a.mastery != b.mastery {
      a.mastery.compare(b.mastery)
    } else {
      b.total.compare(a.total)
    }
  })
  let out : Array[TagNode] = []
  for i, n in sorted {
    if i < limit {
      out.push(n)
    }
  }
  out
}

///|
/// 关联推荐：算「先补哪个最划算」并给出理由。
///
/// 收益模型（直接收益 + 联动收益，均为掌握度量纲，可相加对账）：
/// - 直接收益 `(1 - mastery) * (0.6 + 0.4 * 卡数/最大卡数)`：补本知识点
///   本身的缺口，卡多者权重略高，保底 0.6 避免小知识点被一票否决；
/// - 联动收益 `spillover`：共享未掌握卡复习后邻居掌握度的预计提升合计
///   （定义见文件头），不是共现标签个数——共享卡已掌握则联动收益为 0。
pub fn KnowledgeMap::recommend(
  self : KnowledgeMap,
  limit : Int32,
) -> Array[Recommendation] {
  let empty : Array[Recommendation] = []
  if limit <= 0 {
    return empty
  }
  let mut max_total = 1
  for n in self.nodes {
    if n.total > max_total {
      max_total = n.total
    }
  }
  let recs : Array[Recommendation] = []
  for n in self.nodes {
    let share = n.total.to_double() / max_total.to_double()
    let coverage = 0.6 + 0.4 * share
    let direct_gain = (1.0 - n.mastery) * coverage
    let spillover_gain = n.spillover
    let value = direct_gain + spillover_gain
    let reason = "掌握度 " +
      km_pct(n.mastery) +
      "，" +
      n.total.to_string() +
      " 张卡（缺口 " +
      km_pct(1.0 - n.mastery) +
      "），与 " +
      n.links.to_string() +
      " 个知识点共享 " +
      n.shared_weak_cards.to_string() +
      " 张未掌握卡，补它预计带动邻居掌握度合计 +" +
      km_pct(spillover_gain) +
      "，平均记得概率 " +
      km_pct(n.avg_retrievability)
    recs.push({ tag: n.tag, value, direct_gain, spillover_gain, reason, })
  }
  let sorted = recs
  sorted.sort_by((a, b) => {
    if a.value != b.value {
      b.value.compare(a.value)
    } else {
      a.tag.compare(b.tag)
    }
  })
  let out : Array[Recommendation] = []
  for i, r in sorted {
    if i < limit {
      out.push(r)
    }
  }
  out
}

///|
/// 最该先补的知识点；图谱为空时返回空串。
pub fn KnowledgeMap::next_best(self : KnowledgeMap) -> String {
  let recs = self.recommend(1)
  if recs.length() == 0 {
    ""
  } else {
    recs[0].tag
  }
}

///|
/// 文本版掌握度热力图（弱 -> 强）：每行一个知识点的掌握度、色条、卡数分解、联动数。
pub fn KnowledgeMap::to_heatmap(self : KnowledgeMap) -> String {
  if self.nodes.length() == 0 {
    return "知识点热力图：空卡组，没有可渲染的知识点；先导入卡组并给卡片打上标签。"
  }
  let ranked = self.weakest(self.nodes.length())
  let mut out = "知识点掌握度热力图（弱 -> 强）："
  for n in ranked {
    let detail = n.total.to_string() +
      " 张（掌握 " +
      n.mastered.to_string() +
      " / 学习中 " +
      n.learning.to_string() +
      " / 错题 " +
      n.wrong.to_string() +
      " / 未学 " +
      n.fresh.to_string() +
      "）"
    let line = "\n" +
      n.tag +
      " | " +
      km_pct(n.mastery) +
      " " +
      mastery_bar(n.mastery, 10) +
      " | " +
      detail +
      " | 联动 " +
      n.links.to_string() +
      " 个知识点"
    out = out + line
  }
  let tail = "\n覆盖 " +
    self.tagged_cards.to_string() +
    "/" +
    self.total_cards.to_string() +
    " 张卡，未打标签 " +
    self.untagged_cards.to_string() +
    " 张（未纳入图谱，建议补标签）"
  out + tail
}

///|
/// 图谱文字报告：整体结论 + 最薄弱 + 最该先补 + 热力图。
pub fn KnowledgeMap::to_text(self : KnowledgeMap) -> String {
  if self.nodes.length() == 0 {
    return "知识点图谱：空卡组，没有可分析的知识点。"
  }
  let weak = self.weakest(1)
  let head = "知识点图谱：" +
    self.nodes.length().to_string() +
    " 个知识点（覆盖 " +
    self.tagged_cards.to_string() +
    "/" +
    self.total_cards.to_string() +
    " 张卡），整体掌握度 " +
    km_pct(self.overall_mastery()) +
    "，最薄弱：" +
    weak[0].tag +
    "（" +
    km_pct(weak[0].mastery) +
    "），最该先补：" +
    self.next_best() +
    "。"
  head + "\n" + self.to_heatmap()
}
