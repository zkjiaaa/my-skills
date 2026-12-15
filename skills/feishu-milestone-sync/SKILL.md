---
name: feishu-milestone-sync
description: >-
  Drafts and sends concise, scannable milestone and requirement sync messages
  (optionally paired with a high-DPI swimlane roadmap PNG) to Feishu group chats
  via lark-cli after OA scheduling or task creation. Use when syncing new or
  updated OA milestones, requirements, or iteration schedules to a Feishu group
  (e.g., MyLevis系统开发), rewriting a noisy group sync message, or exporting a
  milestone panorama image to accompany the post. Do not use for release/version
  changelogs (use version-update-log) or creating OA work items (use
  oa-task-create).
---

# 飞书里程碑与需求精简同步规范

将 OA（`https://activity-admin.wearesellers.com`）新增或调整的里程碑、需求与迭代排期同步至飞书群时，统一遵循「**一图 + 按时间分层极简短文**」规范。

## 一、核心原则与红线

1. **先预览、确认后再发**：默认先输出拟发送群名与 `chat_id`、拟 `@` 名单及完整草稿；未经用户确认，严禁直接发群。
2. **1 项 = 1 行，禁止搬运长正文**：详细背景与清单留在 OA 正文内；群消息每条工作项严格压成 1 行，禁止对单个里程碑堆砌多行说明、长段括号列表或重复解释。
3. **按时间/紧迫度分层，组间留空行**：优先把大家最关心的本周截止项放第一屏，顺序固定为 `【本周截止】→【下周截止】→【占位待定】→【待确认 @对接人】`（无内容则省略该分组）。
4. **短锚链接减少折行**：OA 超链接锚文本仅写 `#单号 短标题`（如 `#3165 分销一期 MVP`），禁止贴裸 URL 或携带冗长副标题的超长链接。
5. **真实 `@` 与幂等发送**：发送前先查群成员 `open_id`，使用 `msg_type: post` 写入 `{"tag":"at","user_id":"ou_..."}` 触发真实提醒（不发纯文本 `@姓名`），并附唯一 `--idempotency-key`。
6. **不擅自撤回历史消息**：补发或重发优化版时，除非用户明确同意，否则不要撤回已发出的旧消息。
7. **禁止用 AI 文生图画中文排期表**：需要配排期图时，一律使用 HTML/CSS 通过 `ego-browser` 渲染为 2 倍高清 PNG（避免错字、乱码或数据幻觉）。

## 二、固定消息模板（精简版）

```text
标题：{项目名} 新增里程碑与需求同步（MM/DD）

引言：{一句话说明来源、工作项类型与当前状态，例：今早 5 项需求均已落 OA（需求｜待评审），详情点单号查看，完整排期见上图：}

【本周截止】
• MM-DD  #单号 短标题（Mxx）— @负责人｜一句话关键结论
• MM-DD  #单号 短标题（Mxx 独立碑）— @负责人｜一句话关键结论

【下周截止】
• MM-DD  #单号 短标题（Mxx 独立碑）— @负责人｜一句话关键结论
• MM-DD  #单号 短标题（Mxx 独立碑·暂定）— @负责人｜一句话关键结论

【占位待定】
• MM-DD  #单号 短标题（Mxx 独立碑）— @负责人｜启动前提或待定说明

【待确认 @对接人】
1. #单号 短标题：{需要对方拍板的具体事项，单句收口}
2. #单号 短标题：{需要对方拍板的具体事项，单句收口}

{可选尾注：1 句排期叠加/冲突反馈提示，无则省去}
```

- 链接格式：`https://activity-admin.wearesellers.com/#/oa/projects?project_id=<project_id>&tab=tasks&task_id=<task_id>`
- `【待确认】` 仅保留尚未敲定、确实需要对方在群里回复的条目；已拍板的结论直接浓缩进对应行末尾的「一句话关键结论」中。
- 行内 `@` 直接落在对应负责人姓名处，避免开头重复刷屏一长排 `@`。

## 三、标准范例

