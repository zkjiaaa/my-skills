---
name: interactive-demo-video
description: >-
  Generates 60–90 second interactive UI product-demo MP4 videos (Feishu/Notion/Linear style)
  with dynamic virtual camera zoom/pan, pixel-locked mouse cursor clicks and ripples, live
  typewriter input, neural Chinese voiceover (edge-tts), sidechain-ducked studio Rhodes BGM,
  synchronized UI micro-SFX, single-line synced subtitles, custom 1080p cover thumbnail, and
  optional Feishu group delivery. Use when the user asks to produce a feature launch video,
  colleague onboarding demo video, or interactive UI walkthrough MP4. Do not use for static
  slide decks, raw screen-recording editing, or static poster images.
---

# Interactive Demo Video

Produce polished **60–80 second 1080p interactive UI product-demo MP4 videos** modeled on Feishu / Notion / Linear launch films — never static "moving PPT" slideshows.

## Prerequisites Check

Before building, confirm local runtime dependencies are available (do not install global packages unnecessarily; `edge-tts` runs ephemerally via `uvx`):

- `ffmpeg` and `ffprobe` on `PATH`
- Python 3.10+ with `playwright` (Chromium installed) and `numpy`
- `uvx` (for `uvx edge-tts`, voice `zh-CN-XiaoxiaoNeural` or `zh-CN-YunxiNeural`; fallback to Windows WinRT `Microsoft Yaoyao` only if offline)
- Local CJK font (`Noto Sans SC` or `Microsoft YaHei UI`)

## Core Quality Rules (Non-Negotiable)

1. **Anti-PPT Rule**: Keep total duration **60–80 seconds**. Open with a 8–12s **Before → After pain point**, then demonstrate real UI interaction (desktop app frame, dynamic camera zoom/pan, cursor glide + click ripple, typewriter typing, real state transitions). Never dump paragraphs on static card walls.
2. **Ground Every Fact First**: Read the actual codebase / release docs / `.env` switches before writing narration so schedules, button labels, permissions, and limits are 100% factual.
3. **Pixel-Locked Cursor**: Always calculate cursor coordinates via `centerOf(elId)` using `getBoundingClientRect()` relative to `#camera-rig` divided by current camera scale — never hardcode pixel coordinates.
4. **No-Overlap Safe Zones**: Anchor context pill top-left (`top: 20px; left: 44px`), keep subtitle pill compact at bottom (`bottom: 26px`), and keep badge/tag rows single-line without orphan wraps.
5. **Pre-Render Visual Gate**: Always run [preview_shots.py](./scripts/preview_shots.py) and visually inspect every click/zoom/overlay frame via `read_file` **before** launching the full multi-worker render.
6. **Deadlock-Free `ffmpeg` Piping**: Never attach `stderr=subprocess.PIPE` while writing frames to `ffmpeg.stdin` on Windows (causes silent pipe-buffer deadlock). Always pass `-nostats -loglevel error` and redirect stderr to a log file (already enforced in [render_video.py](./scripts/render_video.py)).
7. **Studio Audio Balance**: Always pair voiceover with low-passed warm BGM using `sidechaincompress` ducking + synchronized UI micro-SFX, and verify `volumedetect` (`mean_volume` around `-18 ~ -21 dB`, `max_volume <= -1.5 dB`).
8. **Zero Repo Pollution**: Put intermediate build files in the conversation scratch directory (`<ArtifactDir>/scratch/video_build/`) and the final MP4 + cover in `<ArtifactDir>/` (unless the user specifies an explicit output path). Never write temporary video binaries into Git repositories.

## End-to-End Workflow

### Step 1: Design the 5-Act Script & `project.json`

Read [references/storyboard-and-motion.md](./references/storyboard-and-motion.md) for the 5-act structure, narration pacing (`~240–290` Chinese chars at `--rate=+14%` ≈ `65–75s`), camera/cursor choreography, and `project.json` schema (acts, SFX cue timeline, preview shots).

### Step 2: Generate Synced Voiceover & Clause Timings

```powershell
python "<skill_dir>\scripts\gen_voice.py" --config "<workdir>\project.json" --workdir "<workdir>"
```

- Produces per-act `.mp3` + `.srt` and `<workdir>\timeline.json` with exact act durations and single-line Chinese subtitle clauses (`<= 24` chars per cue).
- Verify total duration is within target (`60–80s`) and matches any duration mentioned in narration.

### Step 3: Mix Studio Master Audio (Voice + Ducked BGM + UI SFX)

```powershell
python "<skill_dir>\scripts\build_audio_mix.py" --config "<workdir>\project.json" --workdir "<workdir>"
```

- Synthesizes warm Rhodes/felt-pluck BGM (`Fmaj7 -> Em7 -> Dm9 -> Cmaj9` @ 104 BPM, low-passed at `3.2 kHz`, automatic sidechain ducking under narration) + parameterized UI micro-SFX (`pop`, `click`, `key`, `whoosh`, `chime`, `toggle`) into `<workdir>\master_audio.wav`.
- Check printed `mean_volume` (`-18` to `-21 dB`) and `max_volume` (`<= -1.5 dB`).

### Step 4: Build Interactive Stage HTML & Run Pre-Render Visual QA

Author `<workdir>\stage.html` implementing `window.renderFrame(actId, localT, actDur, subtitleText)` following [references/storyboard-and-motion.md](./references/storyboard-and-motion.md).

Run the 2-second keyframe sampler and inspect **every** preview image with `read_file`:

```powershell
python "<skill_dir>\scripts\preview_shots.py" --config "<workdir>\project.json" --workdir "<workdir>"
```

Confirm before proceeding:
- Cursor tip lands dead-center inside every target button, input box, or toggle switch.
- Context pill and subtitle bar never overlap active UI elements.
- No clipped cards, empty zoomed-in screens, or awkward single-item pill wraps.

### Step 5: Render Full-Motion 1080p MP4 & Run Final Verification

```powershell
python "<skill_dir>\scripts\render_video.py" --workdir "<workdir>" --output "<final.mp4>" --fps 24 --workers 4
```

- Renders all acts in parallel via Playwright Chromium (`1920x1080` JPEG pipe -> H.264), stitches seamlessly, overlays a smooth bottom progress bar, and muxes `<workdir>\master_audio.wav` (`AAC 192k 48kHz`, `+faststart`).
- Automatically runs `ffprobe`, `volumedetect`, and extracts 3 spot-check frames from the final MP4 (`final_qa_1..3.jpg`) — visually inspect them with `read_file` before delivering to the user.

### Step 6: Custom 1080p Cover & Optional Feishu Group Sync

Only when the user asks to share the video to Feishu groups, read [references/feishu-video-delivery.md](./references/feishu-video-delivery.md):
- Render a clean 1080p cover JPG (`--video-cover` is mandatory for Feishu video messages) and inspect it visually.
- Send via `lark-cli im +messages-send --as user --video <rel.mp4> --video-cover <rel.jpg>` using cwd-relative paths and a distinct UUID `--idempotency-key` per group.
- Record delivery receipts if synced alongside a release log.
