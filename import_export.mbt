///|
/// MoonMemo 导入导出（功能包 A）：CSV 与 JSON 两种格式，外加格式自动识别。
///
/// 与已有格式的分工（不重复造轮子）：
/// - Anki TSV 已在 `anki.mbt` 实现（`Deck::export_anki_tsv` /
///   `parse_anki_tsv` / `Deck::from_anki_tsv`），本文件不重复实现，
///   只在 `detect_import_format` / `Deck::from_any` 里把它们纳入调度；
/// - Q/A 纯文本已在 `parser.mbt` 实现（`parse_cards` / `Deck::from_text`）；
/// - 本文件新增 CSV（与 Excel / Anki「CSV 导入」互通）和 JSON
///   （MoonMemo 自有完整备份格式，唯一能无损保存复习状态的格式）。
///
/// 三种格式能保存什么：
/// - CSV / Anki TSV：问题、答案、标签。复习状态（间隔、稳定性等）不保存，
///   导入后都是新卡；
/// - JSON：问题、答案、标签，以及 SM-2 与 FSRS 全部复习状态，
///   导出再导入可完整还原牌组，适合备份与换设备迁移。
///
/// 解析器全部手写，不依赖第三方库：
/// - CSV 按 RFC 4180 的引号规则解析：字段可被双引号包裹，包裹内可含
///   逗号、换行与双引号（双写 `""` 表示一个双引号）；
/// - JSON 是完整的递归下降解析器（对象/数组/字符串/数字/布尔/null），
///   字符串支持 `\"` `\\` `\/` `\b` `\f` `\n` `\r` `\t` 与 `\uXXXX`
///   （含代理对，如 emoji），嵌套深度上限 64 层防栈溢出。
///
/// 容错约定与现有导入一致：坏行/坏卡跳过，不让一张坏卡毁掉整副牌组；
/// 但 JSON 语法整体损坏时 `parse_json_cards_strict` 返回 `None`，
/// 调用方可以区分「文件坏了」和「文件是空牌组」。

///|
/// 把字符串拆成字符数组。MoonBit 的 `String::length` 按 UTF-16 代码单元
/// 计数（emoji 占 2），按下标切片会切碎代理对；解析器一律先转成
/// `Array[Char]` 再按字符下标走，保证中文与 emoji 都安全。
fn ie_chars(s : String) -> Array[Char] {
  let chars : Array[Char] = []
  for ch in s {
    chars.push(ch)
  }
  chars
}

///|
/// 字符数组拼回字符串（解析器累积字段用）。
fn ie_chars_to_string(chars : Array[Char]) -> String {
  let parts : Array[String] = []
  for ch in chars {
    parts.push(ch.to_string())
  }
  parts.join("")
}

///|
/// 是否为标签分隔符：空格、制表符、分号、逗号。
/// Anki 标签列用空格分隔，CSV 里用户常写分号，导入时统一成空格。
fn ie_is_tag_sep(ch : Char) -> Bool {
  ch == ' ' || ch == '\t' || ch == ';' || ch == ','
}

///|
/// 规范化单个标签：去掉首尾空白，内部空白换成下划线（Anki 约定，
/// 因为空格是标签分隔符，标签本身不能含空格）。
/// 空标签返回空字符串，调用方应丢弃。
fn ie_normalize_one_tag(raw : String) -> String {
  let trimmed = raw.trim().to_owned()
  let out : Array[Char] = []
  for ch in trimmed {
    if ch == ' ' || ch == '\t' {
      out.push('_')
    } else {
      out.push(ch)
    }
  }
  ie_chars_to_string(out)
}

///|
/// 规范化一串标签（任意分隔符写法）为 `Card.tags` 的标准形式：
/// 空格分隔、去重、保持首次出现顺序。例：`"数据库; 期末,数据库"`
/// 变为 `"数据库 期末"`。
fn ie_normalize_tags(raw : String) -> String {
  let tags : Array[String] = []
  let mut cur : Array[Char] = []
  fn flush(cur : Array[Char], tags : Array[String]) -> Unit {
    let tag = ie_normalize_one_tag(ie_chars_to_string(cur))
    if tag != "" && !tags.contains(tag) {
      tags.push(tag)
    }
  }
  for ch in raw {
    if ie_is_tag_sep(ch) {
      flush(cur, tags)
      cur = []
    } else {
      cur.push(ch)
    }
  }
  flush(cur, tags)
  tags.join(" ")
}

