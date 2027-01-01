# Codex CLI 交互手册（Windows PowerShell / macOS & Linux Bash）

> 已核实基线：
> - **Windows**（2026-12-14）：`codex-cli 0.177.4` · Windows PowerShell 5.1 · `C:\Users\Administrator\AppData\Local\Programs\OpenAI\Codex\bin\codex.exe`。
> - **macOS**（2026-12-18）：`codex-cli 0.179.0` · Zsh / Bash 3.2+ · `/opt/homebrew/bin/codex`（亦兼容 `/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex`）。
>
> `~/.codex/config.toml` 当前默认配置：`model = "gpt-6.3-astra"`、`service_tier = "priority"`、`plan_mode_reasoning_effort = "xhigh"`（`model_reasoning_effort` 继承本机配置）。`invoke-codex.ps1` / `invoke-codex.sh` 按沙盒角色自动选择默认模型（其余项直接继承 `config.toml`）：
> - `read-only`（调研、方案审校、对抗 CR）：默认 **`gpt-6.3-astra`**；
> - `workspace-write` / `danger-full-access`（编码与修复）：默认 **`gpt-6.1-sol`**（`500k` 上下文，推理强度与 `service_tier` 直接继承本机 `config.toml`）；当阶段 1 选用 `Codex (gpt-6.3-astra)` 或第 5 轮 CR 自动升配时，显式传 `-Model gpt-6.3-astra` / `--model gpt-6.3-astra` 覆写。其他特定场景按需用 `-Model` / `--model`、`-Effort` / `--effort`、`-Config` / `--config` 覆写。

## 一、首选调用方式：`scripts/invoke-codex.ps1`（Windows） / `scripts/invoke-codex.sh`（macOS & Linux）

两个脚本契约完全对等：以原始字节流把提示词文件重定向到 `codex` 的 `stdin`（若输入含 UTF-8 BOM 会自动生成无 BOM 临时副本并在结束后清理），把最终消息写入输出文件（`-o`），并自动保存 `.stdout.log` 与 `.stderr.log`。

脚本路径：
- Windows：`D:\Code\my-skills\skills\dev-ui\collab-dev-workflow\scripts\invoke-codex.ps1`
- macOS / Linux：`~/.gemini/config/skills/collab-dev-workflow/scripts/invoke-codex.sh`

### 1. 只读方案审阅 / 对抗 CR / 本地排障（默认 `read-only`）

Windows PowerShell：
```powershell
& 'D:\Code\my-skills\skills\dev-ui\collab-dev-workflow\scripts\invoke-codex.ps1' `
  -PromptFile '<artifactDir>\scratch\codex-topic-review-prompt-v1.md' `
  -OutFile '<artifactDir>\scratch\codex-topic-review-v1.md' `
  -WorkDir 'd:\web\crosstrade-v2' `
  -Sandbox read-only
```

macOS / Linux（Bash / Zsh）：
```bash
"$HOME/.gemini/config/skills/collab-dev-workflow/scripts/invoke-codex.sh" \
  --prompt-file '<artifactDir>/scratch/codex-topic-review-prompt-v1.md' \
  --out-file '<artifactDir>/scratch/codex-topic-review-v1.md' \
  --work-dir '/path/to/repo' \
  --sandbox read-only
```

### 2. 编码执行（`workspace-write`）

#### 默认写码模型（`gpt-6.1-sol`，推理强度与 `service_tier` 继承本机 `config.toml`）

Windows PowerShell：
```powershell
& 'D:\Code\my-skills\skills\dev-ui\collab-dev-workflow\scripts\invoke-codex.ps1' `
  -PromptFile '<artifactDir>\scratch\codex-topic-exec-prompt.md' `
  -OutFile '<artifactDir>\scratch\codex-topic-exec-report.md' `
  -WorkDir 'D:\web\crosstrade-v2\.worktree\<slug>' `
  -Sandbox workspace-write
```

macOS / Linux（Bash / Zsh）：
```bash
"$HOME/.gemini/config/skills/collab-dev-workflow/scripts/invoke-codex.sh" \
  --prompt-file '<artifactDir>/scratch/codex-topic-exec-prompt.md' \
  --out-file '<artifactDir>/scratch/codex-topic-exec-report.md' \
  --work-dir '/path/to/repo/.worktree/<slug>' \
  --sandbox workspace-write
```

