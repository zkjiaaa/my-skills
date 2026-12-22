---
name: ui-review
description: >-
  Adversarial, read-only UI, spacing, visual consistency, accessibility, and interaction-safety
  review skill (the UI counterpart to strict Code Review). Framework- and design-system-agnostic;
  works in both offline static mode (e.g., Codex CLI `--sandbox read-only`) and live-browser
  geometry audit mode (`ego-browser` / Playwright), cross-checking bundled `web-design-guidelines`
  rules and outputting a strict `PASS` / `NEEDS_CHANGES` verdict with `P0`/`P1`/`P2` findings
  anchored to exact `file:line` or pixel measurements. Use whenever the user asks for a UI review,
  spacing audit, button/layout check, visual polish critique, accessibility review, or pre-merge
  frontend UI quality gate.
---

# UI Review — Adversarial Interface & Layout Quality Gate

Conduct a rigorous, evidence-backed **UI Review** in the exact discipline of a senior Code Review: strict read-only inspection, zero subjective hand-waving, concrete `file:line` (or measured pixel/DOM) evidence, and an unambiguous **`PASS`** or **`NEEDS_CHANGES`** verdict.

Works across **any web stack** (React, Next.js, Vue, Svelte, Astro, vanilla HTML/CSS, Tailwind, CSS Modules, CSS-in-JS) and **any design system** (light, dark, monochrome, or brand-colored).

## Core Operating Rules

1. **Read-Only by Default**: Do NOT edit source files, run formatters, or commit during a review pass unless the user explicitly switches from review mode to fix mode.
2. **Evidence Over Opinion**: Never write vague remarks like "spacing feels slightly off" or "looks cluttered". Every finding MUST cite an exact `file:line` (and/or live DOM/pixel evidence such as `gap: 0px`, `height: 46px wrapped`, `contrast 3.9:1 < 4.5:1`) plus a concrete, minimal fix.
3. **Judge Against the Project's Own Contract**: Respect the target repository's design tokens, visual direction, and framework conventions. Flag deviations from its own system as well as universal usability, layout, accessibility, and interaction bugs.
4. **Honest Verification Scope**: Explicitly declare whether the review is **static read-only inspection only** or **static + live-browser geometry & screenshot verification**. Never claim "zero visual clipping" or "verified contrast in runtime" from static code alone.
5. **Cross-Check Upstream Guidelines**: If `web-design-guidelines/references/command.md` is installed in the local skills directory (`~/.codex/skills/web-design-guidelines/references/command.md` or `~/.gemini/config/skills/web-design-guidelines/references/command.md`), read it and apply its applicable rules alongside this skill's checklists.

## Reference Modules (Load On Demand)

- **7-Dimension Static UI/CSS/A11y/Interaction Checklist**: [references/checklist-static.md](./references/checklist-static.md)
- **Live Browser Pixel Geometry & Runtime Audit (`ego-browser`)**: [references/live-browser-audit.md](./references/live-browser-audit.md)

---

## Execution Protocol

### Step 1 · Discover Scope & Design Baseline
1. Identify in-scope files from the user's request, `git status` / `git diff`, or specified routes/components.
2. Read the repository's styling & token baseline FIRST (design tokens, theme variables, global CSS, Tailwind/CSS config, and any CSP headers/middleware) so you understand its exact cascade layers, spacing scale, typography, color roles, and breakpoints before auditing individual pages.

