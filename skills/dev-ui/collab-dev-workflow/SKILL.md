---
name: collab-dev-workflow
description: >-
  Guides the multi-agent collaborative development workflow pairing the primary
  agent (orchestration, research synthesis, independent judgment, optional
  `generative_ui` interactive sketch before coding, optional `tdd` /
  `e2e-testing-patterns` test strategy submodules, host verification, optional QA/PM
  acceptance, Git/OA delivery) with Codex CLI (`codex exec`) for
  independent research, requirement/tech-design review, adversarial code review
  (`gpt-6.3-astra`), and coding (`gpt-6.1-sol` default or `gpt-6.3-astra`), plus
  optional coding executors (OpenCode CLI / Qoder CLI / CodeBuddy CLI / ZCode CLI) for
  code/test implementation and fix rounds. Use when the
  user asks to produce requirement and technical design documents, generate
  pre-execution requirement sketches, craft prompts or delegate plan reviews, PR
  merges, coding, code reviews, or acceptance testing to Codex / OpenCode /
  Qoder / CodeBuddy / ZCode CLI, or run the full "需求 -> 方案 -> Codex 审校 -> 可选草图 -> 编码(可选 TDD/Playwright E2E) -> CR -> 可选验收"
  workflow. Do not use for simple Q&A, direct read-only code lookups, or trivial
  edits when neither requirement docs nor CLI delegation is requested.
---

# 多模型协作研发工作流（Antigravity + Codex / OpenCode / Qoder / CodeBuddy / ZCode）

本技能固化「主控编排（Antigravity）+ 独立审校/对抗 CR（Codex CLI）+ 可选多 CLI 编码执行器（Codex / OpenCode / Qoder / CodeBuddy / ZCode）」的跨项目协作闭环，覆盖**需求与技术文档产出**、**提示词编写**和**Windows PowerShell / macOS & Linux Bash 下的 CLI 交互**（Windows 统一调 `scripts/invoke-*.ps1`，macOS / Linux 统一调 `scripts/invoke-*.sh`）。

## 一、核心原则与红线

1. **尊重执行归属，禁止悄悄越代**：用户要求或当前步骤约定由 Codex CLI（或所选编码执行器 OpenCode CLI / Qoder CLI / CodeBuddy CLI / ZCode CLI）执行的调研、审阅、编码或验收，**必须实际调用对应脚本**，禁止主控自行改完代码代替委派；宿主机负责环境准备、白名单核验、全量验证与 Git/OA 交付。**调研、方案审校与对抗 CR 始终由 Codex CLI（固定 `gpt-6.3-astra`）独立负责**；**编码与修复默认使用 `Codex CLI (gpt-6.1-sol)`**，并支持按阶段 1 选项切换至 `Codex CLI (gpt-6.3-astra)` 或本机可用的 `OpenCode CLI` / `Qoder CLI` / `CodeBuddy CLI` / `ZCode CLI`。
2. **独立判断，不盲从反馈**：Codex 返回审阅或 CR 报告后，主控必须对照一手源码、官方文档与最佳实践独立甄别「必须修（`P0/P1`）」与「非必须/过度防御（`P2/P3`）」，逐项说明采纳或拒绝依据，不得机械照单全收。
3. **官方文档优先，强制 `ego-browser` 实查，代码简洁务实**：
   - **触发即实查（禁凭记忆）**：凡涉及新增/升级依赖、框架迁移、仓库内无先例的第三方 API/配置、安全/权限/数据库迁移/并发/底层 API，或双方对库/平台行为有分歧及计划外报错修复，**必须先核对本地锁定版本源码/类型定义，并强制使用 `ego-browser` 获取一手官方文档与搜索最佳实践**（纯内部业务逻辑可显式标注 `不适用` 跳过）。
   - **工具边界与异常处理**：遵循全局 `use-ego-browser` 规则（操作前先跑 `ego-browser skill`，结束后释放任务空间；遇登录或验证码提示用户在窗口手动完成，严禁绕过）。若 `ego-browser` 未就绪或报错，先告知用户排查，**不得未经同意悄悄降级为其他浏览器或网页工具**；确实无法核实的细节必须显式标注 `待查证`。
   - **简洁务实**：不为假设的未来需求加抽象或防御性分支。
