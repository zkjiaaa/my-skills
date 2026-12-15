# 阿里云证书及云产品操作

以下为 2026-10-15 已验证的操作路线。调用前查本机 CLI 的产品/API `--help` 或最新官方 SDK 文档，确认参数、版本、Endpoint 和响应结构。接口示例中的 `CertId`、区域和资源标识来自本轮计划，不复用历史数字。

## 通用检查

1. 显式指定已核对的 RAM profile/客户端，先执行 STS `GetCallerIdentity`。
2. CAS `ListUserCertificateOrder` / `ListCloudResources` 等实际可用清单需完整分页；再调用各产品专属接口核对实际绑定。
3. 新证书必须在目标账号内，SAN 覆盖实际主机名，有效期优于旧证书，指纹与来源一致。
4. 写前重新读旧绑定；若与基线不同，查清并发变更，不覆盖未知状态。已经是目标指纹则跳过写入。
5. 写后读取真实产品状态。API 返回接受不等于传播完成；超时先查实际结果，不盲目重试。
6. 请求和响应报告只保留必要字段与 RequestId。凭据和证书私钥仅用于受保护的 SDK/官方上传参数，不输出原始响应。

## CAS 新增上传

API 版本历史为 `2020-04-07`。

- 上传：`UploadUserCertificate`，实际输入是证书链、匹配私钥和唯一名称；通过 SDK 内存参数或受保护参数文件传递。
- 名称在本账号内唯一且不超过 63 字符；长域名可缩短可读部分并保留指纹后缀。当前接口支持 `ClientToken` 时保留本次幂等标识，重试前仍查实际记录。
- 读回：`GetUserCertificateDetail`。普通核验用 `CertFilter=True`；确需部署私钥时才用 `CertFilter=False`，响应仅在内存使用。
- 比较叶子 SHA-256，辅以该 API 返回的 SHA-1、SAN、序列号和真实 NotAfter。记录中 `EndDate` 的 UTC 日期可能与北京时间不同，须解析证书精确时间后统一展示。
- 云端列表只有 SHA-1 时先以来源叶子 SHA-1 筛选候选，再核对可获得的公开证书、SAN、序列号与有效期；规范映射仍记录来源 SHA-256。不要为了全量去重导出所有证书私钥。
- 同指纹查重包含完整分页；另一账号的 CertId 无法直接复用。
- 证书命名不作为已上传的唯一证据。操作结果不明时按目标账号和指纹查找，避免重复记录。
- 不调用删除旧证书接口，也不以修改原记录的方式实现“另存新版”。

官方入口：[UploadUserCertificate](https://help.aliyun.com/zh/ssl-certificate/developer-reference/api-cas-2020-04-07-uploadusercertificate)、[GetUserCertificateDetail](https://help.aliyun.com/zh/ssl-certificate/developer-reference/api-cas-2020-04-07-getusercertificatedetail)。

## CDN / DCDN

| 产品 | 读当前证书 | 切换证书 |
|---|---|---|
| CDN | `DescribeDomainCertificateInfo` | `SetCdnDomainSSLCertificate` |
| DCDN | `DescribeDcdnDomainCertificateInfo` | `SetDcdnDomainSSLCertificate` |

历史版本分别是 `2018-05-10`、`2018-01-15`。使用对应产品接口，不互换服务名。

切换已上传 CAS 证书的已验证参数：`DomainName`、`SSLProtocol=on`、`CertType=cas`、本账号新 `CertId`、实际 `CertRegion`。本次证书位于 `cn-hangzhou`，下次重新核对。

读回必须识别准确 DomainName、证书 ID 和启用状态，再做该域名的公网 TLS 指纹检查。保持原有回源、缓存与 HTTPS 其他参数。

## VOD

历史版本 `2017-03-21`；本次 VOD 控制接口位于 `cn-shanghai`，CAS 证书位于 `cn-hangzhou`，两者不要混淆。

- 读：`DescribeVodDomainCertificateInfo`。
- 写：优先支持 CAS 引用的 `SetVodDomainSSLCertificate`，参数包括 `DomainName`、`SSLProtocol=on`、`CertType=cas`、`CertId`、`CertName`、`CertRegion`。
- **即使某版 help 将 CertName 标为可选，CAS 路线实际可能要求它**；传入读回确认的新证书名称。
- 旧 `SetVodDomainCertificate` 的 PEM 上传路线可能因为已有名称返回 `Certificate.Duplicated`。不要通过重复上传、删除旧证书或随机改名来掩盖接口选择错误。

## ALB

历史版本 `2020-06-16`，Endpoint 和操作使用监听器实际区域。

- `GetListenerAttribute` 核对 ListenerId、LoadBalancerId、HTTPS、端口和默认证书。
- `ListListenerCertificates` 核对默认及扩展/SNI 绑定，处理分页。
- 对本次准备好的默认替换，`UpdateListenerAttribute` 的 `Certificates` 引用完整标识，例如 `<CertId>-<CertRegion>`，先核对支持的 DryRun，再提交并使用幂等 ClientToken。
- 多证书/SNI 监听器需按实际证书角色制定计划，保留其他绑定；不能把返回的证书数组直接缩减为一张。
- 读回监听器与关联列表，确认目标证书为 `Associated`、监听器运行正常，未修改其他属性。瞬时异步结果需等待稳定后判断。
- 分别连接实际可用区 IP，用业务域名作为 SNI 验证 TLS。只验证域名一次不能证明全部负载均衡入口已切换。

## OSS 自定义域名

使用官方 OSS SDK，目标 Endpoint 来自 bucket 所在区域。先 `list_bucket_cname`，按完整域名匹配唯一绑定，记录 `status`、旧 `cert_id` 和指纹。

已验证 Python SDK 路线：

```python
request = oss2.models.PutBucketCnameRequest(
    domain,
    oss2.models.CertInfo(
        cert_id=new_certificate_identifier,
        previous_cert_id=actual_old_certificate_identifier,
    ),
)
bucket.put_bucket_cname(request)
```

`previous_cert_id` 是本次读到的并发变更条件，不是上次报告里猜出的值。不要使用强制覆盖、删除 CNAME、重新绑定域名来跳过阻断。

写后读回域名、证书 ID 与指纹；同时对公共域名和 OSS origin 地址用该自定义域名作为 SNI 做 TLS 验证。API 已显示新证书但节点短时仍返回旧证书时等待传播，不重复写入。

若 CNAME `Blocked` 且更新返回 `NoSuchCnameInRecord`，按[官方 PutCname 错误说明](https://help.aliyun.com/zh/oss/developer-reference/putcname)核实备案状态。官方将此错误定义为“域名未备案”，这是核查当前备案/封禁状态的线索，不能代替当前备案证据；域名注册有效、实名成功、已续费和证书已签发也不能替代 ICP 备案。

停止该域名的重复写操作，继续独立项目，记录原绑定未变、新证书已准备及后续需处理的备案/封禁状态。状态解决后，重新读取旧绑定再续作。

## ESA 与其他产品

CAS/ESA 返回零张自定义证书，只能说明该接口没有返回记录。检查公共 DNS、实际 TLS、ALB/源站及自管 Web 服务。不能推定“没有部署”或对已转到 ECS 的服务声称 ESA 已更新。

对未知产品先发现官方证书更新接口、原资源和证书角色，形成映射并验证其影响范围；没有可靠更新方式时只阻塞该项，不尝试通用字符串替换或删除再建资源。
