# Qoder CLI 编码执行手册（可选执行器 · Windows / macOS & Linux）

> 已核实基线（2026-12-23）：`qodercli 1.2.4`（npm 包 `@qoder-ai/qodercli`）· Windows 自动定位独立二进制 `qodercli.exe` 或解包 `%APPDATA%\npm\qodercli.cmd` 为 `node.exe` + `node_modules\@qoder-ai\qodercli\bundle\qodercli.js`；macOS / Linux 自动发现 `PATH` 中的 `qodercli` / `qoder` 或 `~/.qoder/bin/qodercli`、`/opt/homebrew/bin/qodercli`、`/usr/local/bin/qodercli`、`~/.npm-global/bin/qodercli`。
>
> **定位边界**：Qoder CLI 仅作为 `collab-dev-workflow` 中**阶段 5（生产代码与单测编写）**和**阶段 6（CR / QA 缺陷修复）**的可选编码执行器；调研、方案审校与对抗式 Code Review 始终由 Codex CLI（`invoke-codex.ps1 -Sandbox read-only` / `invoke-codex.sh --sandbox read-only`，固定 `gpt-6.3-astra`）独立负责，形成「Antigravity 编排 + Qoder 写码 + Codex 对抗 CR」的异构闭环。

## 一、首选调用方式：`scripts/invoke-qoder.ps1`（Windows） / `scripts/invoke-qoder.sh`（macOS & Linux）

脚本契约与 `invoke-codex.ps1` / `invoke-codebuddy.ps1` / `invoke-opencode.ps1` 对齐：将无 BOM UTF-8 提示词从 `stdin` 喂入 `qodercli -p --output-format json --no-session-persistence --strict-mcp-config`，原始 stdout 落盘 `.stdout.log`，自动过滤可能出现在 JSON 前的启动提示行（如 Skill 重名提示），提取 `type == "result"` 的 `result` 文本落盘输出文件。

脚本路径：
- Windows：`D:\Code\my-skills\skills\dev-ui\collab-dev-workflow\scripts\invoke-qoder.ps1`
- macOS / Linux：`~/.gemini/config/skills/collab-dev-workflow/scripts/invoke-qoder.sh`

### 编码与修复执行（默认 `workspace-write`）

Windows PowerShell：
```powershell
& 'D:\Code\my-skills\skills\dev-ui\collab-dev-workflow\scripts\invoke-qoder.ps1' `
  -PromptFile '<artifactDir>\scratch\qoder-<topic>-exec-prompt.md' `
  -OutFile '<artifactDir>\scratch\qoder-<topic>-exec-report.md' `
  -WorkDir 'D:\web\twzg-admin\.worktrees\<slug>'
```

macOS / Linux（Bash / Zsh）：
```bash
"$HOME/.gemini/config/skills/collab-dev-workflow/scripts/invoke-qoder.sh" \
  --prompt-file '<artifactDir>/scratch/qoder-<topic>-exec-prompt.md' \
  --out-file '<artifactDir>/scratch/qoder-<topic>-exec-report.md' \
  --work-dir '/path/to/repo/.worktrees/<slug>'
