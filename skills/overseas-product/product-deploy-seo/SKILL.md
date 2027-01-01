---
name: product-deploy-seo
description: >-
  Execute production web deployment, preview domain noindex isolation,
  build-time public env preservation (VITE_*/NEXT_PUBLIC_*), DNS/HTTPS checks,
  and launch technical SEO gates (OpenGraph, canonical, hreflang, sitemap,
  JSON-LD). Use when deploying to production or auditing release technical SEO
  ("部署上线", "检查预览域名 noindex", "检查 og:image/canonical/sitemap",
  "本地部署防丢环境变量"). Prefer over generic seo-audit for release/deploy gates.
  Do NOT use for post-launch search submission (use product-analytics-indexing)
  or UI styling edits.
metadata:
  author: 215lab
  version: "1.1.0"
compatibility: Requires curl and bash for scripts/verify-deploy-seo.sh; optional wrangler/DNS CLI.
---

# 生产部署与技术 SEO 门禁（`product-deploy-seo` · Stage 3）

## 1. 定位与边界

负责代码上线部署、预览环境隔离、本地构建防丢公开变量，以及上线前的技术 SEO 硬门禁。具体框架/CLI 细节交由对应平台技能（如 `wrangler` / `cloudflare`），本 Skill 专注**必过发布不变量与高频翻车坑**。

## 2. Entry Gate

- Stage 2（`collab-dev-workflow`）门禁全绿，工作区无脏文件或拟真测试密钥；
- 如在品牌工作区，读取 Profile（优先 `.agents/project-profile.md`，其次 `*-site-launch` Skill）获取 DNS 托管、预览域名模式、公开分析环境变量名与母站双向内链文件清单。

## 3. 部署守卫与技术 SEO 七项门禁

1. **预览域名强制 `noindex` 隔离**：平台默认预览域（`*.pages.dev` / `*.workers.dev` / `*.vercel.app`）必须通过静态响应头（如通配符 `public/_headers`）返回 `X-Robots-Tag: noindex, nofollow`（不用全局中间件烧函数额度）；正式域名严禁含 `noindex`。
2. **本地构建公开环境变量防丢失守卫**：本地执行 `build + deploy` 前，必先拉取线上生产环境配置并显式注入 `VITE_*` / `NEXT_PUBLIC_*`，验证构建产物含有效 ID 后再发布，并立即删除临时配置文件。
3. **DNS 确认**：配置 `CNAME` 前先读取平台真实生成的目标主机名（绝不盲猜），**任何 DNS 修改前必须经用户确认**。
4. **集中构建 OpenGraph**：用统一 helper 生成完整 `openGraph`（含 `1200×630 images`），防子页浅合并丢图。
5. **Canonical + 多语言 `hreflang` + `sitemap.xml`**：全公开路由自引用 `canonical` + `x-default` + 全语种互指；`sitemap.xml` 精确剔除 404/回调页/后台页。
6. **JSON-LD 与反 AI 薄页**：配齐 `WebApplication` / `FAQPage` / `HowTo` / `BreadcrumbList`；严禁批量生成空洞 AI SEO 水文，每个长尾页须自带首屏可用工具或原生本土预设。
7. **双向矩阵内链与文案润色**：母站作品页与子站页脚双向互链（见 Profile），对外公开文案经 `humanizer` 去 AI 味。

## 4. 高频翻车坑（❌ Wrong vs ✅ Right）

### 坑 1：子页面局部 `openGraph` 浅合并覆盖掉父布局 `og:image`
```ts
// ❌ Wrong: Next.js 浅合并导致子页 og:image 静默丢失
export const metadata = { openGraph: { title: "Pricing" } };

// ✅ Right: 统一经 buildOpenGraph() 输出完整 images (1200x630)
export const metadata = { openGraph: buildOpenGraph({ title: "Pricing", path: "/pricing" }) };
```

### 坑 2：本地 `build + wrangler pages deploy` 静默抹掉线上 GA4 / Clarity
```bash
# ❌ Wrong: 本地未注入 VITE_*，线上统计被编译成空字符串
pnpm run build && npx wrangler pages deploy dist --project-name my-app --branch main

# ✅ Right: 先拉取生产配置提取公开变量，显式注入并校验 dist/ 后发布，立刻清理临时文件
mkdir -p /tmp/cf-cfg && (cd /tmp/cf-cfg && npx wrangler pages download config my-app --force)
VITE_GA_ID="G-XXXX" VITE_CLARITY_ID="xxxx" pnpm run build
grep -rn "G-XXXX" dist/assets/ && npx wrangler pages deploy dist --project-name my-app --branch main
rm -rf /tmp/cf-cfg
```

## 5. Exit Gate（运行确定性一键脚本）

执行内置验收脚本确认全部必过项为 `PASS`：
```bash
bash ./scripts/verify-deploy-seo.sh https://<prod-host> https://<preview-host>
```
- [ ] 脚本全部必查项 `PASS`（正式站 `200` 且无 `noindex`、预览站 `noindex`、`robots.txt`、`sitemap.xml`、`canonical`、`og:image`、`JSON-LD`）。
- [ ] 营销素材目录（`marketing/`）在 `.gitignore` 中，仓库零临时配置文件残留。
- [ ] 若存在母站 Profile，双向矩阵内链已同步部署 `HTTP 200`。
