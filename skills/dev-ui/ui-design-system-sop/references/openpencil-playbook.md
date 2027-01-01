# OpenPencil Drawing & Visual Self-QA Playbook

## 1. Document & Page Structure
Organize every project's OpenPencil document cleanly across pages:
1. **`v2 · System Preview`** (or final approved style page):
   - `00-Design-System-Header` spanning full width above the screens (monochrome ramp + 6px status dots + button controls).
   - `01-External-View` (`w=1440`, e.g., Client Portal) and `02-Internal-OS` (`w=1440`, e.g., Primary Workspace / Resource Grid) placed side-by-side (`x=0` and `x=1540`).
2. **`v2 · Component Kit`**:
   - First import the 32 W3C tokens via `openpencil__import_design_tokens` (`files: [{ path: "<brand>-tokens/Light.tokens.json", text: "..." }]`).
   - `00-Foundations-Tokens` (`w=1600`, `x=0, y=0`): Surface/color tokens with exact CSS variable names (`--bg-canvas` etc.), typography scale, spacing/radius/stroke rules.
   - `01-Atomic-Components` (`w=1600`, `x=0, y=400`): 2×3 hairline grid of 6 atoms with complete state matrices (`Default / Hover / Focus Ring / Disabled / Error`).
   - `02-Composite-Components` (`w=1600`, `x=1680, y=0`): 6 domain composite components (`AppSidebar`, `DataGrid` row states + Empty state, `InspectorDrawer` header, `Diff/Callout`, `Sticky DecisionBar + UndoToast`, `Dialog Modal`).

## 2. Critical OpenPencil JSX Authoring Rules (Avoid Known Pitfalls!)
1. **Never use bare `<Frame w={120}>` inside a `flex="row"` table row**:
   - OpenPencil assigns default `h=100` to non-flex frames, stretching every table row to 120px with top-aligned pills!
   - Always write `<Frame flex="row" w={120} h="hug" items="center">` for cell wrappers.
2. **Always add `w="fill"` on multi-line wrapping `<Text>` inside fixed-width drawers/cards**:
   - Without `w="fill"`, long text overflows or clips at the right edge.
3. **Avoid missing-glyph Unicode characters in `Noto Sans SC`**:
   - Characters like `▾` render as a missing-glyph box `☒`. Use ASCII/standard arrows (`↓`, `↗`, `←`, `→`, `×`) verified in `Noto Sans SC` / `Inter` / `Noto Sans Mono`.
4. **Always add `w="fill"` on nested `<Frame flex="col">` wrappers** if a child row uses `justify="between"` — otherwise the child collapses to hug-width and `justify="between"` won't push right-aligned elements flush-right.
5. **Sidebar search placeholder breathing room**: Keep search placeholder concise (e.g. `搜索 / 查重…`, `size={11..12}`) with `gap={8}` so it never crowds `⌘K`.

## 3. Mandatory Visual Verification Loop (Never Skip!)
After every `openpencil__render`:
1. Call `openpencil__zoom_to_fit` on the top-level frames of the active page.
2. Call `openpencil__export_image` (`format: "PNG"`, `maxEdge: 1440..1600`) on EVERY top-level board.
3. Inspect EVERY exported PNG via `read_file` with brutal designer eyes:
   - Check for clipped characters, overflowing rows, vertical alignment inside table rows, glyph boxes, and gutter balance.
   - Fix any visual defect via `openpencil__render` with `replace_id` on the affected sub-frame and re-verify with `export_image` + `read_file` **before** showing the user.
