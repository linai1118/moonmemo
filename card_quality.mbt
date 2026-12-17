///|
/// 卡片质量体检：查出重复卡、题干 / 答案超长、答案泄漏在题干里、缺标签、
/// 难度分布不均等问题，逐卡给质量分与修改建议，输出整组体检报告。
///
/// 公开函数清单：
/// - `Deck::quality_report`：整组体检，逐卡给分与建议
/// - `Deck::needs_cleanup`：是否还存在需要处理的卡片
/// - `QualityReport::worst`：按质量分从低到高取前 limit 张
/// - `QualityReport::to_text`：体检报告文本
///
/// 与现有模块的关系：
/// - 纯内容层能力：只看 `Card.question` / `Card.answer` / `Card.tags`
///   （card.mbt）。调度引擎的数据模型里没有卡片文本，因此不存在对应实现；
/// - 难度分布复用 exam_sim.mbt 的 `card_hardness`，与模拟考的难度口径一致；
/// - 标签写法沿用 anki.mbt 的空格分隔；`____` 挖空由 cloze.mbt 生成，
///   泄漏检测会先把挖空占位符从题干里去掉，避免把填空卡误判为泄漏；
/// - 只出建议不改写任何卡片内容，改不改由卡组作者决定。
///
/// 长度阈值以 `String::length()`（字符数）为准：
/// 题干上限 40 字，答案上限 120 字。

///|
/// 一条质量问题。
pub struct CardIssue {
  code : String
  message : String
  penalty : Int32
}

///|
/// 一张卡片的质量结果。`index` 与 `Deck.cards` 下标一致（0 起算）。
pub struct CardQuality {
  index : Int32
  question : String
  score : Int32
  issues : Array[CardIssue]
}

///|
/// 整组体检报告。
pub struct QualityReport {
  total : Int32
  average : Int32
  flagged : Int32
  duplicates : Int32
  overlong : Int32
  leaks : Int32
  untagged : Int32
  balance_note : String
  cards : Array[CardQuality]
}

///|
/// 题干长度上限（字）。
fn qc_question_limit() -> Int32 {
  40
}

///|
/// 答案长度上限（字）。
fn qc_answer_limit() -> Int32 {
  120
}

///|
/// 答案最短字数（单字答案如「一」不算过短）。
fn qc_min_answer_bytes() -> Int32 {
  1
}

///|
/// 判定「答案要点泄漏」时，要点至少要有这么多字（3 个汉字）才算，
/// 避免「的」「是」这类常见字造成误报。
fn qc_token_min_bytes() -> Int32 {
  3
}

///|
/// 单卡标签数上限。
fn qc_max_tags() -> Int32 {
  6
}

///|
/// 拆标签（空格分隔），与 anki.mbt 的标签列写法一致。
fn qc_card_tags(card : Card) -> Array[String] {
  let tags : Array[String] = []
  for t in card.tags.split(" ") {
    let tag = t.trim().to_owned()
    if tag != "" {
      tags.push(tag)
    }
  }
  tags
}

///|
/// 删掉字符串里所有出现的 pat。
fn qc_drop(s : String, pat : String) -> String {
  let parts : Array[String] = []
  for p in s.split(pat) {
    parts.push(p.to_owned())
  }
  parts.join("")
}

///|
/// 归一化：去掉半角 / 全角空格、制表符与换行，让「什么是主键？」与
/// 「什么是主键 ？」被判为同一道题。
fn qc_squeeze(s : String) -> String {
  let no_space = qc_drop(s, " ")
  let no_full = qc_drop(no_space, "　")
  let no_tab = qc_drop(no_full, "\t")
  qc_drop(no_tab, "\n")
}

///|
/// 按多个分隔符依次切分（用于把答案拆成要点）。
fn qc_split_any(s : String, seps : Array[String]) -> Array[String] {
  let mut parts : Array[String] = []
  parts.push(s)
  for sep in seps {
    let next : Array[String] = []
    for p in parts {
      for piece in p.split(sep) {
        if piece != "" {
          next.push(piece.to_owned())
        }
      }
    }
    parts = next
  }
  parts
}