### Step 2 · Run Mode A — Static UI & Interaction Audit (Always Run)
Read [references/checklist-static.md](./references/checklist-static.md) and systematically inspect all in-scope stylesheets, templates, and components across all **7 dimensions**:
1. **Layout, Spacing & Control Rhythm** — missing flex/grid gaps, touching controls (`< 4px`), toolbar height mismatches, unintended button text wrapping, global button/input CSS leaking into compact/icon/card/inline triggers, and dynamic text overflow.
2. **CSS Cascade, Architecture & Responsive Behavior** — CSS reset/layer ordering conflicts, mismatched breakpoints between related layout elements, mobile media-query specificity loss, `overflow: hidden` breaking `position: sticky`, scrollbar glitches on horizontal tabs, and clipped scroll regions/footers.
3. **Visual Consistency & Design-System Discipline** — off-token hardcoded colors, undefined CSS custom properties, visual clutter (redundant nested cards, noisy badge overuse, decorative chrome clutter), duplicated drawer/modal headers, table header/cell misalignment, and dead placeholder chrome.
4. **Accessibility, Contrast & Keyboard Navigation (WCAG 2.2 AA)** — text contrast `< 4.5:1` across default/hover/active/inverted states, invisible focus outlines (especially on dark/inverted surfaces or suppressed by `:focus { outline: none }`), pointer-only clickable rows/cards, missing ARIA/label bindings, focusable hidden elements, and missing overlay focus trapping/restoration.
5. **Interaction Safety, State & Async Resilience** — stacked-overlay `Escape` leakage, repeated/conflicting keyboard shortcuts, stale async responses overwriting newer edits or shifting selection, unconfirmed destructive actions, missing loading/empty/error states, and showcase/demo routes hitting live mutation APIs.
6. **Frontend Security & Strict CSP Hygiene** — inline `style=` violations on strict-CSP (`style-src 'self'`) routes, unsafe external URL schemes, unescaped dynamic HTML, and spreadsheet formula-injection in CSV exports (when applicable).
7. **Web Interface Guidelines Cross-Check** — typography (`tabular-nums`, truncation), form semantics (`autocomplete`, validation), `prefers-reduced-motion`, URL-synced filters/state, and image layout stability (CLS).

### Step 3 · Run Mode B — Live Browser Pixel & Visual Audit (When Browser Tools Are Available)
If running with browser automation (e.g., `ego-browser`) against a running build (prefer a production build over dev-only HMR when checking styles/CSP):
1. Run the configurable pixel-geometry & runtime scanner from [references/live-browser-audit.md](./references/live-browser-audit.md) across target routes AND opened drawers/modals at both desktop (`1440×900`) and mobile (`390×844`).
2. Capture full-viewport screenshots of key states and inspect them directly (`read_file`) to evaluate visual hierarchy, breathing room, above-the-fold primary CTA visibility, alignment, and polish.
3. Close any temporary browser task space cleanly when done.

### Step 4 · Classify Severity & Issue Verdict

| Severity | Definition | Blocks `PASS`? |
| :--- | :--- | :---: |
| **`P0` (Critical)** | Unusable screen or broken primary flow; severe overlap hiding primary controls; strict CSP violation breaking render/styles; unsafe URL/XSS defect; or showcase/demo route mutating production data. | **Yes** |
| **`P1` (High)** | Touching/overlapping controls (`gap < 4px`); clipped or unintentionally wrapped action button labels; keyboard/focus conflict causing wrong-item action; stacked `Escape` discarding unsaved edits; unconfirmed destructive action; stale async save overwriting newer input; or keyboard-inaccessible primary modal/drawer. | **Yes** |
| **`P2` (Medium / Polish)** | Toolbar height mismatch (`> 4px`); CSS cascade leakage into secondary variants; mobile media-query specificity bug; WCAG AA contrast failure (`< 4.5:1`); invisible focus ring on dark/inverted surfaces; missing `aria-label`/`aria-pressed`/`htmlFor`; undefined CSS token; off-token color drift; or minor visual rhythm defect. | Optional (blocking when full polish sign-off is requested) |

---

## Required Output Format

```markdown
# UI Review — <Scope / Round N>

**Verdict: `PASS` | `NEEDS_CHANGES`**

**Summary:** `<X> P0 · <Y> P1 · <Z> P2` — 1–2 sentence executive summary.
**Verification scope:** Static read-only inspection only | Static + live browser geometry & screenshot audit (`1440×900`, `390×844`).

## P0 — Critical
(List findings or write "None identified.")

## P1 — Must Fix Before Sign-Off
### P1-01 — <Concise defect title>
- **Location:** `path/to/file.tsx:123–145` (and/or route + measured pixels)
- **Defect:** Exact root cause and user-facing impact.
- **Fix:** Concrete, minimal code/CSS change.

## P2 — UI, Spacing, Contrast & Accessibility
| ID | Location | Finding & Concrete Fix |
|---|---|---|
| **P2-01** | `file:line` | ... |

## Verified Checks
- Layout / spacing / height parity: <summary>
- Contrast / focus / accessibility: <summary>
- Responsive / overflow / CSP (if applicable): <summary>
```

### Multi-Round Re-Review Format (R2+)
When re-reviewing after fixes, start with a **Resolution Table** mapping every prior `P0`/`P1`/`P2` ID to `✅ PASS`, `⚠️ PARTIAL`, `❌ UNRESOLVED`, or `⚠️ REGRESSION`, verified directly against the current source files (never trust a fix summary without reading the code).
