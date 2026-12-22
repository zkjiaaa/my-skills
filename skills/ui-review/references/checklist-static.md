# 7-Dimension Static UI Review Checklist

Use this framework- and design-system-agnostic checklist during every static UI Review pass. Cite exact `file:line` evidence for every violation.

## 1. Layout, Spacing & Control Rhythm
- [ ] **No undefined layout containers**: Every class or wrapper grouping interactive controls (toolbars, filter bars, tab strips, action columns, modal/drawer footers) defines an explicit `display: flex | grid` layout and spacing (`gap >= 6px`, or `>= 4px` inside compact segmented controls).
- [ ] **Sibling height parity per row**: Adjacent buttons, text inputs, and selects in the same horizontal bar share a consistent height (height delta `<= 2px` preferred, flag if `> 4px`) and align cleanly along their vertical centerline.
- [ ] **No unintended button wrapping**: Standard single-line action buttons declare `white-space: nowrap; flex-shrink: 0;` so narrow columns or responsive toolbars do not wrap labels onto two cramped lines.
- [ ] **No base-rule cascade leakage**: Broad element selectors (e.g., global `button { min-height: ...; white-space: nowrap; justify-content: center; }`) MUST NOT inadvertently distort:
  - Compact, icon-only, or close buttons that require smaller fixed dimensions
  - Multi-line clickable cards or list items (must allow `min-height: 0; white-space: normal; overflow-wrap: anywhere;`)
  - Inline/link-style table-cell triggers (must preserve left alignment, wrapping, and borderless geometry).
- [ ] **Dynamic label overflow protection**: Controls containing user-generated or variable-length labels (project names, usernames, file names) apply `min-width: 0`, `max-width`, and `overflow: hidden; text-overflow: ellipsis;` instead of blowing out parent containers.

## 2. CSS Cascade, Architecture & Responsive Behavior
- [ ] **Clean cascade & reset isolation**: When combining a utility framework (e.g., Tailwind Preflight) with custom or legacy stylesheets, verify explicit `@layer` ordering so resets do not silently clobber headings, form controls, buttons, or utility classes.
- [ ] **Synchronized responsive breakpoints**: Coupled layout rules (such as hiding a desktop sidebar and revealing a mobile drawer/menu trigger) use the exact same breakpoint across all stylesheets, with no dead gap where neither or both appear.
- [ ] **Mobile selector specificity**: Overrides inside `@media (max-width: ...)` match or exceed desktop selector specificity; flex/grid wrappers inside narrow viewports set `min-width: 0; max-width: 100%;` to prevent horizontal overflow.
- [ ] **Compact vertical padding sanity**: Fixed-height compact controls (`28px–32px`) use horizontal padding + flex centering (`padding: 0 <x>`) rather than large vertical padding that clips glyph ascenders/descenders.
- [ ] **Sticky positioning integrity**: No ancestor of a `position: sticky` header, toolbar, or side inspector sets `overflow: hidden` or `overflow: auto` unintentionally (use `overflow: clip` when clipping corners/shadows without breaking sticky).
- [ ] **Scrollable strips without scrollbar artifacts**: Horizontally scrollable tab bars or pill rows set `overflow-x: auto; overflow-y: hidden;`, prevent item shrinking (`flex: 0 0 auto`), and avoid negative bottom margins that trigger spurious vertical scrollbars (prefer `box-shadow: inset 0 -2px 0` for active underlines).
- [ ] **Bounded scroll containers & resizable inputs**: Flex drawer/modal bodies set `min-height: 0; flex: 1; overflow-y: auto;`; footers and resizable `<textarea>` elements cap `max-height` so user resizing cannot clip adjacent buttons or push actions off-screen.

## 3. Visual Consistency & Design-System Discipline
- [ ] **Token adherence (zero off-token drift)**: Colors, spacing, border radii, shadows, and typography follow the project's design tokens rather than stray hardcoded hex/px values from legacy themes.
- [ ] **Zero undefined CSS custom properties**: Every `var(--token)` referenced in CSS or inline bindings resolves to a defined variable (or an intentional fallback).
- [ ] **Visual restraint & hierarchy**: No redundant nested bordered cards ("box-in-box-in-box"), unsystematic color-badge sprawl, gratuitous shadows/gradients, or stray decorative emojis inside structured chrome (unless explicitly part of the brand system).
- [ ] **No duplicated chrome**: Drawers, panels, and modals do not repeat titles, subtitles, or status headers already rendered by their outer shell.
- [ ] **Table & metric alignment**: Alignment utilities (right-aligned numbers, centered actions) apply identically to both `<th>` and `<td>`; inline progress/trend indicators sit cohesively with their metric, and multi-unit/long values wrap cleanly or expose full `title` text without silent truncation.
- [ ] **No dead placeholder chrome**: Navigation menus, toolbars, and footers contain no non-functional stub links or inert buttons without clear disabled semantics.

