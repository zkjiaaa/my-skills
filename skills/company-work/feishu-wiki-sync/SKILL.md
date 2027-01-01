---
name: feishu-wiki-sync
description: >-
  Syncs local Markdown documentation bundles (with local images, Mermaid
  diagrams, internal cross-links, and HTML/file attachments) into Feishu Wiki
  via lark-cli using native Feishu XML formatting for executive-grade
  readability. Use when the user asks to publish, archive, or beautify local
  Markdown reports/docs into a Feishu Wiki space, or when Markdown-imported
  Feishu docs look cluttered (grey code boxes, squeezed tables, broken local
  links, or misordered images). Do not use for sending Feishu group messages
  (use feishu-milestone-sync) or simple read-only doc fetches.
---

# 本地 Markdown 知识包同步至飞书知识库规范（原生 XML 版）

用于将本地多篇 Markdown 文档、配套截图、Mermaid 图与附件一键同步到飞书知识库，输出**符合飞书原生阅读体验**的在线文档，而非粗糙的 Markdown 直贴。

> **前置必读**：执行任何 `lark-cli` 写操作前，须先通过 `lark-cli skills read lark-shared`、`lark-cli skills read lark-wiki`、`lark-cli skills read lark-doc` 确认当前 CLI 版本规则，且始终显式传入 `--as user`。

---

## 一、同步前安全确认（防建重、防放错空间）

1. **先查本地映射**：检查目标目录是否存在 `飞书同步映射.md`（或历史 `node_token` / `obj_token` 记录）。
   - 若已有绑定：复用已有 `obj_token` 与 `file_token` 原位更新，禁止新建同名重复节点。
   - 若无绑定：先用 `lark-cli wiki +space-list --as user` 与 `wiki +node-list` 核查候选空间，**必须先请用户明确确认目标知识空间、父节点与同步范围**，再执行创建。
2. **多文档专题归拢**：同步 ≥ 2 篇同主题文档时，在目标父节点下建 **1 个专题总览父页**（承载 `README`/总览正文），其余文档与附件作为其子页挂载，避免打散父目录。

---

## 二、两阶段同步流程（保证 0 死链、0 乱序）

### 阶段 1：先建树、再拿全量真链接
1. 按顺序创建专题父节点 + 全部子文档节点（`wiki +node-create --space-id <ID> --parent-node-token <PARENT> --title "<标题>" --as user`）。
2. 若包含离线原型 HTML / PDF 等独立附件，用 `drive +upload --file "<相对路径>" --wiki-token <专题父节点token> --as user` 上传为子文件节点。
3. 收集全部真实 `https://<tenant>.feishu.cn/wiki/<node_token>` 映射表（写入 `manifest.json` 供阶段 2 脚本读取）。

### 阶段 2：转飞书原生 XML 写入 + 精准插图
**严禁直接用 `--doc-format markdown` 裸导复杂调研/方案报告**，统一转为**飞书原生 XML（`--doc-format xml`）**写入，优先复用随附脚本 [scripts/sync_to_feishu_xml.mjs](./scripts/sync_to_feishu_xml.mjs)：

```powershell
# 预览转换与检查 0 残留本地链接（不写入飞书）
node D:/Code/my-skills/skills/company-work/feishu-wiki-sync/scripts/sync_to_feishu_xml.mjs --dir "<本地目录>" --manifest "<manifest.json>" --dry-run

# 仅先试点同步单篇文档
node D:/Code/my-skills/skills/company-work/feishu-wiki-sync/scripts/sync_to_feishu_xml.mjs --dir "<本地目录>" --manifest "<manifest.json>" --only "<文件名.md>"

# 批量全量同步
node D:/Code/my-skills/skills/company-work/feishu-wiki-sync/scripts/sync_to_feishu_xml.mjs --dir "<本地目录>" --manifest "<manifest.json>"
```

