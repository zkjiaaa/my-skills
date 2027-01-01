---
name: product-0to1
description: >-
  Orchestrate a full multi-stage (2+ stages) 0-to-1 product launch from
  discovery/PRD through dev, deploy/SEO, MoR payments, analytics/indexing, and
  cold-start growth. Use ONLY when the user asks to launch a new product
  end-to-end, plan a full 0-to-1 roadmap, or resume multi-stage launch tracking
  ("从 0 到 1 做新站", "规划上线全流程", "立项到上线怎么推进"). Do NOT load for
  a single isolated stage task (such as SEO-only audit, payment-only setup,
  indexing-only, or small code edits) — invoke that single stage skill directly.
metadata:
  author: 215lab
  version: "1.1.0"
compatibility: Requires child stage skills (product-discovery-prd, collab-dev-workflow, product-deploy-seo, product-payment-mor, product-analytics-indexing, product-growth-iteration).
---

# 产品从 0 到 1 总控编排（`product-0to1`）

## 1. 定位与路由边界

本 Skill 仅负责**跨多阶段（>= 2 个阶段）**的立项画像、路径裁剪、可选品牌 Profile 注入、阶段状态持久化与 4 个人工拍板点。**严禁在单阶段任务中加载本总控**，也严禁在早期阶段提前把后期阶段（如 Stage 4 支付）拉进上下文。

| 阶段 | 对应 Skill | 加载时机 |
| :--- | :--- | :--- |
| Stage 1 · 立项与商业切分 | `product-discovery-prd` | 新立项或需定义 Free/Paid 边界时 |
| Stage 2 · 研发与交叉验收 | `collab-dev-workflow` | 复用既有全局 Skill（联动 `collab-ui-workflow` / `ui-review` / `humanizer`） |
| Stage 3 · 部署与技术 SEO | `product-deploy-seo` | 准备生产发布或检查部署/技术 SEO 门禁时 |
| Stage 4 · 全球支付与权益 | `product-payment-mor` | **仅变现项目进入接入阶段时加载；纯免费引流站跳过** |
| Stage 5 · 埋点与搜索收录 | `product-analytics-indexing` | 正式站上线后配统计信标与搜索主动收录时 |
| Stage 6 · 冷启动与迭代止损 | `product-growth-iteration` | 上线收录完成后启动冷启动与双周复盘时 |

## 2. Entry Gate：三维画像与 Profile 发现链

1. **确认三维画像**（用户已给则锁定不重复问）：① 项目形态（独立新站 / 矩阵子站 / SaaS / 内部工具）；② 商业模式（免费引流 / 一次性买断 / 订阅 / 混合）；③ 切入阶段。
2. **显式 Profile 发现优先级链**（按序查找，绝不编造域名/账号/商店 ID）：
   1. 项目根 `.agents/project-profile.md`（纯数据配置优先）；
   2. 当前工作区品牌档案 Skill（如 `.agents/skills/*-site-launch/SKILL.md` 或 `*-profile/SKILL.md`）；
   3. 均无时，按 [assets/profile.template.md](./assets/profile.template.md) 一次性向用户补齐关键参数。
3. **跨会话状态契约（仅多阶段全链路启用）**：
   - 在目标项目建/读 `docs/launch-state.md`（模板见 [assets/launch-state.template.md](./assets/launch-state.template.md)），跨窗口续跑时先读此表，一眼定位当前关卡与已有域名/商品 ID；
   - **单阶段独立任务严禁强迫创建此文件**。

## 3. 动态裁剪与 4 个人工拍板点

- **海外变现工具站**：Stage 1 → 2 → 3 → 4 → 5 → 6
- **免费 SEO 引流站**：Stage 1 → 2 → 3 → *(跳过 Stage 4)* → 5 → 6
- **内部工具**：Stage 1（轻量 PRD）→ 2 → 3（仅部署隔离）→ *(跳过 Stage 4–6)*

仅在 **4 个关键节点暂停交用户拍板**，其余环节自动按门禁推进：
1. **① 立项拍板（Stage 1 末）**：审阅《文化场景简报》与 `PRD.md`，决定做不做、收不收费。
2. **② 草图拍板（Stage 2 编码前）**：审阅离线可交互 HTML 差异对比草图。
3. **③ 真付拍板（Stage 4 末）**：在正式收银台实付 1 笔并后台退款，验证发权/撤权闭环。
4. **④ 外发拍板（Stage 6 前）**：审阅 1v1 外联信与社区帖，用本人账号点发布。

## 4. 硬红线

- **上一关 Exit Gate 未过严禁静默跳关**；严禁把“部署成功”当作“上线完成”。
- **按需逐关加载子 Skill**：在 Stage 1 立项讨论时**只读 `product-discovery-prd` + Profile**，不要提前加载 Stage 3/4/5/6 正文浪费上下文。
- **高风险不可逆动作必先确认**：DNS 变更、正式扣款/退款、删统计资源、对外发帖发信。

## 5. Exit Gate

- [ ] `docs/launch-state.md` 中所有已启用阶段均标记 `✅ Done`（跳过项标 `⏭ Skipped` 并写原因）。
- [ ] 已明确约定第 2 周 GSC 复盘时间与第 45–60 天止损评估日期。
