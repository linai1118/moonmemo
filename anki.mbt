///|
/// Anki 文本（TSV）导入导出，与 Anki 桌面版「导出为纯文本」兼容：
/// 每行一张卡，字段以制表符分隔：正面 \t 背面 \t 标签。
/// 以 `#` 开头的行是 Anki 的指令行（如 #separator:tab、#html:true），导入时跳过。
/// 字段内的换行导出为 `<br>`，导入时还原；导入时剥离简单 HTML 标签。

///|
fn replace_all(s : String, from : String, to : String) -> String {
  let parts : Array[String] = []
  for part in s.split(from) {
    parts.push(part.to_owned())
  }
  parts.join(to)
}

///|
fn strip_html(s : String) -> String {
  // 只剥离像标签的内容：'<' 后跟字母或 '/' 才算标签开头，
  // 避免把 "WHERE a < b AND c > d" 这类正文尖括号误删。
  let chars : Array[Char] = []
  for ch in s {
    chars.push(ch)
  }
  let mut out = ""
  let mut in_tag = false
  let mut i = 0
  while i < chars.length() {
    let ch = chars[i]
    if in_tag {
      if ch == '>' {
        in_tag = false
      }
    } else if ch == '<' &&
      i + 1 < chars.length() &&
      (chars[i + 1].is_ascii_alphabetic() || chars[i + 1] == '/') {
      in_tag = true
    } else {
      out = out + ch.to_string()
    }
    i += 1
  }
  out
}

///|
fn anki_escape(s : String) -> String {
  replace_all(replace_all(s, "\t", " "), "\n", "<br>")
}

///|
fn anki_unescape(s : String) -> String {
  strip_html(replace_all(replace_all(s, "<br>", "\n"), "<br/>", "\n"))
}

///|
/// 导出为 Anki TSV（含指令头，可直接被 Anki 导入）。
pub fn Deck::export_anki_tsv(self : Deck) -> String {
  let lines : Array[String] = [
    "#separator:tab", "#html:true", "#columns:Front\tBack\tTags",
  ]
  for card in self.cards {
    lines.push(
      anki_escape(card.question) +
      "\t" +
      anki_escape(card.answer) +
      "\t" +
      anki_escape(card.tags),
    )
  }
  lines.join("\n") + "\n"
}

///|
/// 解析 Anki TSV 文本为卡片数组。字段不足 2 个的行跳过。
pub fn parse_anki_tsv(text : String) -> Array[Card] {
  let cards : Array[Card] = []
  for raw in text.split("\n") {
    let line = raw.trim().to_owned()
    if line == "" || line.has_prefix("#") {
      continue
    }
    let fields : Array[String] = []
    for f in line.split("\t") {
      fields.push(f.to_owned())
    }
    if fields.length() < 2 {
      continue
    }
    let card = Card::new(
      anki_unescape(fields[0].trim().to_owned()),
      anki_unescape(fields[1].trim().to_owned()),
    )
    if fields.length() >= 3 {
      card.tags = fields[2].trim().to_owned()
    }
    if card.question != "" && card.answer != "" {
      cards.push(card)
    }
  }
  cards
}

///|
/// 从 Anki TSV 导入卡组。
pub fn Deck::from_anki_tsv(text : String) -> Deck {
  Deck::new(parse_anki_tsv(text))
}