#### 可选高阶写码 / 5 轮 CR 自动升配模型（`gpt-6.3-astra`）

Windows PowerShell：
```powershell
& 'D:\Code\my-skills\skills\dev-ui\collab-dev-workflow\scripts\invoke-codex.ps1' `
  -PromptFile '<artifactDir>\scratch\codex-topic-exec-prompt.md' `
  -OutFile '<artifactDir>\scratch\codex-topic-exec-report.md' `
  -WorkDir 'D:\web\crosstrade-v2\.worktree\<slug>' `
  -Sandbox workspace-write `
  -Model gpt-6.3-astra
```

macOS / Linux（Bash / Zsh）：
```bash
"$HOME/.gemini/config/skills/collab-dev-workflow/scripts/invoke-codex.sh" \
  --prompt-file '<artifactDir>/scratch/codex-topic-exec-prompt.md' \
  --out-file '<artifactDir>/scratch/codex-topic-exec-report.md' \
  --work-dir '/path/to/repo/.worktree/<slug>' \
  --sandbox workspace-write \
  --model gpt-6.3-astra
```

> 核验方式：脚本末尾摘要行会打印 `model=gpt-6.1-sol`（`workspace-write` 默认）或 `model=gpt-6.3-astra`（`read-only` 默认 / 显式升配）；阶段 3 方案审校与阶段 6 对抗 CR 仍保持 `-Sandbox read-only` 不传 `-Model`（固定 `gpt-6.3-astra`）。若 CR 达第 5 轮未通过或中途异常，加上 `-Model gpt-6.3-astra` / `--model gpt-6.3-astra` 即可无缝升配接管。

> 说明：在 PowerShell 会话中推荐直接用 `& '...invoke-codex.ps1'`（本机策略为 `RemoteSigned`），可完整保留 `@('k1=v1','k2=v2')` 数组与 TOML 引号；若在受限策略或外部 Shell 中调用，可改用 `powershell -NoProfile -ExecutionPolicy Bypass -File ...`（注意 `-File` 模式会把数组参数合并为逗号字符串，多值参数请改用 `-Command "& '...'"`）。macOS / Linux 下直接执行 `.sh` 脚本即可，多值参数通过重复传参指定（如 `--config 'agents.enabled=false' --config 'service_tier="fast"'`）。

### 3. 常用可选参数

| PowerShell (`.ps1`) | Bash / Zsh (`.sh`) | 说明 |
|---|---|---|
| `-Model <name>` | `--model <name>` | 覆写模型（`read-only` 默认 `gpt-6.3-astra`，`workspace-write` 默认 `gpt-6.1-sol`；传空串 `""` 可回退继承 `config.toml`） |
| `-Effort <level>` | `--effort <level>` | 覆写推理深度，如 `low` / `medium` / `high` / `xhigh` / `ultra`（映射为 `-c model_reasoning_effort="<level>"`） |
| `-Config @('k=v', ...)` | `--config <k=v>`（可重复） | 可重复透传 `-c <key=value>` |
| `-AddDir @('<dir>', ...)` | `--add-dir <dir>`（可重复） | 可重复透传 `--add-dir`（赋予额外目录写权限） |
| `-Image @('<img.png>', ...)` | `--image <img.png>`（可重复） | 附带参考截图/设计稿（`-i`） |
| `-OutputSchema '<schema.json>'` | `--output-schema <schema.json>` | 约束最终回复为指定 JSON Schema（批量自动化审阅/分类） |
| `-LogFile` / `-StdoutLog` | `--log-file` / `--stdout-log` | 自定义 stderr / stdout 日志路径（默认 `<OutFile去扩展名>.stderr.log` / `.stdout.log`） |
| `-Json` | `--json` | 开启 `--json`（stdout 输出 JSONL 事件流） |
| `-PersistSession` | `--persist-session` | 不传 `--ephemeral`，保留会话供后续 `codex exec resume` |
| `-RequireGitRepo` | `--require-git-repo` | 不传 `--skip-git-repo-check` |
| `-ExtraArgs @(...)` | `--extra-arg <arg>` 或 `-- <args...>` | 透传 `codex exec` 新增或特殊参数 |
| `-DryRun` | `--dry-run` | 仅校验路径并打印最终命令，不实际启动 Codex |

---

## 二、原始等价命令（无脚本 / 跨平台备用）

### Windows `cmd`（原始 UTF-8 字节重定向，无 BOM 转换）
```powershell
cmd /c "chcp 65001 >nul && codex exec -m gpt-6.3-astra --sandbox read-only --ephemeral --skip-git-repo-check --color never -C d:\web\crosstrade-v2 -o report.md - < prompt.md > stdout.log 2> stderr.log"
```

### Windows PowerShell 5.1 管道
```powershell
$OutputEncoding = [System.Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
Get-Content -Raw -Encoding UTF8 'prompt.md' | codex exec -m gpt-6.3-astra --sandbox read-only --ephemeral --skip-git-repo-check --color never -C 'd:\web\crosstrade-v2' -o 'report.md' -
```

### macOS / Linux（Bash / Zsh）
```bash
codex exec -m gpt-6.3-astra --sandbox read-only --ephemeral --skip-git-repo-check --color never \
  -C /path/to/repo -o report.md - < prompt.md > stdout.log 2> stderr.log
```

---

## 三、沙盒级别选择矩阵

| 级别 | 适用场景 | 注意事项 |
|---|---|---|
| `read-only`（默认） | 方案/文档审阅、对抗 CR、只读排障 | 严禁写文件且无法直连本机 `ego-browser`；官方依据由宿主机先用 `ego-browser` 查完内联；部分写临时目录的测试会报 `EPERM`，由宿主机补跑 |
| `workspace-write` | 生产代码与测试编写、解冲突 | Windows 下 `.git` 仍可能受保护；由宿主机执行 `git commit/push/merge` 与包安装；不要为查文档放开到 `danger-full-access` |
| `danger-full-access` | 仅限确实需要调用本地服务端口与本机 `ego-browser`（默认本地优先 QA+PM 验收、已授权测试服补验或模板 1 独立外部调研）或跨目录资源的已授权任务 | 必须在提示词中写死“只读/严禁直连正式服写库/零数据污染”红线，结束前执行 `task.finish({ keep: [] })`；仅由宿主机清理本次临时拉起的本地服务，严禁误杀用户原有进程 |

### 官方文档与最佳实践查证分工（强制 `ego-browser`）

- **日常审阅 / 编码 / CR（推荐）**：由**宿主机（Antigravity）**先用 `ego-browser` 获取官方文档与搜索最佳实践，将「锁定版本 + URL + 关键结论」内联写入 `scratch/` 提示词；Codex 保持 `read-only` / `workspace-write` 最小权限。
- **独立外部调研（模板 1）**：若委派 Codex 亲自上网查证，须在授权范围内使用 `-Sandbox danger-full-access` 并强制走 `ego-browser`（先跑 `ego-browser skill`，结束后 `task.finish({ keep: [] })`），严禁修改仓库文件。
- **故障与验证处理**：若 `ego-browser` 未就绪、报错，或目标站点触发登录/图形验证码，立即停止并交由用户在 `ego-browser` 窗口处理，**严禁绕过验证码，也不得未经同意降级为其他浏览器或网页工具**。

---

## 四、异步等待、并行与会话恢复

- **异步调用参数**：`run_command` 建议 `WaitMsBeforeAsync` 设为 `5000`–`10000`，并**务必设置 `NotificationTimeoutSeconds`**：
  - 快速复审 / 小范围改动：`180`–`300` 秒
  - 常规方案审阅 / 中等编码 / CR：`300`–`600` 秒
  - 大型全链路验收 / 多模块改造：`600`–`900` 秒
  - 提交后等待系统通知，**不要轮询**。
- **并行执行**（官方支持单进程 Subagents 与多进程 `codex exec` 并行；参考 [non-interactive-mode](https://learn.chatgpt.com/docs/non-interactive-mode)、[subagents](https://learn.chatgpt.com/docs/agent-configuration/subagents)、[speed](https://learn.chatgpt.com/docs/agent-configuration/speed)）：
  1. **路径与命名隔离**：同一轮并发发起多个 `run_command` 调用 `invoke-codex.ps1`，各自拥有独立的 `-PromptFile`、`-OutFile`（建议带 `<slice>` 后缀，如 `codex-<topic>-exec-be-prompt.md` / `codex-<topic>-exec-fe-prompt.md`，日志自动错开）。
  2. **写入隔离与 worktree**：`workspace-write` 优先一任务一 worktree。Windows 下因 `.git` 沙盒受限、需复用 `vendor` / `node_modules` 链接且默认 `--ephemeral`，**由宿主机预先 `git worktree add`**；`codex exec --worktree` 不可与 `--ephemeral`、`resume`、`review`、`--ignore-user-config` 同用。同 worktree 并行时文件白名单严格零重叠，并在提示词注明“仅改本分片白名单、禁跑重型全量构建 / Docker 测试”。
  3. **禁嵌套与按需降档**：多路 `codex exec` 默认传 `-Config @('agents.enabled=false')`（防与默认开启的内部 Subagents 形成乘法并发）；轻量扫描/探索可按需降档 `-Model gpt-6-luna -Effort high`，常规并发可按需覆写 `-Config @('agents.enabled=false','service_tier="fast"')` 控制额度倍率（参见 [pricing](https://learn.chatgpt.com/docs/pricing)；PowerShell 传多元素数组须用 `& '...invoke-codex.ps1'` 或 `-Command`，勿用 `-File`）。
  4. **只读多视角单路扇出**：同仓只读调研 / 多角度 CR 优先在单个 `codex exec` 内触发 Subagents，并用 `-Config @('agents.max_concurrent_threads_per_session=4')` 限流（子智能体强制继承父会话沙盒与 `service_tier`，不能单独降权）。
  5. **状态、凭据与部分失败处置**：保持默认 `--ephemeral` 可避开 SQLite 写锁；仅在加 `-PersistSession` 并发时为各作业配独立 `CODEX_SQLITE_HOME`（`sqlite_home` 配置项优先级更高，参见 [environment-variables](https://learn.chatgpt.com/docs/config-file/environment-variables)）。单路失败不推翻整批：遇 `429` 限流 → 降并发为 1 串行重试；遇 `401`（ChatGPT 登录态 `auth.json` 并发轮换冲突，详见 [ci-cd-auth](https://learn.chatgpt.com/docs/auth/ci-cd-auth)）→ 立即停并发，单路刷新或重新 `codex login` 后再继续（高频大并发自动化首选 `CODEX_API_KEY`）；切勿跨机共享同一份 `auth.json`。
  6. **收口校验**：多路 `workspace-write` 完成后，主控先确认各分片修改文件交集为空，再由宿主机统一跑全量门禁与 1 轮跨分片 CR。
- **继续上次会话（按需）**：若需要多轮追问同一上下文，首轮加 `-PersistSession`，后续可用 `codex exec resume --last` 或指定 session ID。日常审校/编码推荐保持默认 `--ephemeral`，以文件化 prompt 传递精确上下文，避免旧上下文污染。

---

## 五、Windows 常见问题排查

1. **沙盒内测试报 `EPERM` / `Access is denied`**：属正常沙盒限制（常见于 Vitest/临时目录/IPC 套接字）。提示词里要求 Codex 立刻停手不重试，由宿主机补跑对应测试。
2. **`.git` 锁文件或 `git commit` 失败**：Windows `workspace-write` 下由宿主机统一做 `git merge --no-commit`、`git add/commit/push` 与 worktree 清理。
3. **`OutFile` 缺失或 0 字节**：先查同目录 `*.stderr.log` 与 `*.stdout.log`（脚本在非零退出码时会自动打印 `stderr` 末尾 20 行）。
4. **中文乱码**：确认提示词文件以 UTF-8 保存并经 `invoke-codex.ps1`（或 `cmd /c chcp 65001 < file`）传入，避免 PowerShell 默认 ASCII/GBK 管道。
5. **CLI 升级后参数报错**：此时再执行 `codex --version; codex exec --help` 核对变更，并同步更新 `invoke-codex.ps1` 与本手册。
