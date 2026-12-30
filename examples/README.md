# 示例数据

- `database.txt`：问答格式示例（`Q:`/`A:` 与 `问：`/`答：` 混排，`---` 分隔），用 `Deck::from_text` 导入。
- `english-vocab.txt`：英语单词问答示例。
- `web-demo-cards.txt`：Web 演示可导入卡组（6 张）。
- `notes-cloze.md`：Markdown 笔记示例，`**加粗**` 重点会被挖空，用 `Deck::from_notes` 生成填空卡组。
- `anki-sample.tsv`：Anki TSV 示例（正面/背面/标签），用 `Deck::from_anki_tsv` 导入。
- `cards-sample.csv`：CSV 示例（表头 question/answer/tags），用 `Deck::from_csv` 导入。
- `cards-sample.json`：JSON 示例，用 `Deck::from_json` 导入；JSON 是唯一无损保存复习状态的格式。
- 不确定格式时用 `Deck::from_any` 自动识别。

可运行演示见仓库根目录 `cmd/main`（`moon run cmd/main -- help` 看子命令），
Web 演示见 `docs/index.html`。