核心排版规则（脚本已内置）：
1. **去灰底代码框（最关键可读性优化）**：
   - 中文产品名、系统名、界面标签（如金蝶、合思、官方稳态包）一律剥离 `` ` ``，不用 `<code>`；
   - 仅真正的接口路径、域名、错误码、命令（如 `GET /orders`、`EC-EU-9904`）保留 `<code>`；
   - 状态词按语义着色：`Alpha` → 红色加粗、`Beta` → 橙色加粗、`正式版` → 绿色加粗。
2. **表格原生美化**：
   - 表头加 `background-color="light-gray"`；
   - 按各列实际字符宽度计算合理比例 `<colgroup><col width="..."/></colgroup>`（总宽约 820–900px），防止窄列均分挤压正文列；
   - 表头与正文单元格内 `<br>` 均拆分为真正的多个 `<p>` 段落，严禁转义为字面 `&lt;br&gt;` 或替换为分号导致粘连；两张表格之间必须保留过渡段落（`adjacentTables === 0`）。
3. **克制使用原生富组件**：
   - 顶部导读或核心结论转 `<callout>`（每篇最多 1–2 个），去掉多余 `---` 横线；
   - ` ```mermaid ` 转为 `<whiteboard type="mermaid">`（自动生成飞书原生画板）；
   - 专题总览父页插入 `<sub-page-list></sub-page-list>` 自动展示子页面卡片。
4. **链接净化**：
   - 所有 `file:///` 与相对路径互链全部替换为阶段 1 拿到的飞书 Wiki URL；
   - 链接显示文案剥离 `.md` / `.html` 后缀与本机盘符路径，展示干净中文标题。
5. **100% 顺序保真插图 + 去重图注**：
   - XML 正文中每张图先落位为独立占位段 `<p>FEISHU_IMG_SLOT_i</p>`（严禁相邻图片合并同段）；
   - 逐张调用 `docs +media-insert --doc <obj_token> --file "<相对路径>" --align center --caption "<图注>" --selection-with-ellipsis "FEISHU_IMG_SLOT_i" --as user`（遇到 `.webp` 等非 PNG/JPEG/GIF 格式时，自动解析图片头显式传入 `--width` 与 `--height`）；
   - 插完后调用 `docs +fetch --detail with-ids` 抓取全部 `FEISHU_IMG_SLOT_*` 块 ID，用一次 `docs +update --command block_delete` 批量清除，只留图片下方优雅的原生灰色图注。

---

## 三、Windows 运行环境避坑清单

- **Node 22+ 调 `lark-cli`**：不要 `spawnSync("lark-cli.cmd", ..., { shell: false })`（会报 `EINVAL`），也不要在 PowerShell 5.1 中裸传含双引号的 JSON `--params`；直接用 `process.execPath` 执行 `.../npm/node_modules/@larksuite/cli/scripts/run.js`（`shell: false`）。
- **大正文传参**：统一通过 `stdin`（`--content -`）传入，避免命令长度限制与转义损坏。
- **相对路径约束**：`lark-cli` 的 `--file` 拒绝绝对路径（`unsafe file path`），务必将子进程 `cwd` 设为本地文档目录后传相对路径（如 `images/xxx.png`）。
- **静默版本提示**：子进程环境变量注入 `LARKSUITE_CLI_NO_UPDATE_NOTIFIER=1` 与 `LARKSUITE_CLI_NO_SKILLS_NOTIFIER=1`，确保 stdout 可直接 `JSON.parse()`。

---

## 四、验收与本地映射留档

1. **先试点 1 篇再批量**：多篇同步时，先挑 1 篇含图+表+画板的文档试点并 `docs +fetch` 验收（`warnings === []`、图片顺序正确、0 占位残留），再批量同步其余文档。
2. **全量线上抽检**：验证所有已同步文档均满足 `fileLinks === 0`、`leftoverSlots === 0`、`escapedBrTags === 0`、`adjacentTables === 0`、`uglySemicolons === 0`、`mdLinkText === 0`。
3. **落盘映射文件**：在本地文档目录生成/更新 `飞书同步映射.md`，记录 `space_id`、`parent_node_token` 及每篇的 `node_token`、`obj_token`、`file_token` 与直达 URL，确保后续迭代原位更新不建重。
