///|
/// MoonMemo 牌组管理（功能包 A）：多牌组、合并、去重、子集抽取。
///
/// 设计约定（与现有代码一致）：
/// - `Deck` 只是卡片数组的包装，`due_cards` / `wrong_cards` 等现有
///   方法返回的都是与原牌组共享的同一批 `Card` 对象；本文件的
///   合并、过滤、子集同样共享卡片对象，复习进度互通。
///   需要互不影响的副本时用 `Card::clone` / `Deck::cloned`；
/// - 去重按「正面（问题）内容」判定，判定前做规范化：
///   去首尾空白、内部连续空白折叠为一个空格、英文字母转小写。
///   所以 `"什么是主键？"` 与 `" 什么是主键？ "` 视为重复，
///   `"SQL 是什么"` 与 `"sql 是什么"` 也视为重复；
/// - 随机相关操作（洗牌、抽样）用与 `Deck::draw` 相同的线性同余
///   发生器，相同种子结果可复现，便于测试与演示；
/// - 所有子集操作都不改动原牌组顺序，返回新牌组。

///|
/// 深拷贝一张卡片：问题、答案、标签与全部复习状态逐字段复制。
/// 拷贝后两张卡互不影响（改一张的到期日不影响另一张）。
pub fn Card::clone(self : Card) -> Card {
  {
    question: self.question,
    answer: self.answer,
    repetitions: self.repetitions,
    interval: self.interval,
    ease: self.ease,
    due_day: self.due_day,
    lapses: self.lapses,
    last_grade: self.last_grade,
    stability: self.stability,
    difficulty: self.difficulty,
    last_review_day: self.last_review_day,
    tags: self.tags,
  }
}

///|
/// 深拷贝整副牌组：每张卡都用 `Card::clone` 复制，
/// 新牌组与原牌组的复习状态完全独立。适合做合并前的备份，
/// 或给模拟考试一份不影响真实进度的副本。
pub fn Deck::cloned(self : Deck) -> Deck {
  let cards : Array[Card] = []
  for card in self.cards {
    cards.push(card.clone())
  }
  Deck::new(cards)
}

///|
/// 向牌组末尾添加一张卡片（原地修改本牌组）。
pub fn Deck::add_card(self : Deck, card : Card) -> Unit {
  self.cards.push(card)
}

///|
/// 移除并返回指定下标的卡片；下标越界返回 None 且不改动牌组。
pub fn Deck::remove_card_at(self : Deck, index : Int32) -> Card? {
  if index < 0 || index >= self.cards.length() {
    return None
  }
  Some(self.cards.remove(index))
}

///|
/// 合并两副牌组为一副新牌组：先本牌组的卡，再对方的卡，顺序保留。
/// 卡片对象共享（复习进度互通）；两副原牌组本身不被改动。
/// 合并后可能有正面重复的卡，需要去重用 `Deck::merge_dedup`。
pub fn Deck::merge(self : Deck, other : Deck) -> Deck {
  let cards : Array[Card] = []
  for card in self.cards {
    cards.push(card)
  }
  for card in other.cards {
    cards.push(card)
  }
  Deck::new(cards)
}

///|
/// 正面内容的去重键：去首尾空白、内部连续空白（空格/制表符/换行）
/// 折叠为一个空格、英文字母转小写。两个问题去重键相同即视为重复。
/// 例：`normalize_front_key("  SQL  是什么\n")` 返回 `"sql 是什么"`。
pub fn normalize_front_key(question : String) -> String {
  let parts : Array[String] = []
  let mut pending_space = false
  let mut started = false
  for ch in question.to_lower() {
    if ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r' {
      if started {
        pending_space = true
      }
    } else {
      if pending_space {
        parts.push(" ")
        pending_space = false
      }
      parts.push(ch.to_string())
      started = true
    }
  }
  parts.join("")
}

///|
/// 按正面内容去重：每个去重键只保留第一次出现的卡，
/// 后出现的重复卡丢弃。顺序保留，卡片对象共享，原牌组不改动。
/// 典型场景：从多个来源导入同一批题后清理重复。
pub fn Deck::dedup(self : Deck) -> Deck {
  let seen : Array[String] = []
  let cards : Array[Card] = []
  for card in self.cards {
    let key = normalize_front_key(card.question)
    if !seen.contains(key) {
      seen.push(key)
      cards.push(card)
    }
  }
  Deck::new(cards)
}

///|
/// 列出会被 `Deck::dedup` 丢弃的重复卡（正面与更早的卡重复的那些），
/// 顺序与在牌组中出现的顺序一致。去重前先看一眼会删什么，
/// 或把重复卡导出人工核对答案是否一致。
pub fn Deck::duplicates(self : Deck) -> Array[Card] {
  let seen : Array[String] = []
  let dup : Array[Card] = []
  for card in self.cards {
    let key = normalize_front_key(card.question)
    if seen.contains(key) {
      dup.push(card)
    } else {
      seen.push(key)
    }
  }
  dup
}

