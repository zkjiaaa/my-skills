#!/usr/bin/env bash
set -euo pipefail

# Unified OpenCode CLI launcher for macOS / Linux (Bash 3.2+ compatible).
# Parity with scripts/invoke-opencode.ps1:
# - Uses --standalone + OPENCODE_CONFIG_CONTENT to enforce per-invocation permission guardrails
# - Strips UTF-8 BOM from prompt file if present and feeds via stdin to avoid non-TTY hangs
# - Captures raw NDJSON stream to .stdout.log and extracts final assistant text to --out-file

usage() {
  cat <<'EOF'
Usage: invoke-opencode.sh --prompt-file <file> --out-file <file> [options] [-- <extra opencode args>]

Required:
  --prompt-file <file>      Path to UTF-8 prompt file
  --out-file <file>         Path to write extracted final result (or raw NDJSON with --json)

Optional:
  --work-dir <dir>          Working directory (default: current directory)
  --sandbox <mode>          workspace-write | read-only | danger-full-access (default: workspace-write)
  --model <id>              Model override (provider/model[#variant]; default: inherit opencode.json)
  --agent <name>            Agent override (default: build for write, plan for read-only)
  --attach <file>           Repeatable --file attachment
  --denied-bash <pattern>   Repeatable extra shell deny pattern in OPENCODE_CONFIG_CONTENT
  --no-bash                 Deny all bash/shell tool invocations
  --session <id>            Resume or target a specific session ID
  --continue                Continue the last session
  --persist-session         Omit --archived so the session stays visible in session lists
  --use-service             Skip --standalone when no inline permission guardrails are needed
  --json                    Write raw NDJSON stdout directly to --out-file
  --log-file <file>         Custom stderr log path (default: <outStem>.stderr.log)
  --stdout-log <file>       Custom stdout log path (default: <outStem>.stdout.log)
  --extra-arg <arg>         Repeatable extra argument forwarded to opencode run
  --dry-run                 Validate inputs and print final command without executing
  -h, --help                Show this help
EOF
}

die() {
  printf 'Error: %s\n' "$*" >&2
  exit 1
}

resolve_abs_path() {
  local target="$1"
  python3 -c 'import os, sys; print(os.path.abspath(os.path.expanduser(sys.argv[1])))' "$target"
}

resolve_existing_path() {
  local target="$1"
  python3 -c 'import os, sys; print(os.path.realpath(os.path.expanduser(sys.argv[1])))' "$target"
}

format_shell_cmd() {
  python3 -c 'import shlex, sys; print(" ".join(shlex.quote(a) for a in sys.argv[1:]))' "$@"
}

resolve_opencode_exe() {
  local found=""
  if found="$(command -v opencode 2>/dev/null)" && [[ -x "$found" ]]; then
    printf '%s' "$found"
    return 0
  fi
  local cand
  for cand in \
    "/opt/homebrew/bin/opencode" \
    "/usr/local/bin/opencode" \
    "$HOME/.opencode/bin/opencode" \
    "$HOME/.npm-global/bin/opencode" \
    "$HOME/.local/bin/opencode"; do
    if [[ -x "$cand" ]]; then
      printf '%s' "$cand"
      return 0
    fi
  done
  die "opencode executable not found in PATH or standard macOS/Linux locations"
}

PROMPT_FILE=""
OUT_FILE=""
WORK_DIR="$(pwd)"
SANDBOX="workspace-write"
MODEL=""
AGENT=""
ATTACH_FILES=()
DENIED_BASH=()
NO_BASH=0
SESSION_ID=""
CONTINUE_SESSION=0
PERSIST_SESSION=0
USE_SERVICE=0
JSON_MODE=0
LOG_FILE=""
STDOUT_LOG=""
EXTRA_ARGS=()
DRY_RUN=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --prompt-file)
      [[ $# -ge 2 ]] || die "--prompt-file requires a value"
      PROMPT_FILE="$2"; shift 2 ;;
    --prompt-file=*)
      PROMPT_FILE="${1#*=}"; shift ;;
    --out-file)
      [[ $# -ge 2 ]] || die "--out-file requires a value"
      OUT_FILE="$2"; shift 2 ;;
    --out-file=*)
      OUT_FILE="${1#*=}"; shift ;;
    --work-dir)
      [[ $# -ge 2 ]] || die "--work-dir requires a value"
      WORK_DIR="$2"; shift 2 ;;
    --work-dir=*)
      WORK_DIR="${1#*=}"; shift ;;
    --sandbox)
      [[ $# -ge 2 ]] || die "--sandbox requires a value"
      SANDBOX="$2"; shift 2 ;;
    --sandbox=*)
      SANDBOX="${1#*=}"; shift ;;
    --model)
      [[ $# -ge 2 ]] || die "--model requires a value"
      MODEL="$2"; shift 2 ;;
    --model=*)
      MODEL="${1#*=}"; shift ;;
    --agent)
      [[ $# -ge 2 ]] || die "--agent requires a value"
      AGENT="$2"; shift 2 ;;
    --agent=*)
      AGENT="${1#*=}"; shift ;;
    --attach)
      [[ $# -ge 2 ]] || die "--attach requires a value"
      ATTACH_FILES+=("$2"); shift 2 ;;
    --attach=*)
      ATTACH_FILES+=("${1#*=}"); shift ;;
    --denied-bash)
      [[ $# -ge 2 ]] || die "--denied-bash requires a value"
      DENIED_BASH+=("$2"); shift 2 ;;
    --denied-bash=*)
      DENIED_BASH+=("${1#*=}"); shift ;;
    --no-bash)
      NO_BASH=1; shift ;;
    --session)
      [[ $# -ge 2 ]] || die "--session requires a value"
      SESSION_ID="$2"; shift 2 ;;
    --session=*)
      SESSION_ID="${1#*=}"; shift ;;
    --continue)
      CONTINUE_SESSION=1; shift ;;
    --persist-session)
      PERSIST_SESSION=1; shift ;;
    --use-service)
      USE_SERVICE=1; shift ;;
    --json)
      JSON_MODE=1; shift ;;
    --log-file)
      [[ $# -ge 2 ]] || die "--log-file requires a value"
      LOG_FILE="$2"; shift 2 ;;
    --log-file=*)
      LOG_FILE="${1#*=}"; shift ;;
    --stdout-log)
      [[ $# -ge 2 ]] || die "--stdout-log requires a value"
      STDOUT_LOG="$2"; shift 2 ;;
    --stdout-log=*)
      STDOUT_LOG="${1#*=}"; shift ;;
    --extra-arg)
      [[ $# -ge 2 ]] || die "--extra-arg requires a value"
      EXTRA_ARGS+=("$2"); shift 2 ;;
    --extra-arg=*)
      EXTRA_ARGS+=("${1#*=}"); shift ;;
    --dry-run)
      DRY_RUN=1; shift ;;
    -h|--help)
      usage; exit 0 ;;
    --)
      shift
      while [[ $# -gt 0 ]]; do
        EXTRA_ARGS+=("$1")
        shift
      done
      ;;
    *)
      die "Unknown option: $1 (use --help for usage)" ;;
  esac
done

[[ -n "$PROMPT_FILE" ]] || die "--prompt-file is required"
[[ -n "$OUT_FILE" ]] || die "--out-file is required"

case "$SANDBOX" in
  workspace-write|read-only|danger-full-access) ;;
  *) die "Invalid --sandbox: $SANDBOX (expected workspace-write, read-only, or danger-full-access)" ;;
