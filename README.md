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
│   ├── collab-dev-workflow/
│   └── mcpproxy-setup/          # Windows / macOS MCPProxy 一键部署技能（含 assets/ 与 scripts/）
├── scripts/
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
| `mcpproxy-setup` | `gemini` + `codex` + `agents` | Windows / macOS 跨平台 MCPProxy 一键部署、托管上游 MCP 配置、开机自启与客户端接入 |
| `ui-design-system-sop` | `gemini` + `codex` + `agents` | 端到端去 AI 味 UI/UX 设计系统与 Design-to-Code 落地 SOP（OpenPencil 探索 + W3C Tokens + 12 组件库 + Tailwind v4 隔离 + 设计师/PM 真机验收） |
| `web-design-guidelines` | `gemini` + `codex` + `agents` | Vercel 官方 Web Interface Guidelines（100+ 条 UI/无障碍/表单/焦点/排版 `file:line` 审查门禁，来源 `vercel-labs/agent-skills`） |
| `ui-review` | `gemini` + `codex` + `agents` | 对抗式只读 UI Review 技能（类 Code Review：`PASS`/`NEEDS_CHANGES` + `P0/P1/P2` + 7 维静态检查 + 真机像素几何体检脚本） |
| `collab-ui-workflow` | `gemini` (`~/.gemini/config/skills.json`) | 多模型协作页面 UI/UX 优化工作流（`collab-dev-workflow` 孪生技能：OpenPencil 设计 vs 直接 UI Review 双主路径、冻结契约、三门禁 Before/After 验收与多 CLI 编码） |
| `interactive-demo-video` | `gemini` + `codex` | 60–80s 交互实演风 1080p 产品演示视频（动态镜头推拉、像素锁定光标点击、打字机输入、中文旁白 + 自动闪避 BGM + UI 微音效 + 可选飞书群同步） |
| `gemlatch-delegation` | `codex` | 在 Windows 上通过 GemLatch、ngrok 和 Ego Lite 委派 Gemini 网页只读审查，支持隔离示例和授权单文件，自动校验回执 |
| `article-structure-advisor` | `gemini` + `codex` + `agents` | 正式文章与商业/技术文档结构选型顾问：动笔前自动诊断读者与目标、弹出 8 大黄金结构选型提醒，并按数据先行与同口径红线成稿 |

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

## 新机部署 MCPProxy 与上游 MCP（`mcpproxy-setup` 技能）

已将跨平台 MCPProxy 安装与配置能力封装为自包含技能 `skills/mcpproxy-setup/`（已登记同步至 `gemini` / `codex` / `agents`）：

- **在客户端内直接对话使用（推荐）**：同步技能后，在 Antigravity / Codex / Claude Code 中直接说“帮我初始化 MCPProxy 和我的 MCP”或“检查一下 MCPProxy 状态”，Agent 会先只读体检，**列出完整可选清单（本体、各上游 MCP、开机自启、各客户端）等你勾选后**，再严格按你的选择执行安装与验收。
- **裸机命令行直接执行**（同样支持交互式编号多选或显式传参选择性安装）：
  - Windows：`.\skills\mcpproxy-setup\scripts\install-mcpproxy.ps1`（支持 `-Status` / `-DryRun` / `-Servers gitee,codegraph` / `-Clients antigravity,codex` / `-NonInteractive`）
  - macOS：`./skills/mcpproxy-setup/scripts/install-mcpproxy.sh`（支持 `--status` / `--dry-run` / `--servers gitee,codegraph` / `--clients antigravity,codex` / `--install-method tar|brew|cask`）

### 托管的上游 MCP（`skills/mcpproxy-setup/assets/servers.manifest.json`）

| 名称 | 协议 | 支持平台 | 说明 | 凭据 / 依赖 |
| --- | --- | --- | --- | --- |
| `gitee` | `streamable-http` | Windows / macOS | Gitee 官方 MCP | `gitee_token` / `GITEE_MCP_TOKEN` |
| `openpencil` | `streamable-http` | Windows / macOS | OpenPencil 远程设计 MCP | `openpencil_token` / `OPENPENCIL_MCP_TOKEN` |
| `codegraph` | `stdio` | Windows / macOS | 本地代码图谱索引 | Node.js + 自动 `npm i -g @colbymchenry/codegraph` |
| `cua-driver` | `stdio` | Windows / macOS | 跨平台后台桌面自动化 MCP（`trycua/cua`） | 自动调用官方脚本静默安装独立 Rust 二进制并关闭遥测（macOS 需授辅助功能/录屏权限） |

> 注：公司内部 `twzg-oa-tasks` 等私有 MCP 不纳入仓库托管清单；若本机原配置里已有这些服务器，脚本会原样保留不会覆盖删除。本地凭据可存放在 `~/.mcpproxy/mcp-secrets.local.json`（参考 `skills/mcpproxy-setup/assets/mcp-secrets.example.json`），严禁提交进 Git。

## 绑定远程仓库（按需执行）

由于部分业务 Skill 可能包含团队内部地址或流程规范，建议优先使用**私有仓库**：

```powershell
git remote add origin <你的远程仓库URL>
git push -u origin main
```
