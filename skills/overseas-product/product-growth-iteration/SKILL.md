---
name: product-growth-iteration
description: >-
  Plan $0 cold-start distribution matched to product category, execute bi-weekly
  GSC striking-distance (rank 8-25) and session-recording iterations, and
  enforce Day 45-60 pivot-or-sunset decisions. Use after a site is live and
  indexed when planning free launch backlinks/outreach, reviewing 2-week
  search/Clarity data, or deciding whether to pivot or archive ("0 元冷启动外链",
  "双周 GSC 复盘", "流量迭代", "止损归档"). Do NOT use before deployment or for
  isolated UI bug fixes.
metadata:
  author: 215lab
  version: "1.1.0"
compatibility: Works with GSC/GA4/Clarity exports and humanizer skill for outreach copy.
---

# `$0` 冷启动分发、双周迭代与止损（`product-growth-iteration` · Stage 6）

## 1. 定位与边界

**部署上线只算完成 30%。** 负责零广告预算精准获取首批外链与种子用户，并用双周数据飞轮驱动迭代或果断止损。

## 2. Entry Gate

- Stage 3（`product-deploy-seo`）与 Stage 5（`product-analytics-indexing`）已通过；
- 变现项目已通过 Stage 4（`product-payment-mor`），避免导流却无法收款。

## 3. 核心规则流程

### 3.1 按品类路由 `$0` 冷启动（素材存 gitignored `marketing/`）

| 产品品类 | 高 ROI 免费渠道 |
| :--- | :--- |
| **视觉 / 消费 / 打印工具** | **Pinterest**（6–8 张工具实导 `9:16`/`3:4` 高清图带直链）+ **垂直资源页博主 1v1 邮件外联** |
| **开发者 / B2B / SaaS** | **DEV.to / Hashnode**（复用母站工程文章设 `canonical_url`）、**Show HN**、**Indie Hackers**、垂直 **Reddit** |
| **全品类通用** | **Product Hunt**（周二–周四发布）、**AlternativeTo**、**SaaSHub**（默认跳过纯付费目录与垃圾外链） |

- 所有外联信必须读完对方真实文章定制 1v1 切入点，且全部对外文案过 `humanizer` 去 AI 味。

### 3.2 双周数据迭代飞轮（上线第 2 周起）

1. **GSC 潜力词提权**：专筛 **“有曝光、低点击、平均排名第 8–25 名（第 2–3 页）”** 的词，按真实搜索措辞重写 `<title>`/`description`、补微功能/预设/FAQ 并加强内链。
2. **GA4 + 录屏排障**：盯紧 4 步漏斗断层、高频无效点击（Dead Clicks）与移动端低滚动深度，按小波次迭代（代码改动走 `collab-dev-workflow`）。

### 3.3 第 45–60 天止损纪律

完整跑完冷启动后满 **45–60 天**仍近 **0 曝光 / 0 自然点击**：
1. 排查收录报错、关键词意图错配或工具价值过薄；
2. **最多做 1 次聚焦转向**；再观察 **30 天**仍无起色则果断归档下线，清理过期统计与收录资产。

## 4. Exit Gate（人工拍板点 ④）

- [ ] 本地 `marketing/` 冷启动套件完备且确认未被 Git 追踪。
- [ ] 外发文案与 1v1 邮件已交用户审阅/本人账号发布（严禁 Agent 擅自群发/发帖）。
- [ ] 已登记第 2 周复盘日与第 45–60 天止损评估日（多阶段项目同步更新 `docs/launch-state.md`）。