///|
/// CSV 字段导出转义：字段含逗号、双引号、换行、回车，或首尾有空白时
/// 用双引号包裹，内部双引号双写（RFC 4180）。
fn ie_csv_escape(field : String) -> String {
  let mut need_quote = false
  let chars = ie_chars(field)
  if chars.length() > 0 && (chars[0] == ' ' || chars[chars.length() - 1] == ' ') {
    need_quote = true
  }
  for ch in chars {
    if ch == ',' || ch == '"' || ch == '\n' || ch == '\r' {
      need_quote = true
    }
  }
  if !need_quote {
    return field
  }
  let out : Array[Char] = ['"']
  for ch in chars {
    if ch == '"' {
      out.push('"')
    }
    out.push(ch)
  }
  out.push('"')
  ie_chars_to_string(out)
}

///|
/// 导出为 CSV 文本：首行表头 `question,answer,tags`，其后每行一张卡。
/// 标签列为空格分隔的标签串。行尾用 `\n`（Excel 与 Anki 均可读）。
/// 注意 CSV 不保存复习状态，导入回来是新卡；要无损备份请用 JSON。
pub fn Deck::export_csv(self : Deck) -> String {
  let lines : Array[String] = ["question,answer,tags"]
  for card in self.cards {
    lines.push(
      ie_csv_escape(card.question) +
      "," +
      ie_csv_escape(card.answer) +
      "," +
      ie_csv_escape(card.tags),
    )
  }
  lines.join("\n") + "\n"
}

///|
/// 判断一行是否为 CSV 表头：前两列（去空白、转小写后）是
/// question/answer、front/back、q/a 或中文 问题/答案、正面/背面。
/// 真卡片的问题恰好叫 "question" 且答案叫 "answer" 时会被误判为表头，
/// 这是所有带表头 CSV 的固有歧义，导出格式自带表头故优先表头解释。
fn ie_is_csv_header(fields : Array[String]) -> Bool {
  if fields.length() < 2 {
    return false
  }
  let first = fields[0].trim().to_owned().to_lower()
  let second = fields[1].trim().to_owned().to_lower()
  let first_ok = first == "question" ||
    first == "front" ||
    first == "q" ||
    first == "问题" ||
    first == "正面"
  let second_ok = second == "answer" ||
    second == "back" ||
    second == "a" ||
    second == "答案" ||
    second == "背面"
  first_ok && second_ok
}

///|
/// 解析 CSV 文本为卡片数组。
///
/// 规则：
/// - 列顺序为 问题,答案,标签；标签列可缺省，第三列之后的多余列忽略；
/// - 第一个有内容的行若是表头（见 `ie_is_csv_header`）自动跳过，
///   无表头也可导入；
/// - 引号包裹的字段原样保留（含逗号、换行、首尾空白）；
///   未包裹字段去掉首尾空白；
/// - 标签列可用空格/分号/逗号分隔，导入后统一为空格分隔并去重；
/// - 文件开头的 UTF-8 BOM（Excel 导出常见）自动剥离；
/// - 字段不足 2 个、或问题/答案为空白的行跳过。
pub fn parse_csv(text : String) -> Array[Card] {
  let chars = ie_chars(text)
  let rows : Array[Array[String]] = []
  let quoted_rows : Array[Array[Bool]] = []
  let mut fields : Array[String] = []
  let mut quoted : Array[Bool] = []
  let mut field_chars : Array[Char] = []
  let mut field_quoted = false
  let mut in_quotes = false
  let mut i = 0
  // 剥离 BOM（U+FEFF）
  if chars.length() > 0 && chars[0].to_int() == 65279 {
    i = 1
  }
  fn end_field(
    fields : Array[String],
    quoted : Array[Bool],
    field_chars : Array[Char],
    field_quoted : Bool,
  ) -> Unit {
    fields.push(ie_chars_to_string(field_chars))
    quoted.push(field_quoted)
  }
  while i < chars.length() {
    let ch = chars[i]
    if in_quotes {
      if ch == '"' {
        if i + 1 < chars.length() && chars[i + 1] == '"' {
          field_chars.push('"')
          i = i + 2
        } else {
          in_quotes = false
          i = i + 1
        }
      } else {
        field_chars.push(ch)
        i = i + 1
      }
    } else if ch == '"' && field_chars.length() == 0 {
      in_quotes = true
      field_quoted = true
      i = i + 1
    } else if ch == ',' {
      end_field(fields, quoted, field_chars, field_quoted)
      field_chars = []
      field_quoted = false
      i = i + 1
    } else if ch == '\n' || ch == '\r' {
      end_field(fields, quoted, field_chars, field_quoted)
      rows.push(fields)
      quoted_rows.push(quoted)
      fields = []
      quoted = []
      field_chars = []
      field_quoted = false
      // CRLF 只算一个行尾
      if ch == '\r' && i + 1 < chars.length() && chars[i + 1] == '\n' {
        i = i + 2
      } else {
        i = i + 1
      }
    } else {
      field_chars.push(ch)
      i = i + 1
    }
  }
  // 文件末尾没有换行时补上最后一行；以换行结尾则不产生空行
  if fields.length() > 0 || field_chars.length() > 0 || field_quoted {
    end_field(fields, quoted, field_chars, field_quoted)
    rows.push(fields)
    quoted_rows.push(quoted)
  }
  let cards : Array[Card] = []
  let mut first_data_row = true
  for r, row in rows {
    // 表头判定针对第一个有内容的行，文件开头的空行不影响判定
    if first_data_row && row.length() >= 2 {
      first_data_row = false
      if ie_is_csv_header(row) {
        continue
      }
    }
    if row.length() < 2 {
      continue
    }
    let flags = quoted_rows[r]
    let question = if flags[0] { row[0] } else { row[0].trim().to_owned() }
    let answer = if flags[1] { row[1] } else { row[1].trim().to_owned() }
    if question.trim().to_owned() == "" || answer.trim().to_owned() == "" {
      continue
    }
    let card = Card::new(question, answer)
    if row.length() >= 3 {
      card.tags = ie_normalize_tags(row[2])
    }
    cards.push(card)
  }
  cards
}

