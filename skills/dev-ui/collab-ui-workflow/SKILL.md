---
name: collab-ui-workflow
description: >-
  Multi-agent collaborative UI/UX optimization workflow (the UI/UX counterpart to
  `collab-dev-workflow`), pairing Antigravity (orchestration, visual/UX diagnosis,
  OpenPencil design & optional offline HTML before/after prototype, live `ego-browser`
  Design QA, optional QA/PM acceptance, Git delivery) with Codex CLI (`codex exec`)
  for independent UI/UX diagnosis, design-contract review, adversarial `ui-review`
  (`gpt-6.3-astra`), and UI coding (`gpt-6.1-sol` default or `gpt-6.3-astra`), plus
  optional coding executors (CodeBuddy CLI / ZCode CLI) with 5-round auto-fallback
  to `Codex gpt-6.3-astra`. Routes cleanly between two front-door tracks —
  OpenPencil visual redesign vs direct `ui-review` audit & polish — while invoking
  `ui-review`, `web-design-guidelines`, and optional `ui-design-system-sop` as
  submodules. Use whenever the user asks to optimize, polish, audit, or redesign
  page UI/UX with multi-agent collaboration. Do not use for backend-only feature
  work (use `collab-dev-workflow`); for a pure one-off read-only UI review without
  workflow orchestration or fixes, prefer invoking `ui-review` directly.
---

# 多模型协作 UI/UX 优化工作流（Antigravity + Codex / CodeBuddy / ZCode + OpenPencil + ego-browser）

本技能是 `collab-dev-workflow` 的 **页面 UI / UX 优化孪生工作流**，把真实产品研发团队的 **「现状取证 → 交互/视觉定稿与冻结 → 前端实现 → 对抗 UI Review → 真机 Design QA 走查 → 可选 QA/PM 终验 → Before/After 交付」** 固化为跨项目多 Agent 协作闭环。

> **核心分工一句话**：**用户掌握方向盘**（选 OpenPencil 还是直接 UI Review、视觉基准、验收深度、谁写代码与原型签字），**Antigravity** 掌握编排、设计产出、真机 Design QA 与最终裁决，**Codex CLI** 负责独立质疑与对抗静态 `ui-review`，**指定编码执行器**负责实现，**`ego-browser`** 负责提供真实渲染事实。

---

## 一、核心原则与红线

1. **单编排权（严防递归套娃）**：
   - `collab-ui-workflow` 是本次 UI 优化任务的唯一编排者。
   - **直接复用** `../collab-dev-workflow/scripts/invoke-{codex,codebuddy,zcode}.{sh,ps1}` 及其 runbook 启动多 CLI，不另起重复脚本。
   - **自动调用** `ui-review`（含其内置的 `web-design-guidelines/references/command.md` 交叉核对，合并为**一份去重后的审查报告**，不重复跑两遍）。
   - **条件子模块调用** `ui-design-system-sop`：仅当用户在路径 A 中选择「采用其推荐美学体系（Midday × Twenty × Geist）」或「全站设计系统 / OpenPencil 组件库建设」时，**以子模块模式按需提取其美学规则、W3C Tokens 与 OpenPencil 画图规范**，严禁递归触发该 SOP 内部的重复提问或重复审校循环。
2. **尊重执行归属与用户选择**：
   - 约定由 Codex CLI / CodeBuddy CLI / ZCode CLI 执行的诊断、审校、编码或修复，**必须实际调用对应脚本**，禁止主控暗中代写。
   - **调研、方案审校与对抗 `ui-review` 始终由 Codex CLI（`read-only`，固定 `gpt-6.3-astra`）独立负责**；**UI 编码与修复默认使用 `Codex CLI (gpt-6.1-sol)`**，并支持按阶段 1 开关切换至 `Codex CLI (gpt-6.3-astra)`、`CodeBuddy CLI` 或 `ZCode CLI`（即使编码也走 Codex，对抗复审也必须另开独立 `read-only` 会话以 `gpt-6.3-astra` 直接读真实 `git diff`）。
3. **冻结设计契约，根治多模型审美摇摆**：
   - 编码前必须形成并冻结 **设计契约**（视觉基准、改造项编号 `UI-01...`、Token/组件策略、关键交互与 `Non-Goals`）。
   - 所有审查与走查意见强制分为 4 类：**① 客观缺陷**（间距撞车/裁切/溢出/焦点丢失/对比度不足）、**② 设计契约偏差**（与已拍板设计稿或清单不符）、**③ 主观审美建议**（仅记录，**不自动阻断**）、**④ 新需求**（排除出本轮范围）。**任何模型无权以个人审美偏好推翻用户已拍板的设计方向。**
