# Engineering Cascade Isolation, Strict CSP & Designer/PM Audit Checklist

## 1. Brownfield CSS Cascade Isolation (Tailwind CSS v4)
When upgrading an existing app with legacy global stylesheets (`globals.css`), **do NOT** use `@import "tailwindcss";` directly (it injects global Preflight resets that break legacy headings, grids, and forms). Instead use explicit layer ordering + `tw:` prefix:

```css
@layer theme, legacy, components, utilities;

@import "tailwindcss/theme.css" layer(theme) prefix(tw);
@import "tailwindcss/utilities.css" layer(utilities) prefix(tw);
@import "../styles/tokens.css";

@layer legacy {
  /* Existing legacy rules live here during Phase 1,
     then get cleanly re-themed to monochrome Geist tokens in Phase 2. */
}
```

- Scope component-level resets to `:where(.ds-root)` inside `@layer components` in `tokens.css`.
- Keep desktop/mobile breakpoints strictly synchronized between `tokens.css` and `globals.css` (e.g. both `@media (max-width: 940px)`).
- Always define explicit hover rules for pressed/toggle buttons (`button[aria-pressed='true']:enabled:hover { background: #262626; color: #ffffff; }`) so white text never vanishes on `#fafafa` hover.

## 2. Strict CSP Compliance (`style-src 'self'; font-src 'self'`)
For public/client portals with strict Content-Security-Policy:
- **ZERO inline `style={{ ... }}` attributes** across all `components/ui/*`, `components/pr-os/*`, and portal pages (verify via grep before CR!).
- Use native `<progress className="ds-progress" value={v} max={m} />` instead of `style={{ width: pct + '%' }}`.
- Use native `<dialog className="ds-dialog">` instead of runtime style-injecting modal portals.
- Preserve Next.js per-request script nonces (`proxy.ts` / `force-dynamic`) and verify on a **production build** (`pnpm build && next start`), not dev HMR.

## 3. High-Craft Interaction & Safety Invariants
Check every one of these before signing off:
- **Live Demo Isolation**: `/design-system` must NEVER bind live project IDs or call real mutation endpoints; inject pure fixture data + in-memory simulated callbacks covering every UI state.
- **Topmost Overlay Escape Handling**: Custom drawers/modals listening on `window` for `Escape` MUST ignore Escape whenever a higher overlay is open (`document.querySelector('dialog[open], [data-modal-overlay="true"]')`) so closing a modal or `⌘K` palette never discards unsaved drawer edits underneath.
- **Keyboard Shortcut Guard**: Always guard destructive/mutating shortcuts (like `⌘↵` quick approve) with `if (event.repeat) return;` and per-item pending checks so holding a key cannot mass-mutate sequential rows.
- **Mutation Modal Lifecycle**: Prevent dismissing a credential/link modal (close button, backdrop click, AND native `<dialog>` `onCancel`) while a mutation POST is in flight; clear stale telemetry on optimistic updates; key modal by entity ID and sequence GET requests with `AbortController`.
- **Undo Window Protection**: Never block Undo buttons during background GET refreshes; isolate busy state per item; preserve authoritative POST deadlines against delayed GETs; suppress already-undone versions so stale GETs cannot resurrect Undo buttons.

## 4. Real-Browser Designer Visual Audit Rubric (`1440×900` Production Build)
Inspect real rendered pages in `ego-browser` (using `Page.captureScreenshot` + `read_file` + computed style DOM audit across EVERY route):
1. **Above-the-fold usability**: On `1440×900`, the primary action bar (e.g., `DecisionBar` primary CTA) in split/inspector views must be 100% visible above the fold (`rect.bottom <= viewportHeight`).
2. **Single-row toolbars**: `.ds-toolbar .ds-select` and `.ds-toolbar .ds-input` must have compact explicit widths (`width: auto` / `200px`), never `width: 100%` stacking vertically.
3. **Zero scrollbar artifacts**: Underline tab bars must use `overflow-y: hidden; scrollbar-width: none;` and `box-shadow: inset 0 -2px 0` (avoiding negative margins that trigger macOS scrollbars).
4. **Zero duplicate headers**: Inspector drawers must not repeat the title/status block inside the scrollable body.
5. **Inline target progress**: Keep the `3px` monochrome progress bar inside the target metric cell rather than spanning across unrelated columns; allow multi-currency hints to wrap cleanly with full `title` tooltips.
6. **Table alignment**: Column alignment classes (`right` / `center`) must apply identically to both `<th>` and `<td>`.
7. **Zero legacy accent bleed**: Automated computed-style sweep across ALL routes confirming `body` background is `#FFFFFF`, primary buttons are `#111111`, zero old accent colors remain, zero emojis or dead placeholder items exist in navigation, and `scrollWidth <= innerWidth + 2`.

## 5. Product Manager End-to-End Acceptance Checklist
- Every primary and secondary route returns HTTP 200 with zero unhandled `[role="alert"]` errors.
- Every core user flow (auth, create/edit/import, filters/sorting/view toggles, modals/drawers, external portals, exports) works end-to-end with zero dead buttons.
- Public portals emit **0 `securitypolicyviolation` CSP events** and leak **0 internal fields** (emails, private notes, pricing in warehouse portal).
- Always close browser QA cleanly with `task.finish({ keep: [] })`.