## 4. Accessibility, Contrast & Keyboard Navigation (WCAG 2.2 AA)
- [ ] **Contrast `>= 4.5:1` for normal text (`>= 3:1` for large text / UI boundaries) across ALL states**:
  - Inspect default, `:hover`, `:active`, selected (`aria-pressed="true"` / `aria-selected="true"`), and disabled states.
  - Watch specifically for hover backgrounds overriding selected dark/accent backgrounds while leaving light text unreadable, muted secondary text on tinted surfaces, and nested count badges inside inverted buttons.
- [ ] **Visible keyboard focus indicators everywhere**:
  - Never suppress `:focus-visible` with a later `:focus { outline: none; }` rule.
  - Dark or inverted surfaces (dark toasts, floating action bars, dark-mode headers) use a high-contrast light focus ring rather than a dark ring that vanishes into the background.
- [ ] **Full keyboard parity**: Clickable `<tr>`, `<li>`, or `<div>` items expose a native `<button>` or `<a>` trigger (never pointer-only click handlers).
- [ ] **Complete ARIA & form semantics**:
  - Tabs: `role="tablist"`, `role="tab"`, `aria-selected`, roving `tabIndex`, arrow/Home/End navigation (ignoring modified shortcuts), linked to `role="tabpanel"` via `id`/`aria-controls`.
  - Controls & forms: `aria-pressed` on toggles, `aria-expanded` + `aria-controls` on disclosures/menus, `aria-label` on icon-only buttons and unlabeled toolbar inputs, explicit `<label htmlFor>` (or wrapping `<label>`) on every form field.
  - Hidden UI: Off-screen or collapsed drawers, docks, and panels are unmounted or marked `hidden`/`inert` so invisible controls cannot receive Tab focus.
  - Overlays: Modals and drawers trap `Tab`/`Shift+Tab` inside the topmost layer and restore focus to the invoking trigger on close.

## 5. Interaction Safety, State & Async Resilience
- [ ] **Stacked-overlay `Escape` isolation**: Global `Escape` listeners on underlying drawers or views bail out when a higher-layer overlay (native `<dialog open>`, modal, command palette, popover) is active.
- [ ] **Keyboard shortcut safety**: Mutating shortcuts (submit, delete, approve/reject) guard against key repeat (`preventDefault()` before `if (event.repeat) return`), respect in-flight pending state, and never act on a different item than the one currently focused/selected.
- [ ] **Stale async callback isolation**: Slow network responses validate request sequence (`requestId`/AbortController) and active entity identity so late responses cannot overwrite newer user edits or hijack selection.
- [ ] **Destructive action safeguards**: Irreversible or high-impact actions (delete, revoke, rotate keys/links, bulk overwrite) require explicit confirmation naming the target entity and disable duplicate triggers or accidental dismissal while in flight.
- [ ] **Complete UI state coverage**: Asynchronous views handle loading, empty, error (with recovery), and partial-failure states gracefully without layout collapse.
- [ ] **Showcase / demo isolation**: Component playgrounds, styleguides, or demo routes use fixture data and local simulated handlers — never live mutation endpoints.

## 6. Frontend Security & Strict CSP Hygiene (When Applicable)
- [ ] **Strict CSP compliance (`style-src 'self'`)**: On routes enforcing strict CSP without `'unsafe-inline'`, verify zero inline `style=` attributes on HTML/JSX elements (prefer semantic elements like `<progress>`, `<dialog>`, CSS classes, or data attributes).
- [ ] **Safe links, HTML & exports**: User-supplied external links allow only safe schemes (`http:`, `https:`, `mailto:`); avoid unsanitized HTML injection; CSV exports neutralize spreadsheet formula prefixes (`=`, `+`, `-`, `@`, `\t`, `\r`).

## 7. Web Interface Guidelines Cross-Check
- [ ] When `web-design-guidelines/references/command.md` is installed locally, cross-check numeric alignment (`font-variant-numeric: tabular-nums`), form `autocomplete` & validation ergonomics, `prefers-reduced-motion` support, explicit media dimensions (CLS prevention), and URL-synced filter/tab state.
