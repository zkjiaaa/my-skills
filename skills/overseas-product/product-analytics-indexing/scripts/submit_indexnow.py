#!/usr/bin/env python3
"""Batch-submit URLs from a sitemap.xml file to the IndexNow API via curl.

Usage:
  python3 submit_indexnow.py <host> <key> <sitemap_xml_path>

Example:
  python3 submit_indexnow.py app.example.com 8f4e2a9c... /path/to/out/sitemap.xml
"""

import json
import subprocess
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

BATCH_SIZE = 10000
SITEMAP_NS = {"s": "http://www.sitemaps.org/schemas/sitemap/0.9"}


def extract_urls(sitemap_path: Path) -> list[str]:
    root = ET.parse(sitemap_path).getroot()
    urls = [loc.text.strip() for loc in root.findall(".//s:loc", SITEMAP_NS) if loc.text]
    if not urls:
        # Fallback for sitemaps without XML namespace
        urls = [loc.text.strip() for loc in root.findall(".//loc") if loc.text]
    return urls


def main() -> int:
    if len(sys.argv) != 4 or sys.argv[1] in {"-h", "--help"}:
        print(__doc__.strip())
        return 0 if len(sys.argv) == 2 and sys.argv[1] in {"-h", "--help"} else 2

    host, key, sitemap_arg = sys.argv[1].strip(), sys.argv[2].strip(), sys.argv[3]
    sitemap_path = Path(sitemap_arg)
    if not sitemap_path.is_file():
        print(f"Error: sitemap file not found: {sitemap_path}", file=sys.stderr)
        return 1

    key_url = f"https://{host}/{key}.txt"
    key_check = subprocess.run(
        ["curl", "-sS", "--max-time", "15", "-w", "\n%{http_code}", key_url],
        capture_output=True,
        text=True,
    )
    parts = key_check.stdout.rsplit("\n", 1)
    body, code = (parts[0].strip(), parts[1].strip()) if len(parts) == 2 else ("", "000")
    if code != "200" or body != key:
        preview = body[:120] + ("..." if len(body) > 120 else "")
        print(
            f"Error: key file verification failed at {key_url} (HTTP {code}, body={preview!r})",
            file=sys.stderr,
        )
        return 1

    urls = extract_urls(sitemap_path)
    if not urls:
        print(f"Error: no <loc> URLs found in {sitemap_path}", file=sys.stderr)
        return 1

    for i in range(0, len(urls), BATCH_SIZE):
        batch = urls[i : i + BATCH_SIZE]
        payload = {
            "host": host,
            "key": key,
            "keyLocation": key_url,
            "urlList": batch,
        }
        res = subprocess.run(
            [
                "curl",
                "-sS",
                "--max-time",
                "30",
                "-X",
                "POST",
                "https://api.indexnow.org/indexnow",
                "-H",
                "Content-Type: application/json; charset=utf-8",
                "-d",
                json.dumps(payload),
                "-w",
                "\n%{http_code}",
            ],
            capture_output=True,
            text=True,
        )
        out_parts = res.stdout.rsplit("\n", 1)
        resp_body, status = (
            (out_parts[0].strip(), out_parts[1].strip())
            if len(out_parts) == 2
            else ("", "000")
        )
        print(f"{host}: submitted {len(batch)} URLs -> HTTP {status}")
        if resp_body:
            print(resp_body)
        if status not in {"200", "202"}:
            return 1

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