4. **三项独立裁决（静态 PASS ≠ UI 完成）**：
   - 每次完整 UI 交付必须分别给出三项裁决：**① 静态 UI Review（Codex + `ui-review`）**、**② 真实渲染 Design QA（Antigravity + `ego-browser` 像素扫描与截图肉眼核查）**、**③ 功能与体验回归（受影响主链路 / 可选深度 QA+PM）**。**完整交付须三项全部达成 `PASS`**；缺真实浏览器渲染证据时，门禁 ② 必须标为 `BLOCKED / 未验证`，严禁宣称“视觉完全正常”。
5. **严守业务不退化**：
   - 默认严禁为了追求视觉简洁而删改字段、破坏权限/校验、移除危险操作确认或擅自更改业务接口契约；涉及业务语义变动必须先交用户拍板。
6. **收敛闸门与 5 轮自动切回 Codex（与 `collab-dev-workflow` 保持一致）**：
   - **方案 / 契约审校**：默认最多 **2–3 轮**，`P0/P1` 清零即 `GO`。
   - **视觉方向探索**：OpenPencil 探索默认最多出 **2 个方向**；原型调整连续 2 轮方向反复时暂停交用户裁决。
   - **对抗 UI Review + Design QA 修复循环**：`Codex (gpt-6.3-astra)` 编码默认最多 **3–4 轮**；非 `gpt-6.3-astra` 编码执行器（默认 `Codex (gpt-6.1-sol)` / `CodeBuddy CLI` / `ZCode CLI`）允许推进至第 5 轮审查。三项门禁均达 `PASS` 即放行（标准闭环要求 `P0/P1` 清零；深度验收额外清零约定范围内 `P2`）。
   - **非 `Codex gpt-6.3-astra` 执行器第 5 轮自动升配切回高阶模型**：当编码执行器为 `Codex (gpt-6.1-sol)`、`CodeBuddy CLI` 或 `ZCode CLI` 时，若审查修复循环执行至 **第 5 轮仍未正式通过**（仍有阻断项），**自第 5 轮修复起自动升配转为 `Codex CLI (gpt-6.3-astra, workspace-write)`**（显式传 `-Model gpt-6.3-astra` / `--model gpt-6.3-astra`）接管后续全部编码与修复（先核对 `git status --short` / `git diff --stat` 保留已有有效改动，简短告知用户已切换并无缝续完；切回后最多再跑 **2 轮** Codex 收敛复验，仍未清零则暂停交用户拍板）。
   - **止损（最高优先级）**：无论当前使用何种执行器，只要同一缺陷连续 2 轮修复未收敛、出现主观样式来回摇摆、或命中 `Non-Goals` / 外部登录阻塞时，**优先立刻暂停**并汇总交用户拍板（不等满轮次）。
7. **提示词文件化 & 默认模型约定**：
   - 长提示词统一落盘 `<artifactDir>/scratch/codex-ui-<topic>-<role>-prompt[-vN].md`，结果经统一启动器的 `--out-file`（macOS/Linux `.sh`）或 `-OutFile`（Windows `.ps1`）落同目录；Codex 默认模型与 `collab-dev-workflow` 对齐（`read-only` 审校与对抗 `ui-review` 默认固定 `gpt-6.3-astra`；`workspace-write` 编码与修复默认 `gpt-6.1-sol` 并直接继承本机 `~/.codex/config.toml` 的推理强度与 `service_tier`，选用或升配 `gpt-6.3-astra` 编码时显式传 `-Model gpt-6.3-astra` / `--model gpt-6.3-astra`，不重复探 `--help`）。

---

## 二、主路径与单步路由

进入本工作流时，主控先做轻量只读摸底，然后围绕 **2 条核心主路径**（加 1 条单步直达）路由：

| 路径 | 适用场景 | 执行阶段 |
|---|---|---|
| **路径 A · OpenPencil 设计流程** | 视觉升级、页面布局重构、去 AI 味、建立/统一组件库与 Tokens | 阶段 1 → 2（现状取证）→ 3（OpenPencil 设计 + 可选 HTML 交互原型 → 冻结契约）→ 4（改造方案与 Codex 审校）→ 5（委派编码）→ 6（三重验收闭环）→ 7（交付） |
| **路径 B · 直接走 UI Review 体检优化** | 现有页面结构/风格基本保留，全面查修间距、对齐、响应式、对比度、无障碍与交互细节 | 阶段 1 → 2（基线全量 `ui-review`：Codex 静态 + `ego-browser` 真机扫描与 Before 截图 → 编号清单确认）→ 跳过阶段 3–4，直入阶段 5（委派编码）→ 6（增量复查 + 真机 Design QA 闭环）→ 7（交付） |
| **单步直达** | 显式在本协作流下执行单步（仅现状体检 / 仅画 OpenPencil / 仅画 HTML 交互原型 / 仅多端对抗 UI Review / 仅真机 Design QA） | 直跳对应阶段；纯只读单步任务免弹完整开关面板（若仅需普通一次性只读代码审查，直接调用 `ui-review` 即可） |