///|
/// 合并两副牌组并按正面去重：冲突时保留先出现的那张
/// （本牌组的卡优先于对方的卡）。适合把新导入的题并入已有牌组，
/// 已学过的卡（含复习状态）不会被新导入的同题新卡覆盖。
pub fn Deck::merge_dedup(self : Deck, other : Deck) -> Deck {
  self.merge(other).dedup()
}

///|
/// 按任意条件抽取子牌组：保留谓词返回 true 的卡，顺序保留。
/// 例：`deck.filter(fn(card) { card.lapses > 0 })` 取遗忘过的卡；
/// `deck.filter(fn(card) { card.is_due(0) })` 取今日到期卡。
/// 卡片对象共享，原牌组不改动。
pub fn Deck::filter(self : Deck, pred : (Card) -> Bool) -> Deck {
  let cards : Array[Card] = []
  for card in self.cards {
    if pred(card) {
      cards.push(card)
    }
  }
  Deck::new(cards)
}

///|
/// 取前 n 张卡组成子牌组。n 小于 0 按 0 处理，
/// 大于牌组大小则取全部。
pub fn Deck::take(self : Deck, n : Int32) -> Deck {
  let count = if n < 0 {
    0
  } else if n > self.cards.length() {
    self.cards.length()
  } else {
    n
  }
  let cards : Array[Card] = []
  for i in 0..<count {
    cards.push(self.cards[i])
  }
  Deck::new(cards)
}

///|
/// 取下标区间 [start, end) 的卡组成子牌组（左闭右开，
/// 与数组切片习惯一致）。下标自动钳制到牌组范围内；
/// start 不小于 end 时返回空牌组。
pub fn Deck::slice(self : Deck, start : Int32, end : Int32) -> Deck {
  let size = self.cards.length()
  let lo = if start < 0 { 0 } else if start > size { size } else { start }
  let hi = if end < lo { lo } else if end > size { size } else { end }
  let cards : Array[Card] = []
  for i in lo..<hi {
    cards.push(self.cards[i])
  }
  Deck::new(cards)
}

///|
/// 线性同余发生器步进，与 `Deck::draw` 使用同一组参数，
/// 保证全库随机行为风格一致、种子可复现。
fn do_next_seed(seed : Int32) -> Int32 {
  let mixed = (seed * 1103515245 + 12345) % 2147483647
  if mixed < 0 {
    -mixed
  } else {
    mixed
  }
}

///|
/// 洗牌：返回顺序打乱的新牌组（Fisher-Yates），原牌组顺序不变。
/// 相同种子得到相同顺序；卡片对象共享。
pub fn Deck::shuffled(self : Deck, seed : Int32) -> Deck {
  let cards : Array[Card] = []
  for card in self.cards {
    cards.push(card)
  }
  let mut state = if seed == 0 { 1 } else { seed }
  let mut i = cards.length() - 1
  while i > 0 {
    state = do_next_seed(state)
    let j = state % (i + 1)
    let tmp = cards[i]
    cards[i] = cards[j]
    cards[j] = tmp
    i = i - 1
  }
  Deck::new(cards)
}

///|
/// 无放回随机抽样 n 张卡组成子牌组（同一张卡不会出现两次）。
/// n 钳制到 [0, 牌组大小]；相同种子抽到同一批卡。
/// 适合随机抽查、组一套小测：`deck.sample(20, 42)`。
pub fn Deck::sample(self : Deck, n : Int32, seed : Int32) -> Deck {
  self.shuffled(seed).take(n)
}

///|
/// 逆序子牌组：卡片顺序前后颠倒，原牌组不改动。
pub fn Deck::reversed(self : Deck) -> Deck {
  let cards : Array[Card] = []
  let mut i = self.cards.length() - 1
  while i >= 0 {
    cards.push(self.cards[i])
    i = i - 1
  }
  Deck::new(cards)
}

///|
/// 按到期日从早到晚排序的子牌组；到期日相同按问题字符串序，
/// 保证结果完全确定。原牌组顺序不改动。
/// 与 `Deck::due_cards` 的区别：这里包含未到期的卡、返回牌组。
pub fn Deck::sorted_by_due(self : Deck) -> Deck {
  let cards : Array[Card] = []
  for card in self.cards {
    cards.push(card)
  }
  cards.sort_by((a, b) => {
    if a.due_day != b.due_day {
      a.due_day.compare(b.due_day)
    } else {
      a.question.compare(b.question)
    }
  })
  Deck::new(cards)
}

