# Aesthetic Benchmarks, Anti-AI-Slop Rules & 32 W3C Tokens

## 1. The 4 AI-Template Clichés to Eliminate
When users say a UI "looks AI-generated" ("AI 味太重"), it is almost always caused by:
1. **Card-in-card nesting (套娃圆角卡片)**: Large `rounded-20` containers holding 6 KPI boxes, holding inner gray metric boxes and pastel callout boxes.
2. **Rainbow pastel pills (彩虹药丸泛滥)**: Saturated green/amber/blue/purple rounded badges on every row, filter bar, and card header.
3. **Uniform 6-column KPI square grid**: Identical white stat boxes slapped across the top of every screen without hierarchy.
4. **Blue-purple gradients & loud buttons**: Generic SaaS gradient CTAs and glowing green row buttons.

## 2. World-Class Open-Source Benchmarks
Recommend and study these real-world monochrome minimalist products before designing:
- **Midday (`midday-ai/midday`)**: Commercial OS aesthetic benchmark — pure white `#FFFFFF`, subtle `#FAFAFA`, `1px #EAEAEA` hairlines, `#111111` primary CTAs, tabular monospace numbers, Inbox & Client Share Views.
- **Twenty (`twentyhq/twenty`)**: Modern open-source CRM — edge-to-edge data grids directly on canvas, `1px` dividers, lightweight filters, clean right-hand slide-over record inspector.
- **Dub (`dubinc/dub`) & Cal.com (`calcom/cal.com`)**: Vercel-inspired external share pages — black-on-white restraint, zero decorative noise, immediate action focus.
- **Plane (`makeplane/plane`)**: Replaces colorful status pills with quiet `6px` semantic dots + neutral text.
- **Vercel Geist Design System (`vercel.com/geist`)**: Canonical monochrome gray ramp, `2px` underline tabs, strict `tabular-nums`.

## 3. Canonical 32 W3C Design Tokens (DTCG Format)
Import this directly into OpenPencil (`openpencil__import_design_tokens`) and map 1:1 to `apps/web/src/styles/tokens.css`:

```json
{
  "bg": {
    "canvas": { "$type": "color", "$value": "#FFFFFF", "$description": "Primary page surface" },
    "subtle": { "$type": "color", "$value": "#FAFAFA", "$description": "Sidebar, table header, metric strip, selected row" },
    "muted": { "$type": "color", "$value": "#F5F5F5", "$description": "Hover surface" },
    "active": { "$type": "color", "$value": "#EFEFEF", "$description": "Active sidebar nav surface" },
    "inverse": { "$type": "color", "$value": "#111111", "$description": "Primary monochrome CTA & toast surface" },
    "inverse-hover": { "$type": "color", "$value": "#262626", "$description": "Primary CTA hover surface" }
  },
  "border": {
    "hairline": { "$type": "color", "$value": "#EAEAEA", "$description": "1px structural divider" },
    "row": { "$type": "color", "$value": "#F0F0F0", "$description": "1px table row divider" },
    "control": { "$type": "color", "$value": "#D4D4D4", "$description": "Default button & input border" },
    "control-hover": { "$type": "color", "$value": "#A3A3A3", "$description": "Hovered input/button border" },
    "focus": { "$type": "color", "$value": "#111111", "$description": "Focus ring, active tab underline, 2px selected row edge" }
  },
  "text": {
    "primary": { "$type": "color", "$value": "#111111", "$description": "Titles, key metrics, primary labels" },
    "secondary": { "$type": "color", "$value": "#525252", "$description": "Body copy, table cell values" },
    "muted": { "$type": "color", "$value": "#737373", "$description": "Metadata, secondary descriptions" },
    "subtle": { "$type": "color", "$value": "#8A8A8A", "$description": "Column headers, timestamps, mono URLs" },
    "placeholder": { "$type": "color", "$value": "#A3A3A3", "$description": "Input placeholder & disabled ink" },
    "inverse": { "$type": "color", "$value": "#FFFFFF", "$description": "Text on inverse #111111 surface" },
    "danger": { "$type": "color", "$value": "#B91C1C", "$description": "Destructive text-only action / error copy" }
  },
  "status": {
    "pending": { "$type": "color", "$value": "#111111", "$description": "6px dot: pending / active" },
    "warning": { "$type": "color", "$value": "#D97706", "$description": "6px dot & 2px left bar: revision / needs info" },
    "success": { "$type": "color", "$value": "#16A34A", "$description": "6px dot: approved / reachable / online" },
    "danger": { "$type": "color", "$value": "#DC2626", "$description": "6px dot: rejected / blocked / danger" }
  },
  "radius": {
    "none": { "$type": "dimension", "$value": "0px" },
    "sm": { "$type": "dimension", "$value": "4px" },
    "md": { "$type": "dimension", "$value": "6px" },
    "lg": { "$type": "dimension", "$value": "8px" }
  },
  "space": {
    "1": { "$type": "dimension", "$value": "4px" },
    "2": { "$type": "dimension", "$value": "8px" },
    "3": { "$type": "dimension", "$value": "12px" },
    "4": { "$type": "dimension", "$value": "16px" },
    "5": { "$type": "dimension", "$value": "20px" },
    "6": { "$type": "dimension", "$value": "24px" }
  }
}
```

## 4. Typography & Icon Discipline
- **UI Sans**: `Inter`, `-apple-system`, `BlinkMacSystemFont`, `'PingFang SC'`, `'Noto Sans SC'`, sans-serif.
- **Numbers / URLs / IDs / Shortcuts**: `ui-monospace`, `SFMono-Regular`, `Menlo`, `'Noto Sans Mono'`, monospace with `font-variant-numeric: tabular-nums`.
- **Icons**: `lucide-react` at `14px–16px`, uniform `strokeWidth={1.5}`. **Zero emojis** in navigation, headers, or toolbars.
