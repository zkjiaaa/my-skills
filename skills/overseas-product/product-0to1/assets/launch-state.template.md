# Launch State — `<product-name>`

> 仅在走 `product-0to1` 多阶段全链路时维护（保存为项目内 `docs/launch-state.md`）；单阶段任务无需创建。

- **项目画像**：形态（矩阵子站 / 独立站） · 商业模式（一次性买断 / 订阅 / 纯免费） · Profile（`215lab` / 无）
- **正式域名 / 预览域名**：`https://<prod-host>` · `https://<preview-host>`
- **关键 ID**：Creem Product `prod_...` · GA4 `G-...` · Clarity `...` · IndexNow `<key>`
- **复盘日历**：上线日 `YYYY-MM-DD` · 第 2 周复盘 `YYYY-MM-DD` · 第 45–60 天止损评估 `YYYY-MM-DD`

| Stage | Skill | 状态 (`✅`/`🔄`/`⏸`/`⏭`) | 关键产物 / 备注 |
| :--- | :--- | :---: | :--- |
| 1. 立项与定价 | `product-discovery-prd` | `🔄` | `PRD.md`（拍板点 ①） |
| 2. 研发与验收 | `collab-dev-workflow` | `⏳` | 草图（拍板点 ②）· CR `P0=0, P1=0` |
| 3. 部署与 SEO | `product-deploy-seo` | `⏳` | `verify-deploy-seo.sh` PASS |
| 4. 全球支付 | `product-payment-mor` | `⏳` | `verify-payment-live.sh` PASS + 真付退款（拍板点 ③） |
| 5. 埋点与收录 | `product-analytics-indexing` | `⏳` | 3 路信标 + GSC / Bing / IndexNow |
| 6. 冷启动与止损 | `product-growth-iteration` | `⏳` | `marketing/` 套件（拍板点 ④） |