///|
/// 从 CSV 文本导入牌组（规则见 `parse_csv`）。
pub fn Deck::from_csv(text : String) -> Deck {
  Deck::new(parse_csv(text))
}

///|
/// JSON 字符串转义：双引号、反斜杠与控制字符必须转义，
/// 中文与 emoji 原样输出（JSON 允许未转义的非 ASCII 字符）。
fn ie_json_escape(s : String) -> String {
  let hex = "0123456789abcdef"
  let hex_chars = ie_chars(hex)
  let out : Array[Char] = ['"']
  for ch in s {
    if ch == '"' {
      out.push('\\')
      out.push('"')
    } else if ch == '\\' {
      out.push('\\')
      out.push('\\')
    } else if ch == '\n' {
      out.push('\\')
      out.push('n')
    } else if ch == '\r' {
      out.push('\\')
      out.push('r')
    } else if ch == '\t' {
      out.push('\\')
      out.push('t')
    } else if ch.to_int() < 32 {
      // 其余控制字符写成 \u00XX
      out.push('\\')
      out.push('u')
      out.push('0')
      out.push('0')
      out.push(hex_chars[ch.to_int() / 16])
      out.push(hex_chars[ch.to_int() % 16])
    } else {
      out.push(ch)
    }
  }
  out.push('"')
  ie_chars_to_string(out)
}

///|
/// JSON 数字格式化。非有限值（NaN/无穷）不是合法 JSON，写成 0；
/// 整数值的浮点数补 `.0`，让读的人一眼看出这是浮点字段。
fn ie_json_num(d : Double) -> String {
  let s = d.to_string()
  if s == "nan" ||
    s == "NaN" ||
    s == "inf" ||
    s == "-inf" ||
    s == "Infinity" ||
    s == "-Infinity" {
    return "0.0"
  }
  if s.contains(".") || s.contains("e") || s.contains("E") {
    s
  } else {
    s + ".0"
  }
}

///|
/// 导出为 JSON 文本（MoonMemo 完整备份格式，带缩进便于人工查看）。
///
/// 结构：`{"format": "moonmemo", "version": 1, "cards": [...]}`，
/// 每张卡含 question、answer、tags（字符串数组）以及 SM-2 与 FSRS
/// 全部复习状态字段。导出再用 `Deck::from_json` 导入可完整还原，
/// 包括到期日、稳定性、难度、遗忘次数等。
pub fn Deck::export_json(self : Deck) -> String {
  let lines : Array[String] = []
  lines.push("{")
  lines.push("  \"format\": \"moonmemo\",")
  lines.push("  \"version\": 1,")
  if self.cards.length() == 0 {
    lines.push("  \"cards\": []")
  } else {
    lines.push("  \"cards\": [")
    for idx, card in self.cards {
      let tag_parts : Array[String] = []
      for tag in ie_normalize_tags(card.tags).split(" ") {
        let t = tag.to_owned()
        if t != "" {
          tag_parts.push(ie_json_escape(t))
        }
      }
      lines.push("    {")
      lines.push("      \"question\": " + ie_json_escape(card.question) + ",")
      lines.push("      \"answer\": " + ie_json_escape(card.answer) + ",")
      lines.push("      \"tags\": [" + tag_parts.join(", ") + "],")
      lines.push("      \"repetitions\": " + card.repetitions.to_string() + ",")
      lines.push("      \"interval\": " + card.interval.to_string() + ",")
      lines.push("      \"ease\": " + ie_json_num(card.ease) + ",")
      lines.push("      \"due_day\": " + card.due_day.to_string() + ",")
      lines.push("      \"lapses\": " + card.lapses.to_string() + ",")
      lines.push("      \"last_grade\": " + card.last_grade.to_string() + ",")
      lines.push("      \"stability\": " + ie_json_num(card.stability) + ",")
      lines.push("      \"difficulty\": " + ie_json_num(card.difficulty) + ",")
      lines.push(
        "      \"last_review_day\": " + card.last_review_day.to_string(),
      )
      lines.push(if idx + 1 < self.cards.length() { "    }," } else { "    }" })
    }
    lines.push("  ]")
  }
  lines.push("}")
  lines.join("\n") + "\n"
}