///|
/// 一副有名字的牌组（`DeckCollection` 的元素）。
/// 名字可改（集合的 `rename` 会同步修改这里）。
pub struct NamedDeck {
  mut name : String
  deck : Deck
}

///|
/// 多牌组集合：按名字管理多副牌组，如「数据库」「电磁学」「英语」
/// 各一副。名字去首尾空白后不能为空且不能重复。
/// 集合只持有牌组引用，卡片对象与加入时共享。
pub struct DeckCollection {
  entries : Array[NamedDeck]
}

///|
/// 新建空的多牌组集合。
pub fn DeckCollection::new() -> DeckCollection {
  { entries: [], }
}

///|
/// 集合中牌组的数量。
pub fn DeckCollection::size(self : DeckCollection) -> Int32 {
  self.entries.length()
}

///|
/// 集合中全部牌组的卡片总数。
pub fn DeckCollection::total_cards(self : DeckCollection) -> Int32 {
  let mut total = 0
  for entry in self.entries {
    total = total + entry.deck.size()
  }
  total
}

///|
/// 全部牌组名，按加入顺序。
pub fn DeckCollection::names(self : DeckCollection) -> Array[String] {
  let names : Array[String] = []
  for entry in self.entries {
    names.push(entry.name)
  }
  names
}

///|
/// 按名字加入一副牌组。名字去首尾空白后为空、或与已有牌组重名时
/// 不做改动并返回 false；成功返回 true。
pub fn DeckCollection::add(
  self : DeckCollection,
  name : String,
  deck : Deck,
) -> Bool {
  let clean = name.trim().to_owned()
  if clean == "" {
    return false
  }
  for entry in self.entries {
    if entry.name == clean {
      return false
    }
  }
  self.entries.push({ name: clean, deck, })
  true
}

///|
/// 按名字取牌组（名字先去首尾空白）；不存在返回 None。
/// 返回的是集合中同一副牌组，对它的改动在集合里可见。
pub fn DeckCollection::get(self : DeckCollection, name : String) -> Deck? {
  let clean = name.trim().to_owned()
  for entry in self.entries {
    if entry.name == clean {
      return Some(entry.deck)
    }
  }
  None
}

///|
/// 按名字移除一副牌组。成功返回 true，不存在返回 false。
/// 只从集合中摘除，不影响牌组对象本身。
pub fn DeckCollection::remove(self : DeckCollection, name : String) -> Bool {
  let clean = name.trim().to_owned()
  for idx, entry in self.entries {
    if entry.name == clean {
      ignore(self.entries.remove(idx))
      return true
    }
  }
  false
}

///|
/// 给集合中的牌组改名。旧名不存在、新名为空或与其它牌组重名时
/// 不做改动并返回 false；成功返回 true。改名不改变加入顺序。
pub fn DeckCollection::rename(
  self : DeckCollection,
  old_name : String,
  new_name : String,
) -> Bool {
  let old_clean = old_name.trim().to_owned()
  let new_clean = new_name.trim().to_owned()
  if new_clean == "" {
    return false
  }
  let mut target : NamedDeck? = None
  for entry in self.entries {
    if entry.name == new_clean && entry.name != old_clean {
      return false
    }
    if entry.name == old_clean {
      target = Some(entry)
    }
  }
  match target {
    Some(entry) => {
      entry.name = new_clean
      true
    }
    None => false
  }
}

///|
/// 把集合中全部牌组合并为一副（按加入顺序拼接，可能含重复正面）。
pub fn DeckCollection::merge_all(self : DeckCollection) -> Deck {
  let cards : Array[Card] = []
  for entry in self.entries {
    for card in entry.deck.cards {
      cards.push(card)
    }
  }
  Deck::new(cards)
}

///|
/// 把集合中全部牌组合并并按正面去重（先加入的牌组优先保留）。
/// 适合期末把各章牌组合成一副总复习牌组。
pub fn DeckCollection::merge_all_dedup(self : DeckCollection) -> Deck {
  self.merge_all().dedup()
}

///|
/// 在全部牌组中按关键词搜索卡片（问题/答案/标签，
/// 不区分大小写的子串匹配，与 `Deck::search` 语义一致）。
/// 结果按牌组加入顺序、组内原顺序排列；同一卡对象若同时在
/// 多副牌组中会出现多次。关键词为空白时返回全部卡片。
pub fn DeckCollection::search(
  self : DeckCollection,
  keyword : String,
) -> Array[Card] {
  let needle = keyword.trim().to_owned().to_lower()
  let out : Array[Card] = []
  for entry in self.entries {
    for card in entry.deck.cards {
      if needle == "" ||
        card.question.to_lower().contains(needle) ||
        card.answer.to_lower().contains(needle) ||
        card.tags.to_lower().contains(needle) {
        out.push(card)
      }
    }
  }
  out
}
