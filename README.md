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

## 绑定远程仓库（按需执行）

由于部分业务 Skill 可能包含团队内部地址或流程规范，建议优先使用**私有仓库**：

```powershell
git remote add origin <你的远程仓库URL>
git push -u origin main
```