> **影响面升级提醒**：若本次改动涉及全局基础组件或全局样式（如 `tokens.css`、全局 `Button`、`Modal`、`AppShell`），即便只改 1–2 个文件，也必须在阶段 6 扩大跨页面真机回归范围，不得按单页小修草率放行。

---

## 三、七阶段协作流程

按阶段按需读取 `references/`，不一次性塞满上下文。

### 阶段 1：轻量摸底与用户方向盘确认
1. **轻量摸底（只读）**：快速识别目标页面/路由、现有 CSS/Token 架构、本机可用编码执行器（`codex` / `codebuddy` / `zcode`）以及是否已有现成设计稿。
2. **一次性确认用户方向盘（`ask_question`）**：主控先给出推荐配置，**仅询问尚未明确的项**（用户首轮已点名的项直接锁定不重复问；纯只读单步任务免问）：
   - **① 优化路径**：`走 OpenPencil 设计流程`（视觉/布局重构；复杂交互可按需附带离线 HTML 改前↔改后交互原型） vs `直接走 UI Review 体检优化`（跳过画稿，直接全量静态+真机抓问题并修到通过）
   - **② 视觉风格基准**（仅路径 A 展示；路径 B 默认静默延续现有设计体系）：`延续现有设计体系` / `采用推荐美学体系（如 ui-design-system-sop 的 Midday × Twenty × Geist）` / `用户指定参考`
   - **③ 验收深度**：`标准闭环（默认）`（必跑 Codex 静态 `ui-review` + 真机 Design QA 像素走查 + 受影响核心路径回归，`P0/P1` 清零） vs `深度验收`（额外追加完整 QA 功能回归 + PM 全链路体验终验 + 约定范围内 `P2` 清零）
   - **④ 编码执行器**（未显式指定时展示；`CodeBuddy` / `ZCode` 仅在本机可用时动态列出）：`Codex CLI · gpt-6.1-sol（默认）` / `Codex CLI · gpt-6.3-astra` / 本机可用的 `CodeBuddy CLI` / `ZCode CLI`（审校与对抗 `ui-review` 始终固定 `Codex gpt-6.3-astra`）
3. 显式记录锁定配置（如 `路径: B-直接UI Review | 视觉: 延续现有 | 验收: 标准 | 编码: Codex(gpt-6.1-sol)`）并贯通全程。

### 阶段 2：现状取证与 UI/UX 联合诊断（建立 Before 基线）
- 读取目标仓库的 Design Tokens、全局 CSS、组件源码与 CSP 配置（遵循 `ui-review` Step 1）。
- **双视角独立取证（共享事实、不先入为主）**：
  - **宿主机（Antigravity + `ego-browser`）**：启动或连接本地运行环境，在桌面（`1440×900`）与移动（`390×844`，如适用）抓取 **Before 截图**，跑 [ui-review/references/live-browser-audit.md](../ui-review/references/live-browser-audit.md) 几何扫描脚本，记录真实操作路径与视觉/UX 痛点。
  - **Codex CLI（`read-only`）**：套用 [references/prompt-templates.md](./references/prompt-templates.md) **模板 1**，按 `ui-review` Mode A + `web-design-guidelines` 对源码做独立静态诊断。
- **合并产出编号化问题清单**（`UI-01`, `UI-02`...，格式见 [references/design-contract-and-qa.md](./references/design-contract-and-qa.md)）：
  - **若为路径 B（直接 UI Review）**：将去重分级后的 `UI-01...` 改造清单与 Before 证据呈交用户确认范围与 `Non-Goals`，用户确认后即视为**冻结改造契约**，直接跳至 **阶段 5** 开工。
  - **若为路径 A（OpenPencil）**：将诊断结论作为设计输入，进入 **阶段 3**。

