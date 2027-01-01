# Creem (`creem.io`) + Cloudflare Pages/D1 实操手册

本参考文件作为 `product-payment-mor` 的渐进披露附件，沉淀经一手官方文档核验、对抗 CR 打磨与线上实付验证（`seating.215lab.com` / `venue.215lab.com`）的 **Creem + Cloudflare** 专属细节。

---

## 1. 官方 API 与密钥校验约定

- **API Base URL**：
  - 正式：`https://api.creem.io/v1`（Key 必须匹配 `/^creem_(?!test_)\S+$/`）
  - 测试：`https://test-api.creem.io/v1`（Key 必须匹配 `/^creem_test_\S+$/`）
- **鉴权头**：`x-api-key: <api-key>`（仅限服务端）
- **环境字段（❌ Wrong vs ✅ Right）**：
  ```ts
  // ❌ Wrong: 宽松匹配或接受 "production"，极易把测试 Key 错放进生产
  const isProd = (env.CREEM_ENV || "").toLowerCase().startsWith("prod");

  // ✅ Right: 严格校验 "prod"|"test" + 正向 Key 前缀校验，异常一律 503 fail-closed
  const isProd = env.CREEM_ENV === "prod" && /^creem_(?!test_)\S+$/.test(env.CREEM_API_KEY ?? "");
  const isTest = env.CREEM_ENV === "test" && /^creem_test_\S+$/.test(env.CREEM_API_KEY ?? "");
  ```
- **Webhook 签名头**：`creem-signature`（`HMAC-SHA256` hex，恒定时间比较）。

---

## 2. 复用已认证主商店：5 分钟实时挂载 SOP

> 若品牌 Profile 已提供通过审核的 `215lab`（或其他）主商店 ID，同根域名子站无需再新建商店或重走 KYC。

1. **确认商店与 Live 模式**：
   - 切换至带 Logo 的已认证主商店（避开同名空商店）；
   - 若顶部处于 Test mode，切到 **Live mode**；
   - **DOM 避坑**：Creem 控制台会在隐藏/惰性节点保留 `"Test mode"` 文本，检查时请读**可见可访问性快照（snapshot）**并确认已有线上正式商品可见，而非只查原始 `document.body.innerText`。
2. **新建一次性商品（`prod_...`）**：
   - 模板选「简单产品 / One-time」，设置 USD 金额与描述，税类选择 `Digital goods or service`（税费另计，与主商店现有商品保持一致）。
   - *仅针对 Pattern B 无库激活码模式*：不要设置自定义 Success URL，让 Creem 默认成功页直接展示 License Key 与 Private Note 激活指引。
3. **新建站点专属 Webhook**：
   - URL：`https://<subname>.<domain>/api/webhooks/creem`；
   - 事件仅勾选最小集合：`checkout.completed`、`refund.created`、`dispute.created`；
   - 切勿修改或删除兄弟站的 Webhook；点击「显示」读取 `whsec_...` 并直接写入权限 `0600` 的临时 JSON（**禁打印到终端/聊天**）。
   - **共享主商店广播避坑（实踩必守）**：Creem 会把同商店内**所有商品**的事件广播到商店下全部已启用 Webhook。切忌对 `product !== env.CREEM_PRODUCT_ID` 直接返回 `400`（会把兄弟站失败率拉到 `100%` 并触发重试告警）：
     - 在验签、`mode`（含 `checkout.mode`）及事件去重后，严格解析 `object.product` / `order.product` / `transaction.product` / `checkout.product`；
     - 任一非空字段损坏（空串/空白/非字符串）或存在双向产品 ID 冲突 → 返回 `400 INVALID_PRODUCT` 且**不写入 `webhook_events`**（防误消费本产品撤权）；
     - 归属明确且一致的兄弟产品 → 幂等落库 `webhook_events`（零业务表修改）并返回 **`200 { ok: true, ignored: "other_product" }`**；
     - 真正缺失 `product` 时保持各自原校验（`checkout.completed` 返回 `400`，`refund/dispute` 保守撤权或按 `422` 校验）。
     - 若修复前已有历史失败计数，上线后在 Creem Webhook 详情页点一次 **「重置健康状态」** 清零统计。
4. **新建站点专属 Live API Key**：
   - 命名 `<project>-prod`，校验不以 `creem_test_` 开头；切勿轮换兄弟站密钥。
