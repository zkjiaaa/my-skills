---
name: ui-design-system-sop
description: >-
  End-to-end UI/UX Design-to-Code SOP for eliminating "AI-template slop" and building a cohesive,
  production-grade monochrome minimalist design system (Midday × Twenty CRM × Vercel Geist benchmark)
  from OpenPencil exploration & W3C Design Tokens to Component Kit, Tailwind v4 cascade-safe engineering,
  /design-system live preview, full-site visual unification, Codex CR, and real-browser Designer + PM audit.
  Use whenever the user asks to upgrade/redesign UI & UX, establish a design style or component library in
  OpenPencil, run a standard UI/UX design-to-code workflow, eliminate AI-generated UI aesthetics, or unify
  an app's visual system across internal pages and external portals.
---

# UI/UX Design-to-Code SOP（去 AI 味设计系统与全站落地流程）

This SOP turns vague UI/UX redesign requests into a repeatable, museum-grade **Design → Tokens → Component Kit → Code → Visual Designer Audit → PM Acceptance** pipeline.

> **Core philosophy**: Never code blindly from a vague prompt, never ship generic "AI SaaS template" aesthetics (nested rounded cards, rainbow pills, 6-box KPI grids, purple-blue gradients), and never declare UI done without inspecting real rendered screenshots and auditing every single route.

## Reference Guides (Read On Demand)

- **Aesthetic Rules, Open-Source Benchmarks & 32 W3C Tokens**: [references/aesthetic-benchmarks-and-tokens.md](./references/aesthetic-benchmarks-and-tokens.md)
- **OpenPencil Drawing & Visual Self-QA Playbook**: [references/openpencil-playbook.md](./references/openpencil-playbook.md)
- **CSS Cascade Isolation, Strict CSP & Designer/PM Audit Checklist**: [references/engineering-and-qa-checklist.md](./references/engineering-and-qa-checklist.md)

---

## Standard 7-Phase SOP

### Phase 0 · Taste Calibration & Anti-AI-Slop Guardrails
1. **Enforce the 5 Anti-AI-Slop Iron Laws** (see [aesthetic-benchmarks-and-tokens.md](./references/aesthetic-benchmarks-and-tokens.md)):
   - **Zero nested cards**: Partition full-bleed canvases with `1px #EAEAEA` hairlines instead of boxes inside boxes.
   - **Zero rainbow pills**: Express statuses exclusively with `6px` semantic dots (`#111111` / `#D97706` / `#16A34A` / `#DC2626`) + neutral text.
   - **Zero gradients or decorative shadows**: Primary CTA is solid `#111111` (hover `#262626`), secondary is `#FFFFFF` + `1px #D4D4D4`, danger is text-only `#B91C1C` on white.
   - **Zero 6-box KPI squares**: Replace with a single horizontal `#FAFAFA` `MetricStrip` divided by `1px` vertical hairlines and an inline `3px` progress bar inside the target cell.
   - **High-density Swiss order**: Establish hierarchy via font weight, ink contrast (`#111111` / `#525252` / `#737373`), whitespace, and `tabular-nums` monospace alignment.
2. **Default aesthetic benchmark**: **Midday × Twenty CRM × Vercel Geist** monochrome minimalism. If the user has not confirmed a taste direction yet, ask **one** concise calibration question (offering this benchmark as `(Recommended)` or inviting 1–2 real reference products).

### Phase 1 · OpenPencil Visual Prototype & W3C Design Tokens
Read [references/openpencil-playbook.md](./references/openpencil-playbook.md) before calling OpenPencil tools.
1. Create/open the project's OpenPencil document and draw **2 flagship `1440px` desktop screens** side-by-side (e.g., primary external/client view + primary internal workspace view) to prove the visual language across both contexts.
2. Import canonical W3C DTCG Design Tokens via `openpencil__import_design_tokens` (`bg.*`, `border.*`, `text.*`, `status.*`, `radius.*`, `space.*`) so OpenPencil Variables and CSS Custom Properties stay **1:1 identical**.
3. **Mandatory Visual QA**: Export every artboard via `openpencil__export_image` and inspect with `read_file`. Fix any clipping, default-height `h=100` wrappers, missing font glyphs, or tight spacing **before** presenting to the user.
4. Present the OpenPencil link and get explicit visual approval on the direction.