4. **审校收敛闸门（严防扣细节死循环）**：
   - **文档 / 方案终审**：默认最多 **2–3 轮**。`P0/P1` 清零即判 **`GO`**；`P2/P3`（含格式、措辞、非阻断边角）仅列清单记录，**不阻断开工**。
   - **Code Review 循环**：默认最多 **3–4 轮**。`VERDICT: P0=0, P1=0` 即判通过，停止继续打磨细节。
   - **非 `Codex gpt-6.3-astra` 编码执行器 5 轮 CR 自动升配切回高阶模型**：当本任务编码执行器不是 `Codex CLI (gpt-6.3-astra)`（包括默认 `Codex CLI (gpt-6.1-sol)` 以及 `OpenCode CLI` / `Qoder CLI` / `CodeBuddy CLI` / `ZCode CLI`）时，若 CR 循环已执行至 **第 5 轮仍未正式通过**（第 5 轮 CR 裁决仍有阻断项，未达成 `VERDICT: P0=0, P1=0`），**自第 5 轮修复起自动升配转为使用 `Codex CLI (gpt-6.3-astra)`**（显式传 `invoke-codex.ps1 -Sandbox workspace-write -Model gpt-6.3-astra` / `invoke-codex.sh --sandbox workspace-write --model gpt-6.3-astra`）接管后续编码与修复任务（先由宿主机核对 `git status --short` / `git diff --stat` 保留已有有效改动，简短告知用户已自动切换并无缝续完，不再继续用原执行器空转）。
   - **可选草图、双视角验收、可选编码执行器与可选测试策略（任务前同机确认）**：**需求交互草图（Sketch）**、**QA（测试工程师）整体测试**、**PM（产品经理）验收**以及**自动化测试策略（`常规测试（默认）` / 可选 `tdd` 先测后码 / 可选 `e2e-testing-patterns` 浏览器回归脚本）**均为独立可选项（默认不强制 `tdd` 或新增 `e2e-testing-patterns`）；此外，凡涉及代码改动且用户未在首轮显式指定编码执行器时，**一并在阶段 1 的 `ask_question` 中增加「编码执行器：`Codex CLI · gpt-6.1-sol（默认）` / `Codex CLI · gpt-6.3-astra` / 本机可用的 `OpenCode CLI` / `Qoder CLI` / `CodeBuddy CLI` / `ZCode CLI`（均仅负责写代码与修复，调研、方案审校与对抗 CR 始终固定走 `Codex gpt-6.3-astra`）」**（纯只读/仅文档/仅审校单步任务免问；用户首轮已点名某项开关或写码模型时直接锁定不重复问；其中 `opencode`、`qodercli`（或 `qoder`）、`codebuddy`、`zcode`（含桌面端内置 `resources\glm\zcode.cjs` 或 macOS `/Applications/ZCode.app/Contents/Resources/glm/zcode.cjs`）仅在本机检测到可用时动态列出）：
     - 若开启**需求交互草图**：在需求文档与技术文档定稿后、**正式开始编码执行前**，默认统一由宿主机主控（Antigravity）根据需求文档与技术方案（存量系统改造须先对照真实前端源码，复杂多页再用 `ego-browser` 实看）生成 **100% 离线自包含的可交互 HTML 草图**，内置「现网态 ↔ 目标态」切换与差异高亮标注，供用户一眼看清与当前系统的区别并确认；如有调整同步回写文档，确认通过后再启动编码（阶段 1–2 若用户提前要求画方向对齐草图，亦沿用同一套差异对比规范）。
     - 若开启 **QA / PM 验收**：遵循**「本地开发环境优先闭环，硬缺口经确认再升级测试服」**原则（不新增阶段 1 提问）。编码与门禁完成后，默认直接启动并使用**完整本地开发环境**（本地 Docker/后端服务 + 本地数据库/Redis + 前端 `development` 模式直连本地后端，或本地桌面端；**不要默认用 `--mode test` 连远程测试 API 或手写浏览器 XHR Mock 替代本地开发环境**，仅在本地后端确实无法启动或用户明确要求纯前端 Mock 时才降级并说明），按已开启项严格顺序迭代：**「先 QA（测试工程师）整体测试 → 原开发分支修复并刷新本地环境 → 再 PM（产品经理）验收 → 原开发分支修复并刷新本地环境」**；只要本轮任一已开启阶段做过修复，就自动再跑下一轮复验，直到连续一整轮所有已开启阶段均无待修问题。**本地闭环清零前严禁为验收提前合入 `test` 推测试服**；本地全部清零且无本地无法覆盖的硬缺口即判验收通过；仅存在硬缺口（或用户明确指定测试服）时，说明具体缺口并经用户确认后再提测补验对应子项。
   - 达轮次上限（非 `Codex gpt-6.3-astra` 编码执行器若执行至第 5 轮 CR 仍未正式通过，须先按上述规则自动升配切回 `Codex gpt-6.3-astra` 接管编码），或连续两轮仅剩非阻断项 / 因补丁引发的新边角矛盾、同一验收缺陷连续 2 轮反复未收敛，或命中 `Non-Goals`/需拍板取舍/外部环境与人工登录阻塞时，**立刻暂停循环**，汇总剩余项、影响与推荐取舍交用户拍板。
5. **提示词文件化与版本化**：所有长提示词写入会话 `<artifactDir>/scratch/`（如 `codex-<topic>-<role>-prompt[-vN].md`），结果经 `-o` 落盘到同目录，不把长文本硬塞命令行参数。
6. **分角色默认模型且不重复探 `--help`**：[invoke-codex.ps1](./scripts/invoke-codex.ps1) / [invoke-codex.sh](./scripts/invoke-codex.sh) 按沙盒角色自动设定默认模型（推理强度与 `service_tier` 直接继承本机 `~/.codex/config.toml`）：
   - **只读审校 / 调研 / 对抗 CR（`read-only`）**：默认固定 **`gpt-6.3-astra`**；
   - **编码与修复执行（`workspace-write`）**：默认使用 **`gpt-6.1-sol`**；当阶段 1 选择 **`Codex CLI (gpt-6.3-astra)`** 或触发 5 轮 CR 自动升配时，显式传 `-Model gpt-6.3-astra` / `--model gpt-6.3-astra` 覆写；其余轻量并发扫描或用户明确要求时亦可通过 `-Model` / `--model` 覆写。
   按当前系统直接调用对应脚本（Windows 用 `.ps1`，macOS / Linux 用 `.sh`）或按 [codex-cli-runbook.md](./references/codex-cli-runbook.md) 配方执行；仅在 CLI 报错提示参数不兼容或升级后才重新检查 `codex exec --help`。
7. **不复制单仓库与专用技能规则**（按需路由给唯一 owner）：
   - `crosstrade-v2` 任务流程、命名门禁与评审 → `mylevis-dev-workflow`、`mylevis-naming-standards`、`mylevis-code-review`
   - OA 面向测试的需求正文 → `twzg-oa-requirements`；创建普通 OA 任务 → `oa-task-create`
   - 官方文档查阅、最佳实践搜索、浏览器体验与验收 → `ego-browser`（遵循全局 `use-ego-browser` 规则，不调用内置 `browser` 子代理）
   - 对话内联紧凑微交互草图 → `generative_ui`；完整页面独立草图统一由宿主机主控输出 100% 离线自包含 HTML（零外部 CDN，详见阶段 4）
   - 需求驱动先测后码（仅阶段 1 选定开启时按子模块调用，非必选） → `tdd`（严格以需求/规格文档为独立真相源确认公共测试边界 `Seams`，按「先红（失败测试）→ 后绿（最小实现）」垂直切片推进，禁写照抄实现逻辑的同义反复断言 `Tautological`）
   - Web 端自动化 E2E 回归脚本（仅涉及 Web 页面且阶段 1 选定开启时按子模块调用，非必选） → `e2e-testing-patterns`（严格对照需求文档验收标准编写 Page Object Model + Fixtures + `getByRole`/`getByLabel` 语义化定位器脚本，禁硬编码 `waitForTimeout`，跑红优先排查业务代码偏差而非改松断言）
   - 本地开发服启停托管与前端 DOM/Console 临时侦察排障（阶段 5/6 按需辅助调用，非必选） → `webapp-testing`（通过内置 `scripts/with_server.py` 托管多服务启停，等待 `networkidle` 后先抓取真实渲染 DOM、截图与 Console 报错再写断言或排障，临时脚本测完即清不入库；需保留用户真实登录态或人工接管的页面操作仍走 `ego-browser`）
   - 前端页面布局几何与交互安全体检（阶段 6 开启 QA 且改动涉及前端页面时联动调用；纯 UI/UX 改版专项走孪生总控 `collab-ui-workflow`） → `ui-review`（结合 `ego-browser` 真机像素几何扫描核查桌面/移动视口无横向溢出、遮挡、裁切与对比度硬伤）
   - 完工汇报与提交前实证门禁（阶段 6 门禁与阶段 7 交付的默认底线铁律） → `verification-before-completion`（严禁凭“应该好了”或轻信子 Agent 口头回报宣称完成；宿主机必须独立核查 `git diff` 并当场完整运行最新验证命令、核实真实退出码与通过计数后，方可带新鲜证据汇报或提交）
