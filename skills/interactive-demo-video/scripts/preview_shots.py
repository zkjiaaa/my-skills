#!/usr/bin/env python3
"""Capture fast keyframe previews from stage.html before running the full multi-worker video render."""

import argparse
import json
import os
from playwright.sync_api import sync_playwright


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--config", required=True, help="Path to project.json (with preview_shots)")
    ap.add_argument("--workdir", required=True, help="Working directory containing stage.html and timeline.json")
    ap.add_argument("--html", default=None, help="Override path to stage HTML (default: <workdir>/stage.html)")
    args = ap.parse_args()

    html = args.html or os.path.join(args.workdir, "stage.html")
    with open(args.config, "r", encoding="utf-8") as f:
        cfg = json.load(f)
    with open(os.path.join(args.workdir, "timeline.json"), "r", encoding="utf-8") as f:
        acts = {a["id"]: a for a in json.load(f)["acts"]}

    shots = cfg.get("preview_shots", [])
    if not shots:
        # Default fallback: midpoint of every act
        shots = [{"name": f"preview_{aid}", "act_id": aid, "frac": 0.5, "subtitle": ""} for aid in acts]

    with sync_playwright() as p:
        browser = p.chromium.launch()
        page = browser.new_page(viewport={"width": 1920, "height": 1080})
        page.goto("file:///" + html.replace("\\", "/"), wait_until="networkidle")
        for s in shots:
            aid = s["act_id"]
            dur = float(acts[aid]["duration"])
            lt = float(s["at_sec"]) if "at_sec" in s else dur * float(s.get("frac", 0.5))
            sub = s.get("subtitle", "")
            page.evaluate("([a,t,d,s]) => window.renderFrame(a,t,d,s)", [aid, lt, dur, sub])
            out_img = os.path.join(args.workdir, f"{s['name']}.jpg")
            page.screenshot(path=out_img, type="jpeg", quality=92)
            print(f"PREVIEW: {out_img}")
        browser.close()


if __name__ == "__main__":
    main()
