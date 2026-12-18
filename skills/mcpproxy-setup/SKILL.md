---
name: mcpproxy-setup
description: >-
  Installs, initializes, upgrades, and audits MCPProxy and managed upstream MCP
  servers (gitee, openpencil, codegraph, and cross-platform cua-driver) on
  Windows and macOS, with mandatory interactive component selection, optional
  auto-start, and AI client integration (Antigravity, Codex, Claude Code). Use
  when the user asks to set up or initialize MCPProxy on a new machine,
  selectively install or sync MCP servers, inspect MCPProxy status, wire
  Antigravity/Codex/Claude Code into MCPProxy, or configure auto-start. Do not
  use for calling individual upstream MCP business tools (e.g., Gitee PRs,
  OpenPencil design edits, or desktop GUI actions).
---

# MCPProxy 跨平台选择性部署与配置技能

本技能用于帮助用户在 **Windows** 或 **macOS** 机器上，通过自然语言对话完成 **先体检 → 展示完整可装清单 → 用户多选勾选 → 按选择精准安装与验收** 的 MCPProxy 及上游 MCP 配置流程。

## 技能目录结构（自包含）

- `assets/servers.manifest.json`：跨平台托管上游 MCP 清单（Windows & macOS 通用：`gitee`、`openpencil`、`codegraph`、`cua-driver`；不含公司内部 `twzg-oa-tasks` 等私有 MCP）。
- `assets/mcp-secrets.example.json`：本地凭据模板（空占位，严禁在仓库中保存真实 Token）。
- `assets/Start-MCPProxy.ps1`：Windows 静默自启脚本（core + 就绪探测 + tray）。
- `scripts/install-mcpproxy.ps1`：Windows PowerShell 安装脚本（支持 `-Servers` 选择性安装）。
- `scripts/install-mcpproxy.sh`：macOS Bash 安装脚本（兼容 macOS 默认 Bash 3.2，无 `jq` 依赖，支持 `--servers` 选择性安装）。

## 核心原则与安全红线

1. **强制「先列清单，用户勾选后再装」（禁止擅自全量安装）**：除非用户在首轮指令中已明确指定全部具体项目（如明确点名“只帮我装 codegraph 和 cua-driver，跳过本体和自启”），否则**绝不能直接执行安装**。必须先体检并列出完整可选项清单，等用户选择完成后，严格按用户勾选的范围执行。
2. **只处理已勾选项目**：未勾选的上游 MCP **不询问其 Token、不安装其依赖、不改动其已有配置**；本机原有的非托管 MCP（如 `twzg-oa-tasks`）始终原样保留，修改任何配置文件前均自动备份 `.bak-*`。
3. **绝不回显、记录或提交明文凭据**：不得将 `gitee_token`、`openpencil_token` 或 MCPProxy `api_key` 打印到终端/对话记录，也不得写入可被 Git 追踪的文件（仅允许写入 `~/.mcpproxy/mcp-secrets.local.json`、`~/.mcpproxy/mcp_config.json` 或当次命令环境变量）。
4. **非交互参数调用脚本（防终端挂起）**：Agent 收集完用户选择后，统一用 `-NonInteractive` / `--non-interactive` 配合精确参数调用脚本，避免脚本在无 TTY 终端中等待 `Read-Host` / `read`。

## 标准执行流程

### 第 1 步：只读体检（获取本机现状）

根据当前操作系统，先执行只读状态检查（不做任何写入或下载）：

- **Windows（PowerShell）**：
  ```powershell
  powershell -NoProfile -ExecutionPolicy Bypass -File "<skillDir>\scripts\install-mcpproxy.ps1" -Status
  ```
- **macOS（Bash）**：
  ```bash
  bash "<skillDir>/scripts/install-mcpproxy.sh" --status
  ```

同时简要核对本机前置依赖（`node`/`npm` 用于 `codegraph` 及 macOS 配置管理；`cua-driver` 为独立 Rust 二进制，无需 Python 环境）。

> 若用户只是想查看当前 MCPProxy 状态，汇报完体检结果即可结束。

### 第 2 步：列出完整可选清单，等待用户选择（必经闸门）

把当前系统支持安装的所有项目按分类清晰列成清单（标注每一项的**当前状态、用途与依赖/凭据要求**），并让用户多选（如当前环境支持多选交互组件如 `ask_question`，优先用多选组件；否则在文本中给出编号清单让用户回复要安装的项）：