8. **按条件并行，严控嵌套与资源冲突**（默认串行；满足解耦条件时主动并行提速，细则见 [codex-cli-runbook.md](./references/codex-cli-runbook.md)）：
   - **选型**：同仓只读多视角（调研 / 多角度 CR）优先单 `codex exec` 内启用 Subagents（设 `agents.max_concurrent_threads_per_session`）；跨仓 / 前后端独立写、多 PR 或异构沙盒才并行起多个 `codex exec`。
   - **上限与防嵌套**：默认 `workspace-write` ≤ 2–3 路、`read-only` ≤ 3–4 路（超出分波次）；多路 `codex exec` 默认传 `-c agents.enabled=false` 避免“外层 × 内层”乘法并发，并按任务复杂度按需降配模型 / 推理 / 速度档（`priority` / `ultrafast` 档位额度消耗更高）。
   - **隔离与收口**：写任务优先一任务一 worktree（或严格零重叠文件白名单），独立 `-PromptFile` / `-OutFile`；不并发争抢 Docker / DB / 端口 / `ego-browser`（重型门禁统一由宿主机执行）；多路写完先核验文件交集为空，再合跑一轮跨分片 CR。

## 二、切入模式路由

按用户当前诉求选择最小充分路径，不必每次从头跑满 7 步：

| 模式 | 典型场景 | 执行阶段 |
|---|---|---|
| **完整需求交付** | 新功能、模块重构、复杂工程治理 | 阶段 1 → 2 → 3 → 4（按草图开关）→ 5 → 6 → 7 |
| **PR 评审与融合** | 待合并 PR 审核、解冲突、补测试并合入 | 阶段 1（前置开关确认）→ 2（轻量合并计划）→ 3 → 4（按需）→ 5 → 6 → 7 |
| **单步委派** | 仅调研 / 仅审方案 / 仅画草图 / 仅编码 / 仅 CR / 仅验收 | 直跳对应阶段，套用对应模板（若携现成文档直接切入编码且未确认三项开关，动手前先补问） |

## 三、宿主机与 Codex CLI 职责分工

Windows 沙盒下 `.git` 通常只读，部分测试写临时目录会触发 `EPERM`。除用户另有指定外，统一按以下边界分工：

