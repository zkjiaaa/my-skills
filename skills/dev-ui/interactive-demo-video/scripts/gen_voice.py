#!/usr/bin/env python3
"""Generate synced neural Chinese voiceover tracks and single-line subtitle clauses from project.json."""

import argparse
import json
import os
import re
import subprocess
from concurrent.futures import ThreadPoolExecutor


def parse_srt_ts(ts: str) -> float:
    h, m, rest = ts.split(":")
    s, ms = rest.replace(",", ".").split(".")
    return int(h) * 3600 + int(m) * 60 + int(s) + int(ms) / 1000.0


def parse_srt(path: str):
    cues = []
    with open(path, "r", encoding="utf-8") as f:
        content = f.read()
    for block in re.split(r"\r?\n\r?\n", content.strip()):
        lines = [l.strip() for l in block.splitlines() if l.strip()]
        if len(lines) >= 3 and "-->" in lines[1]:
            a, e = [x.strip() for x in lines[1].split("-->")]
            txt = " ".join(lines[2:]).strip()
            txt = re.sub(r"(?<=[\u4e00-\u9fff\uff00-\uffef])\s+(?=[\u4e00-\u9fff\uff00-\uffef])", "", txt)
            txt = re.sub(r"\s+([，。！？；：、])", r"\1", txt)
            cues.append({"start": round(parse_srt_ts(a), 3), "end": round(parse_srt_ts(e), 3), "text": txt})
    return cues


def split_clauses(cues, lead_in: float, max_chars: int = 24):
    result = []
    for c in cues:
        text = c["text"].strip()
        start = c["start"] + lead_in
        end = c["end"] + lead_in
        if not text:
            continue
        parts = [p.strip() for p in re.split(r"(?<=[。！？；，：])", text) if p.strip()]
        merged = []
        for p in parts:
            if merged and len(merged[-1]) + len(p) <= max_chars and not merged[-1].endswith(("。", "！", "？", "；")):
                merged[-1] += p
            else:
                merged.append(p)
        cleaned = [re.sub(r"[，。；：、]+$", "", m).strip() for m in merged]
        cleaned = [m for m in cleaned if m]
        if not cleaned:
            continue
        weights = [max(1, len(re.sub(r"\s+", "", m))) for m in cleaned]
        tw = sum(weights)
        cur = start
        dur = max(0.1, end - start)
        for i, m in enumerate(cleaned):
            seg = dur * (weights[i] / tw)
            nxt = end if i == len(cleaned) - 1 else cur + seg
            result.append({"start": round(cur, 3), "end": round(nxt, 3), "text": m})
            cur = nxt
    return result


def synth_act(args):
    act, workdir, voice, rate, max_chars = args
    mp3 = os.path.join(workdir, f"{act['id']}.mp3")
    srt = os.path.join(workdir, f"{act['id']}.srt")
    cmd = [
        "uvx", "edge-tts",
        "--voice", voice,
        f"--rate={rate}",
        "--text", act["narration"],
        "--write-media", mp3,
        "--write-subtitles", srt,
    ]
    res = subprocess.run(cmd, capture_output=True, text=True)
    if res.returncode != 0:
        raise RuntimeError(f"edge-tts failed for {act['id']}:\n{res.stderr}")
    dur = float(subprocess.check_output([
        "ffprobe", "-v", "error", "-show_entries", "format=duration",
        "-of", "default=noprint_wrappers=1:nokey=1", mp3
    ], text=True).strip())
    lead_in = float(act.get("lead_in", 0.35))
    cues = parse_srt(srt)
    clauses = split_clauses(cues, lead_in, max_chars=max_chars)
    return {"id": act["id"], "mp3": mp3, "srt": srt, "audio_duration": dur, "clauses": clauses}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--config", required=True, help="Path to project.json")
    ap.add_argument("--workdir", required=True, help="Working directory for audio & timeline outputs")
    ap.add_argument("--max-chars", type=int, default=24, help="Max characters per single-line subtitle clause")
    args = ap.parse_args()

    os.makedirs(args.workdir, exist_ok=True)
    with open(args.config, "r", encoding="utf-8") as f:
        cfg = json.load(f)

    voice = cfg.get("voice", "zh-CN-XiaoxiaoNeural")
    rate = cfg.get("rate", "+14%")
    acts = cfg["acts"]

    jobs = [(act, args.workdir, voice, rate, args.max_chars) for act in acts]
    res_map = {}
    with ThreadPoolExecutor(max_workers=min(5, max(1, len(jobs)))) as ex:
        for r in ex.map(synth_act, jobs):
            res_map[r["id"]] = r

    timeline = []
    t_cursor = 0.0
    for act in acts:
        r = res_map[act["id"]]
        lead_in = float(act.get("lead_in", 0.35))
        tail_pad = float(act.get("tail_pad", 0.50))
        dur = round(lead_in + r["audio_duration"] + tail_pad, 3)
        timeline.append({
            "id": act["id"],
            "start": round(t_cursor, 3),
            "end": round(t_cursor + dur, 3),
            "duration": dur,
            "lead_in": lead_in,
            "tail_pad": tail_pad,
            "audio_duration": round(r["audio_duration"], 3),
            "mp3": r["mp3"],
            "narration": act["narration"],
            "clauses": r["clauses"],
            "sfx": act.get("sfx", []),
        })
        t_cursor += dur

    out_path = os.path.join(args.workdir, "timeline.json")
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump({"total_duration": round(t_cursor, 3), "acts": timeline}, f, ensure_ascii=False, indent=2)

    for a in timeline:
        print(f"{a['id']}: [{a['start']:.2f}s -> {a['end']:.2f}s] dur={a['duration']:.2f}s (audio={a['audio_duration']:.2f}s, clauses={len(a['clauses'])})")
    print(f"TOTAL_DURATION={t_cursor:.2f}s | TIMELINE={out_path}")


if __name__ == "__main__":
    main()
