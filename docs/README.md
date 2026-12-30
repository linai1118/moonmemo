# MoonMemo Web 演示页

`docs/` 是可直接用 GitHub Pages 发布的静态演示页：翻卡、自评 0–5 分、
FSRS-4.5 / SM-2 双算法间隔预览、遗忘曲线、错题重练、模拟天数推进，
以及粘贴问答文本导入自己的卡组。

## 重要说明：静态演示复刻，不是 MoonBit 编译产物

本页的调度计算由 `fsrs.js` 用 JavaScript 按仓库根目录 `fsrs.mbt` /
`sm2.mbt` 的公式与权重逐行复刻（FSRS-4.5 默认权重、grade→rating 映射、
初始难度 D0、向 D0(3) 均值回归、R(t,S)、间隔截断、SM-2 间隔与 ease 更新），
**没有使用 `moon build --target js` 的编译产物**。页面上也已明确标注。
核心算法以 MoonBit 库为准；如演示与库出现差异，以 `.mbt` 源码为准。

后续升级路线（真·MoonBit 编译版）：新增一个 web 入口包导出抽卡演示函数，
用 `moon build --target js` 编译后替换 `fsrs.js` 的实现、保留现有页面结构，
并在 Node 里对编译产物跑同样的数值断言（见下方验证）后再上线。

## 文件

| 文件 | 职责 |
|---|---|
| `index.html` | 页面结构与文案（中文） |
| `style.css` | 深色月夜主题、卡片 3D 翻面、响应式布局，无外部资源 |
| `fsrs.js` | FSRS-4.5 / SM-2 / 问答导入解析的 JS 复刻（浏览器与 Node 通用） |
| `app.js` | 演示交互：卡组、队列、错题本、统计、遗忘曲线、键盘操作 |

示例卡组文本见 [`../examples/web-demo-cards.txt`](../examples/web-demo-cards.txt)，
可粘贴进演示页的导入框，也可被 MoonMemo 库的导入解析器直接读取。

## 发布到 GitHub Pages

1. 仓库 Settings → Pages → Build and deployment → Source 选
   “Deploy from a branch”。
2. Branch 选 `main`、目录选 `/docs`，保存。
3. 等待部署后访问 `https://linai1118.github.io/moonmemo/`。

页面无外部 CDN 依赖，离线打开 `index.html` 也能用（`fsrs.js` / `app.js`
为相对路径引用）。

## 本地验证

核心公式（Node 直接运行 `fsrs.js`，期望值由 `fsrs.mbt` 权重手算）：

```bash
node -e '
const m = require("./docs/fsrs.js");
const g4 = m.reviewFsrs(m.newCardState(), 4, 0, 0.9);
console.log(g4.stability, g4.difficulty, g4.interval); // 3.7145 5.1618 4
console.log(m.retrievability(3.7145, 3.7145));          // 0.9
'
```

关键期望值：

- 首次评 4 分（Good）：S = 3.7145，D = 5.1618，间隔 4 天
- 首次评 5 分（Easy）：S = 13.8206，D = 3.9320，间隔 14 天
- 首次评 0 分（Again）：S = 0.4872，D = 7.6214，间隔 1 天，lapses = 1
- R(S, S) = 0.9；目标保持率 95% 时 Easy 间隔由 14 天缩短为 6 天
- SM-2 连续评 4 分：间隔 1 → 6 → 15 天；评 1 分重置为 1 天
