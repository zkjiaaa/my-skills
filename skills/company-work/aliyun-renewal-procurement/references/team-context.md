# 团队配置

以下为 2026-09-14 会话中使用的绑定，不含凭据。每次运行核对实际身份和表结构；用户新指示优先。

## 阿里云账号

| 名称 / CLI profile | 期望 STS AccountId |
|---|---|
| 知无不言阿里云 | 1421150249092120 |
| 同城会阿里云 | 1761157482051411 |

“我们账号”未限定时检查这两个已配置账号。名称无法映射时澄清，不将语音误识别永久记为别名。使用 `sts GetCallerIdentity --profile` 验证，ID 不符时暂停该账号，不改默认 profile。

## 飞书目标

- 默认 URL：https://qn9peruqoa.feishu.cn/base/XVFKbfZyeaW7Q5s2ruXcGcg2nIf?table=tblO5uK57UkpQKfr&view=vewpg4NSvG
- Base：`XVFKbfZyeaW7Q5s2ruXcGcg2nIf`
- 采购表：`tblO5uK57UkpQKfr`
- 待采购视图：`vewpg4NSvG`，最近名称 `02｜待采购`，筛选“待采购”或“待确认”。
- 账号关联表：`tblifNDhG7xLZOJF`。
- 知无不言账号记录：`recv3wWiMd33Yo`，展示 `【阿里云】szsud******@gmail.com`，使用前读回确认。同城会账号记录需另行查询，不复用此 ID。

旧表 `YetsbCTnbaJ8XTsSh3lcNEaUn5X / tbliD8dhER5FBoe1` 是复制来源，默认不写入，也不再次复制整表。上述 ID 仅用于定位；字段和视图定义以本次读取为准。用户传入历史字段视图时，仍写同表的当前业务字段。

## 工具和认证

- 优先 `Get-Command aliyun`、`Get-Command lark-cli`。本机已知安装路径 `C:\Users\Administrator\AppData\Local\Programs\AliyunCLI\3.5.0\aliyun.exe`，仅 PATH 未提供且实际存在时使用。
- `lark-base` 当前入口为 `C:\Users\Administrator\.agents\skills\lark-base\SKILL.md`，认证由相邻 `lark-shared` 技能处理。
- 不读取、打印或复制 `.aliyun/config.json`、OAuth token、AccessKey、API Key。身份用 STS 获取，授权通过 CLI 官方流程完成。
- 云市场详情可能含密码或 LicenseCode，只投影业务必要字段，不输出整个响应。解析失败不回显敏感原文。
- Windows JSON 文件使用 UTF-8 without BOM，`--json @相对文件名` 配合明确工作目录。普通中文 JSON 读取显式使用 UTF-8；不要把复杂 JSON 拼入 shell 命令。

## 汇报抬头

默认文本：`@Benjamin  @肖聪聪`。仅作报告文字，不代表解析了飞书用户 ID，也不授权发送或通知。
