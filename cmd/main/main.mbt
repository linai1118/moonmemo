///|
/// MoonMemo 演示：导入数据库简答题，模拟抽卡复习与 SM-2 排期。
/// 运行：moon run cmd/main
fn demo() -> Unit {
  let text =
    #|Q: 什么是数据库？
    #|A: 数据库是长期存储在计算机内、有组织、可共享的大量数据的集合。
    #|---
    #|Q: 什么是主键？
    #|A: 能唯一标识一条记录的属性或属性组。
    #|---
    #|问：事务的四个特性（ACID）是什么？
    #|答：原子性、一致性、隔离性、持久性。
    #|---
    #|问：什么是外键？
    #|答：关系中引用另一个关系主键的属性或属性组。
    #|---
    #|Q: SQL 中 WHERE 和 HAVING 的区别？
    #|A: WHERE 过滤行，HAVING 过滤分组后的结果。
  let deck = @lib.Deck::from_text(text)
  println("=== MoonMemo 期末复习抽卡演示 ===")
  println("导入卡片：" + deck.size().to_string() + " 张")
  let today = 0
  let stats0 = deck.stats(today)
  println(
    "今日待复习：" +
    stats0.due.to_string() +
    " 张，已掌握：" +
    stats0.mastered.to_string() +
    " 张",
  )
  // 模拟抽卡：抽一张到期卡片，自评 2 分（没记住）
  match deck.draw(today, 7) {
    Some(card) => {
      println("\n[抽卡] " + card.question)
      println("[答案] " + card.answer)
      card.review(2, today)
      println(
        "[自评 2 分] 已加入错题本，下次复习：第 " +
        card.due_day.to_string() +
        " 天，间隔 " +
        card.interval.to_string() +
        " 天",
      )
    }
    None => println("今天没有到期的卡片。")
  }
  // 模拟其余卡片按不同分数复习，展示排期差异
  let grades = [5, 4, 3, 5]
  let mut i = 0
  for card in deck.cards {
    if card.last_grade < 0 && i < grades.length() {
      card.review(grades[i], today)
      println(
        "[复习] " +
        card.question +
        " -> 自评 " +
        grades[i].to_string() +
        " 分，下次复习：第 " +
        card.due_day.to_string() +
        " 天",
      )
      i = i + 1
    }
  }
  let stats1 = deck.stats(today)
  println(
    "\n统计：总卡 " +
    stats1.total.to_string() +
    "，已复习 " +
    stats1.reviewed.to_string() +
    "，错题 " +
    stats1.wrong.to_string() +
    "，今日剩余待复习 " +
    stats1.due.to_string(),
  )
  println("\n=== 错题本导出（可再次导入） ===")
  println(deck.export_wrong())
  // FSRS 第二套调度器演示
  println("=== FSRS 调度演示 ===")
  let fsrs_card = @lib.Card::new(
    "什么是范式？", "关系模式的规范化等级。",
  )
  fsrs_card.review_fsrs(4, today, 0.9)
  println(
    "自评4分：稳定性 " +
    fsrs_card.stability.to_string() +
    " 天，难度 " +
    fsrs_card.difficulty.to_string() +
    "，间隔 " +
    fsrs_card.interval.to_string() +
    " 天",
  )
  // 学习分析 + 考试冲刺计划
  println("\n=== 学习分析 ===")
  println(deck.mastery_report(today).to_text())
  println(deck.exam_plan(today, 14, 20).to_text())
  // 笔记填空卡生成
  let notes = "事务的特性包括**原子性**与**持久性**。\n主键能**唯一标识**一条记录。\n"
  let cloze_deck = @lib.Deck::from_notes(notes)
  println(
    "\n=== 笔记生成填空卡：" +
    cloze_deck.size().to_string() +
    " 张 ===",
  )
  for card in cloze_deck.cards {
    println(card.question + " -> " + card.answer)
  }
  // 三个升级功能演示：给卡片打标签后组卷、看图谱、做体检
  deck.cards[0].set_tags("数据库基础")
  deck.cards[1].set_tags("数据库基础 键")
  deck.cards[2].set_tags("事务")
  deck.cards[3].set_tags("键")
  deck.cards[4].set_tags("SQL")
  println("\n=== 知识点掌握图谱 ===")
  println(deck.knowledge_map(today).to_text())
  println("=== 模拟考场 ===")
  let spec = @lib.PaperSpec::new(
    [
      @lib.PaperRule::new("数据库基础", 2, 10),
      @lib.PaperRule::new("事务", 1, 20),
      @lib.PaperRule::new("SQL", 1, 10),
    ],
    5.0,
    2,
  )
  let paper = deck.build_paper(spec, today, 42)
  let session = paper.start()
  ignore(session.answer(5, 1))
  ignore(session.answer(4, 1))
  ignore(session.answer(1, 1))
  ignore(session.answer(3, 1))
  let result = session.finish(today)
  println(result.to_text())
  println(result.remedial_plan(today, 7, 10).to_text())
  println("\n=== 卡片质量体检 ===")
  println(deck.quality_report().to_text())
  // Anki 互通
  println("\n=== Anki TSV 导出 ===")
  println(deck.export_anki_tsv())
}
