#!/usr/bin/env bash
# Deterministic Stage 3 Deploy & Technical SEO gate checker.
# Usage:
#   bash verify-deploy-seo.sh <prod_url> [preview_url]
# Example:
#   bash verify-deploy-seo.sh https://seating.215lab.com https://seating-chart-b8b.pages.dev

set -euo pipefail

if [[ $# -lt 1 || "$1" == "-h" || "$1" == "--help" ]]; then
  sed -n '2,6p' "$0" | sed 's/^# \{0,1\}//'
  exit 0
fi

PROD_URL="${1%/}"
PREVIEW_URL="${2:-}"
PREVIEW_URL="${PREVIEW_URL%/}"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

FAILS=0

report() {
  local status="$1" check="$2" detail="$3"
  printf "%-6s | %-28s | %s\n" "$status" "$check" "$detail"
  if [[ "$status" == "FAIL" ]]; then
    FAILS=$((FAILS + 1))
  fi
}

echo "STATUS | CHECK                        | DETAIL"
echo "-------+------------------------------+----------------------------------------------"

# 1. Prod HTTP status & absence of X-Robots-Tag: noindex
PROD_CODE="$(curl -sSL --max-time 15 -D "$TMP_DIR/prod.hdr" -o "$TMP_DIR/prod.html" -w "%{http_code}" "$PROD_URL/" || echo "000")"
if [[ "$PROD_CODE" == "200" ]]; then
  report "PASS" "prod_http_200" "$PROD_URL/ -> HTTP $PROD_CODE"
else
  report "FAIL" "prod_http_200" "$PROD_URL/ -> HTTP $PROD_CODE"
fi

if grep -qiE '^x-robots-tag:.*noindex' "$TMP_DIR/prod.hdr"; then
  report "FAIL" "prod_no_noindex_header" "Unexpected X-Robots-Tag: noindex on production"
else
  report "PASS" "prod_no_noindex_header" "No X-Robots-Tag: noindex on production"
fi

# 2. Preview domain noindex isolation (optional arg)
if [[ -n "$PREVIEW_URL" ]]; then
  PREV_CODE="$(curl -sS --max-time 15 -I "$PREVIEW_URL/" -D "$TMP_DIR/prev.hdr" -o /dev/null -w "%{http_code}" || echo "000")"
  if grep -qiE '^x-robots-tag:.*noindex' "$TMP_DIR/prev.hdr"; then
    XROB="$(grep -i '^x-robots-tag:' "$TMP_DIR/prev.hdr" | head -n 1 | tr -d '\r')"
    report "PASS" "preview_noindex_isolation" "$PREVIEW_URL/ (HTTP $PREV_CODE) -> $XROB"
  else
    report "FAIL" "preview_noindex_isolation" "$PREVIEW_URL/ (HTTP $PREV_CODE) missing X-Robots-Tag: noindex"
  fi
else
  report "INFO" "preview_noindex_isolation" "Skipped (pass preview_url as 2nd arg to verify)"
fi

# 3. robots.txt
ROB_CODE="$(curl -sSL --max-time 15 -o "$TMP_DIR/robots.txt" -w "%{http_code}" "$PROD_URL/robots.txt" || echo "000")"
if [[ "$ROB_CODE" == "200" ]]; then
  report "PASS" "robots_txt" "$PROD_URL/robots.txt -> HTTP 200"
else
  report "FAIL" "robots_txt" "$PROD_URL/robots.txt -> HTTP $ROB_CODE"
fi

# 4. sitemap.xml & URL count
SM_CODE="$(curl -sSL --max-time 15 -o "$TMP_DIR/sitemap.xml" -w "%{http_code}" "$PROD_URL/sitemap.xml" || echo "000")"
LOC_COUNT="$(grep -o '<loc>' "$TMP_DIR/sitemap.xml" 2>/dev/null | wc -l | tr -d ' ')"
if [[ "$SM_CODE" == "200" && "${LOC_COUNT:-0}" -gt 0 ]]; then
  report "PASS" "sitemap_xml" "$PROD_URL/sitemap.xml -> HTTP 200 ($LOC_COUNT <loc> URLs)"
else
  report "FAIL" "sitemap_xml" "$PROD_URL/sitemap.xml -> HTTP $SM_CODE ($LOC_COUNT <loc> URLs)"
fi

# 5. HTML SEO metadata checks (canonical, og:image, JSON-LD, hreflang)
python3 - "$TMP_DIR/prod.html" <<'PY'
import re, sys
from pathlib import Path

html = Path(sys.argv[1]).read_text(encoding="utf-8", errors="ignore")

checks = [
    ("html_canonical", r'<link\b[^>]*rel=["\']canonical["\'][^>]*href=["\']([^"\']+)["\']', True),
    ("html_og_image", r'<meta\b[^>]*property=["\']og:image["\'][^>]*content=["\']([^"\']+)["\']', True),
    ("html_json_ld", r'<script\b[^>]*type=["\']application/ld\+json["\']', True),
    ("html_hreflang", r'<link\b[^>]*rel=["\']alternate["\'][^>]*hreflang=["\']([^"\']+)["\']', False),
]

fails = 0
for name, pat, required in checks:
    matches = re.findall(pat, html, flags=re.I)
    if matches:
        sample = matches[0] if isinstance(matches[0], str) else "present"
        if name == "html_hreflang":
            detail = f"{len(matches)} alternate(s): {', '.join(matches[:6])}"
        elif name == "html_json_ld":
            detail = f"{len(matches)} JSON-LD block(s)"
        else:
            detail = sample[:90]
        print(f"PASS   | {name:<28} | {detail}")
    elif required:
        print(f"FAIL   | {name:<28} | Missing in rendered HTML")
        fails += 1
    else:
        print(f"INFO   | {name:<28} | None found (OK if single-language site)")

sys.exit(1 if fails else 0)
PY
PY_RC=$?
if [[ "$PY_RC" -ne 0 ]]; then
  FAILS=$((FAILS + 1))
fi

echo "-------+------------------------------+----------------------------------------------"
if [[ "$FAILS" -gt 0 ]]; then
  echo "RESULT: FAIL ($FAILS check group(s) failed)"
  exit 1
fi
echo "RESULT: PASS (all required deploy & SEO checks passed)"