### 阶段 3：OpenPencil 视觉设计与契约冻结（路径 A）
- 若用户选用了推荐美学体系或组件库建设，按子模块模式加载 `ui-design-system-sop` 的美学/Token/OpenPencil 规范。
- **分层出图（先方向、后组件）**：
  1. 先画 **1–2 个旗舰 `1440px` 页面** 确认视觉语言与信息层级（探索最多 2 个方向，不盲目铺全套组件）。
  2. 方向确认后，按需同步 W3C Design Tokens 与核心 **Component Kit**（含 `Default / Hover / Focus / Disabled / Error / Empty` 状态矩阵）。
  3. **可选 HTML 交互原型增强**：若涉及复杂跨区联动、抽屉/弹窗流转或用户点名体验交互，补一份 **100% 离线自包含 HTML 原型**（内置「改前 ↔ 改后」切换、桌面/移动切换与空/错态切换，只覆盖关键决策路径，不写成假生产应用）。
- **强制导出自检**：OpenPencil 必须经 `openpencil__export_image` 导出 PNG 并用 `read_file` 逐张肉眼检查（无裁切、无错位、无缺字形）后才交付用户预览。
- **设计冻结**：用户明确确认后，按 [references/design-contract-and-qa.md](./references/design-contract-and-qa.md) 写入并**冻结设计契约**（锁定视觉基准、Token 策略、改动编号 `UI-01...`、关键交互与 `Non-Goals`）。

### 阶段 4：前端改造方案与 Codex 独立审校（路径 A；上限 2–3 轮）
- 输出聚焦前端落地的改造方案（逐文件清单、CSS 层叠隔离与断点策略、CSP/无障碍约束、组件迁移顺序；全站升级采用「Tokens/基础组件 → 旗舰页真机验货 → 分批全站迁移」分阶段策略）。
- 套用 [references/prompt-templates.md](./references/prompt-templates.md) **模板 2**，经 `../collab-dev-workflow/scripts/invoke-codex.{sh,ps1}`（`read-only`）由 Codex 审校交互竞态、CSS 覆盖风险、响应式与业务兼容风险。
- 第 2 轮起用增量复审；`P0/P1` 清零即 `GO`。

### 阶段 5：环境准备与委派编码
- 宿主机确认工作区状态（按需建隔离 worktree / 装依赖）。
- 套用 [references/prompt-templates.md](./references/prompt-templates.md) **模板 3** 编写执行提示词，写明冻结设计契约/编号清单、Token 约束、文件白名单、禁改业务逻辑红线与 `EPERM` 止损规则。
- **按阶段 1 锁定的编码执行器启动**（统一复用 `../collab-dev-workflow/scripts/` 跨平台启动器）：
  - `Codex (gpt-6.1-sol)`（默认写码模型）：`invoke-codex.{sh,ps1}`（`workspace-write` 默认即 `gpt-6.1-sol`，推理强度与 `service_tier` 直接继承本机 `~/.codex/config.toml`；若中途模型限流/异常则显式加 `-Model gpt-6.3-astra` / `--model gpt-6.3-astra` 无缝升配）
  - `Codex (gpt-6.3-astra)`（可选高阶模型）：`invoke-codex.ps1 -Sandbox workspace-write -Model gpt-6.3-astra` / `invoke-codex.sh --sandbox workspace-write --model gpt-6.3-astra`
  - `CodeBuddy`：`invoke-codebuddy.{sh,ps1}`（遵循 `../collab-dev-workflow/references/codebuddy-cli-runbook.md`）
  - `ZCode`：`invoke-zcode.{sh,ps1}`（遵循 `../collab-dev-workflow/references/zcode-cli-runbook.md`）
- 编码完成后，宿主机立即核查 `git status --short` 白名单，并运行构建/类型检查/受影响单测（UI 改动优先验证生产构建产物，避免 dev HMR 掩盖 CSS 打包或 CSP 问题）。

### 阶段 6：三重验收门禁与迭代闭环
遵循**「本地环境优先，严禁直连正式服写库」**原则，每次修复后必须确认构建/刷新生效再复验：

1. **门禁 1 · Codex 静态对抗 UI Review（独立 `read-only` 会话，固定 `gpt-6.3-astra`）**：
   - 套用 [references/prompt-templates.md](./references/prompt-templates.md) **模板 4**，执行 `ui-review` Mode A + `web-design-guidelines` 去重审查，每条发现强制归类（`客观缺陷` / `契约偏差` / `主观审美建议` / `新需求`）并输出 `Verdict: PASS | NEEDS_CHANGES | BLOCKED`（缺必要上下文或无法完成核验时返回 `BLOCKED`）。