5. **写入 Cloudflare Pages 并重部署**：
   ```bash
   # secrets JSON 仅含 CREEM_API_KEY / CREEM_WEBHOOK_SECRET / CREEM_ENV=prod / CREEM_PRODUCT_ID
   npx wrangler pages secret bulk <0600-json> --project-name <project>
   rm -f <0600-json>
   # 必须重新部署一次，Pages Functions 才会绑定新密文（构建时记得保留 VITE_*/NEXT_PUBLIC_*！）
   npx wrangler pages deploy dist --project-name <project> --branch main
   ```
   - `wrangler pages secret bulk` 会干净覆盖旧的 `plain_text` 变量（如旧测试商品 ID）。

---

## 3. Pattern A（D1 账号绑定）与 Pattern B（无库激活码）要点

### Pattern A（默认首选 · Auth + D1）
- 核心端点：`POST /api/checkout`、`POST /api/checkout/confirm`、`POST /api/webhooks/creem`。
- 建单调 `POST {apiBase}/checkouts`，传 `product_id`、`request_id`、`success_url`、`customer: { email }`、`metadata: { user_id, email }`；返回 URL 校验 `https://`。
- 上游超时/网络抖动落 `ambiguous` 态，禁止盲目重下造成双扣；延迟 Webhook 到账自动解锁并置 `completed`。
- **Cloudflare D1 查询避坑**：SQLite 对 6 个及以上 `UNION ALL` 会报 `too many terms in compound SELECT`，审计多表行数时改用单行标量子查询：
  ```sql
  SELECT (SELECT COUNT(*) FROM users) AS users,
         (SELECT COUNT(*) FROM entitlements) AS entitlements,
         (SELECT COUNT(*) FROM webhook_events) AS webhooks;
  ```

### Pattern B（纯静态零数据库）
- 仅部署一个窄函数 `functions/api/verify-license.ts`，严禁放全站 `functions/_middleware.ts`。
- 对接 `/v1/licenses/activate`、`/v1/licenses/validate`、`/v1/licenses/deactivate`；必须校验 `upstream.status === 200`、`data.status === "active"`、`data.product_id === CREEM_PRODUCT_ID`、`data.mode` 匹配及 `expires_at`（非空必可解析且大于当前时间）。
- 用 Web Crypto `HMAC-SHA256`（密钥由 `${CREEM_API_KEY}:${CREEM_PRODUCT_ID}` 派生）签发 `action: "verify-session"` 令牌（上限 30 天），不向前端透传上游原始报错文本。
- 客户端用 `requestSeqRef` + `AbortController` 防并发竞态；临时错误（429/5xx/超时）保留 `instanceId` 元数据，仅显式“释放设备”或“本机忘记”时清空。
- 激活输入框用 `type="password"`、`autoComplete="off"`、`spellCheck={false}` 与 `data-clarity-mask="true"`。

---

## 4. 全球买家支付方式、结算与通知避坑

- **全球覆盖与税务**：支持全球 190+ 国家/地区买家付款；Creem 作为 MoR 自动处理美国各州 Sales Tax、欧盟/英国 VAT 与企业税号发票；**Alipay（支付宝）仅支持一次性买断商品**（订阅不支持），买家结账国家选 China 即可见。
- **拒付费用**：拒付/早期争议警报每笔收 **$25 USD/EUR**，而主动全额退款 Creem 不额外收手续费（仅不退原始通道费）。
- **中国大陆个人收款（Paysway Alipay CNY）避坑**：
  - 结算规则：最低打款 `$50`，每月 1 日与 15 日周期，约 7–12 天风控冻结期；支持支付宝（CNY，单笔上限 `50,000 CNY`）、USDC Polygon（2%）、银行电汇（`$7` 或 1%）。
  - **表单校验 3 个高频坑**：
    1. 默认币种列表中顶部多为 EUR/USD，需滚动/搜索切换为 **`Yuan Renminbi (CNY)`** 才会出现 **`Alipay`** 方式；
    2. 收款人姓名必须填**英文拼音**（如 `Zhang San`），填中文会报错提示非法字符；
    3. 中国大陆手机号作为 Alipay ID 时必须带 **`86-` 前缀**（格式 `86-<11-digit-mobile>`）。
- **实时收款通知**：官方 **Creem** 手机 App（iOS/Android）提供实时付款/退款/打款锁屏推送；如需团队群播报，可在 `/api/webhooks/creem` 验签入库后异步发送飞书/Slack 卡片消息。
