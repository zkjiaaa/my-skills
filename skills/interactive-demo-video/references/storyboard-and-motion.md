# Storyboard, Motion Choreography & `project.json` Spec

## 1. Proven 5-Act Interactive Structure (60–80s Total)

| Act | Target Duration | Narrative Role | Visual & Motion Pattern |
| --- | --- | --- | --- |
| **Act 1 · Pain → Calm** | `9–12s` | Hook with real daily pain, then reveal the solution | Noisy group chat or cluttered list (messages popping, unread badge jumping) → crisp swoosh & snap transition into clean workspace / 1-on-1 DM |
| **Act 2 · Primary User Flow** | `15–19s` | Show the #1 colleague interaction end-to-end | Smooth camera zoom (`1.35x–1.45x`) onto interactive card → cursor glides & clicks button with ripple → quick reply / preview card → cursor clicks Confirm → button morphs to emerald `✓ Done` |
| **Act 3 · Trust / Guardrails** | `10–14s` | Eliminate colleague anxiety (anti-spam / safety) | Camera pulls back (`1.0x`) + frosted glass blur (`backdrop-filter: blur(10px)`) over the app → 3–4 crisp single-line floating pills pop in on beat |
| **Act 4 · Secondary / Self-Serve Flow** | `13–16s` | Show active user pull / query / creation | Camera pushes into input composer (`1.45x`) → cursor clicks input → character-by-character typewriter with keystroke SFX → click Send → camera pulls back as live structured result card pops in |
| **Act 5 · Manager / Admin + Closing** | `14–18s` | Show oversight / control + clear 1-step CTA | Briefing / overview card → cursor clicks Settings/Control → animated toggle switch snaps ON → clean full-viewport closing slate with single CTA pill |

### Pacing & Copy Guidelines
- Total narration length: **240–290 Chinese characters** at `--rate=+14%` (`zh-CN-XiaoxiaoNeural`) yields **65–76 seconds** with natural breathing room (`lead_in: 0.30–0.60s`, `tail_pad: 0.45–1.15s`).
- Never promise a duration in Act 1 (e.g., "一分钟") that contradicts actual rendered duration; check `timeline.json` before finalizing.
- Keep on-screen text scannable: headings `<= 14` chars, pill tags `<= 8` chars, subtitle clauses `<= 24` chars (single line).

## 2. Camera Rig & Pixel-Locked Cursor Primitives

Wrap the interactive application frame, overlays, `#ripple`, and `#cursor` inside `#camera-rig` (`transform-origin: 960px 520px`), while keeping `.scene-kicker` and `.sub-bar` **outside** `#camera-rig` so they stay rock-steady during zooms.

```js
let _camScale = 1.0;
function setCam(scale, tx, ty) {
  _camScale = scale;
  document.getElementById('camera-rig').style.transform =
    `translate3d(${tx.toFixed(1)}px, ${ty.toFixed(1)}px, 0) scale(${scale.toFixed(4)})`;
}

// Always measure target elements dynamically after layout/camera transform
function centerOf(elId, dx = 0, dy = 0) {
  const el = document.getElementById(elId);
  const rig = document.getElementById('camera-rig');
  if (!el || !rig) return { x: 960, y: 540 };
  const r = el.getBoundingClientRect();
  const rr = rig.getBoundingClientRect();
  return {
    x: (r.left + r.width * 0.5 - rr.left) / _camScale + dx,
    y: (r.top + r.height * 0.5 - rr.top) / _camScale + dy,
  };
}
```

### Visual Pitfalls to Avoid
- **Empty zoomed frames**: When zooming into a bottom input composer (Act 4), pre-populate a realistic welcome/context message above it so the upper viewport isn't blank white.
- **Top-pill overlap**: Place `.scene-kicker` at top-left (`top: 20px; left: 44px`), never centered over the app's search bar.
- **Orphan tag wrapping**: Use `flex-wrap: nowrap` or tune pill padding so lists of 5–7 project/feature tags sit cleanly on one row.
- **Deterministic frames**: Never rely on CSS `animation` or `transition` timers (which drift under screenshot capture). Drive **all** opacity, transforms, typing length, cursor positions, ripples, and toggle states purely from `localT` inside `window.renderFrame(actId, localT, actDur, subtitleText)`.

## 3. `project.json` Configuration Schema

```json
{
  "voice": "zh-CN-XiaoxiaoNeural",
  "rate": "+14%",
  "bgm": {
    "enabled": true,
    "bpm": 104,
    "volume_db": -16
  },
  "acts": [
    {
      "id": "act1_pain",
      "lead_in": 0.60,
      "tail_pad": 0.45,
      "narration": "...",
      "sfx": [
        { "type": "pop", "at_sec": 0.45, "pitch": 0.92, "amp": 0.20, "pan": -0.2 },
        { "type": "whoosh", "at_frac": 0.48, "dur": 0.32, "amp": 0.18 },
        { "type": "chime", "at_frac": 0.54, "amp": 0.16 }
      ]
    },
    {
      "id": "act4_chat",
      "lead_in": 0.35,
      "tail_pad": 0.55,
      "narration": "...",
      "sfx": [
        { "type": "click", "at_frac": 0.09, "amp": 0.24 },
        { "type": "keys", "at_frac": 0.12, "count": 15, "interval": 0.075, "amp": 0.11 },
        { "type": "click", "at_frac": 0.31, "amp": 0.26, "pan": 0.2 },
        { "type": "pop", "at_frac": 0.40, "pitch": 1.05, "amp": 0.24 }
      ]
    }
  ],
  "preview_shots": [
    { "name": "k1_chaos", "act_id": "act1_pain", "frac": 0.30, "subtitle": "..." },
    { "name": "k2_click", "act_id": "act2_followup", "frac": 0.43, "subtitle": "..." }
  ]
}
```

Supported SFX types in `scripts/build_audio_mix.py`:
- `pop`: message/card pop (`pitch`, `amp`, `pan`)
- `click`: tactile mouse click (`amp`, `pan`)
- `keys`: burst of subtle mechanical keystrokes (`count`, `interval`, `amp`, `seed`)
- `whoosh`: soft scene-transition sweep (`dur`, `amp`, `pan`)
- `chime`: warm two-note confirmation chime (`amp`, `pan`)
- `toggle`: crisp UI switch snap (`amp`, `pan`)

Timing fields per SFX event: use either `at_sec` (seconds from act start) or `at_frac` (ratio `0.0–1.0` of act duration).
