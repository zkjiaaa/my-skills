# OpenCode CLI 编码执行手册（可选执行器 · Windows / macOS & Linux）

> 已核实基线（2026-12-22）：`opencode v2.6.6`（npm 包 `@opencode/cli`）· Windows 直接定位 `%APPDATA%\npm\node_modules\@opencode\cli\bin\opencode.exe`；macOS / Linux 自动发现 `PATH` 中的 `opencode` 或 `/opt/homebrew/bin/opencode`、`/usr/local/bin/opencode`、`~/.opencode/bin/opencode`。
>
> **规则兼容性**：OpenCode 原生读取仓库根目录与子目录的 **`AGENTS.md`** 及 **`.agents/skills/`（`SKILL.md`）**，与 Codex CLI 保持同一套项目规则与技能目录；并可通过本机 **Magpie 网关（`http://127.0.0.1:3425/v1`）** 统一路由至 WorkBuddy 企业账号或智谱 Coding Plan 等上游模型。
>
> **定位边界**：OpenCode CLI 仅作为 `collab-dev-workflow` 中**阶段 5（生产代码与单测编写）**和**阶段 6（CR / QA 缺陷修复）**的可选编码执行器；调研、方案审校与对抗式 Code Review 始终由 Codex CLI（`invoke-codex.ps1 -Sandbox read-only` / `invoke-codex.sh --sandbox read-only`）独立负责，形成「Antigravity 编排 + OpenCode 写码 + Codex 对抗 CR」的异构闭环。

## 一、首选调用方式：`scripts/invoke-opencode.ps1`（Windows） / `scripts/invoke-opencode.sh`（macOS & Linux）

脚本契约与 `invoke-codex.ps1` / `invoke-codex.sh` 对齐：将无 BOM UTF-8 提示词从 `stdin` 喂入 `opencode --standalone run --format json --auto --archived --agent build`（避免非 TTY 下阻塞读取 `stdin`，并防止污染用户日常会话列表），原始 NDJSON 流落盘 `.stdout.log`，提取最终 assistant 回复文本落盘输出文件。

脚本路径：
- Windows：`D:\Code\my-skills\skills\dev-ui\collab-dev-workflow\scripts\invoke-opencode.ps1`
- macOS / Linux：`~/.gemini/config/skills/collab-dev-workflow/scripts/invoke-opencode.sh`

### 编码与修复执行（默认 `workspace-write`）

Windows PowerShell：
```powershell
& 'D:\Code\my-skills\skills\dev-ui\collab-dev-workflow\scripts\invoke-opencode.ps1' `
  -PromptFile '<artifactDir>\scratch\opencode-<topic>-exec-prompt.md' `
  -OutFile '<artifactDir>\scratch\opencode-<topic>-exec-report.md' `
  -WorkDir 'D:\web\twzg-admin\.worktrees\<slug>'
```

macOS / Linux（Bash / Zsh）：
```bash
"$HOME/.gemini/config/skills/collab-dev-workflow/scripts/invoke-opencode.sh" \
  --prompt-file '<artifactDir>/scratch/opencode-<topic>-exec-prompt.md' \
  --out-file '<artifactDir>/scratch/opencode-<topic>-exec-report.md' \
  --work-dir '/path/to/repo/.worktrees/<slug>'
