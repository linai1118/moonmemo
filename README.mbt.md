# MoonMemo 期末复习抽卡引擎

[![check](https://github.com/linai1118/moonmemo/actions/workflows/stable_check.yml/badge.svg)](https://github.com/linai1118/moonmemo/actions/workflows/stable_check.yml)

- **包注册表**：[linai1118/moonmemo on mooncakes.io](https://mooncakes.io/docs/linai1118/moonmemo)
- **源码仓库**：[github.com/linai1118/moonmemo](https://github.com/linai1118/moonmemo)
- **在线演示**：[linai1118.github.io/moonmemo](https://linai1118.github.io/moonmemo/)（翻卡自评、FSRS/SM-2 间隔预览、遗忘曲线；静态演示复刻，核心算法以 MoonBit 库为准）
- **English**：[README.en.md](README.en.md)

MoonMemo 是一个用 [MoonBit](https://www.moonbitlang.cn) 实现的间隔重复复习引擎，
面向大学生期末复习场景：把简答题整理成 txt / Markdown，导入后抽卡自评，
由 SM-2 / FSRS 双算法自动排下一次复习日期，答错的题自动进错题本，
并提供学习分析、考试冲刺计划、笔记填空卡生成与 Anki 互通。

## 使用场景

- 数据库、操作系统等专业课简答题期末背诵
- 英语单词、考研政治等问答型知识点的间隔复习
- 任何「问题—答案」形式的记忆训练

## 功能

- **导入解析**：解析 txt / Markdown 问答文本生成卡组
- **抽卡**：从今日到期卡片中抽卡（种子伪随机，结果可复现）
- **自评打分**：0–5 分，分数决定下一次复习间隔
- **SM-2 排期**：维护 repetitions / interval / ease factor / due day
- **错题本**：自评低于 3 分的卡片自动进入错题本，答对后移出
- **统计**：总卡数、已掌握、待复习、错题数、掌握率
- **导出**：错题本或全部卡片导出为 txt，可再次导入
- **FSRS 调度**：与 SM-2 并列可选的第二套算法，维护稳定性/难度/可提取性，
  按目标保持率换算间隔（`review_fsrs`）
- **学习分析**：未来 7/30 天复习量预测、快遗忘的高风险卡片、掌握度报告
- **考试冲刺计划**：输入考试日期与每日上限，把卡组克隆后逐日按真实
  FSRS 排期模拟到考试日（每天只复习到期卡、调用同一 `review_fsrs`），
  考前掌握数即模拟结束时考试日可提取性 R≥0.9 的卡数，预测与排期同源；
  每日配额是考前全部达标所需的最小每日量（逐日模拟二分求得），
  已达考前掌握标准时才建议 0 张；未达标时建议量必大于 0，
  达不到全部达标则建议用满每日上限并明说按上限仍不达标与预计
  掌握率，不会把未达标说成来得及；同时给出 grade=3 保守预测
- **笔记填空卡生成**：Markdown 笔记中 **加粗** 的重点自动挖空生成卡片，
  一章笔记零手工变卡组
- **Anki 互通**：Anki TSV 文本导入导出（含标签、多行 `<br>`、HTML 剥离），
  已有 Anki 卡组可迁入，MoonMemo 卡组可迁回 Anki
- **模拟考场**（`exam_sim.mbt`）：按标签配比 + 目标难度智能组卷，限时作答，
  交卷自动评分、按知识点归因失分、失分卡自动进错题本，并生成考后补救计划：
  逐卡逐日模拟核对每一次复习的到期日，全部失分卡考前按间隔排完到
  掌握标准（且考试日 R >= 0.9）、不超每日上限才判来得及；平均每日量
  不超上限但到期日排到考试日之后一律判排不完，并区分卡在间隔还是上限。
- **知识点掌握图谱**（`knowledge_map.mbt`）：按标签聚合掌握度生成热力图；
  先补推荐 = 直接收益（本知识点加权缺口）+ 联动收益（共享未掌握卡复习后
  邻居掌握度的预计增量合计；共享卡已掌握时联动归零）
- **卡片质量体检**（`card_quality.mbt`）：查重复卡、答案泄漏进题干、题干/答案
  超长、缺标签、难度分布失衡，逐卡给质量分与修改建议

- **CSV / JSON 互通**（`import_export.mbt`）：CSV 走 RFC 4180 状态机
  （引号内逗号/换行/双写引号、CRLF、BOM、表头自动识别）；JSON 手写
  递归下降解析器（全部转义含代理对、64 层嵌套上限），是唯一无损
  保存 SM-2 + FSRS 全部复习状态的格式，严格版可区分文件损坏与空牌组；
  `detect_import_format` / `Deck::from_any` 自动识别 JSON/CSV/Anki TSV/问答文本
- **标签与搜索**（`tags.mbt`）：单卡标签增删、标签频次统计、按标签
  并集/交集过滤、问题/答案/标签关键词搜索（多词 AND）、批量改名合并
- **多牌组管理**（`deck_ops.mbt`）：`DeckCollection` 多牌组增删改名、
  跨牌组搜索、合并与按正面去重（已学卡不被新导入同题覆盖）、
  子集/无放回抽样/按到期排序
- **遗忘曲线分析**（`retention.mbt`）：曲线采样、R 降到目标值的精确
  天数反解、记忆半衰期、最佳复习时机、期望记住张数、即将跌破目标
  的预警名单
- **Leech 顽固卡检测**（`leech.mbt`）：四级分级（阈值默认 8，与 Anki
  一致）、确诊/观察名单与分级处理建议
- **牌组健康度**（`health.mbt` / `grades.mbt` / `streak.mbt`）：四阶段
  分层、稳定性/难度/间隔/可提取性分布（四分位）、0–100 健康分与
  A–E 等级、评分分布与通过率、学习连续天数
- **命令行 CLI**：`moon run cmd/main -- help`，子命令
  demo/stats/health/retention/leech/grades/tags/search/export/version
- **Web 演示**（`docs/`）：静态交互页，翻卡自评、评分间隔预览、
  FSRS/SM-2 切换、遗忘曲线、错题重练、粘贴导入自己的卡组

## 功能矩阵

| 能力 | MoonMemo |
|---|---|
| SM-2 + FSRS-4.5 双调度 | ✅ |
| txt/Markdown 问答、填空卡生成 | ✅ |
| CSV / JSON / Anki TSV 导入导出、格式自动识别 | ✅ |
| 标签、搜索、多牌组、去重 | ✅ |
| 抽卡、错题本、模拟考场、冲刺计划 | ✅ |
| 遗忘曲线、Leech、健康度、streak、评分分布 | ✅ |
| 知识点图谱、卡片质量体检 | ✅ |
| CLI 子命令、Web 演示、136 个测试四目标 | ✅ |

## 导入格式

```text
Q: 什么是数据库？
A: 数据库是长期存储在计算机内、有组织、可共享的大量数据的集合。
---
问：事务的四个特性（ACID）是什么？
答：原子性、一致性、隔离性、持久性。
```

规则：

- 问题行以 `Q:` / `Q：` / `问：` / `问:` 开头，答案行以 `A:` / `A：` / `答：` / `答:` 开头
- 问题或答案可以多行，后续普通行会追加到当前部分
- `---` 分隔行和空行会被忽略
- 只有问题没有答案的卡片会被丢弃

示例数据见 [`examples/`](examples/)（7 个数据文件：问答 txt、英语词汇、填空笔记、Anki TSV、CSV、JSON、Web 演示卡组）。

## 安装

需要 MoonBit 工具链（moonc 不低于 1.0.0-rc3），安装见
[MoonBit 官网](https://www.moonbitlang.cn/download/)。

作为库加入你的 MoonBit 项目：

```bash
moon add linai1118/moonmemo
```

或克隆仓库直接运行演示与测试：

```bash
git clone https://github.com/linai1118/moonmemo
cd moonmemo
moon run cmd/main
moon test
```

## 运行演示

```bash
moon run cmd/main
```

演示会导入 5 道数据库简答题，模拟抽卡、自评、SM-2/FSRS 排期、统计、错题导出、
学习分析、冲刺计划、填空卡生成、知识点图谱、模拟考场与卡片体检。

## 运行测试

```bash
moon test
```

测试覆盖导入解析器、SM-2 间隔计算（1 天 → 6 天 → 乘难度系数）、
遗忘重置、难度系数下限、抽卡可复现性、错题本进出与导出往返，
以及 FSRS 稳定性增长/遗忘收缩、可提取性曲线、复习量预测、
Anki TSV 往返、冲刺计划配额、填空卡生成，以及模拟考场组卷/限时/归因/补救、
知识点图谱推荐与热力图、卡片体检九项检查（共 136 个测试，全部通过，含复审驳回的回归测试）。

## 作为库使用

以下示例会被 `moon test` 编译并运行验证（`mbt check`）：

```mbt check
///|
test "import, draw, review and stats" {
  let deck = @moonmemo.Deck::from_text(
    "Q: 什么是主键？\nA: 能唯一标识一条记录的属性。\n---\nQ: 什么是外键？\nA: 引用另一个关系主键的属性。\n",
  )
  inspect(deck.size(), content="2")
  match deck.draw(0, 42) {
    Some(card) => card.review(4, 0) // 自评 4 分，今天是第 0 天
    None => fail("expected a due card")
  }
  let stats = deck.stats(0)
  inspect(stats.total, content="2")
  inspect(stats.reviewed, content="1")
  inspect(deck.export_wrong(), content="")
}
```

## 与同类项目的区别

MoonBit 生态已有间隔重复**调度引擎**（如 NekoYume517/recall：
SM-2/FSRS/Leitner 调度、复习日志重放、负载模拟）。MoonMemo 的定位不同：
它是面向期末复习的**内容层应用引擎**——处理卡片内容本身。

| 能力 | recall（调度引擎） | MoonMemo（复习应用引擎） |
|---|---|---|
| SM-2 / FSRS 调度 | 有 | 有（双算法可选） |
| 卡片内容模型（问答/标签） | 无（只有 card_id 与日志） | 有 |
| txt/Markdown 问答导入 | 无 | 有 |
| 笔记自动生成填空卡 | 无 | 有 |
| 抽卡 / 错题本 | 无 | 有 |
| Anki TSV 导入导出 | 无 | 有 |
| 考试日期冲刺计划 | 无（有通用负载模拟） | 有（按考试日算配额） |
| 复习量预测 / 掌握度报告 | 有负载模拟 | 有（基于真实卡组状态） |
| 模拟考场组卷 / 限时 / 错题归因 | 无 | 有 |
| 知识点掌握图谱 / 先补推荐 | 无 | 有 |
| 卡片质量体检（重复/泄漏/超长） | 无 | 有 |

即：recall 回答「调度算法如何计算」，MoonMemo 回答「学生如何把一门课
的简答题变成卡组、每天复习多少、考前能否掌握」。两者互补而非重复。

## 项目结构

| 文件 | 职责 |
|---|---|
| `card.mbt` / `deck.mbt` | 卡片与卡组模型、抽卡、错题本 |
| `parser.mbt` | txt / Markdown 问答导入解析 |
| `sm2.mbt` / `fsrs.mbt` | SM-2 与 FSRS-4.5 双调度算法 |
| `stats.mbt` / `analytics.mbt` | 卡组统计、复习量预测与掌握度报告 |
| `exam.mbt` / `exam_sim.mbt` | 考试冲刺计划、模拟考场组卷与补救计划 |
| `cloze.mbt` | Markdown 笔记自动生成填空卡 |
| `anki.mbt` | Anki TSV 导入导出 |
| `knowledge_map.mbt` / `card_quality.mbt` | 知识点掌握图谱、卡片质量体检 |
| `import_export.mbt` / `tags.mbt` / `deck_ops.mbt` | CSV/JSON 互通、标签搜索、多牌组管理 |
| `retention.mbt` / `leech.mbt` / `health.mbt` | 遗忘曲线、顽固卡、健康度与分布 |
| `grades.mbt` / `streak.mbt` | 评分分布、学习连续天数 |
| `docs/` | Web 演示静态页（GitHub Pages） |
| `cmd/main/` | CLI 与演示（`moon run cmd/main -- help`） |
| `examples/` | 示例数据（问答 txt、填空笔记） |
| `*_test.mbt` / `*_wbtest.mbt` | 黑盒与白盒测试（共 136 个） |

版本变更见 [CHANGELOG.md](CHANGELOG.md)。

## 算法出处

### SM-2

SM-2 由 Piotr Wozniak 于 1987 年为 SuperMemo 提出，
是 Anki 等间隔重复软件的理论基础。自评 0–5 分：
低于 3 分视为遗忘，间隔重置为 1 天；答对时间隔依次为
1 天、6 天，之后乘以难度系数（初始 2.5，下限 1.3）。

### FSRS

FSRS（Free Spaced Repetition Scheduler）由 Jarrett Ye 等人提出
（Ye et al., 2023），2023 年起为 Anki 内置调度器。本实现采用
FSRS-4.5 公开公式与默认权重：稳定性 S、难度 D、可提取性
R(t,S) = (1 + 19/81 · t/S)^(-1/2)，按目标保持率换算间隔。
初始难度 D0(G) = w4 - (G - 3) · w5（默认权重下 Good 为 5.1618），
难度更新 D' = w7·D0(3) + (1-w7)·(D - w6·(G-3))，向 D0(Good) 均值回归
（4.5 无 FSRS-5 的 (10-D)/9 阻尼）；冲刺/补救计划模拟调用同一
`review_fsrs`，与真实复习同源。

## 数据语义约定

- 时间以整数「天」计（第 0 天为起始日），不涉及时区与日界换算；
  导出文件中的 due_day / last_review_day 均为天序号。
- 自评 0–5 分映射 FSRS 四档，与 SM-2「低于 3 分为遗忘」同一口径：
  0–2 分 -> Again(1)（算答错，计 lapse 并进错题本），3 分 -> Hard(2)，
  4 分 -> Good(3)，5 分 -> Easy(4)（见 `fsrs.mbt` 的 `fsrs_rating`）。
  与 Anki 的 1–4 档不同，跨工具迁移时注意。
- CLI 子命令作用于内置示例卡组，暂不支持从文件/stdin 读取卡组；
  未知子命令、非法导出格式、search 缺参以退出码 2 结束，
  search 支持未加引号的多词关键词（逐词命中去重）。
- CSV/Anki TSV 只保存内容与标签；JSON 无损保存全部复习状态。
- 健康度评分为启发式指数（公式公开于 `health.mbt`），非 FSRS 量。

## 许可证

Apache-2.0
