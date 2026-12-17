///|
/// 从 Markdown 笔记自动生成填空卡（cloze deletion）。
///
/// 学生复习笔记里常用 **加粗** 标重点：把加粗词挖空作问题、
/// 原句作答案提示，即可零手工把一章笔记变成卡组。
/// 这是内容生成层能力，纯调度引擎不处理卡片内容。

///|
/// 解析一行中的 **加粗** 片段，返回 (挖空后的句子, 加粗词数组)。
fn cloze_line(line : String) -> (String, Array[String]) {
  let parts : Array[String] = []
  for part in line.split("**") {
    parts.push(part.to_owned())
  }
  if parts.length() < 3 {
    return (line, [])
  }
  let blanks : Array[String] = []
  let mut out = ""
  for i, part in parts {
    if i % 2 == 1 {
      blanks.push(part)
      out = out + "____"
    } else {
      out = out + part
    }
  }
  (out, blanks)
}

///|
/// 从 Markdown 文本生成填空卡：每个含 **加粗** 的行生成一张卡，
/// 问题为挖空句，答案为被挖的词（多个词以「、」连接）。
/// 标题行（# 开头）不生成卡，但标题文本自动成为其后卡片的标签，
/// 生成的卡组可直接进入知识点图谱与按标签组卷。
pub fn generate_cloze(text : String) -> Array[Card] {
  let cards : Array[Card] = []
  let mut chapter = ""
  for raw in text.split("\n") {
    let line = raw.trim().to_owned()
    if line == "" {
      continue
    }
    if line.has_prefix("#") {
      chapter = replace_all(line, "#", "").trim().to_owned()
      chapter = replace_all(chapter, " ", "")
      continue
    }
    let (question, blanks) = cloze_line(line)
    if blanks.length() > 0 {
      let card = Card::new(question, blanks.join("、"))
      card.tags = chapter
      cards.push(card)
    }
  }
  cards
}

///|
/// 从 Markdown 笔记生成填空卡组。
pub fn Deck::from_notes(text : String) -> Deck {
  Deck::new(generate_cloze(text))
}
