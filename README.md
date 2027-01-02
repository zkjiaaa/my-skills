# my-skills

个人自建 Agent Skills 的唯一源码源（Single Source of Truth）：
- **Antigravity (`gemini`)**：通过 `~/.gemini/config/skills.json` 直接引用本仓库 `skills/` 目录并按 `include_only` 精确声明（因为 Antigravity 不跟随 Windows Directory Junction）；
- **Codex (`codex`) 等其他端**：通过 Windows Directory Junction 软链接同步到对应技能目录。

做到**在仓库迭代即生效、版本可追溯、跨设备易复用**。

## 目录结构

```text
my-skills/
├── skills.manifest.json         # Skill 清单与各端目标目录映射
├── skills/                      # 所有自建 Skill 源码（按 5 个一级分类目录组织）
│   ├── overseas-product/        # 出海与新站从 0 到 1 模块化套件（1 总控 + 5 阶段）
│   ├── dev-ui/                  # 通用研发协作、UI 设计/审查、演示视频与产品调研（7 个）
│   ├── qa-testing/              # 深模块边界、测试驱动、Web 调试排障、E2E 回归工程与完工实证门禁（5 个）
│   ├── company-work/            # 公司 OA、飞书、文档结构、发版与阿里云/证书运维（7 个）
│   └── tooling/                 # 本机开发环境与基建工具（mcpproxy-setup、gemlatch-delegation）
├── plugins/
│   └── core-guardrails/         # 全局常驻工程底线规则插件（完工实证铁律 + ego-browser 优先级，双端同步）
├── scripts/
│   ├── sync-skills.ps1          # Windows 同步（skills.json 按分类父目录自动分组，其余端建 Junction）
│   ├── sync-skills.sh           # macOS / Linux 同步与校验（自动拍平软链接到各端；支持 --status / --dry-run）
│   ├── validate-skills.ps1      # 校验 manifest 与每个 Skill 的 SKILL.md frontmatter（识别一级分类目录）
│   └── new-skill.ps1            # 新建 Skill 脚手架（支持 -Category）并自动登记到 manifest
└── templates/
    └── skill-template/          # 新建 Skill 模板
```

## 当前收录的 Skill

