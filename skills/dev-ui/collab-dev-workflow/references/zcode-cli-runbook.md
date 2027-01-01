# ZCode CLI 编码执行手册（可选执行器 · Windows / macOS & Linux）

> 已核实基线（2026-12-18）：`zcode 0.18.4` · Windows 桌面端内置 CLI `E:\zcode\resources\glm\zcode.cjs`（复用 `%USERPROFILE%\.zcode\cli\config.json`）；macOS / Linux 自动发现 `PATH` 中的 `zcode` 或 `/Applications/ZCode.app/Contents/Resources/glm/zcode.cjs`（复用 `~/.zcode/cli/config.json` 与已有 Z.AI / BigModel 登录态）。
>
> **定位边界**：ZCode CLI 作为 `collab-dev-workflow` 中**阶段 5（生产代码与单测编写）**和**阶段 6（CR / QA 缺陷修复）**的可选编码执行器；调研、方案审校与对抗式 Code Review 始终由 Codex CLI（`invoke-codex.ps1 -Sandbox read-only` / `invoke-codex.sh --sandbox read-only`）独立负责，形成「Antigravity 编排 + ZCode 写码 + Codex 对抗 CR」的异构闭环。

## 一、首选调用方式：`scripts/invoke-zcode.ps1`（Windows） / `scripts/invoke-zcode.sh`（macOS & Linux）

脚本契约与 `invoke-codex.*` / `invoke-codebuddy.*` 对齐：
1. 自动定位 `zcode`（优先显式参数 / `ZCODE_CLI_ENTRY` / `PATH` 中的 `zcode`，其次自动发现桌面端内置 `resources/glm/zcode.cjs` 或 macOS `/Applications/ZCode.app/Contents/Resources/glm/zcode.cjs`）；
2. **自动适配运行时与环境变量**：脱离 Electron 直接用系统 `node` 启动 macOS `ZCode.app` 内置 `zcode.cjs` 时，不仅缺少 `ZCODE_BUILTIN_PROVIDER_CONFIG_FILE`，还会因 ESM 无法从 `app.asar` 解析 `@napi-rs/keyring` 而报 `System credential storage is unavailable`。`invoke-zcode.sh` 检测到 macOS `ZCode.app` 时，会自动以 `ELECTRON_RUN_AS_NODE=1 /Applications/ZCode.app/Contents/MacOS/ZCode` 搭配同目录 [zcode-asar-hook.cjs](../scripts/zcode-asar-hook.cjs) 挂载 `app.asar/node_modules/@napi-rs/keyring`，并自动注入 `ZCODE_BUILTIN_PROVIDER_CONFIG_FILE`（仅在子进程运行期间生效）；
3. **无 BOM UTF-8 附件投递**：通过 `--attach <PromptFile>` 传递长提示词（彻底规避命令行长度与中文引号转义限制），配合 `--json --no-color` 将原始 JSON 落盘 `.stdout.log`，提取 `.response` 文本落盘输出文件。

脚本路径：
- Windows：`D:\Code\my-skills\skills\dev-ui\collab-dev-workflow\scripts\invoke-zcode.ps1`
- macOS / Linux：`~/.gemini/config/skills/collab-dev-workflow/scripts/invoke-zcode.sh`

### 编码与修复执行（默认 `workspace-write`，映射 `--mode yolo`）

Windows PowerShell：
```powershell
& 'D:\Code\my-skills\skills\dev-ui\collab-dev-workflow\scripts\invoke-zcode.ps1' `
  -PromptFile '<artifactDir>\scratch\zcode-<topic>-exec-prompt.md' `
  -OutFile '<artifactDir>\scratch\zcode-<topic>-exec-report.md' `
  -WorkDir 'D:\web\twzg-admin\.worktrees\<slug>'
```

macOS / Linux（Bash / Zsh）：
```bash
"$HOME/.gemini/config/skills/collab-dev-workflow/scripts/invoke-zcode.sh" \
  --prompt-file '<artifactDir>/scratch/zcode-<topic>-exec-prompt.md' \
  --out-file '<artifactDir>/scratch/zcode-<topic>-exec-report.md' \
  --work-dir '/path/to/repo/.worktrees/<slug>'