esac

[[ -f "$PROMPT_FILE" ]] || die "PromptFile not found: $PROMPT_FILE"
PROMPT_FULL="$(resolve_existing_path "$PROMPT_FILE")"
[[ -s "$PROMPT_FULL" ]] || die "PromptFile is empty: $PROMPT_FULL"

[[ -d "$WORK_DIR" ]] || die "WorkDir not found: $WORK_DIR"
WORK_DIR_FULL="$(resolve_existing_path "$WORK_DIR")"

OUT_FULL="$(resolve_abs_path "$OUT_FILE")"
OUT_DIR="$(dirname "$OUT_FULL")"
OUT_BASE="$(basename "$OUT_FULL")"
if [[ "$OUT_BASE" == *.* && "$OUT_BASE" != .* ]]; then
  OUT_STEM="${OUT_BASE%.*}"
else
  OUT_STEM="$OUT_BASE"
fi

if [[ -n "$LOG_FILE" ]]; then
  STDERR_FULL="$(resolve_abs_path "$LOG_FILE")"
else
  STDERR_FULL="$OUT_DIR/${OUT_STEM}.stderr.log"
fi

if [[ -n "$STDOUT_LOG" ]]; then
  STDOUT_FULL="$(resolve_abs_path "$STDOUT_LOG")"
