# 阿里云只读巡查

先用当前 CLI 的 `--help` / `--cli-section response` 核对参数和响应。示例是已验证入口，不代表所有产品均被覆盖。

```powershell
aliyun sts GetCallerIdentity --profile '知无不言阿里云'
aliyun bssopenapi QueryAvailableInstances --profile '知无不言阿里云' --SubscriptionType Subscription --PageNum 1 --PageSize 300
aliyun domain QueryDomainList --profile '知无不言阿里云' --PageNum 1 --PageSize 100 --OrderKeyType ExpirationDate --OrderByType ASC
```

每个目标账号分别执行。`QueryAvailableInstances` 的实例列表在 `Data.InstanceList.Instance`；按本次响应的总数和分页字段查完，域名同样完成分页。核对退出码和业务成功状态，无数据与请求失败分别处理。

## 时间、区域与资源类型

- 窗口按实际查询时间计算。UTC 转北京时间，带偏移值按其偏移解析；无时区日期先查产品说明，不无条件再加 8 小时。
- 统一列表不限定产品和资源区域后声称全覆盖。CLI 全局 `--region` 与 API `--Region` 资源筛选含义不同；专属产品查询枚举实际资源区域。
- 对发现或用户关注的 ECS、RDS、Redis、云市场订阅、资源包等补专属查询，报告真实覆盖范围。
- 域名以专属列表核对到期和自动续费；与统一列表中的同域名合并为一个候选。
- `RenewStatus` 常见 `AutoRenewal`、`ManualRenewal`、`NotRenewal`，未知状态先补查，不当成手动续费。
- 统一列表可能包含旧短信、商标等条目，结合产品性质和当前状态判断，不只看过期日期。

## 预算核对

1. 用 `<product> --help-search <关键词>` 发现能力，读具体 API 帮助及官方说明后调用。不能凭记忆编写报价 API，也不能根据 Query/Describe 名字推断副作用。
2. 仅用只读详情、报价或价格查询。不为获取价格提交订单。
3. 域名按后缀、溢价属性、账号活动、续费年限核价。不能将 `.cn` 42 元、`.com` 95 元硬编码为未来价格。
4. 账号报价不可得时可用当日官网公开价，注明参考价；活动必须仍有效。历史记录仅作暂估。
5. 云市场软件按实际席位、时长、套餐配置核价，不能把单席位价格当整个实例价格。
6. 不同资源包可能覆盖不同区域和计费项；不能合并余量后声称全部业务都有保障。按量消费和预充值不视为定期续费。

每个账号保留核实身份、查询时间、产品/区域覆盖、分页完成与权限缺口。候选应能说明哪个账号的哪个资源、何时到期、为何需处理；只有旧实例 ID 或历史费用时先列待核实。