2. **门禁 2 · 宿主机真机 Design QA 像素走查（`ego-browser` 必跑）**：
   - 在本地最新运行构建上，按与阶段 2 **完全一致的路由、账号角色、样本数据与适用视口（桌面 `1440×900`，及适用范围内的移动端 `390×844`）**重跑 `ui-review` Mode B 几何扫描脚本并抓取 **After 截图**（含打开的抽屉/弹窗/Tab 态）。
   - 用 `read_file` 亲自逐张肉眼审视 Before vs After 截图，按冻结设计契约与项目视觉基准核验间距、对齐、首屏主按钮可见性、无横向溢出、无约定外旧色/样式残留及 `0` CSP 报错（若路由启用严格 CSP）。
3. **门禁 3 · 功能回归与可选深度验收（必跑受影响核心路径）**：
   - **标准闭环（默认）**：验证所有受影响核心交互链路（点击、表单提交、键盘/Escape、空态/错态）无业务退化，输出 `PASS` / `NEEDS_CHANGES` / `BLOCKED`。
   - **深度验收（阶段 1 勾选时）**：严格按 **先 QA（测试工程师）全模块功能回归 → 修复并刷新本地环境 → 再 PM（产品经理）全链路体验终验** 串行闭环，同时清零契约中约定的 `P2` 打磨项。
4. **修复与切回循环**：
   - 任一门禁未达 `PASS` 时，主控独立甄别并列出最小修复方案，委派当前编码执行器修复 → 宿主机重建刷新 → 进入下一轮增量复验（仅复核未关闭项与本轮改动引入的回归）；**三项门禁全部达成 `PASS` 方可进入阶段 7**。
   - 非 `Codex gpt-6.3-astra` 执行器（默认 `Codex (gpt-6.1-sol)` / `CodeBuddy` / `ZCode`）若执行至 **第 5 轮仍未通过**（且未先触发连续 2 轮同缺陷止损），自第 5 轮修复起自动升配切回 **Codex CLI（`gpt-6.3-astra` / `workspace-write`，显式传 `-Model gpt-6.3-astra` / `--model gpt-6.3-astra`）** 接管后续修复（最多再跑 2 轮收敛复验）并告知用户。
   - 收尾时清理临时浏览器任务空间（`task.finish({ keep: [] })`）与本次临时拉起的本地服务进程（除非用户要求保留预览）。

### 阶段 7：Before / After 交付收尾
- **遵循 `verification-before-completion` 实证交卷铁律**：不轻信编码执行器口头回报；三项门禁 `PASS`、生产构建 `exit 0` 与 Before/After 结论均须基于宿主机本轮新鲜实跑输出与真实截图证据，严禁无实证宣称完成。
- 按 [references/design-contract-and-qa.md](./references/design-contract-and-qa.md) 输出交付报告：
  1. **三项独立裁决总表**（静态 UI Review / 真机 Design QA / 功能与体验回归，如实标明验证范围与视口）
  2. **`UI-01...` 逐项 Before / After 对照与截图证据**
  3. 留存的非阻断 `P2` / 主观审美建议（交由用户决定是否另开单处理）
- 在用户明确授权后，由宿主机执行 `git commit` / `push` / 提 PR 与临时分支清理。

---

## 四、参考文件索引

| 文件 | 用途 | 何时读取 |
|---|---|---|
| [references/prompt-templates.md](./references/prompt-templates.md) | 4 套 UI/UX 专属 Codex/编码执行器提示词模板（联合诊断、方案审校、UI 编码、对抗 UI Review） | 阶段 2 / 4 / 5 / 6 写提示词前 |
| [references/design-contract-and-qa.md](./references/design-contract-and-qa.md) | 编号化问题清单、冻结设计契约、原型自检清单与三门禁 Before/After 交付报告模板 | 阶段 2 / 3 / 6 / 7 产出与验收时 |
| [../ui-review/SKILL.md](../ui-review/SKILL.md) | 对抗式只读 UI Review 主协议（Mode A 7 维静态 + Mode B 真机几何扫描脚本） | 阶段 2 / 6 执行静态与真机审查时 |
| [../ui-design-system-sop/SKILL.md](../ui-design-system-sop/SKILL.md) | 可选美学与设计系统子模块（Midday × Twenty × Geist、W3C Tokens、OpenPencil 画图规范） | 路径 A 选用推荐美学体系或组件库时 |
| [../collab-dev-workflow/scripts/](../collab-dev-workflow/scripts/) | 跨平台 CLI 统一启动器（`invoke-codex` / `invoke-codebuddy` / `invoke-zcode`）与对应 runbook | 每次调用外部 CLI 时直接复用 |