else
  STDOUT_FULL="$OUT_DIR/${OUT_STEM}.stdout.log"
fi

if [[ "$STDERR_FULL" == "$STDOUT_FULL" ]]; then
  die "LogFile and StdoutLog must be different paths: $STDERR_FULL"
fi

LAUNCHER_EXE="$(resolve_opencode_exe)"

if [[ -n "$AGENT" ]]; then
  EFFECTIVE_AGENT="$AGENT"
elif [[ "$SANDBOX" == "read-only" ]]; then
  EFFECTIVE_AGENT="plan"
else
  EFFECTIVE_AGENT="build"
fi

INLINE_CONFIG_JSON="$(python3 - "$SANDBOX" "$NO_BASH" "${DENIED_BASH[@]+"${DENIED_BASH[@]}"}" <<'PY'
import json
import sys

sandbox = sys.argv[1]
no_bash = sys.argv[2] == "1"
extra_denied = [x for x in sys.argv[3:] if x]

perm = {}
if sandbox == "read-only":
    perm = {"edit": "deny", "write": "deny", "bash": "deny"}
elif sandbox == "workspace-write":
    if no_bash:
        perm["bash"] = "deny"
    else:
        rules = {
            "git add*": "deny",
            "git commit*": "deny",
            "git push*": "deny",
            "git merge*": "deny",
            "git rebase*": "deny",
            "git reset*": "deny",
            "git checkout*": "deny",
            "git switch*": "deny",
            "git branch*": "deny",
            "git worktree*": "deny",
            "npm install*": "deny",
            "pnpm install*": "deny",
            "composer install*": "deny",
            "composer update*": "deny",
        }
        for r in extra_denied:
            rules[r] = "deny"
        perm["bash"] = rules
elif sandbox == "danger-full-access":
    if no_bash:
        perm["bash"] = "deny"
    elif extra_denied:
        perm["bash"] = {r: "deny" for r in extra_denied}

if perm:
    print(json.dumps({"permission": perm}, separators=(",", ":")))
PY
)"

USE_STANDALONE=1
if [[ "$USE_SERVICE" -eq 1 && -z "$INLINE_CONFIG_JSON" ]]; then
  USE_STANDALONE=0
fi

ARGS=()
if [[ "$USE_STANDALONE" -eq 1 ]]; then
  ARGS+=(--standalone)
fi
ARGS+=(run --format json --auto --agent "$EFFECTIVE_AGENT")

if [[ "$PERSIST_SESSION" -eq 0 ]]; then
  ARGS+=(--archived)
fi
if [[ -n "$MODEL" ]]; then
  ARGS+=(--model "$MODEL")
fi
if [[ -n "$SESSION_ID" ]]; then
  ARGS+=(--session "$SESSION_ID")
elif [[ "$CONTINUE_SESSION" -eq 1 ]]; then
  ARGS+=(--continue)