### Phase 2 · OpenPencil Component Kit (`Component Kit` Page)
1. Create a dedicated `Component Kit` page in the same OpenPencil document.
2. Draw only the high-frequency **12 core components** with explicit state matrices (`Default / Hover / Focus / Disabled / Error / Empty`):
   - **6 Foundational Atoms**: `Button`, `StatusDot & ReasonChip`, `Input / Search / Filter`, `UnderlineTabs`, `PropertyRow`, `MetricStrip`.
   - **6 Domain Composites**: `AppSidebar`, `DataGrid` (with `2px` left active indicator & empty state), `InspectorDrawer` (with continuous `← Prev / Next →` header), `Diff / Callout Block` (`2px` left hairline, no pastel fill), `Sticky ActionBar + Inverse UndoToast`, `Native Dialog Modal`.
3. Export and visually inspect all Component Kit boards via `openpencil__export_image` + `read_file`, polish any glitches, and get user sign-off.

### Phase 3 · Scope Alignment (`/grill-me`) & Tech Design
1. **Inspect the codebase first** (DB schema, auth/permissions, existing `globals.css`, CSP headers, existing routes/tests) before asking anything.
2. Align via `/grill-me` (**one question at a time**, `(Recommended)` first):
   - Rollout phasing (Recommended: **Phase 1** = engineering foundation + `/design-system` + `AppShell` + highest-value flagship flow; **Phase 2** = full-site legacy CSS & remaining pages unification).
   - Data/functional boundaries and explicit Out-of-Scope items.
   - Collaborative workflow switches (if pairing with `collab-dev-workflow`: Codex independent plan review → coding executor → Codex adversarial CR → browser QA).
3. Write the formal Tech Design doc in `docs/plans/` and run **Codex read-only plan review** until all P0/P1 blockers are resolved.

### Phase 4 · Zero-Collision Engineering Foundation
Read [references/engineering-and-qa-checklist.md](./references/engineering-and-qa-checklist.md) before coding.
1. Install minimal, high-craft primitives: `tailwindcss` + `@tailwindcss/postcss` (v4), `lucide-react` (`1.5px` stroke), `@tanstack/react-table`.
2. Establish **strict CSS cascade isolation** in `globals.css` so existing pages never break during phased migration:
   - Explicit layer order: `@layer theme, legacy, components, utilities;`
   - Import Tailwind v4 **without global Preflight**, using `prefix(tw)` + `tokens.css` (1:1 CSS custom properties).
3. Enforce **strict CSP zero-inline-style hygiene**: ZERO `style={{...}}` in `components/ui/*`, `components/pr-os/*`, and any portal/public page. Use native `<progress>` and `<dialog>`.
4. Build an internal **`/design-system`** live interactive preview page wired **exclusively to pure fixture data and simulated callbacks** (never connect demo modals to live mutation endpoints!).

### Phase 5 · Phased Delivery, Full-Site Unification & Adversarial CR
1. **Phase 1**: Ship `tokens.css` + 12 reusable components + `/design-system` + upgraded monochrome `AppShell`/`AppSidebar` (zero emojis, zero dead placeholder links) + flagship rebuilt page(s).
2. **Phase 2 (Full-Site Visual Unification)**: Re-theme all remaining `@layer legacy` rules, login page, and secondary portals so **zero old accent color, zero rainbow pills, and zero thick rounded card clutter** remain anywhere in the app.
3. Run **Codex Adversarial CR (`--sandbox read-only`)** and resolve all P0/P1 findings (checking keyboard `event.repeat`, topmost-overlay Escape isolation across `<dialog>` and custom modals, optimistic locking, zero inline styles, and responsive breakpoints).
4. Run full host verification: `pnpm typecheck`, full `pnpm test` (including real DB integration tests if configured), `pnpm build` (production bundle), and `git diff --check`.

### Phase 6 · Iterative Designer Visual Audit & PM End-to-End Acceptance
Never stop at unit tests. Boot the **production build** (`next start`, not dev HMR only) and audit in `ego-browser` (load `ego-browser skill` first):
1. **Designer Visual Audit Loop** (repeat edit → build → restart → inspect until 0 visual flaws remain):
   - Capture real `1440×900` screenshots of flagship views and inspect with `read_file`.
   - Check every item on the Designer rubric in [references/engineering-and-qa-checklist.md](./references/engineering-and-qa-checklist.md) (above-the-fold primary CTA, single-row toolbar, zero tab scrollbars, zero duplicate drawer headers, aligned headers/cells, zero legacy color bleed across ALL routes, zero horizontal overflow).
2. **PM Full-Machine Acceptance**:
   - Traverse every internal & external route and verify all core flows, interactive states, nested Escape behavior, empty/error states, and strict CSP `0` violations.
   - Finish cleanly with `task.finish({ keep: [] })`.
3. Present a concise **Designer Review + PM Acceptance Report** with live local URLs and wait for explicit user authorization before any `git commit` or `git push`.