```

### 常用可选参数

| PowerShell (`.ps1`) | Bash / Zsh (`.sh`) | 说明 |
|---|---|---|
| `-Model <name>` | `--model <name>` | 覆写模型（默认 `Kimi-K3.2-Flash`；可通过 `qodercli --list-models` 查看当前账号可用模型，如 `Auto`、`Ultimate`、`Fast`、`Efficient`、`Qwen4-Max`、`DeepSeek-V4-Pro`、`GLM-5.4`、`Kimi-K3.1-Pro`、`MiniMax-M4` 等） |
| `-Effort <level>` | `--effort <level>` | 覆写推理强度（映射 `--reasoning-effort`，默认留空继承模型默认；支持 `high` 等） |
| `-Thinking <mode>` | `--thinking <mode>` | 显式控制思考模式（`auto` / `adaptive` / `enabled` / `disabled`） |
| `-NoBash` | `--no-bash` | 纯文件改动场景下完全禁用 `Bash` 工具（仅放行 `Read,Write,Edit,Glob,Grep`） |
| `-AddDir @('<dir>')` | `--add-dir <dir>`（可重复） | 授权额外只读/参考目录 |
| `-DisallowedTools @(...)` | `--disallowed-tool <rule>`（可重复） | 在默认护栏之上追加禁用工具或命令规则（如 `Bash(rm -rf:*)`） |
| `-KeepMcp` | `--keep-mcp` | 默认开启 `--strict-mcp-config` 跳过多余 MCP 加速冷启动；确需加载本地 MCP 时传此开关 |
| `-PersistSession` | `--persist-session` | 默认开启 `--no-session-persistence`；需要保留本地会话时传此开关 |
| `-Json` | `--json` | 将原始 stdout 原样写入输出文件 |
| `-DryRun` | `--dry-run` | 仅校验路径并打印最终启动器与参数，不实际调用 |

---

## 二、前置检查、核心差异与三层安全护栏

1. **登录态与版本核查**：
   - 运行 `qodercli status` 确认本机已登录且显示有效账号；运行 `qodercli --list-models` 核实凭据未过期；
   - 升级：`npm install -g @qoder-ai/qodercli@latest` 或 `qodercli update`；重新登录：`qodercli login`。
2. **三层硬护栏补偿（已于 `qodercli 1.2.4` 实测验证）**：
   - **CLI 级硬拦截**：`workspace-write` 模式下不使用 `--dangerously-skip-permissions`，而是采用 `--permission-mode dont_ask --allowed-tools Read,Write,Edit,Glob,Grep,Bash` 搭配重复 `--disallowed-tools` **真硬拦截** `git add/commit/push/merge/rebase/reset/checkout/switch/branch/worktree`、`npm/pnpm/composer install|update` 及内置 `EnterWorktree`/`ExitWorktree`（已实测拦截并返回 `Command denied by cliArg rule`，同时正常 Bash 命令可顺利放行）；
   - **隔离 worktree + 文件白名单**：宿主机预先创建隔离 worktree，并在提示词（复用模板 3）中写死文件白名单；
   - **宿主机必检产物**：Qoder 执行完毕后，**宿主机必须第一时间检查 `git status --short` 与 `git diff --stat`** 核验零越界改动，再交给 Codex CLI 做只读对抗 CR。
3. **产物解析与抗干扰**：
   - 实测 `qodercli -p -o json` 可能在 JSON 之前向 `stdout` 输出非 JSON 提示行（如 `Skill command '/memory' was renamed...`）；脚本已自动按行过滤并精准提取 `type == "result"` 对象中的 `result`、`is_error`、`permission_denials`、`modelUsage` 与 `total_credits`；遇到 `is_error=true` 时返回退出码 `1`，避免把鉴权/额度错误误判为成功。

---

## 三、中途故障与 5 轮 CR 自动切回 Codex

若 Qoder 编码途中报登录过期、额度用尽、上游限流或超时，或**在阶段 6 中 CR 已执行至第 5 轮仍未正式通过**（仍有 `P0/P1 > 0`）：
1. 宿主机在当前 worktree 运行 `git status --short` 与 `git diff --stat` 核实已完成部分；
2. 保留已有正确改动，基于同一份 `scratch/` 提示词（或本轮 CR 修复提示词）补一行「接续当前 worktree 已有改动完成剩余未完成项」，**自动改调 `invoke-codex.ps1 -Sandbox workspace-write` / `invoke-codex.sh --sandbox workspace-write`** 接管后续全部编码与修复任务（中途故障切回默认走 `gpt-6.1-sol`；若因 **第 5 轮 CR 未通过** 触发升配，则显式加 `-Model gpt-6.3-astra` / `--model gpt-6.3-astra`；简短告知用户已自动切换），**零返工**。