```

### 常用可选参数

| PowerShell (`.ps1`) | Bash / Zsh (`.sh`) | 说明 |
|---|---|---|
| `-Mode <mode>` | `--mode <mode>` | 显式覆写 ZCode 权限模式（`build` / `edit` / `plan` / `yolo` / `guarded`；默认 `workspace-write` 走 `yolo`，`read-only` 走 `plan`） |
| `-Attach @('<file>')` | `--attach <file>`（可重复） | 在提示词文件之外追加参考附件（如规范、截图、错误日志，可多个） |
| `-NoBash` | `--no-bash` | 禁用 `Bash` 工具（纯文件改写/文案修订场景实现零 Shell 执行） |
| `-DisallowedTools @(...)` | `--disallowed-tool <tool>`（可重复） | 禁用指定整类工具（如 `Bash`、`Edit`、`Write`；**注意**：ZCode 仅支持整类工具名，不支持 `Bash(git *)` 子命令模式，传 `Bash(git *)` 会把整个 `Bash` 禁用） |
| `-Resume <id>` / `-Continue` | `--resume <id>` / `--continue` | 续接指定会话或当前目录最近会话（`session_id` 在摘要输出中给出） |
| `-Target <text>` | `--target <text>` | 启用 ZCode 无头目标模式（`--target`） |
| `-ZCodeEntry <path>` | `--zcode-entry <path>` | 显式指定 `zcode.cjs` 或 `zcode` 路径（也支持环境变量 `ZCODE_CLI_ENTRY`） |
| `-BuiltinProviderConfig <path>` | `--builtin-provider-config <path>` | 显式指定 `zcode-builtin.json` 路径（默认自动按 `zcode.cjs` 位置推导） |
| `-Json` | `--json` | 将原始完整 JSON 直接写入输出文件（默认提取 `.response` 纯文本） |
| `-DryRun` | `--dry-run` | 仅校验路径、自动发现结果与启动参数，不实际调用模型 |

---

## 二、与 Codex CLI / CodeBuddy CLI 的核心差异与安全护栏

1. **无 OS 级沙盒且不支持细粒度命令拒绝规则**：
   - Codex CLI 有内核级 `--sandbox workspace-write` 目录与 `.git` 只读保护；
   - CodeBuddy CLI 支持 `--disallowedTools Bash(git commit:*)` 按子命令硬拦截；
   - **ZCode CLI `0.18.4` 的 `--disallowed-tools` 仅按整类工具名生效**（传 `Bash(git *)` 会直接移除整个 `Bash` 工具），因此默认编码模式下不可通过 `--disallowed-tools` 精细封禁单个 git 子命令。
2. **三层补偿护栏（必须遵守）**：
   - **隔离工作区**：宿主机必须预先创建隔离 worktree（`../.worktrees/<slug>`）并传 `-WorkDir`（脚本映射为 `--cwd`）；
   - **提示词硬约束 + 可选 `-NoBash`**：在 `scratch/` 提示词（复用模板 3）中写死文件白名单，明确禁止 `git add/commit/push/merge/rebase/reset/checkout/switch/branch/worktree` 与包安装；纯代码改写不需要跑测试时直接传 `-NoBash`；
   - **宿主机必检**：ZCode 执行结束后，**宿主机必须第一时间检查 `git status --short` 与 `git diff --stat`** 确认零越界文件、无意外 git 提交或分支变动，再交给 Codex CLI（`read-only`）做对抗 CR。
3. **产物与错误识别**：`zcode --json` 输出单个 JSON 对象，包含 `sessionId`、`traceId`、`response`、`usage.totalTokens`、`projection.status`。脚本在退出码非 0 或 `projection.status` 为 `error`/`failed` 时返回非 0，避免把异常误判为成功。

---

## 三、本机可用性探测与中途回退

### 1. 本机探测方式
以下任一成立即视为本机 `zcode` 可用：
- `PATH` 中存在 `zcode` / `zcode.exe` / `zcode.cmd`；
- 环境变量 `ZCODE_CLI_ENTRY` 指向有效文件；
- 桌面端内置入口存在（Windows：`E:\zcode\resources\glm\zcode.cjs` 或 `%LOCALAPPDATA%\Programs\ZCode\resources\glm\zcode.cjs`；macOS：`/Applications/ZCode.app/Contents/Resources/glm/zcode.cjs` 或 `~/Applications/ZCode.app/Contents/Resources/glm/zcode.cjs`）。

### 2. 中途额度耗尽 / 登录失效 / 5 轮 CR 未通过自动切回 Codex
若 ZCode 编码途中报登录过期、额度耗尽、超时，或**在阶段 6 中 CR 已执行至第 5 轮仍未正式通过**（仍有 `P0/P1 > 0`）：
1. 宿主机在当前 worktree 运行 `git status --short` 与 `git diff --stat` 核实已完成部分；
2. 保留已有正确改动，基于同一份 `scratch/` 提示词（或本轮 CR 修复提示词）补一行「接续当前 worktree 已有改动完成剩余未完成项」，**自动改调 `invoke-codex.ps1 -Sandbox workspace-write` / `invoke-codex.sh --sandbox workspace-write`** 接管后续全部编码与修复任务（中途故障切回默认走 `gpt-6.1-sol`；若因 **第 5 轮 CR 未通过** 触发升配，则显式加 `-Model gpt-6.3-astra` / `--model gpt-6.3-astra`；简短告知用户已自动切换），**零返工**；
3. 若需重新授权登录，用户可在终端执行：
   ```powershell
   # Windows PowerShell
   $env:ZCODE_BUILTIN_PROVIDER_CONFIG_FILE = 'E:\zcode\resources\config\provider\zcode-builtin.json'
   node 'E:\zcode\resources\glm\zcode.cjs' login bigmodel
   ```
   ```bash
   # macOS（需经 ZCode.app 的 ELECTRON_RUN_AS_NODE + zcode-asar-hook.cjs 加载 app.asar 内 @napi-rs/keyring）
   ELECTRON_RUN_AS_NODE=1 \
   ZCODE_ASAR_NODE_MODULES='/Applications/ZCode.app/Contents/Resources/app.asar/node_modules' \
   ZCODE_BUILTIN_PROVIDER_CONFIG_FILE='/Applications/ZCode.app/Contents/Resources/config/provider/zcode-builtin.json' \
     '/Applications/ZCode.app/Contents/MacOS/ZCode' \
     -r "$HOME/.gemini/config/skills/collab-dev-workflow/scripts/zcode-asar-hook.cjs" \
     '/Applications/ZCode.app/Contents/Resources/glm/zcode.cjs' login zai
   ```
