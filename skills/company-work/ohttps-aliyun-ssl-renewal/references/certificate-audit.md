# 只读证书与 TLS 核验脚本

`scripts/certificate_audit.py` 只读取本地证书/私钥或发起 TLS 握手，不调用云 API，不上传、部署或更改证书。Python 3.10+，依赖现有 `cryptography>=39`；先发现本机运行时，不把历史 Python 路径视为必然存在。

## 检查来源材料

```text
python scripts/certificate_audit.py inspect --cert fullchain.pem --key privkey.pem --domain example.com --domain www.example.com
```

输出叶子指纹、公钥算法/位数/曲线、SAN、序列号、北京时间有效期、私钥公钥匹配和各域名覆盖结果。不会输出 PEM 或私钥。可用 `--expected-sha256` 或 `--expected-sha1` 与已有指纹核对；二者同时指定时均须匹配。

省略 `--key` 时 `privateKeyMatched=null`，不能报告已验证私钥匹配。本地 inspect 检查材料一致性，不验证证书链信任；`certificateChainTrustVerified=false` 须与后续严格 TLS probe 的结论区分。

匹配实际合法 DNS 名称，一层泛域名不覆盖根域或过深子域。材料不匹配、过期、尚未生效、预期域名不覆盖或指纹不匹配均以非零状态退出；只有检查全部通过才退出 0。

## 检查真实入口

```text
python scripts/certificate_audit.py probe --server-name www.example.com --expected-sha256 LEAF_SHA256_HEX
python scripts/certificate_audit.py probe --server-name www.example.com --connect-host 192.0.2.10 --port 443 --expected-sha256 LEAF_SHA256_HEX
```

第二行示例的 IP 为文档用地址，实际使用本次核实的 ALB/服务器/origin 地址。`--connect-host` 可为 IP 或 origin DNS；SNI 和主机名校验始终使用 `--server-name`。未提供 connect-host 则连接 server-name 的公共 DNS。

默认系统信任链 + 主机名验证，脚本不提供忽略验证的选项。错误码、主机名和公开证书元信息可用于诊断；握手失败不能当作指纹匹配成功。可用 `--timeout` 调整单次连接超时，用 `--output <路径>` 保存不含秘密的 JSON。

非法 DNS 名称（如含下划线）在握手前报告 `errorStage=input_validation`、`invalid_dns_name` 和 `verifyCode=null`，并保留目标身份。实际连接/TLS 失败报告 `errorStage=connection_or_tls` 及工具真实返回的错误码；两者均不算线上通过。

探测时必须至少给一个预期指纹，避免“任何受信任证书都算新版”。SHA-256 推荐用于身份判定；SHA-1 用于匹配部分阿里云 API 的既有字段，不用于签名或生成证书。

## 离线自检

```text
python scripts/test_certificate_audit.py
```

测试只生成临时证书材料并使用本地回环 TLS 服务；不连接 OHTTPS、阿里云或公网，不使用团队凭据。
