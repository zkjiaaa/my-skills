# ECS 与轻量服务器内部证书迁移

## 盘点实际部署

核对账号归属、区域、实例 ID、公网 IP、实例运行状态和现有 Cloud Assistant/命令助手在线状态。API 清单需完整分页及覆盖实际区域。没有权限或 Agent 不可用时记录缺口，不擅自安装 Agent、创建 SSH 凭据或扩权。

ECS 可用 `DescribeInstances`、`DescribeCloudAssistantStatus`；轻量应用用 `swas-open ListInstances`。实例 ID、API 服务及单值/数组参数不同，不混用。轻量 CAS 属性“未开 HTTPS”不代表内部没有 Nginx TLS。

通过官方命令助手执行只读清点：实际 443 监听进程、Nginx 路径、加载的配置文件、`server_name`、`listen`、`ssl_certificate` 和 `ssl_certificate_key`。常见二进制是：

```text
/www/server/nginx/sbin/nginx
/usr/local/nginx/sbin/nginx
/usr/sbin/nginx
```

从运行进程和 `nginx -T` 确认实际实例，避免找到另一个已安装但不服务的 Nginx。完整 `nginx -T` 可能含上游凭据或业务参数；仅在服务器内解析，输出本次必要的配置路径和 TLS 摘要，不能原样回显完整配置。

读取公有叶子证书的指纹、有效期和 SAN；不打印私钥。Linux 未安装 Python 时使用现有 shell、awk、OpenSSL，无需为盘点安装软件。老版本 OpenSSL 可能不支持 `x509 -ext`，可在服务器内从 `-text` 仅提取 SAN 行。

## 制定逐配置映射

每项记录：账号、区域、实例、二进制、配置文件、所有 server_name、原证书/私钥路径与叶子指纹、新证书/私钥路径、目标指纹、实际 TLS 端口、核验主机名及回退路径。

- 优先选能覆盖所有业务 DNS 名称的唯一目标，保持当前有效 SAN 覆盖。
- 现有配置中已经存在不受旧证书覆盖的别名，须记录这一事实；新证书不得进一步丢失原有效覆盖。公网验收不能把这些别名忽略后报告“全部通过”。
- HTTP-only 配置不自动开 HTTPS；不在本次证书 SAN 范围内的域名单列。
- 多张 RSA/ECDSA 证书、变量路径、动态证书加载、复合 include 或非 Nginx 服务需要专项映射，不能按一对路径脚本替换。
- 同域名在多实例存在时逐实例检查，兼顾当前 DNS、负载均衡后端及源站关联；不要只处理 DNS 目前指向的一台。

双 RSA/ECDSA 配置先逐对检查证书与私钥，记录各自公钥算法、位数/曲线、SAN、指纹及对应指令；核验脚本会输出这些公开算法字段。为每个现有算法角色找到相应有效新版，保留其他算法和 TLS 设置。全部目标明确且材料准备好后才能按准确指令位置替换；缺少某个算法的对应新版时，不用同一张 RSA 证书填充两对路径，也不悄悄移除 ECDSA。该配置保留为待映射，其他独立配置可继续。

## 安全传输新文件

在旧目录旁创建唯一版本目录，例如 `ohttps-<运行日>-<新CertId>`，原文件不覆盖、不移动、不删除。证书链可以 0644，私钥必须 root 所有且 0600；临时传输和备份目录 0700。先验证目录和目标路径，避免路径越界或符号链接替换。

ECS 优先官方 `SendFile`（确认当前大小限制、Base64 方式、文件 owner/group/mode、`Overwrite=False`），记录 InvokeId 并验证实际文件；`DescribeSendFileResults` 或后续文件存在性/指纹/权限检查可证明已送达。

轻量应用服务器优先官方控制台“命令助手 → 发送文件”或受支持的官方文件传输。参考[轻量服务器上传文件](https://help.aliyun.com/zh/simple-application-server/user-guide/upload-files-to-the-lightweight-application-server)。控制台存在功能不表示公开 `swas-open` 一定提供同名 `SendFile` API；先确认可用能力。

**RunCommand 的命令内容可能进入云端历史，明文私钥和仅 Base64 编码的私钥不能放入命令。** 若现有可靠传输通道不可用，不临时公开 OSS 文件或搭建未授权的下载服务。已有获授权的 SSH/SFTP 可安全使用；需要新凭据/授权时仅阻塞该项并说明。

本次轻量场景曾采用经过核验的加密传输：接收端 root 专属目录生成一次性传输密钥；本地仅内存读取 CAS 私钥，以接收端公钥封装传输秘密并加密材料包；命令历史只含密文，接收端解密、校验包完整性、固定成员名称及文件权限，完成后删除一次性传输私钥、口令和明文包。此路线不是默认要求；仅在现有工具能可靠实现并验证时采用，不能复制未经验证的自制加密片段。

本技能不附带通用 RunCommand 加密传输执行器；上段是历史方案说明，不代表当前已具备传输能力。只有 RunCommand 且没有经过验证的传输实现时，将该实例标记为安全传输待解决，明确报告，保留其他已完成结果。

## 切换引用及回退

对每台服务器串行完成一个完整批次；准备完成、成功读回之前不交错另一项修改：

1. 校验新文件已送达、root/0600、叶子指纹、SAN、有效期、证书与私钥公钥匹配。
2. 原配置 `nginx -t` 必须先通过；失败时先报告原有问题，不把原错误归因于本次变更。
3. 变更前重新核对当前证书指纹、实际引用和配置哈希。保留原证书/私钥哈希，证明旧文件未改。
4. 将原配置完整备份到 root 专属目录。为全部目标准备临时配置，只替换准确的 `ssl_certificate` / `ssl_certificate_key` 值，保留其他内容、权限、owner 和必要安全标签。
5. 临时/备份文件不能被现有 Nginx `include` 通配符加载。使用配置所在文件系统的临时文件进行原子替换；切换前再次验证原配置哈希未变。
6. 记录本次已替换文件。检查整个 Nginx 配置，通过后只进行平滑 reload，不停服重启。若配置检查或 reload 失败，恢复本次已改配置；必要时检查并重新加载原配置，明确回退是否成功。
7. 读回实际引用和新文件指纹，核对旧证书及私钥哈希仍一致，并验证运行中的 TLS；不能只凭 reload 返回码判定生效。

避免盲目的全局 sed 替换；证书路径、配置路径必须来自盘点且经参数安全引用。已有并发变更、版本目录存在但内容不匹配或结果不明时先查明状态，不能无条件覆盖。

## 命令助手结果

| 类型 | 提交 | 查询结果 |
|---|---|---|
| ECS | `ecs RunCommand` | `ecs DescribeInvocationResults` |
| 轻量应用 | `swas-open RunCommand` | `swas-open DescribeInvocationResult` |

本次 ECS 支持 `ContentEncoding=PlainText` 读取输出；轻量结果中的 Output 为 Base64，需要在内存解码。检查 InvocationStatus、ExitCode、实例 ID、输出截断和实际核验标志，不能只检查提交返回 InvokeId。

轻量服务历史 API 版本 `2020-06-01`，公网 Endpoint 为 `swas.<region>.aliyuncs.com`，以[官方接入点](https://help.aliyun.com/zh/simple-application-server/developer-reference/api-swas-open-2020-06-01-endpoint)和当前 SDK 为准。不要根据 ECS API 机械推断轻量参数。