> **MyLevis 新增里程碑与需求同步（12/09 精简版）**
>
> 今早 5 项需求均已落 OA（需求｜待评审），详情点单号查看，完整排期见上图：
>
> **【本周截止】**
> - 12-10  `#3163 招募问卷 Banner`（M90）— @古胜豪｜与大赛盲盒做轮播
> - 12-10  `#3164 展会抽奖 H5`（M90）— @徐逸琳｜后台可设奖品，独立 H5 不随发版
> - 12-11  `#3165 分销一期 MVP`（M92 独立碑）— @古胜豪｜赶 12-15 大会
>
> **【下周截止】**
> - 12-17  `#3167 企业版数据总览看板 V1`（M94 独立碑）— @徐逸琳｜BI/拖拽/AI/手机端后置 V2
> - 12-17  `#3168 模型与 MCP 调用折扣`（M95 独立碑·暂定）— @郭宏府｜不含夜间/订阅折扣
>
> **【占位待定】**
> - 12-31  `#3166 分销二期｜结算提现与统计`（M93 独立碑）— @古胜豪｜视一期参与人数决定是否启动
>
> **【待确认 @潘鹏】**
> 1. #3167 数据总览看板：基于今天原型，确认 M81 #3081 的 V1 指标与页面范围。
> 2. #3168 调用折扣：确认折扣率、起止时间、H10 上限、是否含技能/智能体，及 12-17 是否提前。
>
> 本周同时有 M78 生图与 M83 企业版周迭代（12-10），排期有冲突请直接群里或单内反馈。

## 四、可选：配套全景排期图（HTML → 2× PNG）

当本次同步涉及 **3 个及以上里程碑** 或用户要求出排期图时执行：

1. **信息结构**：按 **周列（如 W1–W5）× 业务泳道** 组织卡片，高亮当前周、关键外部节点（如大会/锁版日）与本次新增项；其余历史待收口/逾期节点压入底部单行摘要条，底部并排放置「核心风险」与「待确认」提示卡。
2. **排版细节**：设置 `html, body { overflow: hidden; }` 去除滚动条；顶部 KPI 卡片加 `white-space: nowrap`；给较长标题列留足宽度，避免单字孤立换行。
3. **高清导出**：使用 `ego-browser`（先按全局规则核对 `ego-browser skill`）通过 `page.cdp("Emulation.setDeviceMetricsOverride", { width, height, deviceScaleFactor: 2, mobile: false })` 测量 `document.body.getBoundingClientRect().height` 后 `page.screenshot({ path })` 输出 PNG；正式文件存放在对应项目资料目录（如 `D:\公司资料\06_项目资料\MyLevis\YYYY-MM-DD_MyLevis里程碑全景排期图.png`）。
4. **目视复核与收尾**：导出后必须用 `read_file` 查看图片，确认无截断、重叠、滚动条与孤字换行；核验完毕后在独立脚本中调用 `task.finish({ keep: [] })` 关闭浏览器会话。

## 五、飞书发送与 Windows 执行 SOP

1. **查询群与成员 `open_id`**：
   - 群列表/检索：`lark-cli im +chat-search --query "<群关键词>"`
   - 成员 ID：`lark-cli im +chat-members-list --chat-id "<chat_id>" --page-all`
2. **用户确认草稿**：在对话中完整列出目标群名、`chat_id`、拟 `@` 人员与按本模板整理的正文；待用户明确放行后再发送。
3. **Windows 安全的 `post` JSON 发送**：
   - 在 Windows PowerShell 5.1 中不要把含中文与双引号的长 JSON 直接拼进命令行；将脚本写成 UTF-8 `.mjs` 文件，并通过 Node `spawnSync` 直接调用 `@larksuite/cli/scripts/run.js`（避免直接 `spawnSync("lark-cli.cmd", ...)` 触发 `EINVAL`）：
     ```js
     spawnSync(process.execPath, [
       "C:\\Users\\Administrator\\AppData\\Roaming\\npm\\node_modules\\@larksuite\\cli\\scripts\\run.js",
       "im", "+messages-send",
       "--as", "user",
       "--chat-id", chatId,
       "--msg-type", "post",
       "--content", JSON.stringify(postContent),
       "--idempotency-key", uniqueKey,
     ], { encoding: "utf8", shell: false });
     ```
   - 段落空行用 `[{"tag":"text","text":""}]` 显式分隔；分组标题加 `"style":["bold"]`。
   - 若同时发排期图，**先发图片、确认 exit code 0 后再发 `post` 文本**；传 `--image` 时将 `spawnSync` 的 `cwd` 设为图片所在目录并仅传相对文件名（不含 `..`）。
4. **回执校验与汇报**：建议首次改结构时先带 `--dry-run` 校验载荷；发送成功后向用户汇报 `create_time`、`message_id`（有图则分两条列出）及是否保留历史消息。