| Skill | 同步目标端 | 说明 |
| --- | --- | --- |
| `dev-ui/collab-dev-workflow` | `gemini` (`~/.gemini/config/skills.json`) | 多模型协作研发与审校工作流（主 Agent + Codex 审校/CR + Codex/CodeBuddy/ZCode/Qoder/OpenCode 可选编码 + 可选 `tdd` / `e2e-testing-patterns` 测试策略） |
| `company-work/feishu-milestone-sync` | `gemini` (`~/.gemini/config/skills.json`) | 飞书里程碑与需求精简同步规范 |
| `company-work/feishu-wiki-sync` | `gemini` (`~/.gemini/config/skills.json`) | 本地 Markdown 知识包原生 XML 同步至飞书知识库规范 |
| `company-work/oa-task-create` | `gemini` (`~/.gemini/config/skills.json`) | 公司 OA 创建任务 4 段式规范 |
| `company-work/version-update-log` | `gemini` + `codex` | 版本更新留档、飞书群通知与 MyLevis 官网更新日志 |
| `company-work/article-structure-advisor` | `gemini` + `codex` + `agents` | 正式文章与商业/技术文档结构选型顾问：动笔前自动诊断读者与目标、弹出 8 大黄金结构选型提醒，并按数据先行与同口径红线成稿 |
| `dev-ui/product-research-report` | `gemini` + `codex` | SaaS/B2B 单品深度产品调研规范（6 段式产品解剖、一手取证、真实界面截图与格式验收） |
| `company-work/aliyun-renewal-procurement` | `codex` (`~/.codex/skills`) | 阿里云多账号到期续费巡查与飞书采购登记汇报 |
| `company-work/ohttps-aliyun-ssl-renewal` | `codex` (`~/.codex/skills`) | OHTTPS SSL 证书续期与阿里云/服务器部署迁移 |
| `tooling/mcpproxy-setup` | `gemini` + `codex` + `agents` | Windows / macOS 跨平台 MCPProxy 一键部署、托管上游 MCP 配置、开机自启与客户端接入 |
| `tooling/gemlatch-delegation` | `codex` | 在 Windows 上通过 GemLatch、ngrok 和 Ego Lite 委派 Gemini 网页只读审查，支持隔离示例和授权单文件，自动校验回执 |
| `dev-ui/ui-design-system-sop` | `gemini` + `codex` + `agents` | 端到端去 AI 味 UI/UX 设计系统与 Design-to-Code 落地 SOP（OpenPencil 探索 + W3C Tokens + 12 组件库 + Tailwind v4 隔离 + 设计师/PM 真机验收） |
| `dev-ui/web-design-guidelines` | `gemini` + `codex` + `agents` | Vercel 官方 Web Interface Guidelines（100+ 条 UI/无障碍/表单/焦点/排版 `file:line` 审查门禁，来源 `vercel-labs/agent-skills`） |
| `dev-ui/ui-review` | `gemini` + `codex` + `agents` | 对抗式只读 UI Review 技能（类 Code Review：`PASS`/`NEEDS_CHANGES` + `P0/P1/P2` + 7 维静态检查 + 真机像素几何体检脚本） |
| `dev-ui/collab-ui-workflow` | `gemini` (`~/.gemini/config/skills.json`) | 多模型协作页面 UI/UX 优化工作流（`collab-dev-workflow` 孪生技能：OpenPencil 设计流程 vs 直接 UI Review 双主路径、冻结契约、三门禁 Before/After 验收与多 CLI 编码） |
| `dev-ui/interactive-demo-video` | `gemini` + `codex` | 60–80s 交互实演风 1080p 产品演示视频（动态镜头推拉、像素锁定光标点击、打字机输入、中文旁白 + 自动闪避 BGM + UI 微音效 + 可选飞书群同步） |
| `overseas-product/product-0to1` | `gemini` + `codex` + `agents` | 产品从 0 到 1 总控编排（动态裁剪阶段、可选品牌 Profile 注入、管控 4 个人工拍板点） |
| `overseas-product/product-discovery-prd` | `gemini` + `codex` + `agents` | Stage 1 立项与商业切分（四项 Go/No-Go 验证、竞品痛点拆解、文化场景简报、透明定价公式与 `PRD.md`） |
| `overseas-product/product-deploy-seo` | `gemini` + `codex` + `agents` | Stage 3 部署与技术 SEO（预览 `noindex` 隔离、本地构建公开环境变量守卫、七项技术 SEO 门禁） |
| `overseas-product/product-payment-mor` | `gemini` + `codex` + `agents` | Stage 4 全球支付与权益（合规四件套、主商店复用决策树、DB+Webhook / 无库激活码双模式、Creem + 支付宝参考手册） |
| `overseas-product/product-analytics-indexing` | `gemini` + `codex` + `agents` | Stage 5 三层埋点与搜索收录（生产域名脚本守卫、4 步漏斗与隐私脱敏、GSC / Bing / IndexNow 主动推送） |
| `overseas-product/product-growth-iteration` | `gemini` + `codex` + `agents` | Stage 6 `$0` 冷启动与迭代止损（品类路由、双周搜索词与录屏复盘、45–60 天转向或归档止损铁律） |
| `qa-testing/codebase-design` | `gemini` + `codex` + `agents` | 深模块与测试边界（Seam）架构设计规范：供 `tdd` 与模块重构统一界定接口深度、Seam 与可测试性（来源 `mattpocock/skills`） |
| `qa-testing/tdd` | `gemini` + `codex` + `agents` | 需求驱动测试先行（Red-Green-Refactor）：锁定公共接口边界 Seams，禁写同义反复与实现耦合测试（来源 `mattpocock/skills`） |
| `qa-testing/webapp-testing` | `gemini` + `codex` + `agents` | 本地 Web 应用自动化测试与排障工具箱：多服务启停托管（`with_server.py`）与 Playwright DOM/Console 先侦察后断言（来源 `anthropics/skills`） |
| `qa-testing/e2e-testing-patterns` | `gemini` + `codex` + `agents` | 生产级 Playwright / Cypress E2E 回归测试工程规范：Page Object Model、Fixtures 数据隔离与防 Flaky 稳定性治理（来源 `wshobson/agents`） |
| `qa-testing/verification-before-completion` | `gemini` + `codex` + `agents` | 完工与提交前实证门禁：强制当场执行完整验证命令并核验真实退出码与输出后方可宣称完成（来源 `obra/superpowers`） |

## 日常迭代流程

### 1. 修改已有 Skill