///|
/// JSON 解析中间值。只在导入时短暂存在，不对外暴露。
priv enum IeValue {
  IeNull
  IeBool(Bool)
  IeNum(Double)
  IeStr(String)
  IeArr(Array[IeValue])
  IeObj(Array[(String, IeValue)])
}

///|
/// JSON 解析器状态：字符数组 + 当前位置 + 是否已出错。
/// 出错后 `failed` 置位，解析尽快收尾，由调用方决定返回 None。
priv struct IeParser {
  chars : Array[Char]
  mut pos : Int32
  mut failed : Bool
}

///|
/// 跳过 JSON 空白（空格、制表符、换行、回车）。
fn ie_skip_ws(p : IeParser) -> Unit {
  while p.pos < p.chars.length() {
    let ch = p.chars[p.pos]
    if ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r' {
      p.pos = p.pos + 1
    } else {
      break
    }
  }
}

///|
/// 十六进制数字字符转数值，非十六进制返回 -1。
fn ie_hex_val(ch : Char) -> Int32 {
  let c = ch.to_int()
  if c >= 48 && c <= 57 {
    c - 48
  } else if c >= 97 && c <= 102 {
    c - 87
  } else if c >= 65 && c <= 70 {
    c - 55
  } else {
    -1
  }
}

///|
/// 解析 `\uXXXX` 的四位十六进制（调用时 pos 指向 `u` 之后）。
/// 成功返回码点并推进 pos；失败置 failed 并返回 -1。
fn ie_parse_hex4(p : IeParser) -> Int32 {
  if p.pos + 4 > p.chars.length() {
    p.failed = true
    return -1
  }
  let mut value = 0
  for k in 0..<4 {
    let digit = ie_hex_val(p.chars[p.pos + k])
    if digit < 0 {
      p.failed = true
      return -1
    }
    value = value * 16 + digit
  }
  p.pos = p.pos + 4
  value
}

///|
/// 码点转字符；非法码点用替换字符 U+FFFD，避免解析中断。
fn ie_codepoint_char(cp : Int32) -> Char {
  match cp.to_char() {
    Some(ch) => ch
    None => (65533).unsafe_to_char()
  }
}

///|
/// 解析 JSON 字符串（调用时当前字符是开头的双引号）。
/// 支持全部 JSON 转义；`\uXXXX` 代理对合并为一个字符
/// （如 `\uD83D\uDE00` 还原为 emoji），落单代理写成 U+FFFD。
/// 字符串未闭合或转义非法时置 failed。
fn ie_parse_string(p : IeParser) -> String {
  // 跳过开头双引号
  p.pos = p.pos + 1
  let out : Array[Char] = []
  while p.pos < p.chars.length() {
    let ch = p.chars[p.pos]
    if ch == '"' {
      p.pos = p.pos + 1
      return ie_chars_to_string(out)
    } else if ch == '\\' {
      p.pos = p.pos + 1
      if p.pos >= p.chars.length() {
        p.failed = true
        return ie_chars_to_string(out)
      }
      let esc = p.chars[p.pos]
      p.pos = p.pos + 1
      if esc == '"' {
        out.push('"')
      } else if esc == '\\' {
        out.push('\\')
      } else if esc == '/' {
        out.push('/')
      } else if esc == 'b' {
        out.push((8).unsafe_to_char())
      } else if esc == 'f' {
        out.push((12).unsafe_to_char())
      } else if esc == 'n' {
        out.push('\n')
      } else if esc == 'r' {
        out.push('\r')
      } else if esc == 't' {
        out.push('\t')
      } else if esc == 'u' {
        let first = ie_parse_hex4(p)
        if p.failed {
          return ie_chars_to_string(out)
        }
        if first >= 55296 && first <= 56319 {
          // 高代理：后面应跟 \uDC00-\uDFFF 低代理
          if p.pos + 1 < p.chars.length() &&
            p.chars[p.pos] == '\\' &&
            p.chars[p.pos + 1] == 'u' {
            p.pos = p.pos + 2
            let second = ie_parse_hex4(p)
            if p.failed {
              return ie_chars_to_string(out)
            }
            if second >= 56320 && second <= 57343 {
              let cp = 65536 + (first - 55296) * 1024 + (second - 56320)
              out.push(ie_codepoint_char(cp))
            } else {
              out.push(ie_codepoint_char(65533))
              out.push(ie_codepoint_char(second))
            }
          } else {
            out.push(ie_codepoint_char(65533))
          }
        } else if first >= 56320 && first <= 57343 {
          out.push(ie_codepoint_char(65533))
        } else {
          out.push(ie_codepoint_char(first))
        }
      } else {
        p.failed = true
        return ie_chars_to_string(out)
      }
    } else if ch.to_int() < 32 {
      // JSON 字符串内不允许未转义的控制字符（含裸换行）
      p.failed = true
      return ie_chars_to_string(out)
    } else {
      out.push(ch)
      p.pos = p.pos + 1
    }
  }
  // 走到文件尾还没闭合
  p.failed = true
  ie_chars_to_string(out)
}

