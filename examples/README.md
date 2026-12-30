# 示例数据

- `database.txt`：问答格式示例（`Q:`/`A:` 与 `问：`/`答：` 混排，`---` 分隔），
  用 `Deck::from_text` 导入。
- `notes-cloze.md`：Markdown 笔记示例，`**加粗**` 重点会被挖空，
  用 `Deck::from_notes` 生成填空卡组，标题行成为卡片标签。

可运行演示见仓库根目录 `cmd/main`：

```bash
moon run cmd/main
```