fi
if [[ ${#ATTACH_FILES[@]} -gt 0 ]]; then
  for f in "${ATTACH_FILES[@]}"; do
    [[ -f "$f" ]] || die "Attach file not found: $f"
    ARGS+=(--file "$(resolve_existing_path "$f")")
  done
fi
if [[ ${#EXTRA_ARGS[@]} -gt 0 ]]; then
  for extra in "${EXTRA_ARGS[@]}"; do
    [[ -n "$extra" ]] && ARGS+=("$extra")
  done
fi

if [[ "$DRY_RUN" -eq 1 ]]; then
  printf 'DRY_RUN: true\n'
  printf 'LAUNCHER: %s\n' "$LAUNCHER_EXE"
  printf 'WORKDIR: %s\n' "$WORK_DIR_FULL"
  printf 'SANDBOX: %s\n' "$SANDBOX"
  printf 'AGENT: %s\n' "$EFFECTIVE_AGENT"
  printf 'STANDALONE: %s\n' "$USE_STANDALONE"
  printf 'PROMPT_FILE: %s\n' "$PROMPT_FULL"
  printf 'OUT_FILE: %s\n' "$OUT_FULL"
  printf 'STDOUT_LOG: %s\n' "$STDOUT_FULL"
  printf 'STDERR_LOG: %s\n' "$STDERR_FULL"
  printf 'INLINE_CONFIG: %s\n' "$INLINE_CONFIG_JSON"
  printf 'ARGS: %s\n' "$(format_shell_cmd "${ARGS[@]}")"
  exit 0
fi

mkdir -p "$(dirname "$OUT_FULL")" "$(dirname "$STDOUT_FULL")" "$(dirname "$STDERR_FULL")"
rm -f "$OUT_FULL"

TEMP_PROMPT=""
cleanup() {
  if [[ -n "$TEMP_PROMPT" && -f "$TEMP_PROMPT" ]]; then
    rm -f "$TEMP_PROMPT"
  fi
}
trap cleanup EXIT

STDIN_FILE="$PROMPT_FULL"
HAS_BOM="$(python3 -c '
import sys
with open(sys.argv[1], "rb") as f:
    print("1" if f.read(3) == b"\xef\xbb\xbf" else "0")
' "$PROMPT_FULL")"

if [[ "$HAS_BOM" == "1" ]]; then
  TEMP_PROMPT="$(mktemp "${TMPDIR:-/tmp}/opencode-prompt.XXXXXX")"
  python3 -c '
import sys
with open(sys.argv[1], "rb") as src, open(sys.argv[2], "wb") as dst:
    src.seek(3)
    dst.write(src.read())
' "$PROMPT_FULL" "$TEMP_PROMPT"
  STDIN_FILE="$TEMP_PROMPT"
fi

START_TS="$(python3 -c 'import time; print(f"{time.time():.6f}")')"

set +e
(
  cd "$WORK_DIR_FULL"
  if [[ -n "$INLINE_CONFIG_JSON" ]]; then
    OPENCODE_CONFIG_CONTENT="$INLINE_CONFIG_JSON" "$LAUNCHER_EXE" "${ARGS[@]}" < "$STDIN_FILE" > "$STDOUT_FULL" 2> "$STDERR_FULL"
  else
    "$LAUNCHER_EXE" "${ARGS[@]}" < "$STDIN_FILE" > "$STDOUT_FULL" 2> "$STDERR_FULL"
  fi
)
PROC_EXIT=$?
set -e

ELAPSED_SEC="$(python3 -c 'import sys, time; print(f"{max(0.0, time.time() - float(sys.argv[1])):.1f}")' "$START_TS")"

PARSE_META="$(python3 - "$STDOUT_FULL" "$OUT_FULL" "$JSON_MODE" <<'PY'
import json
import os
import sys

stdout_path, out_path, json_mode = sys.argv[1], sys.argv[2], sys.argv[3] == "1"
raw = ""
if os.path.isfile(stdout_path):
    with open(stdout_path, "r", encoding="utf-8", errors="replace") as f:
        raw = f.read()

final_text = ""
session_id = ""
in_tokens = 0
out_tokens = 0
is_error = False
error_msg = ""

if json_mode:
    final_text = raw
elif raw.strip():
    msg_texts = {}
    msg_order = []
    fallback_texts = []
    parsed_any = False

    for line in raw.splitlines():
        s = line.strip()
        if not s or not s.startswith("{"):
            continue
        try:
            ev = json.loads(s)
            parsed_any = True
        except Exception:
            continue
        if not isinstance(ev, dict):
            continue

        if ev.get("sessionID"):
            session_id = str(ev["sessionID"])

        ev_type = str(ev.get("type") or "")
        if ev_type == "error":
            is_error = True
            err = ev.get("error")
            if isinstance(err, str):
                error_msg = err
            elif isinstance(err, dict):
                data = err.get("data")
                if err.get("message"):
                    error_msg = str(err["message"])
                elif isinstance(data, dict) and data.get("message"):
                    error_msg = str(data["message"])
                else:
                    error_msg = json.dumps(err, ensure_ascii=False)
        elif ev_type == "text":
            part = ev.get("part")
            if isinstance(part, dict) and part.get("text") is not None:
                txt = str(part["text"])
                mid = str(part.get("messageID") or "")
                if mid:
                    if mid not in msg_texts:
                        msg_texts[mid] = []
                        msg_order.append(mid)
                    msg_texts[mid].append(txt)
                else:
                    fallback_texts.append(txt)
        elif ev_type == "step_finish":
            part = ev.get("part")
            if isinstance(part, dict):
                tokens = part.get("tokens")
                if isinstance(tokens, dict):
                    if isinstance(tokens.get("input"), (int, float)):
                        in_tokens += int(tokens["input"])
                    if isinstance(tokens.get("output"), (int, float)):
                        out_tokens += int(tokens["output"])

    for mid in reversed(msg_order):
        cand = "".join(msg_texts[mid])
        if cand.strip():
            final_text = cand
            break
    if not final_text and fallback_texts:
        final_text = "".join(fallback_texts)
    elif not final_text and not parsed_any:
        final_text = raw
    elif not final_text and error_msg:
        final_text = f"ERROR: {error_msg}"

if final_text:
    with open(out_path, "w", encoding="utf-8", newline="") as f:
        f.write(final_text)

print(session_id or "none")
print(in_tokens)
print(out_tokens)
print("true" if is_error else "false")
PY
)"

{
  IFS= read -r PARSED_SESSION
  IFS= read -r IN_TOKENS
  IFS= read -r OUT_TOKENS
  IFS= read -r IS_ERROR
} <<< "$PARSE_META"

if [[ -f "$OUT_FULL" ]]; then
  OUT_BYTES="$(wc -c < "$OUT_FULL" | tr -d ' ')"
else
  OUT_BYTES="-1"
fi

if [[ "$PROC_EXIT" -ne 0 ]]; then
  EFFECTIVE_EXIT="$PROC_EXIT"
elif [[ "$IS_ERROR" == "true" ]]; then
  EFFECTIVE_EXIT=1
else
  EFFECTIVE_EXIT=0
fi

MODEL_LABEL="${MODEL:-default}"
printf 'exit_code=%s elapsed_sec=%s sandbox=%s agent=%s model=%s session_id=%s in_tokens=%s out_tokens=%s is_error=%s out_bytes=%s\n' \
  "$EFFECTIVE_EXIT" "$ELAPSED_SEC" "$SANDBOX" "$EFFECTIVE_AGENT" "$MODEL_LABEL" "$PARSED_SESSION" "$IN_TOKENS" "$OUT_TOKENS" "$IS_ERROR" "$OUT_BYTES"
printf 'out_file=%s\n' "$OUT_FULL"
printf 'stdout_log=%s\n' "$STDOUT_FULL"
printf 'stderr_log=%s\n' "$STDERR_FULL"

if [[ "$EFFECTIVE_EXIT" -ne 0 && -s "$STDERR_FULL" ]]; then
  printf '%s\n' '--- stderr tail (last 20 lines) ---'
  tail -n 20 "$STDERR_FULL"
fi

exit "$EFFECTIVE_EXIT"