///|
/// 解析 JSON 数字：`-?(0|[1-9]\d*)(\.\d+)?([eE][+-]?\d+)?`。
/// 格式不合规（只有负号、小数点后无数字等）置 failed。
fn ie_parse_number(p : IeParser) -> Double {
  let mut negative = false
  if p.pos < p.chars.length() && p.chars[p.pos] == '-' {
    negative = true
    p.pos = p.pos + 1
  }
  let mut value = 0.0
  let mut int_digits = 0
  while p.pos < p.chars.length() {
    let c = p.chars[p.pos].to_int()
    if c >= 48 && c <= 57 {
      value = value * 10.0 + (c - 48).to_double()
      int_digits = int_digits + 1
      p.pos = p.pos + 1
    } else {
      break
    }
  }
  if int_digits == 0 {
    p.failed = true
    return 0.0
  }
  // 前导零非法：0 后面不能再跟数字（01 不是合法 JSON 数字）
  if int_digits > 1 && value < @math.pow(10.0, (int_digits - 1).to_double()) {
    p.failed = true
    return 0.0
  }
  if p.pos < p.chars.length() && p.chars[p.pos] == '.' {
    p.pos = p.pos + 1
    let mut frac = 0.0
    let mut scale = 1.0
    let mut frac_digits = 0
    while p.pos < p.chars.length() {
      let c = p.chars[p.pos].to_int()
      if c >= 48 && c <= 57 {
        frac = frac * 10.0 + (c - 48).to_double()
        scale = scale * 10.0
        frac_digits = frac_digits + 1
        p.pos = p.pos + 1
      } else {
        break
      }
    }
    if frac_digits == 0 {
      p.failed = true
      return 0.0
    }
    value = value + frac / scale
  }
  if p.pos < p.chars.length() &&
    (p.chars[p.pos] == 'e' || p.chars[p.pos] == 'E') {
    p.pos = p.pos + 1
    let mut exp_negative = false
    if p.pos < p.chars.length() &&
      (p.chars[p.pos] == '+' || p.chars[p.pos] == '-') {
      exp_negative = p.chars[p.pos] == '-'
      p.pos = p.pos + 1
    }
    let mut exponent = 0
    let mut exp_digits = 0
    while p.pos < p.chars.length() {
      let c = p.chars[p.pos].to_int()
      if c >= 48 && c <= 57 {
        exponent = exponent * 10 + (c - 48)
        exp_digits = exp_digits + 1
        p.pos = p.pos + 1
      } else {
        break
      }
    }
    if exp_digits == 0 {
      p.failed = true
      return 0.0
    }
    // 指数过大时钳制，避免循环上万次；结果溢出为无穷由上层钳制
    let capped = if exponent > 400 { 400 } else { exponent }
    for _ in 0..<capped {
      value = if exp_negative { value / 10.0 } else { value * 10.0 }
    }
  }
  if negative {
    -value
  } else {
    value
  }
}

///|
/// 解析字面量 true / false / null，逐字核对。
fn ie_parse_literal(p : IeParser, word : String) -> Bool {
  let want = ie_chars(word)
  if p.pos + want.length() > p.chars.length() {
    p.failed = true
    return false
  }
  for k in 0..<want.length() {
    if p.chars[p.pos + k] != want[k] {
      p.failed = true
      return false
    }
  }
  p.pos = p.pos + want.length()
  true
}