```

### 常用可选参数

| PowerShell (`.ps1`) | Bash / Zsh (`.sh`) | 说明 |
|---|---|---|
| `-Model <provider/model>` | `--model <provider/model>` | 覆写模型（默认留空，继承 `~/.config/opencode/opencode.json` 默认模型，如 `magpie/workbuddy/minimax-m4-highspeed`、`magpie/workbuddy/glm-5.4`、`magpie/zhipu/glm-5.4`） |
| `-Agent <name>` | `--agent <name>` | 覆写内置 Agent（默认 `workspace-write` 走 `build`，`read-only` 走 `plan`） |
| `-Attach @('<file>')` | `--attach <file>`（可重复） | 经 `--file` 附加额外参考文件 |
| `-NoBash` | `--no-bash` | 纯文件改动场景下完全禁用 `bash` / shell 工具 |
| `-DeniedBash @('<pat>')` | `--denied-bash <pat>`（可重复） | 在默认 Git / 包安装护栏之上追加禁用命令模式 |
| `-Session <id>` / `-Continue` | `--session <id>` / `--continue` | 续跑指定或上一次会话 |
| `-PersistSession` | `--persist-session` | 去掉默认 `--archived`，在交互会话列表中保留记录 |
| `-Json` | `--json` | 将原始 NDJSON 原样写入输出文件 |
| `-DryRun` | `--dry-run` | 仅校验路径并打印最终启动器、注入权限 JSON 与参数，不实际调用 |

---

## 二、前置条件与安全护栏

1. **Magpie 网关前置检查（当模型走 `magpie/*` 时）**：
   - 若 `~/.config/opencode/opencode.json` 默认模型或 `-Model` 以 `magpie/` 开头，宿主机启动前可确认 `magpie status` 正在 `127.0.0.1:3425` 监听（桌面托盘模式默认常驻）。
2. **三层硬护栏补偿（对齐 CodeBuddy / ZCode 规范）**：
   - **进程内联权限硬拦截**：默认启用 `--standalone` 独立会话服务并通过环境变量 `OPENCODE_CONFIG_CONTENT` 注入 `permission.bash` 拒绝规则，搭配 `--auto`（仅自动放行未被显式 `deny` 的权限），**真硬拦截** `git add/commit/push/merge/rebase/reset/checkout/switch/branch/worktree` 与 `npm/pnpm/composer install|update`；调用结束后自动恢复原环境变量，不污染全局 `opencode.json`；
   - **隔离 worktree + 文件白名单**：宿主机预先创建隔离 worktree，并在提示词（复用模板 3）中写死文件白名单；
   - **宿主机必验产物**：OpenCode 执行完毕后，**宿主机必须第一时间检查 `git status --short` 与 `git diff --stat`** 核验零越界改动，再交给 Codex CLI 做只读对抗 CR。
3. **非 TTY 防挂起**：
   - 实测 `opencode run` 在 Windows 非 TTY 终端下若不关闭/重定向 `stdin` 会一直阻塞等待输入；`invoke-opencode.ps1` / `.sh` 统一将无 BOM UTF-8 提示词文件重定向至 `stdin`，并直接调用 `opencode.exe` 规避 `cmd.exe` 引号转义问题。
4. **产物与错误识别**：
   - `opencode run --format json` 输出按行分隔的 NDJSON 事件（`step_start`、`text`、`step_finish`、`error`）。脚本提取最后一个非空 assistant `messageID` 的文本写入输出文件，累计 `in_tokens` / `out_tokens`，遇到 `type == "error"` 时将退出码置为 `1`。

---

## 三、中途故障与 5 轮 CR 自动切回 Codex

若 OpenCode 编码途中遇上游限流/额度耗尽、Magpie 网关异常、频繁超时，或**在阶段 6 中 CR 已执行至第 5 轮仍未正式通过**（仍有 `P0/P1 > 0`）：
1. 宿主机在当前 worktree 运行 `git status --short` 与 `git diff --stat` 核实已完成部分；
2. 保留已有正确改动，基于同一份 `scratch/` 提示词（或本轮 CR 修复提示词）补一行「接续当前 worktree 已有改动完成剩余未完成项」，**自动改调 `invoke-codex.ps1 -Sandbox workspace-write` / `invoke-codex.sh --sandbox workspace-write`** 接管后续全部编码与修复任务（中途故障切回默认走 `gpt-6.1-sol`；若因 **第 5 轮 CR 未通过** 触发升配，则显式加 `-Model gpt-6.3-astra` / `--model gpt-6.3-astra`；简短告知用户已自动切换），**零返工**。
