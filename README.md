# my-skills

个人自建 Agent Skills 的唯一源码源（Single Source of Truth）：
- **Antigravity (`gemini`)**：通过 `~/.gemini/config/skills.json` 直接引用本仓库 `skills/` 目录并按 `include_only` 精确声明（因为 Antigravity 不跟随 Windows Directory Junction）；
- **Codex (`codex`) 等其他端**：通过 Windows Directory Junction 软链接同步到对应技能目录。

做到**在仓库迭代即生效、版本可追溯、跨设备易复用**。

## 目录结构

```text
my-skills/
├── skills.manifest.json         # Skill 清单与各端目标目录映射
├── skills/                      # 所有自建 Skill 源码
│   └── collab-dev-workflow/
├── mcpproxy/                    # 新机 MCPProxy 一键部署清单与模板
│   ├── servers.manifest.json    # 托管上游 MCP 清单（gitee / openpencil / codegraph / windows-computer-use）
│   ├── mcp-secrets.example.json # 本地凭据模板（复制到 mcp-secrets.local.json 填写，已 gitignore）
│   ├── Start-MCPProxy.ps1       # 静默自启脚本（core + 就绪探测 + tray）
│   └── windows-computer-use/
│       └── background.py        # 后台安全子集包装脚本（锁 windows-computer-use-mcp==0.4.3）
├── scripts/
│   ├── install-mcpproxy.ps1     # Windows 新机一键安装 MCPProxy + 上游 MCP + 自启/客户端配置
│   ├── install-mcpproxy.sh      # macOS 新机一键安装 MCPProxy + 上游 MCP + LaunchAgent/客户端配置
│   ├── sync-skills.ps1          # 按 manifest 同步（gemini 写 skills.json，其余端建 Junction；支持 -Status / -DryRun）
│   ├── validate-skills.ps1      # 校验 manifest 与每个 Skill 的 SKILL.md frontmatter
│   └── new-skill.ps1            # 新建 Skill 脚手架并自动登记到 manifest
└── templates/
    └── skill-template/          # 新建 Skill 模板
```

## 当前收录的 Skill

| Skill | 同步目标端 | 说明 |
| --- | --- | --- |
| `collab-dev-workflow` | `gemini` (`~/.gemini/config/skills.json`) | 多模型协作研发与审校工作流（主 Agent + Codex 审校/CR + Codex/CodeBuddy/ZCode 可选编码） |
| `feishu-milestone-sync` | `gemini` (`~/.gemini/config/skills.json`) | 飞书里程碑与需求精简同步规范 |
| `feishu-wiki-sync` | `gemini` (`~/.gemini/config/skills.json`) | 本地 Markdown 知识包原生 XML 同步至飞书知识库规范 |
| `oa-task-create` | `gemini` (`~/.gemini/config/skills.json`) | 公司 OA 创建任务 4 段式规范 |
| `version-update-log` | `gemini` + `codex` | 版本更新留档、飞书群通知与 MyLevis 官网更新日志 |
| `product-research-report` | `gemini` + `codex` | SaaS/B2B 单品深度产品调研规范（6 段式产品解剖、一手取证、真实界面截图与格式验收） |
| `aliyun-renewal-procurement` | `codex` (`~/.codex/skills`) | 阿里云多账号到期续费巡查与飞书采购登记汇报 |
| `ohttps-aliyun-ssl-renewal` | `codex` (`~/.codex/skills`) | OHTTPS SSL 证书续期与阿里云/服务器部署迁移 |

## 日常迭代流程

### 1. 修改已有 Skill

直接在 `skills/<skill-name>/` 下编辑文件即可；由于 Antigravity 通过 `skills.json` 直连仓库、Codex 等端使用 Junction 软链接指向仓库目录，修改会立即生效。改完后建议执行校验并提交：

```powershell
.\scripts\validate-skills.ps1
git status
git add -A
git commit -m "feat(collab-dev-workflow): ..."
```

### 2. 新增 Skill

```powershell
# 创建新 Skill 骨架，并登记到 skills.manifest.json
.\scripts\new-skill.ps1 -Name "my-new-skill" -Targets @("gemini") -Notes "技能说明"

# 同步到各目标端（更新 ~/.gemini/config/skills.json 并维护其余端的 Junction）
.\scripts\sync-skills.ps1
```

### 3. 同步与检查映射状态

```powershell
# 查看当前映射状态（只读，不做修改）
.\scripts\sync-skills.ps1 -Status

# 演练同步操作（只打印计划，不做修改）
.\scripts\sync-skills.ps1 -DryRun

# 执行同步（若目标处已有非链接实体目录，会先备份到 ~/.skill-backups 再替换）
.\scripts\sync-skills.ps1
```

