#!/usr/bin/env bash
# Deterministic Stage 4 Payment Compliance & Live Endpoint gate checker.
# Usage:
#   bash verify-payment-live.sh <prod_origin> [auth_me_path] [webhook_path]
# Example:
#   bash verify-payment-live.sh https://venue.215lab.com /api/auth/me /api/webhooks/creem

set -euo pipefail

if [[ $# -lt 1 || "$1" == "-h" || "$1" == "--help" ]]; then
  sed -n '2,6p' "$0" | sed 's/^# \{0,1\}//'
  exit 0
fi

ORIGIN="${1%/}"
AUTH_ME_PATH="${2:-/api/auth/me}"
WEBHOOK_PATH="${3:-/api/webhooks/creem}"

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

# 1. Public compliance pages (/pricing, /terms, /privacy)
for page in /pricing /terms /privacy; do
  CODE="$(curl -sSL --max-time 15 -o /dev/null -w "%{http_code}" "${ORIGIN}${page}" || echo "000")"
  if [[ "$CODE" == "200" ]]; then
    report "PASS" "compliance_${page#/}" "${ORIGIN}${page} -> HTTP 200"
  else
    report "FAIL" "compliance_${page#/}" "${ORIGIN}${page} -> HTTP $CODE"
  fi
done

# 2. Readiness endpoint (purchaseReady: true)
AUTH_CODE="$(curl -sS --max-time 15 -o "$TMP_DIR/auth.json" -w "%{http_code}" "${ORIGIN}${AUTH_ME_PATH}" || echo "000")"
AUTH_BODY="$(head -c 240 "$TMP_DIR/auth.json" 2>/dev/null | tr '\n' ' ')"
if [[ "$AUTH_CODE" == "200" ]] && grep -qE '"purchaseReady"\s*:\s*true' "$TMP_DIR/auth.json"; then
  report "PASS" "api_purchase_ready" "${AUTH_ME_PATH} -> HTTP 200 (purchaseReady: true)"
else
  report "FAIL" "api_purchase_ready" "${AUTH_ME_PATH} -> HTTP $AUTH_CODE (body: ${AUTH_BODY})"
fi

# 3. Webhook POST must NOT redirect (301/308) and must reject unsigned request (401/400, NOT 503)
WH_CODE="$(curl -sS --max-time 15 -X POST -o "$TMP_DIR/wh.out" -w "%{http_code}" "${ORIGIN}${WEBHOOK_PATH}" || echo "000")"
WH_BODY="$(head -c 160 "$TMP_DIR/wh.out" 2>/dev/null | tr '\n' ' ')"
if [[ "$WH_CODE" == "401" || "$WH_CODE" == "400" ]]; then
  report "PASS" "webhook_post_guard" "POST ${WEBHOOK_PATH} -> HTTP $WH_CODE (no redirect, signature check active)"
elif [[ "$WH_CODE" == "301" || "$WH_CODE" == "302" || "$WH_CODE" == "307" || "$WH_CODE" == "308" ]]; then
  report "FAIL" "webhook_post_guard" "POST ${WEBHOOK_PATH} -> HTTP $WH_CODE REDIRECT (webhooks drop POST body on redirect!)"
else
  report "FAIL" "webhook_post_guard" "POST ${WEBHOOK_PATH} -> HTTP $WH_CODE (body: ${WH_BODY})"
fi

echo "-------+------------------------------+----------------------------------------------"
if [[ "$FAILS" -gt 0 ]]; then
  echo "RESULT: FAIL ($FAILS check(s) failed)"
  exit 1
fi
echo "RESULT: PASS (all payment compliance & live endpoint checks passed)"