1. **MCPProxy 本体**
   - 展示当前是否已安装及版本；询问是否需要安装/升级本体（macOS 若需安装，提供方式选择：`tar` 免 `sudo` 默认版 / `cask` 菜单栏 App / `brew` CLI）。
2. **上游 MCP 服务清单（Windows 与 macOS 均支持全部 4 项）**
   - `gitee`（远程 HTTP，Gitee 仓库/PR/Issue/搜索，需 `gitee_token`）
   - `openpencil`（远程 HTTP，OpenPencil 设计协作，需 `openpencil_token`）
   - `codegraph`（本地 Node.js stdio，代码图谱索引，自动全局安装 `@colbymchenry/codegraph`）
   - `cua-driver`（本地 Rust stdio，来自 `trycua/cua` 的跨平台后台桌面自动化 MCP，自动静默安装官方二进制并关闭遥测，无需修改客户端直连配置）
   - *支持只选其中任意几项、全选，或都不选（仅装/配 MCPProxy 本体）。*
3. **附加集成项（可多选或全不选）**
   - 开机自启（Windows：`Start-MCPProxy.ps1` + 启动快捷方式；macOS：`~/Library/LaunchAgents/com.mcpproxy.plist`）
   - 接入 `Antigravity`（`~/.gemini/antigravity/mcp_config.json`）
   - 接入 `Codex`（`~/.codex/config.toml`）
   - 接入 `Claude Code`（`~/.claude.json`）

**暂停并等待用户完成选择。**

### 第 3 步：仅针对已勾选且缺 Token 的项补收凭据

检查用户已勾选的上游 MCP：
- 若用户勾选了 `gitee` 或 `openpencil`，且第 1 步体检显示其 `token missing`（本地 `mcp-secrets.local.json`、环境变量与现有配置均无可用 Token），再向用户索取对应一项的 Bearer Token（用户未勾选的项**绝不追问**；允许用户先跳过，跳过则以 `disabled` 写入）。
- 收到 Token 后，不复述明文；写入 `~/.mcpproxy/mcp-secrets.local.json`（仅当前用户可读）或通过当次子进程环境变量 `GITEE_MCP_TOKEN` / `OPENPENCIL_MCP_TOKEN` 传入脚本。

### 第 4 步：严格按用户选择精准执行

把用户勾选结果精确映射为参数并执行（可先 `-DryRun` / `--dry-run` 核对计划）：

- **参数映射规则**：
  - 上游 MCP：`-Servers <逗号分隔的已选项>` / `--servers <逗号分隔的已选项>`（若用户一个都没选，传 `none`）
  - 未勾选安装/升级本体：追加 `-SkipProxyInstall` / `--skip-proxy-install`
  - 未勾选开机自启：追加 `-SkipStartup` / `--skip-startup`
  - 客户端接入：`-Clients <逗号分隔的已选客户端>` / `--clients <逗号分隔的已选客户端>`（若全未选，传 `none`）

- **Windows 执行示例（仅装 `gitee` + `cua-driver`，跳过本体，接入 `antigravity` 和 `codex`）**：
  ```powershell
  powershell -NoProfile -ExecutionPolicy Bypass -File "<skillDir>\scripts\install-mcpproxy.ps1" `
    -NonInteractive `
    -SkipProxyInstall `
    -Servers gitee,cua-driver `
    -Clients antigravity,codex
  ```

- **macOS 执行示例（用 `cask` 装本体 + 仅装 `codegraph` 和 `cua-driver`，配置 LaunchAgent，接入 `codex`）**：
  ```bash
  bash "<skillDir>/scripts/install-mcpproxy.sh" \
    --non-interactive \
    --install-method cask \
    --servers codegraph,cua-driver \
    --clients codex
  ```

### 第 5 步：健康验收与收尾汇报

1. 再次执行 `-Status` / `--status` 核对本次**用户所选项**是否均已落位、服务是否 `ONLINE`。
2. 若 `mcpproxy` 命令可用，执行 `mcpproxy upstream list` 汇报在线工具数（若勾选了 `cua-driver` 且仍有 `pending held` 工具如 `get_window_state`，执行 `mcpproxy upstream approve cua-driver get_window_state check_for_update` 放行）。
3. **macOS 若勾选了 `cua-driver`**：提醒用户在「系统设置 → 隐私与安全性」中为 `CuaDriver.app` 授予**辅助功能（Accessibility）**与**屏幕录制（Screen Recording）**权限，并可运行 `cua-driver permissions status` 核验。
4. 提醒用户重启已更新配置的客户端（Antigravity / Codex / Claude Code）使变更生效。
