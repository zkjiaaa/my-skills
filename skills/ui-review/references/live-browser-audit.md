# Live Browser Pixel Geometry & Runtime Audit (`ego-browser`)

When reviewing a running web application (prefer a production build over dev-only HMR so CSS bundling and CSP headers match production), load `ego-browser skill` first, then run this configurable geometry & runtime scanner across target routes, viewports, and interactive overlays.

## 1. Configurable Pixel Geometry & Runtime Scanner

Update `CONFIG` for the target application, then execute via `ego-browser nodejs`:

```js
const CONFIG = {
  baseUrl: "http://127.0.0.1:3000",
  routes: [
    ["home", "/"],
    // Add all in-scope routes (dashboards, detail views, auth pages, public portals)
  ],
  viewports: [
    { name: "desktop", width: 1440, height: 900, mobile: false },
    { name: "mobile", width: 390, height: 844, mobile: true },
  ],
  // Set to a root selector (e.g. "body" or "#app") to audit inline style="" attributes on strict-CSP routes
  cspScopeSelector: "body",
  // Optional selectors for intentionally tall interactive cards/tiles to exclude from wrapped-button alerts
  ignoreTallSelectors: [],
  // Thresholds
  maxSingleLineBtnHeight: 44,
  minSiblingGap: 4,
  maxHeightDelta: 4,
  maxCenterYDelta: 3,
};

const task = await createTaskSpace("ui-review-audit");
const page = task.page("p1");

async function scanCurrentView(routeName, viewportName, cfg) {
  return page.evaluate(({ routeName, viewportName, cfg }) => {
    const controls = [
      ...document.querySelectorAll(
        'button, [role="button"], a[class*="btn"], a[class*="button"], input:not([type=hidden]):not([type=checkbox]):not([type=radio]), select'
      ),
    ].filter((el) => {
      const r = el.getBoundingClientRect();
      const cs = getComputedStyle(el);
      return (
        r.width > 0 &&
        r.height > 0 &&
        cs.visibility !== "hidden" &&
        cs.display !== "none" &&
        parseFloat(cs.opacity) > 0
      );
    });

    const issues = [];
    const btnHeights = new Set();

    const getLabel = (el) =>
      (el.textContent || el.getAttribute("placeholder") || el.getAttribute("aria-label") || "")
        .trim()
        .replace(/\s+/g, " ")
        .slice(0, 28);

    const isMultiBlockCard = (el) =>
      el.querySelectorAll("div, p, h1, h2, h3, h4, h5, h6, ul, ol, li, article, section").length > 0;

    const isIgnoredTall = (el) =>
      isMultiBlockCard(el) || cfg.ignoreTallSelectors.some((sel) => el.matches(sel) || el.closest(sel));

    for (const el of controls) {
      const r = el.getBoundingClientRect();
      const cs = getComputedStyle(el);
      const tag = el.tagName.toLowerCase();
      const txt = getLabel(el);
      const isBtn =
        tag === "button" ||
        el.getAttribute("role") === "button" ||
        (tag === "a" && /\b(btn|button)\b/i.test(el.className || ""));

      if (isBtn) {
        const h = Math.round(r.height);
        const w = Math.round(r.width);
        btnHeights.add(h);

        // 1. Horizontal text clipping inside button
        if (el.scrollWidth > el.clientWidth + 2) {
          issues.push({
            type: "TEXT_CLIP",
            txt,
            cls: el.className,
            scrollWidth: el.scrollWidth,
            clientWidth: el.clientWidth,
          });
        }

        // 2. Unintended wrapped / overly tall single-line action button
        if (h > cfg.maxSingleLineBtnHeight && !isIgnoredTall(el)) {
          issues.push({
            type: "TALL_OR_WRAPPED_BTN",
            txt,
            cls: el.className,
            height: h,
            width: w,
          });
        }

        // 3. Cramped horizontal padding on bordered/filled non-icon buttons
        const pl = parseFloat(cs.paddingLeft);
        const pr = parseFloat(cs.paddingRight);
        const hasVisibleBorder =
          parseFloat(cs.borderTopWidth) > 0 &&
          cs.borderTopStyle !== "none" &&
          cs.borderTopColor !== "rgba(0, 0, 0, 0)";
        const hasVisibleBg = cs.backgroundColor !== "rgba(0, 0, 0, 0)" && cs.backgroundColor !== "transparent";
        const isSquareIconBtn = Math.abs(w - h) <= 6 && w <= 36;

        if ((pl < 6 || pr < 6) && (hasVisibleBorder || hasVisibleBg) && !isSquareIconBtn && txt.length > 1) {
          issues.push({
            type: "CRAMPED_BTN_PAD",
            txt,
            cls: el.className,
            paddingLeft: Math.round(pl),
            paddingRight: Math.round(pr),
            height: h,
          });
        }
      }
    }

    // 4. Sibling spacing, height parity & vertical centerline alignment
    const byParent = new Map();
    for (const el of controls) {
      const p = el.parentElement;
      if (!p) continue;
      if (!byParent.has(p)) byParent.set(p, []);
      byParent.get(p).push(el);
    }

    for (const [parent, children] of byParent.entries()) {
      if (children.length < 2) continue;
      const pcs = getComputedStyle(parent);
      const pCls = parent.className || parent.tagName.toLowerCase();
      const rects = children
        .map((el) => ({ el, r: el.getBoundingClientRect(), txt: getLabel(el) }))
        .sort((a, b) => (Math.abs(a.r.top - b.r.top) < 16 ? a.r.left - b.r.left : a.r.top - b.r.top));

      for (let i = 0; i < rects.length - 1; i++) {
        const a = rects[i];
        const b = rects[i + 1];
        const aCy = (a.r.top + a.r.bottom) / 2;
        const bCy = (b.r.top + b.r.bottom) / 2;
        const sameRow = Math.abs(aCy - bCy) < 18;
        if (!sameRow) continue;

        const hGap = Math.round(b.r.left - a.r.right);
        const hDiff = Math.round(Math.abs(a.r.height - b.r.height));
        const cyDiff = Math.round(Math.abs(aCy - bCy));

        if (hGap < cfg.minSiblingGap) {
          issues.push({
            type: "TOUCHING_SIBLINGS",
            parent: pCls,
            gap: hGap,
            a: a.txt,
            b: b.txt,
            parentGap: pcs.gap,
          });
        }
        if (hDiff > cfg.maxHeightDelta && a.r.height < 48 && b.r.height < 48) {
          issues.push({
            type: "HEIGHT_MISMATCH",
            parent: pCls,
            a: `${a.txt}(${Math.round(a.r.height)}px)`,
            b: `${b.txt}(${Math.round(b.r.height)}px)`,
            diff: hDiff,
          });
        }
        if (cyDiff > cfg.maxCenterYDelta) {
          issues.push({
            type: "VERTICAL_MISALIGN",
            parent: pCls,
            a: a.txt,
            b: b.txt,
            cyDiff,
          });
        }
      }
    }

    const overflowX = document.documentElement.scrollWidth > window.innerWidth + 2;
    const inlineStyleCount = cfg.cspScopeSelector
      ? document.querySelectorAll(`${cfg.cspScopeSelector} [style]`).length
      : 0;
    const alerts = [...document.querySelectorAll('[role="alert"]')]
      .map((e) => e.textContent?.trim())
      .filter(Boolean);

    return {
      route: routeName,
      viewport: viewportName,
      overflowX,
      inlineStyleCount,
      btnHeights: [...btnHeights].sort((a, b) => a - b),
      alerts,
      cspViolations: window.__uiReviewCspViolations || [],
      issueCount: issues.length,
      issues,
    };
  }, { routeName, viewportName, cfg });
}

const results = [];
for (const vp of CONFIG.viewports) {
  await page.cdp("Emulation.setDeviceMetricsOverride", {
    width: vp.width,
    height: vp.height,
    deviceScaleFactor: 2,
    mobile: vp.mobile,
  });

  for (const [routeName, routePath] of CONFIG.routes) {
    await page.goto(CONFIG.baseUrl + routePath);
    await page.waitForLoadState("load");
    await page.evaluate(() => {
      window.__uiReviewCspViolations = [];
      window.addEventListener("securitypolicyviolation", (e) => {
        window.__uiReviewCspViolations.push(`${e.violatedDirective}: ${e.blockedURI}`);
      });
    });
    await page.waitForTimeout(450);
    results.push(await scanCurrentView(routeName, vp.name, CONFIG));
  }
}

console.log(JSON.stringify(results, null, 2));
```

## 2. Visual Screenshot & Interactive State Verification

1. **Inspect interactive overlays too**: After scanning initial page loads, open key drawers, modals, dropdowns, and tabs and re-run `scanCurrentView(...)` so hidden/dynamic surfaces are audited as well.
2. **Capture & inspect real screenshots**: Save desktop (`1440×900`) and mobile (`390×844`) PNGs via `page.cdp("Page.captureScreenshot", { format: "png" })` into `<artifactDir>/scratch/` and inspect EVERY PNG with `read_file` (never claim visual polish from DOM metrics alone).
3. **Above-the-fold primary CTA check**: On key split/detail/landing views, verify primary CTA buttons satisfy `rect.bottom <= window.innerHeight` without forcing awkward scrolling.
4. **Clean teardown**: Close the temporary task space cleanly when finished:
   ```js
   const task = await useTaskSpace("ui-review-audit");
   await task.finish({ keep: [] });
   ```