///|
/// 递归下降解析一个 JSON 值。嵌套超过 64 层视为损坏（防栈溢出），
/// 尾随逗号、缺冒号等语法错误一律置 failed。
fn ie_parse_value(p : IeParser, depth : Int32) -> IeValue {
  if depth > 64 {
    p.failed = true
    return IeNull
  }
  ie_skip_ws(p)
  if p.pos >= p.chars.length() {
    p.failed = true
    return IeNull
  }
  let ch = p.chars[p.pos]
  if ch == '{' {
    p.pos = p.pos + 1
    let entries : Array[(String, IeValue)] = []
    ie_skip_ws(p)
    if p.pos < p.chars.length() && p.chars[p.pos] == '}' {
      p.pos = p.pos + 1
      return IeObj(entries)
    }
    while !p.failed {
      ie_skip_ws(p)
      if p.pos >= p.chars.length() || p.chars[p.pos] != '"' {
        p.failed = true
        break
      }
      let key = ie_parse_string(p)
      ie_skip_ws(p)
      if p.pos >= p.chars.length() || p.chars[p.pos] != ':' {
        p.failed = true
        break
      }
      p.pos = p.pos + 1
      let value = ie_parse_value(p, depth + 1)
      entries.push((key, value))
      ie_skip_ws(p)
      if p.pos < p.chars.length() && p.chars[p.pos] == ',' {
        p.pos = p.pos + 1
      } else if p.pos < p.chars.length() && p.chars[p.pos] == '}' {
        p.pos = p.pos + 1
        break
      } else {
        p.failed = true
        break
      }
    }
    IeObj(entries)
  } else if ch == '[' {
    p.pos = p.pos + 1
    let items : Array[IeValue] = []
    ie_skip_ws(p)
    if p.pos < p.chars.length() && p.chars[p.pos] == ']' {
      p.pos = p.pos + 1
      return IeArr(items)
    }
    while !p.failed {
      let value = ie_parse_value(p, depth + 1)
      items.push(value)
      ie_skip_ws(p)
      if p.pos < p.chars.length() && p.chars[p.pos] == ',' {
        p.pos = p.pos + 1
      } else if p.pos < p.chars.length() && p.chars[p.pos] == ']' {
        p.pos = p.pos + 1
        break
      } else {
        p.failed = true
        break
      }
    }
    IeArr(items)
  } else if ch == '"' {
    IeStr(ie_parse_string(p))
  } else if ch == 't' {
    if ie_parse_literal(p, "true") {
      IeBool(true)
    } else {
      IeNull
    }
  } else if ch == 'f' {
    if ie_parse_literal(p, "false") {
      IeBool(false)
    } else {
      IeNull
    }
  } else if ch == 'n' {
    ignore(ie_parse_literal(p, "null"))
    IeNull
  } else if ch == '-' || (ch.to_int() >= 48 && ch.to_int() <= 57) {
    IeNum(ie_parse_number(p))
  } else {
    p.failed = true
    IeNull
  }
}

///|
/// 在 JSON 对象里按候选键名顺序取第一个存在的值。
fn ie_obj_get(
  entries : Array[(String, IeValue)],
  keys : Array[String],
) -> IeValue? {
  for key in keys {
    for entry in entries {
      if entry.0 == key {
        return Some(entry.1)
      }
    }
  }
  None
}

///|
/// 取字符串值；不是字符串返回 None。
fn ie_as_string(value : IeValue?) -> String? {
  match value {
    Some(IeStr(s)) => Some(s)
    _ => None
  }
}

///|
/// 取数字值；不是数字返回 None。
fn ie_as_number(value : IeValue?) -> Double? {
  match value {
    Some(IeNum(n)) => Some(n)
    _ => None
  }
}

///|
/// 数字转 Int32 并钳制范围，避免超大数溢出。
fn ie_num_to_int(n : Double) -> Int32 {
  if n > 2000000000.0 {
    2000000000
  } else if n < -2000000000.0 {
    -2000000000
  } else {
    n.to_int()
  }
}