| 事项 | 负责方 | 说明 |
|---|---|---|
| 需求澄清、架构取舍、反馈甄别 | 宿主机（主控） | 结合官方文档与源码做最终判断，控制收敛 |
| 官方文档查阅与最佳实践搜索 | 宿主机（默认）或 Codex CLI | **强制使用 `ego-browser`**；日常由宿主机查完后将版本、URL 与关键结论内联进 `scratch/` 提示词，保持 Codex `read-only` / `workspace-write` 最小权限 |
| 外部/竞品调研、方案审阅、对抗 CR | Codex CLI（`read-only`，固定 `gpt-6.3-astra`） | 独立视角挑战假设，给出 `P0–P3` 与 `GO/NO-GO`（若需 Codex 直调 `ego-browser` 调研则见 runbook 沙盒说明） |
| 需求交互草图生成与对齐（可选，任务前确认） | 宿主机主控（纯离线 HTML / 内联 `generative_ui`） | 任务开始前与 QA / PM 同机确认开关；阶段 4 编码前正式把关（阶段 1–2 亦可按需提前画方向对齐草图）；存量改造须还原真实上下游入口并内置「现网态 ↔ 目标态」切换与差异高亮标注，确认变更回写文档后再开工 |
| worktree 创建、`git merge --no-commit`、装依赖 | 宿主机 | 避免沙盒 `.git` 只读和网络/权限阻塞；若开启 `Playwright E2E` 且目标 Web 仓库尚未初始化 `@playwright/test`，由宿主机在阶段 5 前完成依赖与浏览器二进制安装 |
| 生产代码与自动化测试编写（单测 / 可选 TDD / 可选 Playwright E2E） | Codex CLI（`workspace-write`，默认 `gpt-6.1-sol`；可选 `gpt-6.3-astra`）或 OpenCode CLI / Qoder CLI / CodeBuddy CLI / ZCode CLI（阶段 1 可选） | 严格限定文件白名单，禁跑 Git 写命令与包安装；按阶段 1 锁定的 `测试策略` 决定是否加载 `tdd` / `e2e-testing-patterns` 子模块规范（默认常规测试不强制）；若沙盒内起本地端口或启动 Playwright 浏览器触发 `EPERM`/权限限制，立即停止重试交由宿主机门禁实跑；默认走 `Codex (gpt-6.1-sol)` 时直接调 [invoke-codex.ps1](./scripts/invoke-codex.ps1) / [invoke-codex.sh](./scripts/invoke-codex.sh)（`-Sandbox workspace-write` 默认即 `gpt-6.1-sol`，直接继承本机 `config.toml` 推理强度与 `service_tier`）；选 `Codex (gpt-6.3-astra)` 时显式传 `-Model gpt-6.3-astra` / `--model gpt-6.3-astra`；走 OpenCode 用 [invoke-opencode.ps1](./scripts/invoke-opencode.ps1) / [invoke-opencode.sh](./scripts/invoke-opencode.sh)（`--standalone` + `OPENCODE_CONFIG_CONTENT` 硬拦截 Git/装包，与 Codex 共享 `AGENTS.md` 和 `.agents/skills/`），走 Qoder 用 [invoke-qoder.ps1](./scripts/invoke-qoder.ps1) / [invoke-qoder.sh](./scripts/invoke-qoder.sh)（`--permission-mode dont_ask` + `--disallowed-tools` 硬拦截 Git/装包与内置 worktree，自动过滤 stdout 启动杂讯），走 CodeBuddy 用 [invoke-codebuddy.ps1](./scripts/invoke-codebuddy.ps1) / [invoke-codebuddy.sh](./scripts/invoke-codebuddy.sh)（含 `--disallowedTools` 硬护栏），走 ZCode 用 [invoke-zcode.ps1](./scripts/invoke-zcode.ps1) / [invoke-zcode.sh](./scripts/invoke-zcode.sh)（隔离 worktree + `--attach` 投递 + 可选 `-NoBash` / `--no-bash`）；结束后宿主机必查 `git status` 白名单 |
| 快速单测自检 | 所选编码执行器（Codex / OpenCode / Qoder / CodeBuddy / ZCode CLI） | 遇沙盒 `EPERM` 立刻停止重试，回报宿主机；非 `Codex gpt-6.3-astra` 编码执行器（默认 `Codex (gpt-6.1-sol)` / `OpenCode` / `Qoder` / `CodeBuddy` / `ZCode` 等）若中途额度耗尽、模型/鉴权/网关失败，或 **CR 已执行至第 5 轮仍未正式通过**，宿主机核对 `git status` 后自动无缝切换/升配接管后续编码与修复（5 轮 CR 未过或 `gpt-6.1-sol` 异常时显式升配 `-Model gpt-6.3-astra` / `--model gpt-6.3-astra`） |
| 完整测试矩阵、typecheck、命名/架构门禁 | 宿主机 | 补跑全量验证与沙盒 `EPERM` 用例 |
| QA → PM 双视角迭代验收（可选，任务前确认） | 宿主机主控（默认）或 Codex CLI | 任务开始前向用户分别确认是否开启 QA / PM 验收；开发与门禁完成后仅执行已开启项（两者都开时严格先 QA 整体测试、再 PM 产品验收，默认由主控亲自执行，用户指定时委派 Codex CLI）。**遵循本地优先**：由宿主机负责本地环境启停、反漂移核验与临时进程收尾；发现已核实问题回原开发分支修复并刷新本地环境直至清零，不为了多轮返工提前提测；仅命中硬缺口且经用户确认后再升级测试服补验；涉及页面统一使用 `ego-browser`，严禁直连正式服写库，仅操作指定隔离试点/测试数据并记录待清理单号 |
| `git commit` / `push` / 提 PR / 删 worktree / OA 流转 | 宿主机 | 严格在用户已授权范围内执行 |

## 四、七阶段协作流程

按阶段按需读取 `references/`，不一次性加载全部参考文件。

### 阶段 1：摸底与前置确认
- **前置确认可选开关**（凡涉及代码改动/交付的任务；纯只读调研、仅审方案、仅 CR 或仅写文档的单步任务免问）：若用户首轮未明确选择，**任务开始执行时必须用 `ask_question` 一次性分别询问以下五项**（用户首轮已显式指定的项直接锁定不重复问；第 4 项中的 `OpenCode` / `Qoder` / `CodeBuddy` / `ZCode` 仅在本机检测到可用时动态展示；第 5 项中的 `Playwright E2E` 选项仅在涉及 Web 页面任务时展示）：
  1. **需求交互草图**：写完需求与技术文档后、正式开始编码前，是否需要根据需求文档生成可交互 HTML 草图？
  2. **功能整体测试（QA）**：本次功能完成后，是否需要以**测试工程师（QA）**视角整体测试？
  3. **产品经理验收（PM）**：本次功能完成后，是否需要以**产品经理（PM）**视角验收？
  4. **编码执行器（未显式指定时提问）**：本次编码与修复阶段走 **`Codex CLI · gpt-6.1-sol（默认）`**、**`Codex CLI · gpt-6.3-astra`**，还是本机可用的 **OpenCode CLI** / **Qoder CLI** / **CodeBuddy CLI** / **ZCode CLI**（均仅负责写码/修复，方案审校与对抗 CR 始终固定走 `Codex gpt-6.3-astra`）？
  5. **自动化测试策略（可选，非必选）**：
     - **`常规测试（默认）`**：按仓库既有测试习惯补齐必要单测并跑通现有门禁，不强制 TDD 仪式或新增 E2E 脚本；
     - **`开启 TDD 先测后码（tdd 技能）`**：严格按需求规格确认公共边界（Seams）并先写失败测试（Red）再写最小实现（Green），防照抄实现自证；
     - **`开启 Playwright E2E 回归脚本（e2e-testing-patterns 技能，仅 Web 页面展示）`**：按需求验收标准沉淀可重复运行的浏览器 E2E 回归脚本（防迭代改崩，与阶段 6 `ego-browser` 人工式探索 QA 互补）；
     - **`同时开启 TDD + Playwright E2E`**（仅 Web 页面展示：核心逻辑走 `tdd` 先红后绿，页面主流程沉淀 `e2e-testing-patterns` 回归脚本）。
  - 将确认结果（`草图: 开启/跳过`，`测试策略: 常规(默认)/TDD/Playwright-E2E/TDD+Playwright-E2E`，`QA: 开启/跳过`，`PM: 开启/跳过`，`编码执行器: Codex(gpt-6.1-sol)/Codex(gpt-6.3-astra)/OpenCode/Qoder/CodeBuddy/ZCode`）显式记录并贯通后续阶段；若直接从已有文档切入编码或 PR 融合阶段且此前未确认，同样在正式开始执行前补问一次。