直接在 `skills/<category>/<skill-name>/` 下编辑文件即可；由于 Antigravity 通过 `skills.json`（Windows）或软链接（macOS）直连仓库、Codex 等端使用软链接指向仓库目录，修改会立即生效。改完后建议执行校验并提交：

```powershell
.\scripts\validate-skills.ps1
git status
git add -A
git commit -m "feat(collab-dev-workflow): ..."
```

### 2. 新增 Skill

```powershell
# 创建新 Skill 骨架（支持 -Category 指定一级分类目录），并登记到 skills.manifest.json
.\scripts\new-skill.ps1 -Name "my-new-skill" -Category "overseas-product" -Targets @("gemini") -Notes "技能说明"

# 同步到各目标端（更新 ~/.gemini/config/skills.json 并维护其余端的 Junction）
.\scripts\sync-skills.ps1
```

### 3. 同步与检查映射状态

```powershell
# Windows: 查看当前映射状态 / 演练 / 执行同步（-Rules 可单独同步全局常驻底线规则）
.\scripts\sync-skills.ps1 -Status
.\scripts\sync-skills.ps1 -DryRun
.\scripts\sync-skills.ps1
.\scripts\sync-skills.ps1 -Rules
```

```bash
# macOS / Linux: 校验并拍平同步软链接（支持一级分类目录；--rules 同步全局常驻底线规则）
./scripts/sync-skills.sh --status
./scripts/sync-skills.sh --dry-run
./scripts/sync-skills.sh
./scripts/sync-skills.sh --rules
```

## 新机部署 MCPProxy 与上游 MCP（`mcpproxy-setup` 技能）

已将跨平台 MCPProxy 安装与配置能力封装为自包含技能 `skills/tooling/mcpproxy-setup/`（已登记同步至 `gemini` / `codex` / `agents`）：

- **在客户端内直接对话使用（推荐）**：同步技能后，在 Antigravity / Codex / Claude Code 中直接说“帮我初始化 MCPProxy 和我的 MCP”或“检查一下 MCPProxy 状态”，Agent 会先只读体检，**列出完整可选清单（本体、各上游 MCP、开机自启、各客户端）等你勾选后**，再严格按你的选择执行安装与验收。
- **裸机命令行直接执行**（同样支持交互式编号多选或显式传参选择性安装）：
  - Windows：`.\skills\tooling\mcpproxy-setup\scripts\install-mcpproxy.ps1`（支持 `-Status` / `-DryRun` / `-Servers gitee,codegraph` / `-Clients antigravity,codex` / `-NonInteractive`）
  - macOS：`./skills/tooling/mcpproxy-setup/scripts/install-mcpproxy.sh`（支持 `--status` / `--dry-run` / `--servers gitee,codegraph` / `--clients antigravity,codex` / `--install-method tar|brew|cask`）

### 托管的上游 MCP（`skills/tooling/mcpproxy-setup/assets/servers.manifest.json`）

| 名称 | 协议 | 支持平台 | 说明 | 凭据 / 依赖 |
| --- | --- | --- | --- | --- |
| `gitee` | `streamable-http` | Windows / macOS | Gitee 官方 MCP | `gitee_token` / `GITEE_MCP_TOKEN` |
| `openpencil` | `streamable-http` | Windows / macOS | OpenPencil 远程设计 MCP | `openpencil_token` / `OPENPENCIL_MCP_TOKEN` |
| `codegraph` | `stdio` | Windows / macOS | 本地代码图谱索引 | Node.js + 自动 `npm i -g @colbymchenry/codegraph` |
| `cua-driver` | `stdio` | Windows / macOS | 跨平台后台桌面自动化 MCP（`trycua/cua`） | 自动调用官方脚本静默安装独立 Rust 二进制并关闭遥测（macOS 需授辅助功能/录屏权限） |

> 注：公司内部 `twzg-oa-tasks` 等私有 MCP 不纳入仓库托管清单；若本机原配置里已有这些服务器，脚本会原样保留不会覆盖删除。本地凭据可存放在 `~/.mcpproxy/mcp-secrets.local.json`（参考 `skills/tooling/mcpproxy-setup/assets/mcp-secrets.example.json`），严禁提交进 Git。

## 绑定远程仓库（按需执行）

由于部分业务 Skill 可能包含团队内部地址或流程规范，建议优先使用**私有仓库**：

```powershell
git remote add origin <你的远程仓库URL>
git push -u origin main
```
