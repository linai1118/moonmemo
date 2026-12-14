///|
/// 问答导入解析器。
///
/// 支持的导入格式（txt / Markdown 通用，逐行解析）：
///
/// ```text
/// Q: 什么是数据库？
/// A: 数据库是长期存储在计算机内、有组织、可共享的数据集合。
/// ---
/// 问：什么是主键？
/// 答：能唯一标识一条记录的属性或属性组。
/// ```
///
/// 规则：
/// - 以 `Q:` / `Q：` / `问：` / `问:` 开头的行开始一张新卡片的问题部分；
/// - 以 `A:` / `A：` / `答：` / `答:` 开头的行开始答案部分；
/// - 问题或答案后续的普通行会追加到当前部分（支持多行）；
/// - `---` 分隔行和空行会被忽略；
/// - 只有问题没有答案的卡片会被丢弃，避免生成无效卡片。
fn strip_prefix(line : String, prefixes : Array[String]) -> String? {
  for prefix in prefixes {
    if line.has_prefix(prefix) {
      let rest = line[prefix.length():]
      return Some(rest.trim().to_string())
    }
  }
  None
}

///|
fn is_question_line(line : String) -> String? {
  strip_prefix(line, ["Q:", "Q：", "问：", "问:"])
}

///|
fn is_answer_line(line : String) -> String? {
  strip_prefix(line, ["A:", "A：", "答：", "答:"])
}

///|
/// 解析问答文本，返回卡片数组。
pub fn parse_cards(text : String) -> Array[Card] {
  let cards : Array[Card] = []
  let mut question = ""
  let mut answer = ""
  let mut in_answer = false
  let mut has_card = false
  fn flush() -> Unit {
    if has_card && question != "" && answer != "" {
      cards.push(Card::new(question, answer))
    }
  }
  for raw in text.split("\n") {
    let line = raw.trim().to_string()
    if line == "" || line == "---" {
      continue
    }
    match is_question_line(line) {
      Some(q) => {
        flush()
        question = q
        answer = ""
        in_answer = false
        has_card = true
      }
      None =>
        match is_answer_line(line) {
          Some(a) => {
            answer = a
            in_answer = true
          }
          None =>
            if has_card {
              if in_answer {
                answer = if answer == "" { line } else { answer + "\n" + line }
              } else {
                question = if question == "" {
                  line
                } else {
                  question + "\n" + line
                }
              }
            }
        }
    }
  }
  flush()
  cards
}
