# my-skills

个人自建 Agent Skills 的唯一源码源（Single Source of Truth），通过 Windows Directory Junction 软链接同步到 Antigravity / `.agents` / Codex 等本机目录，做到**在仓库迭代即生效、版本可追溯、跨设备易复用**。

## 目录结构

```text
my-skills/
├── skills.manifest.json         # Skill 清单与各端目标目录映射
├── skills/                      # 所有自建 Skill 源码
│   └── codex-collab-workflow/
├── scripts/
│   ├── sync-skills.ps1          # 按 manifest 同步 Junction 软链接（支持 -Status / -DryRun）
│   ├── validate-skills.ps1      # 校验 manifest 与每个 Skill 的 SKILL.md frontmatter
│   └── new-skill.ps1            # 新建 Skill 脚手架并自动登记到 manifest
└── templates/
    └── skill-template/          # 新建 Skill 模板
```

## 当前收录的 Skill

| Skill | 同步目标端 | 说明 |
| --- | --- | --- |
| `codex-collab-workflow` | `gemini` (`~/.gemini/config/skills`) | 双模型协作开发与审校工作流（主 Agent + Codex CLI） |

## 日常迭代流程

### 1. 修改已有 Skill

直接在 `skills/<skill-name>/` 下编辑文件即可；由于目标端使用 Junction 软链接指向仓库目录，修改会立即生效。改完后建议执行校验并提交：

```powershell
.\scripts\validate-skills.ps1
git status
git add -A
git commit -m "feat(codex-collab-workflow): ..."
```

### 2. 新增 Skill

```powershell
# 创建新 Skill 骨架，并登记到 skills.manifest.json
.\scripts\new-skill.ps1 -Name "my-new-skill" -Targets @("gemini") -Notes "技能说明"

# 同步软链接到对应目标目录
.\scripts\sync-skills.ps1
```

### 3. 同步与检查软链接状态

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
