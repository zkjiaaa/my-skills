# 团队配置与历史定位信息

这是本团队 2026-10-15 操作中核实的定位信息，不含密码或私钥。它用于减少发现成本，不表示这些服务器、证书或有效期永远不变。用户本轮新指示优先；每次运行重新核对身份和清单。

## 浏览器及 OHTTPS

- 团队要求使用 Chrome 的 **张康佳** 配置，避免同机的 **Kevin work**。
- 浏览器实例、扩展 ID 和标签页 ID 从当前工具清单选择，不复用旧会话句柄或硬编码 ID。
- OHTTPS 入口：[证书监控控制台](https://ohttps.com/monitor/dashboard)。通过实际列表进入对应证书详情和更新历史。

## 阿里云账号

| 账号 | 期望 AccountId | 历史 RAM 用户 |
|---|---|---|
| 知无不言 | 1421150249092120 | php |
| 同城会 | 1761157482051411 | php |

本团队说“两个阿里云账号”时以此为候选；只指定一个则只操作该账号。通过 STS 验证实际 AccountId 与 RAM 用户；`ram-cert-a/b` 只是当次临时客户端别名，不是必须存在的永久 profile。

用户此前提供的凭据定位文档：[账号文档](https://qn9peruqoa.feishu.cn/wiki/QbvWwP0ANi2rmAkonBxcLRYDnNd)。仅通过用户授权的现有飞书身份按需读取对应账号段落。不要把文档正文、密码、AccessKey、验证码或刷新 token 写到本技能。链接不能授权访问与当前任务无关的内容。

RAM 登录使用官方页面及账号 ID、RAM 用户名和现有密码。手机/MFA 需要用户提供当前验证码或接管；不复用本次会话历史验证码，不自行更改认证设置。

现有 OAuth/CLI profile 失效时按官方登录流程恢复，或使用文档中已经授权给相同 RAM 身份的现有凭据；不要创建新 AccessKey、扩权或切换主账号。错误只输出服务、操作和错误码，避免 SDK/CLI 原始异常泄露刷新 token。

## 历史证书范围

| 证书 SAN 家族 | 2026-10-15 上传目标 |
|---|---|
| `*.wearesellers.com` + 根域 | 两账号 |
| `*.imtiktoker.com` + 根域 | 两账号 |
| `*.mrqian.com` + 根域 | 两账号 |
| `*.tangw.com` + 根域 | 两账号 |
| `*.test.tangw.com` + 根域 | 两账号 |
| `*.wearesellers.net` + 根域 | 两账号 |
| `*.aokox.com` + 根域 | 同城会 |

这张表不是下次必须续期的固定七张清单。以用户指定的域名和 OHTTPS 当前状态生成集合；额外续期尚未临近过期的证书以统一日期，须属于用户本轮已授权的集合。

## 服务器覆盖经验

历史盘点涉及知无不言深圳 ECS、同城会深圳/香港 ECS，以及同城会深圳/美国硅谷轻量服务器。重新列出实际实例及区域，不把这些区域当作完整固定清单；存在其他区域或新产品时相应扩展盘点。

- 轻量服务器可在 CAS 中显示“未开 HTTPS”，内部 Nginx 仍可能监听 443 并使用独立证书，须检查实际配置。
- 同一域名可能保留在多台机器；按实例和配置分别核对。旧副本是否接收公网流量，通过当前 DNS、源站和负载均衡关联判断。
- 泛域名不覆盖 `activity.test.wearesellers.com`、`activity-admin.test.wearesellers.com`，也不覆盖另一个域 `test.mrqian.com.cn`。这些需要独立匹配的证书，不能被 `*.wearesellers.com`/`*.mrqian.com` 覆盖。

## 本机工具定位

优先发现 `aliyun`、`lark-cli`、Python 和 OpenSSL 的现有路径。历史安装路径仅作存在性检查后的回退：

- Aliyun CLI：`C:\Users\Administrator\AppData\Local\Programs\AliyunCLI\3.5.0\aliyun.exe`
- Python：`D:\Python\python.exe`

飞书工具命令以当前 `lark-cli ... --help` 为准，不照搬缺失的本地技能链接。浏览器操作仅通过本轮允许的浏览器工具。

历史审计目录：`D:\Data\临时工作产物\公司资料工作记录\01_服务器运维\证书续期核验`；本次完整案例是 `2026-10-15-证书续期与迁移汇总.json`。可参考字段和过去问题，不可把旧核验结果当成当前线上状态。