///|
/// 在字符串列表里找下标，找不到返回 -1。
fn qc_pos(list : Array[String], item : String) -> Int32 {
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
fn qc_pct(rate : Double) -> String {
  let p = (rate * 100.0 + 0.5).to_int().to_string()
  p + "%"
}

///|
/// 难度分布诊断。只统计已复习过的卡片——未复习的卡没有真实难度数据，
/// 拿估计值下结论会误报；已复习不足 6 张时只报「待观察」。
fn qc_balance_note(cards : Array[Card]) -> String {
  if cards.length() == 0 {
    return "难度分布：空卡组。"
  }
  let mut reviewed = 0
  let mut easy = 0
  let mut mid = 0
  let mut hard = 0
  for card in cards {
    if card.last_review_day >= 0 {
      reviewed = reviewed + 1
      let h = card_hardness(card)
      if h < 4.0 {
        easy = easy + 1
      } else if h > 7.0 {
        hard = hard + 1
      } else {
        mid = mid + 1
      }
    }
  }
  let detail = "（易 " +
    easy.to_string() +
    " / 中 " +
    mid.to_string() +
    " / 难 " +
    hard.to_string() +
    "）"
  if reviewed < 6 {
    let n = reviewed.to_string()
    "难度分布待观察：已复习卡片 " +
    n +
    " 张（不足 6 张），先复习几天再判断" +
    detail
  } else {
    let top = if easy >= mid && easy >= hard {
      easy
    } else if mid >= hard {
      mid
    } else {
      hard
    }
    let label = if top == easy {
      "易"
    } else if top == mid {
      "中"
    } else {
      "难"
    }
    let share = top.to_double() / reviewed.to_double()
    let head = "难度分布"
    let counted = "：已复习 " + reviewed.to_string() + " 张"
    if share > 0.7 {
      let pct = qc_pct(share)
      let gap = " 落在「" + label + "」档"
      let advice = "，组卷区分度不足，建议替换或补录其他难度档的卡片"
      head + "失衡" + counted + pct + gap + detail + advice
    } else {
      head + "正常" + counted + detail
    }
  }
}

///|
/// 整组体检。逐卡检查 9 项，按扣分算质量分（0-100，越低越该改）：
/// 题干或答案为空 -40；题干重复 -25；答案与更早卡片相同 -8；
/// 答案整体泄漏进题干 -30 / 答案要点泄漏 -18；题干超长 -12；答案超长 -18；
/// 答案过短 -12；缺标签 -10；标签过多（超过 6 个）-6。
/// 重复与相同答案都指向「更早的那张卡」，因此被标出的一定是可以删掉的那张。
pub fn Deck::quality_report(self : Deck) -> QualityReport {
  let seen_q : Array[String] = []
  let seen_a : Array[String] = []
  let results : Array[CardQuality] = []
  let mut sum = 0
  let mut flagged = 0
  let mut duplicates = 0
  let mut overlong = 0
  let mut leaks = 0
  let mut untagged = 0
  for i, card in self.cards {
    let issues : Array[CardIssue] = []
    let q_key = qc_squeeze(card.question)
    let a_key = qc_squeeze(card.answer)
    if q_key == "" || a_key == "" {
      issues.push({
        code: "empty",
        message: "题干或答案为空，无法抽卡、组卷与归因，建议删除或补全",
        penalty: 40,
      })
    }
    let dup_q = if q_key == "" { -1 } else { qc_pos(seen_q, q_key) }
    if dup_q >= 0 {
      let who = (dup_q + 1).to_string()
      issues.push({
        code: "duplicate",
        message: "题干与第 " +
        who +
        " 张卡片重复，建议合并（保留复习进度更高的那张）",
        penalty: 25,
      })
      duplicates = duplicates + 1
    }
    let dup_a = if a_key == "" { -1 } else { qc_pos(seen_a, a_key) }
    if dup_a >= 0 {
      let who = (dup_a + 1).to_string()
      issues.push({
        code: "same_answer",
        message: "答案与第 " +
        who +
        " 张卡片完全相同，题干不同而答案相同通常可合并成一张卡",
        penalty: 8,
      })
    }
    // 挖空占位符先去掉，填空卡（cloze.mbt 生成）不算泄漏
    let q_plain = qc_drop(q_key, "____")
    let full_leak = a_key != "" && q_plain != "" && q_plain.contains(a_key)
    if full_leak {
      issues.push({
        code: "leak_full",
        message: "答案整段出现在题干里，回忆测试失效，建议改写题干或精简答案",
        penalty: 30,
      })
      leaks = leaks + 1
    } else {
      let seps = ["、", "，", "。", ",", ";", "；", "\n", " "]
      let mut leaked = ""
      for t in qc_split_any(card.answer, seps) {
        let tk = qc_squeeze(t)
        if tk.length() >= qc_token_min_bytes() {
          if q_plain != "" {
            if leaked == "" && q_plain.contains(tk) {
              leaked = tk
            }
          }
        }
      }
      if leaked != "" {
        issues.push({
          code: "leak_partial",
          message: "答案要点「" +
          leaked +
          "」已经写在题干里，等于把答案抄在问题上",
          penalty: 18,
        })
        leaks = leaks + 1
      }
    }
    if card.question.length() > qc_question_limit() {
      let len = card.question.length().to_string()
      let cap = qc_question_limit().to_string()
      issues.push({
        code: "long_question",
        message: "题干 " +
        len +
        " 字，超过 " +
        cap +
        " 字（上限 40 字），抽卡时读题干就花掉一半时间，建议只留问句主干",
        penalty: 12,
      })
      overlong = overlong + 1
    }
    if card.answer.length() > qc_answer_limit() {
      let len = card.answer.length().to_string()
      let cap = qc_answer_limit().to_string()
      issues.push({
        code: "long_answer",
        message: "答案 " +
        len +
        " 字，超过 " +
        cap +
        " 字（上限 120 字），长答案应拆成多张卡或提炼要点",
        penalty: 18,
      })
      overlong = overlong + 1
    }
    if a_key != "" && a_key.length() < qc_min_answer_bytes() {
      issues.push({
        code: "short_answer",
        message: "答案过短，不构成有效回忆线索，建议补上完整表述",
        penalty: 12,
      })
    }
    let tags = qc_card_tags(card)
    if tags.length() == 0 {
      issues.push({
        code: "untagged",
        message: "没有任何标签，无法进入知识点图谱，也无法按标签配比组卷",
        penalty: 10,
      })
      untagged = untagged + 1
    } else if tags.length() > qc_max_tags() {
      let n = tags.length().to_string()
      let cap = qc_max_tags().to_string()
      issues.push({
        code: "too_many_tags",
        message: "标签 " +
        n +
        " 个（超过 " +
        cap +
        " 个），标签过散会让组卷配比与图谱统计失真，建议只留知识点主标签",
        penalty: 6,
      })
    }
    let mut score = 100
    for it in issues {
      score = score - it.penalty
    }
    let s = if score < 0 { 0 } else { score }
    if issues.length() > 0 {
      flagged = flagged + 1
    }
    sum = sum + s
    results.push({ index: i, question: card.question, score: s, issues, })
    if q_key != "" {
      seen_q.push(q_key)
    }
    if a_key != "" {
      seen_a.push(a_key)
    }
  }
  let total = self.cards.length()
  let average = if total == 0 { 0 } else { (sum + total / 2) / total }
  {
    total,
    average,
    flagged,
    duplicates,
    overlong,
    leaks,
    untagged,
    balance_note: qc_balance_note(self.cards),
    cards: results,
  }
}

///|
/// 是否还有需要处理的卡片。
pub fn Deck::needs_cleanup(self : Deck) -> Bool {
  self.quality_report().flagged > 0
}

///|
/// 质量分从低到高取前 limit 张（分数相同按下标在前），不修改报告本身。
pub fn QualityReport::worst(
  self : QualityReport,
  limit : Int32,
) -> Array[CardQuality] {
  let empty : Array[CardQuality] = []
  if limit <= 0 {
    return empty
  }
  let copy : Array[CardQuality] = []
  for c in self.cards {
    copy.push({
      index: c.index,
      question: c.question,
      score: c.score,
      issues: c.issues,
    })
  }
  let sorted = copy
  sorted.sort_by((a, b) => {
    if a.score != b.score {
      a.score.compare(b.score)
    } else {
      a.index.compare(b.index)
    }
  })
  let out : Array[CardQuality] = []
  for i, c in sorted {
    if i < limit {
      out.push(c)
    }
  }
  out
}

///|
/// 体检报告文本：总量与分项统计、难度分布、最需要改的卡片及修改建议。
pub fn QualityReport::to_text(self : QualityReport) -> String {
  if self.total == 0 {
    return "卡片体检：空卡组，没有可体检的卡片。"
  }
  let head = "卡片体检：" +
    self.total.to_string() +
    " 张，平均质量分 " +
    self.average.to_string() +
    "，需要处理 " +
    self.flagged.to_string() +
    " 张（重复 " +
    self.duplicates.to_string() +
    "、超长 " +
    self.overlong.to_string() +
    "、答案泄漏 " +
    self.leaks.to_string() +
    "、缺标签 " +
    self.untagged.to_string() +
    "）"
  let mut out = head + "\n" + self.balance_note
  if self.flagged == 0 {
    return out + "\n全部卡片通过体检。"
  }
  out = out + "\n最需要改的卡片："
  let mut shown = 0
  for c in self.worst(self.total) {
    if c.issues.length() > 0 && shown < 8 {
      shown = shown + 1
      let no = (c.index + 1).to_string()
      let title = "\n- 第 " +
        no +
        " 张（" +
        c.score.to_string() +
        " 分）「" +
        c.question +
        "」"
      let mut block = title
      let mut k = 0
      for it in c.issues {
        if k < 3 {
          k = k + 1
          block = block + "\n  · " + it.message
        }
      }
      out = out + block
    }
  }
  if self.flagged > shown {
    let n = (self.flagged - shown).to_string()
    out + "\n（另有 " + n + " 张需要处理，见 QualityReport::cards）"
  } else {
    out
  }
}