## 新机部署 MCPProxy 与上游 MCP

本仓库内置跨平台一键安装与配置脚本（Windows：`scripts/install-mcpproxy.ps1`；macOS：`scripts/install-mcpproxy.sh`），共用同一份清单 `mcpproxy/servers.manifest.json`，用于在新机器上自动完成：
1. 安装/升级 MCPProxy：
   - **Windows**：从 GitHub Releases 自动下载对应架构安装包静默安装；
   - **macOS**：默认从 GitHub Releases 下载 `darwin-arm64`/`darwin-amd64` `.tar.gz` 安装到 `~/.local/bin/mcpproxy`（免 `sudo`），也支持 `--install-method brew` / `--install-method cask`（菜单栏 `.app`）；
2. 自动安装本地依赖：全局 npm 包 `@colbymchenry/codegraph`；Windows 端额外使用 `uv`/Python 自动建 venv 安装 `windows-computer-use-mcp==0.4.3` + `background.py`；
3. 生成或增量更新 `~/.mcpproxy/mcp_config.json`（保留本机已有非托管 MCP，更新前自动备份）；
4. 过程中交互式询问是否配置开机自启（Windows 启动快捷方式 / macOS `LaunchAgent`），以及是否接入 **Antigravity / Codex / Claude Code** 客户端。

### 托管的上游 MCP（`mcpproxy/servers.manifest.json`）

| 名称 | 协议 | 支持平台 | 说明 | 凭据 / 依赖 |
| --- | --- | --- | --- | --- |
| `gitee` | `streamable-http` | Windows / macOS | Gitee 官方 MCP | `gitee_token` / `GITEE_MCP_TOKEN` |
| `openpencil` | `streamable-http` | Windows / macOS | OpenPencil 远程设计 MCP | `openpencil_token` / `OPENPENCIL_MCP_TOKEN` |
| `codegraph` | `stdio` | Windows / macOS | 本地代码图谱索引 | Node.js + 自动 `npm i -g @colbymchenry/codegraph` |
| `windows-computer-use` | `stdio` | 仅 Windows | 后台安全桌面自动化子集 | `uv`（或 Python 3.12+）自动建 venv + `windows-computer-use-mcp==0.4.3`（macOS 自动跳过） |

> 注：公司内部 `twzg-oa-tasks` 等私有 MCP 不纳入仓库托管清单；若本机原配置里已有这些服务器，脚本会原样保留不会覆盖删除。

### 凭据准备（严禁入库）

凭据按以下优先级自动读取，若未提供会在运行中交互式提示输入（`mcpproxy_api_key` 留空则在新机自动随机生成）：
1. `-SecretsFile` / `--secrets-file` 指定文件
2. 本地未入库文件 `mcpproxy/mcp-secrets.local.json`（可从 `mcpproxy/mcp-secrets.example.json` 复制后填写）或 `.env`
3. 环境变量 `MCPPROXY_API_KEY`、`GITEE_MCP_TOKEN`、`OPENPENCIL_MCP_TOKEN`
4. 已存在的 `~/.mcpproxy/mcp_config.json` 中的旧值

### 常用命令（Windows PowerShell）

```powershell
# 查看当前机器 MCPProxy、上游依赖与客户端接入状态（只读）
.\scripts\install-mcpproxy.ps1 -Status

# 演练执行计划（只打印步骤，不做任何修改）
.\scripts\install-mcpproxy.ps1 -DryRun

# 一键安装与配置（交互式询问 Token、开机自启与客户端接入）
.\scripts\install-mcpproxy.ps1

# 非交互模式（配合本地 secrets 文件与指定客户端）
.\scripts\install-mcpproxy.ps1 -NonInteractive -Clients antigravity,codex
```

### 常用命令（macOS Terminal）

```bash
chmod +x ./scripts/install-mcpproxy.sh

# 查看当前机器状态（只读）
./scripts/install-mcpproxy.sh --status

# 演练执行计划（只打印步骤，不做任何修改）
./scripts/install-mcpproxy.sh --dry-run

# 一键安装与配置（默认免 sudo 安装到 ~/.local/bin/mcpproxy，交互询问 Token、LaunchAgent 与客户端接入）
./scripts/install-mcpproxy.sh

# 如偏好用 Homebrew 安装带菜单栏托盘的 macOS App：
./scripts/install-mcpproxy.sh --install-method cask

# 非交互模式
./scripts/install-mcpproxy.sh --non-interactive --clients antigravity,codex
```

## 绑定远程仓库（按需执行）

由于部分业务 Skill 可能包含团队内部地址或流程规范，建议优先使用**私有仓库**：

```powershell
git remote add origin <你的远程仓库URL>
git push -u origin main
```
