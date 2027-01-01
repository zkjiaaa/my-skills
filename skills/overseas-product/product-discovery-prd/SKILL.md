---
name: product-discovery-prd
description: >-
  Validate product demand, keyword/SERP winnability, 45-day seasonal lead-time,
  competitor UX pain points, cultural context, and Free-vs-Paid pricing
  boundaries to produce an approved Product Brief and PRD. Use when starting a
  new product idea, checking keyword/market viability, or defining Free vs Paid
  tiers ("找词立项", "竞品痛点拆解", "定价切分", "写立项 PRD"). Do NOT use once
  PRD is locked and implementation coding has started.
metadata:
  author: 215lab
  version: "1.1.0"
compatibility: Works with web search and ego-browser for live SERP/competitor inspection.
---

# 立项调研、定价切分与 PRD（`product-discovery-prd` · Stage 1）

## 1. 定位与边界

在写第一行代码前，用一手搜索与社区证据验证需求真伪、时间窗口、竞品硬伤与商业切分，产出经用户拍板的《文化场景简报》与仓库根 `PRD.md`（模板见 [assets/prd.template.md](./assets/prd.template.md)）。

## 2. Entry Gate

- 用户给出产品方向、候选关键词、痛点或竞品参考；
- 若存在品牌 Profile（优先 `.agents/project-profile.md`，其次工作区 `*-site-launch` Skill），先读取预算铁律、默认退款期与商业偏好。

## 3. 四项 Go / No-Go 立项门禁

1. **可赢需求（Demand & Winnability）**：
   - 先用免费无痕渠道初筛（Google Trends、目标区无痕 SERP、社区热帖），再把有限的关键词查询额度留给入围词；
   - 确认真实搜索量 + 低竞争度，且 **Google 首页已有 2–3 个独立小站**排上去，避开巨头/官方文档 100% 锁死词。
2. **时效窗口提前量（>= 45 天硬门槛）**：
   - 距离单次节日/热点峰值不足 **45 天**，**拒绝立项纯 SEO 新站**；优先常青需求或连续多波峰词簇。
3. **竞品 UX 差评切口**：
   - 拆解 Top 5 竞品与 Reddit / Product Hunt 真实吐槽，锁定可一击打穿的硬伤（强制注册、弹窗广告、移动端错位、满屏水印、排完导出才弹付费墙）；**严禁让 AI 编造伪需求**。
4. **文化与场景简报（防“站长看不懂”）**：
   - 用通俗中文写清：① 目标海外用户与真实使用情境；② 首屏「输入 → 输出」核心差异；③ 主词/长尾词簇与数据依据；④ 商业定位（直接变现 vs 免费导流）。

## 4. 高信任定价与免费边界公式

变现类工具默认遵循以下切分（复杂工具可配合 `/grill-me` 压力测试）：
- **进门明码标价**：首屏/导航提前透明展示免费范围与付费项，绝不在用户干完活导出时搞偷袭付费墙；
- **核心免登录真免费**：打开即用，基础导出（标准 PNG / A4 PDF / CSV）无恶心水印；
- **终态专业交付一次性买断**：将印刷级大图、CAD/BOM、商业署名、扩容云同步划为 `$9–$10` 一次性买断（免去订阅反感，且在 Creem 等 MoR 上天然解锁全球 Alipay）；仅持续产生 API/算力成本时选订阅制。

## 5. Exit Gate（人工拍板点 ①）

- [ ] 四项 Go/No-Go 门禁均附有一手验证依据（未凭中文直译猜词）。
- [ ] 已按 [assets/prd.template.md](./assets/prd.template.md) 锁定 `Non-Goals`、Free vs Paid 边界、4 步漏斗与第 45–60 天止损指标。
- [ ] **用户明确拍板同意《文化场景简报》与 `PRD.md`** 后，方可进入 Stage 2（`collab-dev-workflow`）。
