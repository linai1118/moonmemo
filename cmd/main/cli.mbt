///|
/// MoonMemo 命令行入口。
///
/// 无参数运行完整演示；带子命令时对内置示例卡组执行对应操作：
/// `demo` 完整演示、`stats` 卡组统计、`health` 健康度报告、
/// `retention` 遗忘曲线与保持率统计、`leech` 顽固卡检测、
/// `grades` 评分分布、`export <csv|json|anki|txt>` 导出、
/// `search <关键词>` 搜索、`tags` 标签统计、`version` 版本、
/// `help` / `--help` / `-h` 帮助。未知子命令、非法导出格式、
/// search 缺参均以退出码 2 结束。各子命令作用于内置示例卡组，
/// 暂不支持从文件/stdin 读取（限制见 README）。
fn main {
  let args = @env.args()
  // args[0] 是程序名，子命令从 args[1] 开始；个别运行时不含程序名，
  // 用「首个参数是否为已知子命令」兼容两种情况。
  let mut start = 1
  if args.length() > 0 && is_command(args[0]) {
    start = 0
  }
  if args.length() <= start {
    demo()
    return
  }
  let cmd = args[start]
  match cmd {
    "demo" => demo()
    "help" | "--help" | "-h" => println(help_text())
    "version" | "--version" | "-V" => println("moonmemo 0.2.0")
    "stats" => {
      let deck = sample_deck()
      let s = deck.stats(0)
      println("总卡数：" + s.total.to_string())
      println("今日待复习：" + s.due.to_string())
      println("已掌握：" + s.mastered.to_string())
      println("错题数：" + s.wrong.to_string())
    }
    "health" => println(sample_deck().health_report(0).to_text())
    "retention" => {
      let deck = sample_deck()
      println(deck.retention_stats(0).to_text())
      println(
        "期望记住张数：" + deck.expected_recall_count(0).to_string(),
      )
    }
    "leech" =>
      println(
        sample_deck().leech_report(@lib.default_leech_threshold()).to_text(),
      )
    "grades" => println(sample_deck().grade_distribution().to_text())
    "tags" =>
      for tc in sample_deck().tag_counts() {
        println(tc.tag + "：" + tc.count.to_string() + " 张")
      }
    "search" =>
      if args.length() <= start + 1 {
        println("用法：moonmemo search <关键词>")
        @env.exit(2)
      } else {
        // 未加引号的多词关键词逐词搜索并去重（任一词命中即算）
        let deck = sample_deck()
        let hits : Array[@lib.Card] = []
        let mut i = start + 1
        while i < args.length() {
          for card in deck.search(args[i]) {
            let mut seen = false
            for h in hits {
              if h.question == card.question {
                seen = true
              }
            }
            if !seen {
              hits.push(card)
            }
          }
          i += 1
        }
        println("命中 " + hits.length().to_string() + " 张：")
        for card in hits {
          println("- " + card.question)
        }
      }
    "export" => {
      let deck = sample_deck()
      let format = if args.length() > start + 1 {
        args[start + 1]
      } else {
        "txt"
      }
      match format {
        "csv" => println(deck.export_csv())
        "json" => println(deck.export_json())
        "anki" => println(deck.export_anki_tsv())
        "txt" => println(deck.export_all())
        _ => {
          println(
            "未知导出格式：" + format + "（可选 csv/json/anki/txt）",
          )
          @env.exit(2)
        }
      }
    }
    _ => {
      println("未知子命令：" + cmd)
      println(help_text())
      @env.exit(2)
    }
  }
}

///|
/// 判断字符串是否为已知子命令（兼容 args 是否含程序名）。
fn is_command(s : String) -> Bool {
  match s {
    "demo"
    | "help"
    | "--help"
    | "-h"
    | "version"
    | "--version"
    | "-V"
    | "stats"
    | "health"
    | "retention"
    | "leech"
    | "grades"
    | "tags"
    | "search"
    | "export" => true
    _ => false
  }
}

///|
/// 帮助文本：列出全部子命令与用法。
fn help_text() -> String {
  "MoonMemo 期末复习抽卡引擎 0.2.0\n" +
  "用法：moon run cmd/main -- <子命令> [参数]\n" +
  "  demo            完整演示（无参数时默认）\n" +
  "  stats           卡组统计\n" +
  "  health          牌组健康度报告\n" +
  "  retention       遗忘曲线与保持率统计\n" +
  "  leech           顽固卡（leech）检测\n" +
  "  grades          评分分布与通过率\n" +
  "  tags            标签统计\n" +
  "  search <关键词> 搜索问题/答案/标签\n" +
  "  export <格式>   导出 csv/json/anki/txt\n" +
  "  version         版本\n" +
  "  help            本帮助"
}

///|
/// 内置示例卡组：数据库简答题，带标签并模拟一轮复习，
/// 供各子命令展示真实计算结果。
fn sample_deck() -> @lib.Deck {
  let deck = @lib.Deck::from_text(
    "Q: 什么是数据库？\nA: 长期存储在计算机内、有组织、可共享的大量数据的集合。\n" +
    "---\nQ: 什么是主键？\nA: 能唯一标识一条记录的属性或属性组。\n" +
    "---\n问：事务的四个特性（ACID）是什么？\n答：原子性、一致性、隔离性、持久性。\n" +
    "---\n问：什么是外键？\n答：引用另一个关系主键的属性或属性组。\n" +
    "---\nQ: WHERE 和 HAVING 的区别？\nA: WHERE 过滤行，HAVING 过滤分组后的结果。\n",
  )
  let grades = [5, 4, 2, 4, 3]
  let mut i = 0
  for card in deck.cards {
    ignore(card.add_tag("数据库"))
    if i < grades.length() {
      card.review_fsrs(grades[i], 0, 0.9)
      i += 1
    }
  }
  deck
}
