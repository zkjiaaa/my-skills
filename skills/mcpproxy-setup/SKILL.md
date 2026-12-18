---
name: mcpproxy-setup
description: >-
  Installs, initializes, upgrades, and audits MCPProxy and managed upstream MCP
  servers (gitee, openpencil, codegraph, and Windows-only windows-computer-use)
  on Windows and macOS, with optional auto-start and AI client integration
  (Antigravity, Codex, Claude Code). Use when the user asks to set up or
  initialize MCPProxy on a new machine, install or sync their standard MCP
  servers, inspect MCPProxy status, wire Antigravity/Codex/Claude Code into
  MCPProxy, or configure auto-start. Do not use for calling individual upstream
  MCP business tools (e.g., Gitee PRs or OpenPencil design edits).
---

# MCPProxy 跨平台一键部署与配置技能

本技能用于帮助用户在 **Windows** 或 **macOS** 新机器上，通过自然语言对话完成 **MCPProxy 本体安装 + 托管上游 MCP 配置 + 开机自启 + 客户端接入（Antigravity / Codex / Claude Code）** 的全流程初始化与健康体检。

## 技能目录结构（自包含）

- `assets/servers.manifest.json`：托管上游 MCP 清单（跨平台 `gitee`、`openpencil`、`codegraph`；仅 Windows `windows-computer-use`；不含公司内部 `twzg-oa-tasks` 等私有 MCP）。
- `assets/mcp-secrets.example.json`：本地凭据模板（空占位，严禁在仓库中保存真实 Token）。
- `assets/Start-MCPProxy.ps1`：Windows 静默自启脚本（core + 就绪探测 + tray）。
- `assets/windows-computer-use/background.py`：Windows 后台安全子集包装脚本（锁 `windows-computer-use-mcp==0.4.3`）。
- `scripts/install-mcpproxy.ps1`：Windows PowerShell 安装脚本。
- `scripts/install-mcpproxy.sh`：macOS Bash 安装脚本（兼容 macOS 默认 Bash 3.2，无 `jq` 依赖）。

## 安全红线

1. **绝不回显、记录或提交明文凭据**：不得将 `gitee_token`、`openpencil_token` 或 MCPProxy `api_key` 打印到终端/对话记录，也不得写入可被 Git 追踪的文件（仅允许写入 `~/.mcpproxy/mcp-secrets.local.json`、`~/.mcpproxy/mcp_config.json` 或当次命令环境变量）。
2. **保留存量自定义配置**：脚本默认增量 upsert 清单内的托管服务，自动保留本机已存在的其他 MCP（如 `twzg-oa-tasks`）并在修改前自动生成 `.bak-*` 备份；禁止未经用户允许覆盖删除用户原有的其他 MCP。
3. **非交互优先（防终端卡住）**：Agent 在工具终端中调用脚本时，**应先在对话里向用户确认选项，再以 `-NonInteractive` / `--non-interactive` 模式传入参数执行**，避免 `Read-Host` / `read` 在无 TTY 终端中挂起。

## 标准执行流程

### 第 1 步：只读体检（先看现状再动手）

根据当前操作系统，先运行对应脚本的只读状态检查：

- **Windows（PowerShell）**：
  ```powershell
  powershell -NoProfile -ExecutionPolicy Bypass -File "<skillDir>\scripts\install-mcpproxy.ps1" -Status
  ```
- **macOS（Bash）**：
  ```bash
  bash "<skillDir>/scripts/install-mcpproxy.sh" --status
  ```

同时简要核对前置依赖是否就绪：
- 通用：`node`、`npm`（用于 `codegraph` 及 macOS 配置管理）。
- 仅 Windows：`uv`（推荐）或 `python` 3.12+（用于 `windows-computer-use` 独立 venv）。

把体检结果精简汇报给用户：MCPProxy 安装/版本/在线状态、各托管上游配置与依赖状态、开机自启状态、各客户端接入状态。

> 若用户只是想“看看当前 MCPProxy 状态”，在第 1 步汇报完即可结束。

### 第 2 步：在对话中确认安装选项与缺失凭据

在执行任何修改前，向用户一次确认以下偏好（若用户已在首轮消息中明确指定则跳过对应提问）：

1. **开机自启**：是否配置开机自动启动？
   - Windows：同步 `Start-MCPProxy.ps1` + 创建启动目录 `MCPProxy.lnk`；
   - macOS：生成并加载 `~/Library/LaunchAgents/com.mcpproxy.plist`。
2. **客户端接入**：需要把 MCPProxy（`http://localhost:8080/mcp/all` + `X-API-Key`）写入哪些客户端？
   - `antigravity`（`~/.gemini/antigravity/mcp_config.json`）
   - `codex`（`~/.codex/config.toml`）
   - `claude`（`~/.claude.json`）
3. **macOS 安装方式（仅 macOS 且未安装或需重装时）**：
   - `tar`（默认，免 `sudo` 安装 CLI 到 `~/.local/bin/mcpproxy`）；
   - `cask`（通过 Homebrew 安装带顶部菜单栏图标的 `/Applications/mcpproxy.app`）；
   - `brew`（通过 Homebrew 安装纯 CLI）。
4. **缺失的远程 Token**：仅当第 1 步显示 `gitee` 或 `openpencil` 为 `token missing` 时，询问用户提供对应 Bearer Token（允许用户选择暂跳过，跳过则自动以 `disabled` 状态写入，后续随时可补）。
   - 如用户提供 Token，不要在回复中重复明文；执行时优先写入 `~/.mcpproxy/mcp-secrets.local.json`（权限仅当前用户可读）或通过当次子进程环境变量 `GITEE_MCP_TOKEN` / `OPENPENCIL_MCP_TOKEN` 传入。

### 第 3 步：按确认结果执行安装与配置

先可选跑 `-DryRun` / `--dry-run` 演练，确认无误后以非交互参数正式执行：

- **Windows（PowerShell）**：
  ```powershell
  powershell -NoProfile -ExecutionPolicy Bypass -File "<skillDir>\scripts\install-mcpproxy.ps1" `
    -NonInteractive `
    -Clients antigravity,codex
  # 若用户选择不配开机自启，追加：-SkipStartup
  # 若仅想更新配置不重装二进制，追加：-SkipProxyInstall
  ```
- **macOS（Bash）**：
  ```bash
  bash "<skillDir>/scripts/install-mcpproxy.sh" \
    --non-interactive \
    --install-method tar \
    --clients antigravity,codex
  # 若用户选择不配 LaunchAgent，追加：--skip-startup
  # 若仅想更新配置不重装二进制，追加：--skip-proxy-install
  ```

### 第 4 步：健康验收与收尾提示

1. 再次运行 `-Status` / `--status` 确认服务为 `ONLINE`、托管上游均已就绪。
2. 如 `mcpproxy` 命令在 `PATH` 可用，运行 `mcpproxy upstream list` 展示各上游工具数与在线状态。
3. 提醒用户：**重启已更新配置的客户端（Antigravity / Codex / Claude Code）**使新 MCP 工具列表生效；若某远程 MCP 因未填 Token 处于 `disabled`，告知后续只需补填 Token 后重跑本技能即可自动启用。
