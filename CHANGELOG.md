# Changelog

## 0.2.0 - 2026-12-31
- 导入导出：CSV（RFC 4180 状态机）、JSON（递归下降解析、无损保存
  SM-2/FSRS 状态、严格版区分损坏与空牌组）、格式自动识别
  `detect_import_format` / `Deck::from_any`（含 Anki TSV 与问答文本）。
- 标签与搜索：单卡标签增删、整副牌标签统计、按标签并集/交集过滤、
  关键词搜索（多词 AND）、批量改名与清除。
- 多牌组管理：`DeckCollection`、合并、按正面去重、子集/抽样/排序。
- 复习智能：遗忘曲线采样与反解、最佳复习时机、期望记住张数、
  Leech 顽固卡四级检测、牌组健康度评分与阶段分层、分布统计
  （四分位）、学习 streak、评分分布与通过率。
- 命令行：`cmd/main` 升级为子命令 CLI（demo/stats/health/retention/
  leech/grades/tags/search/export/version/help）。
- Web 演示：`docs/` 静态交互页（翻卡自评、FSRS/SM-2 间隔预览、
  遗忘曲线、错题重练、自定义导入；静态复刻，算法以 MoonBit 库为准）。
- 示例扩充至 7 个数据文件；README 功能矩阵与英文版 README.en.md。
- 测试 63 -> 134，四目标（wasm/wasm-gc/js/native）全过。

## 0.1.1 - 2026-12-31
- README 补安装说明、mooncakes.io 链接与项目结构表；「作为库使用」
  示例改为 `mbt check`，由 `moon test` 编译运行验证，不再是未校验片段。
- 新增填空笔记示例 `examples/notes-cloze.md` 与示例说明。
- 新增 `.moonignore`，发布包不再包含 Agent 说明与 git hooks。

## 0.1.0 - 2026-12-31
- 首次发布到 mooncakes.io（`linai1118/moonmemo@0.1.0`）。

## 2026-12-27
- 修复 FSRS 初始难度公式与 FSRS-4.5 不一致（评审驳回理由）：原实现误用
  FSRS-5 的 exp 形式配 4.5 权重，Good 首次复习初始难度被 clamp 为 1；
  改为 D0(G) = w4 - (G - 3) * w5，Good = 5.1618（Again/Hard/Easy 为
  7.6214 / 6.3916 / 3.9320）。难度均值回归目标、冲刺/补救计划模拟均
  走同一函数，同步修正；补救排期边界随之由第 137 天变为第 69 天，
  相关回归测试日期已更新。新增初始难度回归测试。
- 全面核查 FSRS-4.5 一致性：难度更新原混用 FSRS-5 的 (10-D)/9 阻尼，
  改为严格 4.5 的 D' = w7*D0(3)+(1-w7)*(D-w6*(G-3))，均值回归目标
  D0(3)；初始稳定性/难度、成功/遗忘稳定性、可提取性、间隔公式核查
  与 4.5 一致。新增难度更新回归测试（共 62 个测试）。

## 2026-12-25
- 同步 README.md 与 README.mbt.md（60 个测试、新版冲刺/补救计划与图谱收益口径），删除重复句。
- 补回 .github/workflows/stable_check.yml，CI 覆盖 moon check / fmt / test。
- moon.mod 补 keywords。

## 2026-12-23
- 补救计划逐卡逐日核对每一次复习到期日，全部失分卡考前排完到掌握标准才判来得及（60 个测试）。

## 2026-12-22
- 冲刺计划未达标时建议量必大于 0，不把未达标判为来得及。

## 2026-12-21
- 冲刺计划与 FSRS 排期同源模拟；图谱联动收益按共享卡传导对账。
