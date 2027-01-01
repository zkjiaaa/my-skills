---
name: product-analytics-indexing
description: >-
  Configure hostname-guarded multi-layer analytics (CF/GA4/Clarity),
  privacy-masked 4-step conversion funnels, feedback widgets, and search engine
  indexing (Google Search Console, Bing Webmaster Tools, IndexNow). Use when
  wiring production tracking, fixing preview analytics pollution, or submitting
  URLs to search engines ("配 GA4/Clarity 埋点", "防预览流量污染", "推谷歌/Bing/IndexNow
  收录", "通知搜索引擎收录"). Do NOT use for pre-deploy HTML metadata checks
  (use product-deploy-seo) or cold-start outreach.
metadata:
  author: 215lab
  version: "1.1.0"
compatibility: Requires python3 and curl for scripts/submit_indexnow.py; ego-browser for GSC/Bing/GA4 dashboards.
---

# 三层埋点观测与搜索收录（`product-analytics-indexing` · Stage 5）

## 1. 定位与边界

负责线上真实数据闭环（严防本地/预览域名污染生产报表）与三大主动收录通道（Google、Bing/AI 搜索、IndexNow）。

## 2. Entry Gate

- Stage 3（`product-deploy-seo`）已通过：正式站 `HTTP 200` 无 `noindex`，预览站含 `noindex`；
- 如在品牌工作区，读取 Profile 获取 `analytics_account_id`、`gsc_domain_property` 与 `feedback_widget_url`。

## 3. 核心规则流程

1. **三层互补 + 生产域名守卫**：
   - 无 Cookie 基础 PV/UV（CF Web Analytics）+ 事件漏斗（GA4）+ 会话录屏（Clarity）；
   - **三路脚本均严格限定 `window.location.hostname === "<prod-host>"` 才加载**。
2. **4 步转化漏斗与隐私脱敏**：
   - 固化 `landing → core_action → preview/studio_open → export/purchase_complete`，在 GA4 标为 **Key Events**，在 Clarity 首日建 4 步 Funnel；
   - 所有用户输入与隐私文本节点加 `data-clarity-mask="true"` 并在 `/privacy` 披露；按需挂载 Profile 提供的统一反馈浮窗并设 `data-avoid-selector`。
3. **三大主动收录通道**：
   - **GSC**：提交 `sitemap.xml`（核对发现 URL 数与构建产物一致），为核心 2–3 个支柱页主动请求索引；
   - **Bing Webmaster Tools**（同步喂给 Bing 与 ChatGPT Search）：从 GSC 一键导入并确认 `sitemap.xml` 已提交；未登录时显式 `handOff()`，**严禁静默跳过**；
   - **IndexNow**：确认 `https://<prod-host>/<key>.txt` 返回 `200` 且正文等于 `<key>`，运行：
     ```bash
     python3 ./scripts/submit_indexnow.py <prod-host> <key> <path-to-sitemap.xml>
     ```

## 4. 高频翻车坑（❌ Wrong vs ✅ Right）

### 坑 1：GA4 自定义事件传保留归因字段导致渠道变 `Unassigned`
```ts
// ❌ Wrong: source/medium/campaign/content/term 是 GA4 保留字，会覆盖整次会话归因
gtag("event", "export_pdf", { source: "toolbar", medium: "desktop" });

// ✅ Right: 统一加业务前缀
gtag("event", "export_pdf", { export_source: "toolbar", device_mode: "desktop" });
```

### 坑 2：统计脚本未做正式域名守卫，预览站流量污染生产数据
```ts
// ❌ Wrong: 无条件注入，*.pages.dev 和 localhost 都会上报进生产 GA4/Clarity
loadGtag(GA_ID);

// ✅ Right: 严格锁定生产主机名
if (typeof window !== "undefined" && window.location.hostname === "app.example.com") {
  loadGtag(GA_ID);
}
```

## 5. Exit Gate

逐项回报显式状态（`✅ Done` / `⏸ Needs user login` / `⏭ Skipped`）：
- [ ] 真机访问正式域名实测 3 路统计信标发出且 `tid` 匹配，预览域名零上报。
- [ ] GA4 4 步漏斗无保留字冲突且已标 Key Events；Clarity 脱敏与 Funnel 已就绪。
- [ ] GSC `sitemap.xml` 状态 `Success`、Bing WMT 已同步、IndexNow 返回 `HTTP 200/202`。
