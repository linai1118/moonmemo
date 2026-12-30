///|
/// MoonMemo 标签与搜索（功能包 A）。
///
/// 标签存储沿用现有约定：`Card.tags` 是一个空格分隔的字符串
/// （与 `anki.mbt` 的 TSV 标签列、`knowledge_map.mbt` 的知识点、
/// `exam_sim.mbt` 的组卷规则共用同一份数据，本文件不另设存储）。
/// 本文件补齐此前缺失的操作层：
/// - 单卡：列出 / 判断 / 添加 / 移除 / 清空标签；
/// - 整副牌：全部标签与计数、按标签（任一/全部）过滤、无标签卡；
/// - 搜索：关键词在问题/答案/标签里做不区分大小写的子串匹配；
/// - 维护：整副牌批量改名、批量移除某个标签。
///
/// 标签规范化规则（与 Anki 一致）：标签本身不能含空格，
/// 添加时内部空白换成下划线（如「数据库 基础」变为 `数据库_基础`）；
/// 标签比较区分大小写（`SQL` 与 `sql` 是两个标签），
/// 但关键词搜索不区分大小写。重复添加同一标签是无操作。

///|
/// 一个标签及其在牌组中出现的卡片数（`Deck::tag_counts` 的元素）。
pub struct TagCount {
  tag : String
  count : Int32
}

///|
/// 规范化单个标签：去首尾空白，内部空白（空格/制表符）换成下划线。
/// 例：`normalize_tag(" 数据库 基础 ")` 返回 `"数据库_基础"`。
/// 输入为空白时返回空字符串，表示无效标签。
pub fn normalize_tag(raw : String) -> String {
  let trimmed = raw.trim().to_owned()
  let parts : Array[String] = []
  for ch in trimmed {
    if ch == ' ' || ch == '\t' {
      parts.push("_")
    } else {
      parts.push(ch.to_string())
    }
  }
  parts.join("")
}

///|
/// 把 `Card.tags` 字符串拆成标签数组：按空格切分、去空、去重、
/// 保持首次出现顺序。无标签时返回空数组。
fn tg_split_tags(raw : String) -> Array[String] {
  let tags : Array[String] = []
  for part in raw.split(" ") {
    let tag = part.trim().to_owned()
    if tag != "" && !tags.contains(tag) {
      tags.push(tag)
    }
  }
  tags
}

///|
/// 卡片的标签列表（去重、保持添加顺序）。无标签返回空数组。
pub fn Card::tag_list(self : Card) -> Array[String] {
  tg_split_tags(self.tags)
}

///|
/// 卡片是否带有某个标签。入参先规范化，所以 `has_tag("数据库 基础")`
/// 能匹配存为 `数据库_基础` 的标签。比较区分大小写。
pub fn Card::has_tag(self : Card, tag : String) -> Bool {
  let want = normalize_tag(tag)
  if want == "" {
    return false
  }
  self.tag_list().contains(want)
}

///|
/// 给卡片添加一个标签。成功返回 true；标签为空或已存在时
/// 不做任何改动并返回 false。添加后 `Card.tags` 保持空格分隔格式，
/// 可直接被 Anki TSV / CSV / JSON 导出带走。
pub fn Card::add_tag(self : Card, tag : String) -> Bool {
  let want = normalize_tag(tag)
  if want == "" {
    return false
  }
  let tags = self.tag_list()
  if tags.contains(want) {
    return false
  }
  tags.push(want)
  self.tags = tags.join(" ")
  true
}

///|
/// 从卡片移除一个标签。成功返回 true；本来就没有该标签返回 false。
pub fn Card::remove_tag(self : Card, tag : String) -> Bool {
  let want = normalize_tag(tag)
  let tags = self.tag_list()
  if !tags.contains(want) {
    return false
  }
  let kept : Array[String] = []
  for t in tags {
    if t != want {
      kept.push(t)
    }
  }
  self.tags = kept.join(" ")
  true
}

///|
/// 清空卡片的全部标签。
pub fn Card::clear_tags(self : Card) -> Unit {
  self.tags = ""
}

///|
/// 牌组中出现过的全部标签，按 MoonBit 字符串序排序
/// （先按长度、再按字典序，与 `knowledge_map.mbt` 的标签排序一致）。
/// 无标签牌组返回空数组。适合做标签筛选器的选项列表。
pub fn Deck::all_tags(self : Deck) -> Array[String] {
  let tags : Array[String] = []
  for card in self.cards {
    for tag in card.tag_list() {
      if !tags.contains(tag) {
        tags.push(tag)
      }
    }
  }
  tags.sort_by((a, b) => a.compare(b))
  tags
}

///|
/// 每个标签的卡片数，按数量从多到少排序，数量相同按标签字符串序。
/// 一张卡带多个标签时每个标签各计一次，所以各计数之和可大于总卡数。
pub fn Deck::tag_counts(self : Deck) -> Array[TagCount] {
  let counts : Array[TagCount] = []
  for card in self.cards {
    for tag in card.tag_list() {
      let mut found = -1
      for idx, entry in counts {
        if found < 0 && entry.tag == tag {
          found = idx
        }
      }
      if found >= 0 {
        counts[found] = { tag, count: counts[found].count + 1, }
      } else {
        counts.push({ tag, count: 1, })
      }
    }
  }
  counts.sort_by((a, b) => {
    if a.count != b.count {
      b.count.compare(a.count)
    } else {
      a.tag.compare(b.tag)
    }
  })
  counts
}