- 先拿一手证据：核查源码/锁定版本依赖与线上数据；涉及现有页面先用 `ego-browser` 从 QA + PM 视角体验；命中「官方文档实查」触发条件（含外部方案、竞品、无先例第三方 API/配置或依赖升级）时，**强制使用 `ego-browser` 查阅一手官方文档与搜索最佳实践**，记录版本号、URL 与关键结论（独立调研见 [prompt-templates.md](./references/prompt-templates.md) 模板 1）。
- 只对会实质改变方案的分歧用 `ask_question` 向用户澄清。

### 阶段 2：产出需求与技术文档
- 读取 [doc-templates.md](./references/doc-templates.md)，按任务体量选择「需求 + 技术双文档」或「轻量 PR 融合/修复计划」，并按唯一入口约定落盘（产品需求统一落 `D:\公司资料\06_项目资料\<项目名>\01_需求与规划\`，技术方案与任务包随代码仓维护）。
- 业务需求优先采用 4 段式（OA 研发需求遵循 `twzg-oa-requirements`）；纯工程治理采用 5 段式 PRD。
- 技术方案必须锁定源码路径、官方依据（版本号 + `ego-browser` 实查 URL 或本地类型路径 + 采纳结论）、逐文件改动清单、边界风险、验证矩阵（常规门禁，及按阶段 1 开关按需纳入的 `tdd` 边界切片 / `e2e-testing-patterns` 回归用例映射）与回滚方式。

### 阶段 3：双模型方案审校（上限 2–3 轮）
- 套用 [prompt-templates.md](./references/prompt-templates.md) 模板 2，将提示词写入 `scratch/`，通过 [invoke-codex.ps1](./scripts/invoke-codex.ps1)（Windows）或 [invoke-codex.sh](./scripts/invoke-codex.sh)（macOS/Linux）以 `read-only` 沙盒调用 Codex 审阅。
- 收到报告后，主控独立核对每条 Finding 并向用户呈现「必须修（`P0/P1`）vs 非必须（`P2/P3`）」与修订结论。
- 第 2 轮起使用**增量复审提示词**，只复核上一轮未闭环的 `P0/P1` 及本次修改直接引入的新回归，禁止重开已关闭项或把格式/措辞问题升格为 `NO-GO`。
- `P0/P1` 清零即 `GO`；达上限仍未收敛则暂停交用户拍板。

### 阶段 4：需求交互草图对齐（可选，正式编码前门禁）
- **开关与触发时机**：
  - 若任务前已确认 `草图: 跳过`，直接进入阶段 5 并显式标注「用户选择跳过草图」；若此前未询问过该开关（例如已有需求与技术文档、直接准备开始执行），**必须在进入阶段 5 编码前先补问是否需要根据需求文档画草图**。
  - 若确认 `草图: 开启`，在需求文档与技术文档均已就绪（完成阶段 3 审校定稿，或跳过审校直接成稿）后、**进入阶段 5 委派编码前**执行本环节。
  - **前期对齐衔接**：若用户在阶段 1–2 方案讨论或开会前主动要求提前画探索/对齐草图，允许提前套用本节同一套现网差异对比规范出图；进入阶段 4 时直接复用并补齐定稿后的真实字段、枚举状态与改动编号即可。
- **现网基线取证（禁画脱离系统的“孤岛新页”）**：
  - 凡涉及存量系统/既有页面改造，画草图前必须先读取真实前端源码锁定**完整上下游路径与关联入口**（如列表页 → 详情抽屉/弹窗 → 目标页面 → 相关开关/配置），避免只孤立画新组件、漏掉原有系统的触发点与联动处；遇多页联动或复杂既有页面，再用 `ego-browser` 实看现网/测试页确认排版与入口。
- **双模式差异可视化与范围红线**：
  - 严格依据需求文档与技术方案的真实字段、枚举状态及正常/空态/异常反馈绘制；**严守 `Non-Goals`**，需求明确本期不做的功能不得画成正式可点控件塞进草图。
  - 顶部须设置与正式产品控件明确区隔的**演示控制条**，默认标配以下差异对比能力，让评审者一眼看出「当前系统」与「本次要开发/改动功能」的区别：
    1. **「现网态（改前）↔ 目标态（改后）」一键切换**：支持原地对比当前系统与改造后的布局、控件增删及交互流转变化；
    2. **差异标注高亮开关（默认开启，可一键隐藏查看纯净效果图）**：用统一语义区分 `✅ 现网已有（不变）`、`✨ 本次新增/修改（①②③ 编号，直接对应需求改动点）`、`🗑 本次移除`、`🔜 后续预留（本期灰态/不做）`；
    3. **页内「改动对照摘要」**：按「不动 / 新增 / 修改 / 移除」汇总全量改动点，便于逐项核对不漏项。
- **离线自包含输出与落盘约定**：
  - 单屏紧凑微交互（高度 `<= 450px`、至多一行控制栏）可参考 `generative_ui` 技能通过 `<agent-embed>` 内联渲染；
  - 完整后台页面、多 Tab/筛选/宽表、弹窗/抽屉流转或多状态预览，统一输出为 **100% 离线自包含的独立 HTML Artifact（`UserFacing: true`）**——**严禁引用 `gstatic.com` 等任何外部 CDN 脚本或字体，全部使用内联纯 CSS + 原生 JS**，确保在侧栏预览或本地浏览器直接双击均可离线秒开、样式不丢；默认仅存会话 Artifact，用户需要开会演示或归档时再顺手落盘一份到对应需求/资料同级目录。
- **确认与回写闭环**：将草图交用户预览确认；若用户提出布局、交互、字段或文案调整，主控即时迭代草图并将定稿结论**同步回写需求文档与技术方案**（仅在改动触及核心数据契约/架构边界时补跑 1 轮增量方案复审），**待用户明确确认草图无误后，方可进入阶段 5 开始编码执行**。

### 阶段 5：环境准备与委派编码
- 如用户要求，先在 OA 创建或关联研发需求单。
- 宿主机完成隔离 worktree、`git merge --no-commit` 与依赖安装（若开启 `Playwright E2E` 且目标 Web 仓库尚未安装 `@playwright/test`，由宿主机同步完成 `@playwright/test` 与浏览器二进制安装）。
- 套用 [prompt-templates.md](./references/prompt-templates.md) 模板 3 编写执行提示词（若经过阶段 4 草图对齐，提示词须引用同步草图结论后的最新需求/技术规格），写明宿主机已完成项、文件白名单（含按需新增/修改的测试目录）、禁改项、项目硬约束（如命名门禁）、按阶段 1 锁定的 `测试策略` 注入对应规范（默认常规测试不强制先红后绿或新增 E2E；仅开启 `TDD` 时注入 `tdd` 边界与先红后绿要求，仅开启 `Playwright E2E` 时注入 `e2e-testing-patterns` POM/语义化定位器与“以需求为准禁改松断言”要求；若前端编码或编写 E2E 前需在未启动服务上探查动态渲染 DOM 选择器与 Console 报错，可按需调用 `webapp-testing` 的 `with_server.py` 先侦察后断言，临时探测脚本测完即清不入库）与 `EPERM` 止损规则。
- **按阶段 1 锁定的 `编码执行器` 启动编码**（Windows 用 `.ps1`，macOS / Linux 用 `.sh`）：
  - `Codex (gpt-6.1-sol)`（默认写码模型）：经 [invoke-codex.ps1](./scripts/invoke-codex.ps1) / [invoke-codex.sh](./scripts/invoke-codex.sh) 以 `workspace-write` 沙盒启动（不传 `-Model` 即默认走 `gpt-6.1-sol`，推理强度与 `service_tier` 直接继承本机 `~/.codex/config.toml`；提示词与报告沿用 `scratch/codex-<topic>-exec-prompt.md` / `codex-<topic>-exec-report.md`，核验脚本摘要输出的 `model=gpt-6.1-sol`；前后端解耦或多 PR 互不重叠时，按原则 8 并行启动多个 `codex exec`，文件集合严格零重叠、禁嵌套 Subagents）；若中途遇模型限流/异常，宿主机核对已有改动后显式加 `-Model gpt-6.3-astra` / `--model gpt-6.3-astra` 无缝升配续完剩余项。
  - `Codex (gpt-6.3-astra)`（可选高阶模型）：经 [invoke-codex.ps1](./scripts/invoke-codex.ps1)（`-Sandbox workspace-write -Model gpt-6.3-astra`）或 [invoke-codex.sh](./scripts/invoke-codex.sh)（`--sandbox workspace-write --model gpt-6.3-astra`）启动（核验脚本摘要输出的 `model=gpt-6.3-astra`）。
  - `OpenCode`（可选，与 Codex 共享 `AGENTS.md` 与 `.agents/skills/`）：按 [opencode-cli-runbook.md](./references/opencode-cli-runbook.md) 经 [invoke-opencode.ps1](./scripts/invoke-opencode.ps1) / [invoke-opencode.sh](./scripts/invoke-opencode.sh) 以 `workspace-write` 沙盒启动（提示词与报告命名为 `scratch/opencode-<topic>-exec-prompt.md` / `opencode-<topic>-exec-report.md`；走 `magpie/*` 模型前先核验 `magpie status` 正常监听，纯文件改动可加 `-NoBash` / `--no-bash`）；完成后宿主机立即核查 `git status --short` 与 `git diff --stat` 确认零越界文件；若中途额度耗尽、上游限流或网关异常，宿主机核对已有改动后无缝切回 `invoke-codex.ps1` / `invoke-codex.sh` 续完剩余项。
  - `Qoder`（可选）：按 [qoder-cli-runbook.md](./references/qoder-cli-runbook.md) 经 [invoke-qoder.ps1](./scripts/invoke-qoder.ps1) / [invoke-qoder.sh](./scripts/invoke-qoder.sh) 以 `workspace-write` 沙盒启动（提示词与报告命名为 `scratch/qoder-<topic>-exec-prompt.md` / `qoder-<topic>-exec-report.md`；默认使用 `Kimi-K3.2-Flash`，可按需传 `-Model Auto` / `Ultimate` / `Qwen4-Max` / `DeepSeek-V4-Pro` 等，纯文件改动可加 `-NoBash` / `--no-bash`）；完成后宿主机立即核查 `git status --short` 与 `git diff --stat` 确认零越界文件；若中途登录过期、额度耗尽或上游限流，宿主机核对已有改动后无缝切回 `invoke-codex.ps1` / `invoke-codex.sh` 续完剩余项。
  - `CodeBuddy`（短期可选）：按 [codebuddy-cli-runbook.md](./references/codebuddy-cli-runbook.md) 经 [invoke-codebuddy.ps1](./scripts/invoke-codebuddy.ps1) / [invoke-codebuddy.sh](./scripts/invoke-codebuddy.sh) 以 `workspace-write` 沙盒启动（提示词与报告命名为 `scratch/codebuddy-<topic>-exec-prompt.md` / `codebuddy-<topic>-exec-report.md`）；完成后宿主机立即核查 `git status --short` 确认零越界文件；若中途额度耗尽或鉴权失效，宿主机核对已有改动后无缝切回 `invoke-codex.ps1` / `invoke-codex.sh` 续完剩余项。
  - `ZCode`（可选）：按 [zcode-cli-runbook.md](./references/zcode-cli-runbook.md) 经 [invoke-zcode.ps1](./scripts/invoke-zcode.ps1) / [invoke-zcode.sh](./scripts/invoke-zcode.sh) 以 `workspace-write` 沙盒启动（自动注入 `ZCODE_BUILTIN_PROVIDER_CONFIG_FILE` 并通过 `--attach` 投递长提示词；提示词与报告命名为 `scratch/zcode-<topic>-exec-prompt.md` / `zcode-<topic>-exec-report.md`；纯文件改动可加 `-NoBash` / `--no-bash`）；完成后宿主机立即核查 `git status --short` 与 `git diff --stat` 确认零越界文件与无意外 Git 写操作；若中途额度耗尽或登录失效，宿主机核对已有改动后无缝切回 `invoke-codex.ps1` / `invoke-codex.sh` 续完剩余项。

### 阶段 6：对抗 CR、宿主机验证与双视角验收（CR 上限 3–4 轮）
- **Code Review**：套用模板 4 **始终使用 Codex CLI（固定 `gpt-6.3-astra`）**（`invoke-codex.ps1 -Sandbox read-only` 或 `invoke-codex.sh --sandbox read-only`）审阅 `git diff <base>` 与未跟踪源码（可与宿主机测试门禁并行；若开启 `TDD` 或 `Playwright E2E`，额外核查有无照抄实现代码的同义反复断言、脆弱 CSS/XPath 或 `waitForTimeout` 硬等待，以及有无为凑通过擅自放宽需求规格断言）；主控甄别并安排当前所选编码执行器（`Codex (gpt-6.1-sol)` / `Codex (gpt-6.3-astra)` / `OpenCode` / `Qoder` / `CodeBuddy` / `ZCode`）修复 `P0/P1`（每轮先明确最小修复方案，再委派修改），循环至 `VERDICT: P0=0, P1=0` 或达轮次上限交用户拍板。
  - **非 `Codex gpt-6.3-astra` 编码执行器自动升配切回高阶模型**：若当前编码执行器不是 `Codex CLI (gpt-6.3-astra)`（包括默认 `Codex (gpt-6.1-sol)` 以及 `OpenCode` / `Qoder` / `CodeBuddy` / `ZCode`），且 CR 已执行至 **第 5 轮仍未正式通过**（仍有 `P0/P1 > 0`），宿主机核对 `git status --short` 与 `git diff --stat` 后，**自第 5 轮修复起自动升配切换编码执行器为 `Codex CLI (gpt-6.3-astra)`**（显式传 `invoke-codex.ps1 -Sandbox workspace-write -Model gpt-6.3-astra` / `invoke-codex.sh --sandbox workspace-write --model gpt-6.3-astra`）接管后续全部编码/修复任务，并简短告知用户已完成自动切换。
- **宿主机门禁（严格执行 `verification-before-completion` 实证门禁）**：不轻信编码执行器口头“自检已过”，宿主机必须独立核查 `git status` / `git diff` 并当场完整运行受影响测试、类型检查、生产构建（Lint 通过 ≠ 构建通过）、架构/命名门禁与 `git diff --check`，核实最新 `exit 0` 与通过计数；补跑 Codex 沙盒内 `EPERM` 的用例；本地多服务联调排障或抓取 Console/DOM 诊断时可按需调用 `webapp-testing`（`with_server.py`）；若开启 `Playwright E2E`，由宿主机启动/连接本地服务实跑完整 `playwright test` 套件（规避 CLI 沙盒端口/浏览器限制）——需求驱动断言跑红时优先定位并修复业务实现偏差，严禁为凑绿灯削弱需求断言。
- **可选双视角迭代验收（按任务前确认的开关执行，本地优先、先 QA 后 PM）**：
  - 若用户确认**两项均跳过**，直接进入阶段 7 并显式标注「用户选择跳过」；若中途才补齐流程且此前未询问，进入本步前补问一次。
  - **验收环境路由（本地优先，不新增前置提问）**：
    - **默认直接启用本地开发环境**：本地测试与验收时，凡本机具备本地开发栈的场景，**明确优先直接启动本地完整开发环境**（如本地 Docker/后端服务 + 本地数据库/Redis + 前端 `development` 模式直连本地后端，或本地桌面端）跑真实前后端联调；**禁止未经说明就默认用 `--mode test` 连远程测试 API（易触发跨站登录态/OAuth 回调域名阻塞）或在浏览器里手写临时 XHR Mock 替代本地开发环境**（仅当本地后端确实无法启动且已告知用户时才降级）。**本地清零前严禁为了验收提前合入 `test` 分支、触发 CI 构建或推送测试服**。
    - **本地安全与反漂移护栏**：严禁本地验收直连正式服写库；开验前先核实访问入口运行的是当前工作区最新改动（排查旧进程、旧端口、未重编译产物与浏览器缓存），每轮修复后确认热更新/重构建/重启生效再复验。
    - **升级测试服硬门槛（须先经用户确认）**：先在本地清零全部可覆盖项；仅当剩余子项命中本地无法覆盖的硬缺口（公网回调/Webhook/OAuth、CI 构建或容器部署链路验证、本地缺失的测试服专有外部基础设施/密钥）或用户明确指定测试服时，向用户说明具体缺口并**经用户确认后**，再按仓库规范提测并补验对应子项（严禁在 `test` 直改、反向 cherry-pick 或绕过流水线手动覆盖测试服产物；进入测试服补验前须核对探针 SHA / 健康检查 / 迁移与配置已生效）。
  - **默认由宿主机主控（Antigravity）亲自执行**；若用户明确指定委派 Codex CLI，则套用 [prompt-templates.md](./references/prompt-templates.md) 模板 5（主控自验亦沿用模板 5 的核查维度与裁决格式）。按已开启项串行闭环：
    1. **阶段 A · 测试工程师（QA）视角整体测试**（仅 `QA: 开启` 时执行）：从测试工程师视角整体测试本次修改的功能，核验功能主链路、边界/异常、权限与跨场景隔离、幂等/并发、接口响应/日志/数据落库及关联回归；若本次改动涉及前端 Web 页面，在 `ego-browser` 真机功能测试的同时**联动 `ui-review` 像素几何检查**（核查桌面/移动视口无横向溢出、遮挡、裁切与无障碍硬伤；纯 UI/UX 改版专项则直接路由至 `collab-ui-workflow`）；输出分级问题清单与复现证据。若发现已核实的待修问题，**直接回到原开发分支修复** → 补测并跑宿主机受影响门禁 → 刷新当前验证环境并确认生效（默认本地重启/重构建/HMR 核验；仅当本轮已获用户确认走测试服补验时，才按仓库规范重提测试服并核探针 SHA）。
    2. **阶段 B · 产品经理（PM）视角验收**（仅 `PM: 开启` 时执行；若同时开启 QA，须在 QA 通过或本轮 QA 修复生效后执行）：从产品经理视角验收本次功能（涉及页面时统一使用本机 `ego-browser` 真实体验），核验需求目标是否闭环、操作流程、文案精简与业务语言、信息密度、空/错/加载态及项目时间/数值展示规范并截图留证。若发现已核实的体验或产品问题，**同样直接回到原开发分支修复 → 补测跑门禁 → 刷新当前验证环境并确认生效**。
    3. **跨轮复验、通过判据与收尾**：只要第 `R` 轮任一**已开启**阶段发生过代码修复并刷新了验证环境，就自动进入第 `R+1` 轮（复核本轮全部修复点 + 回归已开启阶段的受影响主链路），**直到连续一整轮所有已开启阶段均无待修问题**才判验收通过；本地全部清零且无待补验硬缺口即直接进入阶段 7（不默认追加测试服复核）。收尾时清理或列明产生的测试数据单号，**默认自动停止本次验收临时拉起的本地服务进程（严禁误杀用户原本已运行的服务）**并调用 `task.finish()`；仅当遇阻塞需用户接管或用户明确要求保留预览时，保持本地服务运行并在汇报中注明访问入口与 PID。
    4. **止损与边界**：严格在本地/已授权测试服/试点范围内操作；若发现项属于 `Non-Goals`、需要变更对外契约/产品取舍、属于纯外部阻塞（缺配置/权限/扫码或人工配合），或同一问题连续 2 轮修复仍未收敛（或出现主观样式反复摇摆），立即暂停并交用户拍板。

### 阶段 7：交付收尾
- **遵循 `verification-before-completion` 交卷铁律**：汇报任何“已完成 / 已修复 / 测试与构建通过”结论或执行 `git commit / push / PR` 前，必须持有本轮最新实跑命令的真实退出码与输出证据，并逐条核对需求 Checklist（测试全绿 ≠ 需求达成，Lint 通过 ≠ 构建通过），严禁使用“应该没问题了”等无实证措辞。
- 在用户授权范围内由宿主机完成 `git commit` / `push` / 创建或合并 PR、清理临时 worktree/分支、回填 OA 状态与验收摘要。
- 汇报时先给结论、改动与验证证据（区分已通过 / 未运行 / 不适用，并注明交互草图、测试策略（常规 / TDD / Playwright E2E）、QA 与 PM 验收各自为已确认或已通过 / 阻塞 / 用户选择跳过，以及实际验收环境为 `本地` / `已授权测试服` / `本地 + 测试服补验`；若存在待确认的测试服补验缺口或应要求保留预览的本地入口与 PID 一并列明），再列出留存的 `P2/P3` 建议与待授权动作。

## 五、参考文件与脚本索引

| 文件 | 用途 | 何时读取 |
|---|---|---|
| [references/doc-templates.md](./references/doc-templates.md) | 需求文档、PRD、技术方案、PR 融合计划模板与仓库落盘规则 | 阶段 2 写文档/计划前 |
| [references/prompt-templates.md](./references/prompt-templates.md) | 5 类 Codex 提示词模板 + 增量复审写法 + 命名约定 | 阶段 1/3/5/6 写提示词前 |
| [references/codex-cli-runbook.md](./references/codex-cli-runbook.md) | Codex CLI 本机配置基线、脚本用法、原始等价命令、沙盒/超时/并行与排障 | 首次调用或遇到参数/沙盒/编码问题时 |
| [scripts/invoke-codex.ps1](./scripts/invoke-codex.ps1) / [invoke-codex.sh](./scripts/invoke-codex.sh) | Codex CLI 跨平台统一启动器（Windows `.ps1` / macOS & Linux `.sh`；无 BOM UTF-8 stdin、自动落盘 `-o` 与日志） | 每次调用 `codex exec` 时直接执行 |
| [references/opencode-cli-runbook.md](./references/opencode-cli-runbook.md) | OpenCode CLI（可选编码执行器，与 Codex 共享 `AGENTS.md` / `.agents/skills/`）参数基线、Magpie 网关检查、权限护栏与回退 Codex 步骤 | 选择 `编码执行器: OpenCode` 时读取 |
| [scripts/invoke-opencode.ps1](./scripts/invoke-opencode.ps1) / [invoke-opencode.sh](./scripts/invoke-opencode.sh) | OpenCode CLI 跨平台统一启动器（Windows `.ps1` / macOS & Linux `.sh`；`--standalone` + `OPENCODE_CONFIG_CONTENT` 硬拦截 Git/装包、无 BOM UTF-8 stdin、NDJSON 提取） | 编码/修复阶段路由至 OpenCode 时调用 |
| [references/qoder-cli-runbook.md](./references/qoder-cli-runbook.md) | Qoder CLI（可选编码执行器）本机登录/模型核查基线、参数映射、权限护栏与回退 Codex 步骤 | 选择 `编码执行器: Qoder` 时读取 |
| [scripts/invoke-qoder.ps1](./scripts/invoke-qoder.ps1) / [invoke-qoder.sh](./scripts/invoke-qoder.sh) | Qoder CLI 跨平台统一启动器（Windows `.ps1` / macOS & Linux `.sh`；`dont_ask` + `--disallowed-tools` 硬拦截 Git/装包与内置 worktree、自动过滤 stdout 杂讯并提取 JSON 结果） | 编码/修复阶段路由至 Qoder 时调用 |
| [references/codebuddy-cli-runbook.md](./references/codebuddy-cli-runbook.md) | CodeBuddy CLI（短期可选编码执行器）参数基线、权限护栏、回退 Codex 与退场步骤 | 选择 `编码执行器: CodeBuddy` 时读取 |
| [scripts/invoke-codebuddy.ps1](./scripts/invoke-codebuddy.ps1) / [invoke-codebuddy.sh](./scripts/invoke-codebuddy.sh) | CodeBuddy CLI 跨平台统一启动器（Windows `.ps1` / macOS & Linux `.sh`；硬禁 Git 写命令、JSON 结果提取） | 编码/修复阶段路由至 CodeBuddy 时调用 |
| [references/zcode-cli-runbook.md](./references/zcode-cli-runbook.md) | ZCode CLI（可选编码执行器）本机内置入口基线、环境变量注入、安全护栏与回退 Codex 步骤 | 选择 `编码执行器: ZCode` 时读取 |
| [scripts/invoke-zcode.ps1](./scripts/invoke-zcode.ps1) / [invoke-zcode.sh](./scripts/invoke-zcode.sh) | ZCode CLI 跨平台统一启动器（Windows `.ps1` / macOS & Linux `.sh`；自动定位 `zcode.cjs` 与 `zcode-builtin.json`、`--attach` 投递长提示词、JSON 响应提取） | 编码/修复阶段路由至 ZCode 时调用 |
