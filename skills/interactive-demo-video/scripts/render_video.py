#!/usr/bin/env python3
"""Deadlock-free parallel 24fps Playwright->ffmpeg renderer + progress bar + audio mux + QA checks."""

import argparse
import json
import os
import subprocess
import time
from concurrent.futures import ProcessPoolExecutor


def get_sub(clauses, local_t: float) -> str:
    for c in clauses:
        if c["start"] <= local_t <= c["end"] + 0.05:
            return c["text"]
    return ""


def render_act(job):
    from playwright.sync_api import sync_playwright

    act, html_path, workdir, fps = job
    aid = act["id"]
    dur = float(act["duration"])
    total_frames = int(round(dur * fps))
    clauses = act["clauses"]
    clip_path = os.path.join(workdir, f"vclip_{aid}.mp4")
    err_log = os.path.join(workdir, f"ff_{aid}.log")

    t0 = time.time()
    # CRITICAL: Redirect stderr to file (NEVER subprocess.PIPE) to prevent Windows pipe buffer deadlocks
    with open(err_log, "wb") as lf:
        ff = subprocess.Popen(
            [
                "ffmpeg", "-y",
                "-nostats", "-loglevel", "error",
                "-f", "image2pipe",
                "-vcodec", "mjpeg",
                "-framerate", str(fps),
                "-i", "-",
                "-c:v", "libx264",
                "-preset", "fast",
                "-crf", "17",
                "-pix_fmt", "yuv420p",
                "-r", str(fps),
                clip_path,
            ],
            stdin=subprocess.PIPE,
            stdout=subprocess.DEVNULL,
            stderr=lf,
        )

        with sync_playwright() as p:
            browser = p.chromium.launch()
            page = browser.new_page(viewport={"width": 1920, "height": 1080}, device_scale_factor=1)
            page.goto("file:///" + html_path.replace("\\", "/"), wait_until="networkidle")

            for fidx in range(total_frames):
                lt = fidx / fps
                sub = get_sub(clauses, lt)
                page.evaluate("([a, t, d, s]) => window.renderFrame(a, t, d, s)", [aid, lt, dur, sub])
                jpg = page.screenshot(type="jpeg", quality=92)
                ff.stdin.write(jpg)

            browser.close()

        ff.stdin.close()
        rc = ff.wait()

    if rc != 0:
        with open(err_log, "r", encoding="utf-8", errors="ignore") as f:
            raise RuntimeError(f"ffmpeg failed for {aid}: {f.read()[-800:]}")
    elapsed = round(time.time() - t0, 1)
    print(f"  DONE {aid}: {total_frames} frames in {elapsed}s", flush=True)
    return {"id": aid, "clip": clip_path, "frames": total_frames, "elapsed": elapsed}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--workdir", required=True, help="Working directory containing stage.html, timeline.json, master_audio.wav")
    ap.add_argument("--output", required=True, help="Final output MP4 path")
    ap.add_argument("--html", default=None, help="Override path to stage HTML (default: <workdir>/stage.html)")
    ap.add_argument("--fps", type=int, default=24, help="Video framerate (default: 24)")
    ap.add_argument("--workers", type=int, default=4, help="Parallel Chromium worker processes (default: 4)")
    ap.add_argument("--bar-color", default="0x3370FF", help="Bottom progress bar hex color (default: 0x3370FF)")
    args = ap.parse_args()

    t_all = time.time()
    html_path = args.html or os.path.join(args.workdir, "stage.html")
    master_audio = os.path.join(args.workdir, "master_audio.wav")
    with open(os.path.join(args.workdir, "timeline.json"), "r", encoding="utf-8") as f:
        tl = json.load(f)

    acts = tl["acts"]
    total_dur = float(tl["total_duration"])
    os.makedirs(os.path.dirname(os.path.abspath(args.output)), exist_ok=True)

    print(f"Rendering {len(acts)} acts at {args.fps}fps (workers={args.workers})...", flush=True)
    jobs = [(a, html_path, args.workdir, args.fps) for a in acts]
    with ProcessPoolExecutor(max_workers=min(args.workers, len(jobs))) as ex:
        results = list(ex.map(render_act, jobs))

    by_id = {r["id"]: r for r in results}
    concat_list = os.path.join(args.workdir, "concat_list.txt")
    with open(concat_list, "w", encoding="utf-8") as f:
        for a in acts:
            p = by_id[a["id"]]["clip"].replace("\\", "/")
            f.write(f"file '{p}'\n")

    print("Muxing video + progress bar + studio master audio...", flush=True)
    fc = (
        f"color=c=0x0F172A@0.08:s=1920x5:r={args.fps}:d={total_dur:.3f},format=rgba[pb_bg];"
        f"color=c={args.bar_color}:s=1920x5:r={args.fps}:d={total_dur:.3f},format=rgba[pb_fg];"
        f"[0:v][pb_bg]overlay=x=0:y=1075:shortest=1[v1];"
        f"[v1][pb_fg]overlay=x='-w+w*min(1,t/{total_dur:.3f})':y=1075:shortest=1[vfinal]"
    )
    res = subprocess.run([
        "ffmpeg", "-y", "-nostats", "-loglevel", "error",
        "-f", "concat", "-safe", "0", "-i", concat_list,
        "-i", master_audio,
        "-filter_complex", fc,
        "-map", "[vfinal]", "-map", "1:a",
        "-c:v", "libx264", "-preset", "medium", "-crf", "18", "-pix_fmt", "yuv420p", "-r", str(args.fps),
        "-c:a", "aac", "-b:a", "192k", "-ar", "48000",
        "-shortest", "-movflags", "+faststart",
        args.output,
    ], capture_output=True, text=True)
    if res.returncode != 0:
        raise RuntimeError(f"Final mux failed:\n{res.stderr[-1000:]}")

    final_dur = float(subprocess.check_output([
        "ffprobe", "-v", "error", "-show_entries", "format=duration",
        "-of", "default=noprint_wrappers=1:nokey=1", args.output
    ], text=True).strip())
    size_mb = os.path.getsize(args.output) / (1024 * 1024)

    # Extract 3 spot-check QA frames from final MP4
    for idx, frac in enumerate([0.25, 0.62, 0.88], start=1):
        qa_img = os.path.join(args.workdir, f"final_qa_{idx}.jpg")
        subprocess.run([
            "ffmpeg", "-y", "-nostats", "-loglevel", "error",
            "-ss", f"{final_dur * frac:.2f}", "-i", args.output, "-frames:v", "1", qa_img
        ], check=True)
        print(f"QA_FRAME: {qa_img}")

    vd = subprocess.run(["ffmpeg", "-i", args.output, "-af", "volumedetect", "-f", "null", "-"], capture_output=True, text=True).stderr
    for line in vd.splitlines():
        if "mean_volume" in line or "max_volume" in line:
            print(line.strip())
    print(f"SUCCESS: {args.output} | duration={final_dur:.2f}s | size={size_mb:.2f} MB | wall={time.time()-t_all:.1f}s")


if __name__ == "__main__":
    main()
