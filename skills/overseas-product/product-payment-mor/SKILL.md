---
name: product-payment-mor
description: >-
  Implement and verify global Merchant-of-Record or payment gateway integration
  (pre-review compliance pages, verified main-store reuse vs new-store KYC,
  account-bound DB/webhook or stateless license unlock, live payment-to-refund
  verification). Use ONLY when actively wiring, configuring, migrating, or
  verifying payments, webhooks, or payouts ("接 Creem 支付", "配置 Webhook/收款",
  "主商店复用", "实付退款闭环"). Do NOT load during early Stage 1 ideation or PRD
  planning before payment implementation begins.
metadata:
  author: 215lab
  version: "1.1.0"
compatibility: Requires curl and bash for scripts/verify-payment-live.sh; Creem/Cloudflare details in references/creem-cloudflare-playbook.md.
---

# 全球支付、合规与权益闭环（`product-payment-mor` · Stage 4）

## 1. 定位与边界

负责变现型产品的全球收款接入（优先 MoR 免多国税务注册），覆盖合规四件套、商店策略、双模式发权架构、密钥激活与真付退款闭环。**纯免费项目跳过；涉及 Creem + Cloudflare Pages/D1 或大陆支付宝结算时，必读 [references/creem-cloudflare-playbook.md](./references/creem-cloudflare-playbook.md)。**

## 2. Entry Gate（先读品牌 Profile！）

- 正式自定义域名已公开可访问（`HTTP 200`，绝不用预览域名提审），价格与退款期已在 `PRD.md` 锁定；
- **动手配商店前，必须先检查品牌 Profile**（优先 `.agents/project-profile.md`，其次当前工作区 `*-site-launch` Skill 如 `215lab-site-launch`），读取已过审主商店 ID（`verified_payment_store_id`）、客服邮箱（`support_email`）与现有兄弟站基线，**防止误建未认证重复空商店**。

## 3. 核心规则流程

1. **前置合规四件套（免登录 `200`，进 `sitemap.xml`）**：
   - `/pricing`（明码标价、币种、买断/订阅、Free vs Pro 对照）；
   - `/terms#refunds`（退款窗口、MoR 账单商户名披露、3 工作日客服 SLA、第三方格式免责声明）；
   - `/privacy`（支付处理方、本地 vs 服务端数据边界与脱敏说明）；
   - 品牌域名客服邮箱（页脚/定价/条款/解锁弹窗与后台一致且真能收信）；全站零 `"coming soon"` 占位词与虚假好评。
2. **商店策略决策树**：
   - **同根品牌矩阵子站** → **优先复用 Profile 中的已过审主商店**（切入 **Live 模式**，新建独立商品 `prod_...` + 独立 Webhook + 独立实时 API Key，绝不改动兄弟站配置，约 5 分钟挂载）；
   - **全新独立根品牌 / 独立法人** → 新建独立商店走站点审核 + KYC/KYB。
3. **双模式技术架构**：
   - **Pattern A（默认 · 有账号与数据库）**：`checkout_attempts` 单活锁 + 服务端查单确认 + 恒定时间 HMAC 验签 Webhook（订阅 `checkout.completed` / `refund.created` / `dispute.created`，幂等去重、退款/争议自动吊销权限）；
   - **Pattern B（零数据库纯静态工具）**：单窄接口 Fail-Closed 校验 + 服务端 HMAC-SHA256 有期限解锁令牌。
4. **密文激活与真付闭环**：
   - 密文经权限 `0600` 临时文件批量上传并**立即删除临时文件**（**绝不把原始 Key/Secret 打印到终端或聊天**）；
   - **必须触发新一次生产部署**使函数运行时绑定新密文（保留构建期公开统计变量）；
   - 从正式站拉起真实收银台确认商品名、金额、归属商户名无误后，交还浏览器给用户完成实付 + 后台退款回收验证。

## 4. Exit Gate（脚本核验 + 人工拍板点 ③）

先执行内置确定性接口探针脚本：
```bash
bash ./scripts/verify-payment-live.sh https://<prod-host> /api/auth/me /api/webhooks/creem
```
- [ ] 脚本全项 `PASS`（`/pricing` `/terms` `/privacy` 均 `200`、就绪接口 `purchaseReady:true`、`POST /api/webhooks/*` 直返 `401` 且**无 `308`/`301` 重定向**）。
- [ ] 正式收银台已拉起并确认金额与主商店名称正确，兄弟站接口回归正常。
- [ ] 用户已完成 **实付 → 数据库自动发权解锁 → 后台全额退款 → Webhook 自动吊销权限** 闭环验收。
