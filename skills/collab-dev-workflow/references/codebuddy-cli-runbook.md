# CodeBuddy CLI 编码执行手册（短期可选执行器 · Windows / PowerShell）

> 已核实基线（2026-12-18）：`codebuddy 2.191.3`（alias `cbc`）· Windows PowerShell 5.1 · npm shim `C:\Users\Administrator\AppData\Roaming\npm\codebuddy.cmd`（底层直接由 `node.exe` 启动 `@tencent-ai/codebuddy-code/bin/codebuddy`）。
>
> **定位边界**：CodeBuddy CLI 仅作为 `collab-dev-workflow` 中**阶段 5（生产代码与单测编写）**和**阶段 6（CR / QA 缺陷修复）**的短期可选编码执行器；调研、方案审校与对抗式 Code Review 始终由 Codex CLI（`invoke-codex.ps1 -Sandbox read-only`）独立负责，形成「Antigravity 编排 + CodeBuddy 写码 + Codex 对抗 CR」的异构闭环。

## 一、首选调用方式：`scripts/invoke-codebuddy.ps1`

脚本契约与 `invoke-codex.ps1` 对齐：直接调用 `node.exe` + JS 入口（规避 Windows `.ps1` / `cmd.exe` 引号转义问题），将无 BOM UTF-8 提示词从 `stdin` 喂入 `codebuddy -p --output-format json --no-session-persistence --strict-mcp-config`，原始 JSON 流落盘 `.stdout.log`，提取最终 `result` 文本落盘 `-OutFile`。

脚本路径：
`D:\Code\my-skills\skills\collab-dev-workflow\scripts\invoke-codebuddy.ps1`

### 编码与修复执行（默认 `-Sandbox workspace-write`）

```powershell
& 'D:\Code\my-skills\skills\collab-dev-workflow\scripts\invoke-codebuddy.ps1' `
  -PromptFile '<artifactDir>\scratch\codebuddy-<topic>-exec-prompt.md' `
  -OutFile '<artifactDir>\scratch\codebuddy-<topic>-exec-report.md' `
  -WorkDir 'D:\web\twzg-admin\.worktrees\<slug>'
```

### 常用可选参数

| 参数 | 说明 |
|---|---|
| `-Model <id>` | 覆写模型（默认留空，继承本机 CodeBuddy 登录态默认模型；支持 `glm-5.4`、`kimi-k3.1-pro`、`deepseek-v4-pro`、`minimax-m4` 等） |
| `-Effort <level>` | 覆写推理强度（`minimal` / `low` / `medium` / `high` / `xhigh` / `max`） |
| `-MaxTurns <n>` | 限制最大 agentic 轮次（防止异常循环） |
| `-AddDir @('<dir>')` | 授权额外只读/参考目录 |
| `-DisallowedTools @(...)` | 在默认护栏之上追加禁用工具规则 |
| `-KeepMcp` | 默认开启 `--strict-mcp-config` 跳过多余 MCP 加速冷启动；确需加载本地 MCP 时传此开关 |
| `-PersistSession` | 默认开启 `--no-session-persistence`；需要保留本地会话时传此开关 |
| `-DryRun` | 仅校验路径并打印最终启动器与参数，不实际调用 |

---

## 二、与 Codex CLI 的核心差异与安全护栏

1. **无操作系统级目录沙盒**：Codex 的 `--sandbox workspace-write` 有内核级目录与 `.git` 只读保护；CodeBuddy 无头模式没有 OS 级沙盒，且实测 `-y`（`--dangerously-skip-permissions`）会绕过 `--disallowedTools`。
2. **三层硬护栏补偿**：
   - `invoke-codebuddy.ps1` 在 `workspace-write` 下不使用 `-y`，而是采用 `--permission-mode dontAsk --allowedTools Read Write Edit MultiEdit Glob Grep LS Bash` 搭配 `--disallowedTools` **真硬拦截** `git add/commit/push/merge/rebase/reset/checkout/switch/branch/worktree` 与 `npm/pnpm/composer install|update`（已实测触发 `denied by deny rule`）；
   - 宿主机预先创建隔离 worktree，并在提示词（复用模板 3）中写死文件白名单；
   - CodeBuddy 执行完毕后，**宿主机必须第一时间检查 `git status --short`** 核验未触碰白名单外文件，再交给 Codex CLI 做只读对抗 CR。
3. **产物与错误识别**：`codebuddy -p --output-format json` 返回 JSON 数组，末尾 `type == "result"` 条目含 `result`、`is_error`、`permission_denials`。脚本会在 `is_error=true` 时返回退出码 `1`，并在终端摘要打印 `permission_denials` 数量，避免把鉴权/额度错误误判为成功。

---

## 三、短期可用性：中途回退与到期退场

### 1. 中途额度耗尽 / 登录失效无缝切回 Codex
若 CodeBuddy 编码途中报鉴权失效、额度用尽或频繁超时：
1. 宿主机在当前 worktree 运行 `git status --short` 与 `git diff --stat` 核实已完成部分；
2. 保留已有正确改动，基于同一份 `scratch/` 提示词补一行「接续当前 worktree 已有改动完成剩余未完成项」，直接改调 `invoke-codex.ps1 -Sandbox workspace-write` 完成收尾，**零返工**。

### 2. 几天后到期彻底退场（10 秒清理）
1. 删除 `scripts/invoke-codebuddy.ps1`；
2. 删除 `references/codebuddy-cli-runbook.md`；
3. 从 `SKILL.md` 移除「编码执行器（可选 CodeBuddy CLI）」相关条目与索引行，主流程即 100% 恢复纯 Codex 双模型形态。