///|
/// 从 JSON 对象还原一张卡。问题/答案缺失或为空白时返回 None（跳过该卡）。
/// 字段别名兼容常见写法：question/front/q、answer/back/a；
/// tags 可以是字符串（任意分隔符）或字符串数组。
/// 复习状态字段可缺省，缺省用新卡默认值； present 但越界的值钳制到
/// 引擎不变量内（ease 不低于 1.3、difficulty 在 1-10 或 0 表示未用 FSRS）。
fn ie_card_from_json(value : IeValue) -> Card? {
  let entries = match value {
    IeObj(entries) => entries
    // null / 布尔 / 数字 / 字符串 / 数组都不是一张卡，跳过
    IeNull | IeBool(_) | IeNum(_) | IeStr(_) | IeArr(_) => return None
  }
  let question = ie_as_string(ie_obj_get(entries, ["question", "front", "q"]))
  let answer = ie_as_string(ie_obj_get(entries, ["answer", "back", "a"]))
  match (question, answer) {
    (Some(q), Some(a)) => {
      if q.trim().to_owned() == "" || a.trim().to_owned() == "" {
        return None
      }
      let card = Card::new(q, a)
      match ie_obj_get(entries, ["tags", "tag"]) {
        Some(IeStr(raw)) => card.tags = ie_normalize_tags(raw)
        Some(IeArr(items)) => {
          let tags : Array[String] = []
          for item in items {
            match item {
              IeStr(raw) => {
                let tag = ie_normalize_one_tag(raw)
                if tag != "" && !tags.contains(tag) {
                  tags.push(tag)
                }
              }
              _ => ()
            }
          }
          card.tags = tags.join(" ")
        }
        _ => ()
      }
      match ie_as_number(ie_obj_get(entries, ["repetitions"])) {
        Some(n) =>
          card.repetitions = if ie_num_to_int(n) < 0 {
            0
          } else {
            ie_num_to_int(n)
          }
        None => ()
      }
      match ie_as_number(ie_obj_get(entries, ["interval"])) {
        Some(n) =>
          card.interval = if ie_num_to_int(n) < 0 {
            0
          } else {
            ie_num_to_int(n)
          }
        None => ()
      }
      match ie_as_number(ie_obj_get(entries, ["ease"])) {
        Some(n) => if n > 0.0 { card.ease = if n < 1.3 { 1.3 } else { n } }
        None => ()
      }
      match ie_as_number(ie_obj_get(entries, ["due_day"])) {
        Some(n) => card.due_day = ie_num_to_int(n)
        None => ()
      }
      match ie_as_number(ie_obj_get(entries, ["lapses"])) {
        Some(n) =>
          card.lapses = if ie_num_to_int(n) < 0 { 0 } else { ie_num_to_int(n) }
        None => ()
      }
      match ie_as_number(ie_obj_get(entries, ["last_grade"])) {
        Some(n) => {
          let g = ie_num_to_int(n)
          card.last_grade = if g < -1 { -1 } else if g > 5 { 5 } else { g }
        }
        None => ()
      }
      match ie_as_number(ie_obj_get(entries, ["stability"])) {
        Some(n) => card.stability = if n < 0.0 { 0.0 } else { n }
        None => ()
      }
      match ie_as_number(ie_obj_get(entries, ["difficulty"])) {
        Some(n) =>
          card.difficulty = if n <= 0.0 {
            0.0
          } else if n < 1.0 {
            1.0
          } else if n > 10.0 {
            10.0
          } else {
            n
          }
        None => ()
      }
      match ie_as_number(ie_obj_get(entries, ["last_review_day"])) {
        Some(n) =>
          card.last_review_day = if ie_num_to_int(n) < -1 {
            -1
          } else {
            ie_num_to_int(n)
          }
        None => ()
      }
      Some(card)
    }
    _ => None
  }
}

///|
/// 严格解析 JSON 牌组文本。
///
/// 接受两种顶层结构：
/// - MoonMemo 导出格式：`{"format": "moonmemo", "version": 1, "cards": [...]}`；
/// - 裸卡片数组：`[{"question": "...", "answer": "..."}, ...]`
///   （字段别名见 `ie_card_from_json` 的说明）。
///
/// JSON 语法损坏、顶层结构不对、或值之后还有多余内容时返回 `None`；
/// 结构合法但某张卡缺问题/答案时只跳过该卡，不算整体失败。
/// `version` 高于 1（未来格式）同样返回 `None`，避免静默误读。
/// 空牌组（`"cards": []`）返回 `Some([])`，与损坏可区分。
pub fn parse_json_cards_strict(text : String) -> Array[Card]? {
  let chars = ie_chars(text)
  let mut start = 0
  if chars.length() > 0 && chars[0].to_int() == 65279 {
    start = 1
  }
  let parser : IeParser = { chars, pos: start, failed: false, }
  let root = ie_parse_value(parser, 0)
  ie_skip_ws(parser)
  if parser.failed || parser.pos != chars.length() {
    return None
  }
  let items = match root {
    IeArr(items) => items
    IeObj(entries) => {
      // version 若存在必须是数字且不高于本实现支持的 1；
      // 未来版本格式宁可明确失败，也不要静默误读
      match ie_obj_get(entries, ["version"]) {
        Some(IeNum(n)) => if n > 1.0 { return None }
        Some(IeBool(b)) => {
          ignore(b)
          return None
        }
        Some(IeStr(_)) | Some(IeArr(_)) | Some(IeObj(_)) => return None
        _ => ()
      }
      match ie_obj_get(entries, ["cards"]) {
        Some(IeArr(items)) => items
        _ => return None
      }
    }
    _ => return None
  }
  let cards : Array[Card] = []
  for item in items {
    match ie_card_from_json(item) {
      Some(card) => cards.push(card)
      None => ()
    }
  }
  Some(cards)
}