///|
/// 带有某个标签的全部卡片（保持牌组原顺序）。
/// 返回的卡片与原牌组共享同一对象，复习状态改动互相可见。
pub fn Deck::cards_with_tag(self : Deck, tag : String) -> Array[Card] {
  let out : Array[Card] = []
  for card in self.cards {
    if card.has_tag(tag) {
      out.push(card)
    }
  }
  out
}

///|
/// 带有给定标签中任意一个的卡片（并集，保持原顺序、不重复）。
/// 标签列表为空时返回空数组。
pub fn Deck::cards_with_any_tag(
  self : Deck,
  tags : Array[String],
) -> Array[Card] {
  let out : Array[Card] = []
  for card in self.cards {
    let mut hit = false
    for tag in tags {
      if card.has_tag(tag) {
        hit = true
      }
    }
    if hit {
      out.push(card)
    }
  }
  out
}

///|
/// 同时带有全部给定标签的卡片（交集，保持原顺序）。
/// 标签列表为空时返回全部卡片（「满足全部零个条件」恒真，
/// 与过滤器语义一致）。
pub fn Deck::cards_with_all_tags(
  self : Deck,
  tags : Array[String],
) -> Array[Card] {
  let out : Array[Card] = []
  for card in self.cards {
    let mut hit = true
    for tag in tags {
      if !card.has_tag(tag) {
        hit = false
      }
    }
    if hit {
      out.push(card)
    }
  }
  out
}

///|
/// 没有任何标签的卡片（整理牌组时补标签用）。
pub fn Deck::untagged_cards(self : Deck) -> Array[Card] {
  let out : Array[Card] = []
  for card in self.cards {
    if card.tag_list().length() == 0 {
      out.push(card)
    }
  }
  out
}

///|
/// 按标签抽取子牌组：新牌组只含带该标签的卡片，
/// 卡片对象与原牌组共享（复习进度互通），牌组本身相互独立。
/// 适合「只复习某一章」：`deck.filter_by_tag("事务").due_cards(today)`。
pub fn Deck::filter_by_tag(self : Deck, tag : String) -> Deck {
  Deck::new(self.cards_with_tag(tag))
}

///|
/// 关键词是否出现在卡片的问题、答案或标签中（不区分大小写）。
/// 关键词先去首尾空白；为空时恒为 true（空搜索不过滤）。
fn tg_card_matches(card : Card, keyword : String) -> Bool {
  let needle = keyword.trim().to_owned().to_lower()
  if needle == "" {
    return true
  }
  card.question.to_lower().contains(needle) ||
  card.answer.to_lower().contains(needle) ||
  card.tags.to_lower().contains(needle)
}

///|
/// 按关键词搜索卡片：在问题、答案、标签中做不区分大小写的
/// 子串匹配（搜 `sql` 能找到问题含 `SQL` 的卡，搜「事务」
/// 能找到答案或标签里带「事务」的卡）。保持牌组原顺序。
/// 关键词为空白时返回全部卡片。
pub fn Deck::search(self : Deck, keyword : String) -> Array[Card] {
  let out : Array[Card] = []
  for card in self.cards {
    if tg_card_matches(card, keyword) {
      out.push(card)
    }
  }
  out
}

///|
/// 多关键词搜索（AND）：每个关键词都必须在卡片的问题/答案/标签
/// 某处出现，不同关键词可以命中不同字段。
/// 例：`search_all(["数据库", "主键"])` 找既提到数据库又提到主键的卡。
/// 空白关键词忽略；列表为空时返回全部卡片。
pub fn Deck::search_all(self : Deck, keywords : Array[String]) -> Array[Card] {
  let out : Array[Card] = []
  for card in self.cards {
    let mut hit = true
    for keyword in keywords {
      if !tg_card_matches(card, keyword) {
        hit = false
      }
    }
    if hit {
      out.push(card)
    }
  }
  out
}

///|
/// 把整副牌中某个标签批量改名，返回被改动的卡片数。
/// 目标标签已存在于同一张卡时只删旧标签（合并，不产生重复）；
/// 新名为空或与旧名相同（规范化后）时不做改动、返回 0。
/// 适合整理标签体系，如把「DB」统一改成「数据库」。
pub fn Deck::rename_tag(
  self : Deck,
  old_tag : String,
  new_tag : String,
) -> Int32 {
  let old_norm = normalize_tag(old_tag)
  let new_norm = normalize_tag(new_tag)
  if old_norm == "" || new_norm == "" || old_norm == new_norm {
    return 0
  }
  let mut changed = 0
  for card in self.cards {
    if card.has_tag(old_norm) {
      ignore(card.remove_tag(old_norm))
      ignore(card.add_tag(new_norm))
      changed = changed + 1
    }
  }
  changed
}

///|
/// 从整副牌的每张卡上移除某个标签，返回被改动的卡片数。
pub fn Deck::remove_tag_everywhere(self : Deck, tag : String) -> Int32 {
  let mut changed = 0
  for card in self.cards {
    if card.remove_tag(tag) {
      changed = changed + 1
    }
  }
  changed
}
