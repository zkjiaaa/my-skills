# Feishu Video Cover & Group Delivery Guide

Use this reference only when the user explicitly requests sending the rendered MP4 to Feishu chats/groups.

## 1. Generate a Clean 1080p Cover Thumbnail (Required)

Feishu's `lark-cli im +messages-send --video` **requires** `--video-cover`. Render a crisp 1920×1080 JPG cover (no subtitle bar) with:
- Clear product/feature title (`OA AI 项目经理 · 1 分钟同事使用指南`)
- 1-line value/scope subtitle
- Subtle play CTA pill (`▶ 点击观看交互实演（01:14）`)

Inspect the cover image via `read_file` before uploading.

## 2. Hard Constraints of `lark-cli im +messages-send --video`

- **CWD-relative paths only**: `lark-cli` rejects absolute paths and `..` segments for `--video` and `--video-cover`. Always `Set-Location` to the directory holding both files first.
- **No mixed content flags**: Do not combine `--video` with `--text` or `--markdown` in the same call.
- **File size**: Keep MP4 comfortably under Feishu's upload ceiling (`<= 20 MB` recommended; `1920x1080 @ 24fps, CRF 18` for 75s is typically `10–16 MB`).
- **Authorized identity & targets**: Confirm target `chat_id`s and sending identity (`--as user` by default for group announcements). Never guess chat IDs or broadcast to unapproved groups.
- **Per-group idempotency key**: Generate a distinct UUID `--idempotency-key` per target group so retries within 1 hour never double-post.

## 3. PowerShell Send Template

```powershell
Set-Location "<directory_containing_video_and_cover>"
$k1 = [guid]::NewGuid().ToString()
lark-cli im +messages-send `
  --chat-id "<chat_id>" `
  --as user `
  --video "<video-filename.mp4>" `
  --video-cover "<cover-filename.jpg>" `
  --idempotency-key $k1 `
  --format json
```

Verify `ok: true` and capture `message_id` + `create_time` for each target group. If this video accompanies a production release recorded under `version-update-log`, append the video delivery receipts to `docs/version-updates.md`.