///|
/// 解析 JSON 牌组文本为卡片数组（宽容版）：语法损坏时返回空数组，
/// 与 `parse_csv` / `parse_anki_tsv` 的容错风格一致。
/// 需要区分「文件损坏」与「空牌组」时用 `parse_json_cards_strict`。
pub fn parse_json_cards(text : String) -> Array[Card] {
  match parse_json_cards_strict(text) {
    Some(cards) => cards
    None => []
  }
}

///|
/// 从 JSON 文本导入牌组（规则见 `parse_json_cards_strict`，
/// 损坏时得到空牌组）。这是唯一能还原复习状态的导入方式。
pub fn Deck::from_json(text : String) -> Deck {
  Deck::new(parse_json_cards(text))
}

///|
/// 剥离 UTF-8 BOM（U+FEFF）：Windows 记事本/Excel 导出的文件常带 BOM，
/// 不剥离会让 JSON 首字符判定失效、被误判成 CSV。
fn ie_strip_bom(text : String) -> String {
  let chars = ie_chars(text)
  if chars.length() > 0 && chars[0] == '\u{feff}' {
    let rest : Array[Char] = []
    let mut i = 1
    while i < chars.length() {
      rest.push(chars[i])
      i += 1
    }
    let mut out = ""
    for ch in rest {
      out = out + ch.to_string()
    }
    out
  } else {
    text
  }
}

///|
/// 识别导入文本的格式，返回 `"json"` / `"csv"` / `"anki-tsv"` /
/// `"qa-text"` / `"unknown"` 之一。
///
/// 判定顺序：首个非空白字符是 `[` 或 `{` 为 JSON；首个非空行是
/// Anki 指令行（`#separator` 等）或含制表符为 Anki TSV；首行是
/// Q/A 标记为问答文本；首行含逗号为 CSV；其余再扫描全文找
/// Q/A 标记与制表符；都找不到为 unknown。空文本为 unknown。
pub fn detect_import_format(text : String) -> String {
  let text = ie_strip_bom(text)
  let trimmed = text.trim().to_owned()
  if trimmed == "" {
    return "unknown"
  }
  let first = ie_chars(trimmed)[0]
  if first == '[' || first == '{' {
    return "json"
  }
  let mut first_line = ""
  for raw in text.split("\n") {
    let line = raw.trim().to_owned()
    if line != "" {
      first_line = line
      break
    }
  }
  if first_line.has_prefix("#separator") ||
    first_line.has_prefix("#html") ||
    first_line.has_prefix("#columns") ||
    first_line.has_prefix("#tags") ||
    first_line.has_prefix("#deck") {
    return "anki-tsv"
  }
  if first_line.has_prefix("Q:") ||
    first_line.has_prefix("Q：") ||
    first_line.has_prefix("问：") ||
    first_line.has_prefix("问:") {
    return "qa-text"
  }
  if first_line.contains("\t") {
    return "anki-tsv"
  }
  if first_line.contains(",") {
    return "csv"
  }
  // 首行看不出来时扫全文：有 Q/A 标记按问答文本，有制表符按 TSV
  for raw in text.split("\n") {
    let line = raw.trim().to_owned()
    if line.has_prefix("Q:") ||
      line.has_prefix("Q：") ||
      line.has_prefix("问：") ||
      line.has_prefix("问:") {
      return "qa-text"
    }
    if line.contains("\t") {
      return "anki-tsv"
    }
  }
  "unknown"
}

///|
/// 按 `detect_import_format` 的识别结果解析任意格式文本为卡片数组。
/// unknown 时返回空数组。
pub fn parse_any(text : String) -> Array[Card] {
  let text = ie_strip_bom(text)
  let format = detect_import_format(text)
  if format == "json" {
    parse_json_cards(text)
  } else if format == "csv" {
    parse_csv(text)
  } else if format == "anki-tsv" {
    parse_anki_tsv(text)
  } else if format == "qa-text" {
    parse_cards(text)
  } else {
    []
  }
}

///|
/// 从任意格式文本导入牌组：自动识别 JSON / CSV / Anki TSV / Q/A 文本。
/// 适合「用户随手粘贴一段文本」或文件导入入口，不用先选格式。
pub fn Deck::from_any(text : String) -> Deck {
  Deck::new(parse_any(text))
}
