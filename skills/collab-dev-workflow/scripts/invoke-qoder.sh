#!/usr/bin/env bash
set -euo pipefail

# Unified Qoder CLI launcher for macOS / Linux (Bash 3.2+ compatible).
# Parity with scripts/invoke-qoder.ps1:
# - Preserves workspace-write guardrails (--permission-mode dont_ask + --allowed-tools + repeatable --disallowed-tools)
# - Strips UTF-8 BOM from prompt file if present and feeds via stdin
# - Captures raw stdout (including any startup notice lines + JSON result line) to .stdout.log
# - Extracts final result text to --out-file while tolerating non-JSON notice lines before the JSON line

usage() {
  cat <<'EOF'
Usage: invoke-qoder.sh --prompt-file <file> --out-file <file> [options] [-- <extra qodercli args>]

Required:
  --prompt-file <file>      Path to UTF-8 prompt file
  --out-file <file>         Path to write extracted final result (or raw stdout with --json)

Optional:
  --work-dir <dir>          Working directory (default: current directory)
  --sandbox <mode>          workspace-write | read-only | danger-full-access (default: workspace-write)
  --model <id>              Model override (default: Kimi-K3.2-Flash; e.g. Auto, Ultimate, Qwen4-Max, DeepSeek-V4-Pro, GLM-5.4)
  --effort <level>          Reasoning effort override (--reasoning-effort, default: inherit)
  --thinking <mode>         Thinking mode override (auto | adaptive | enabled | disabled)
  --add-dir <dir>           Repeatable --add-dir directory
  --no-bash                 Disable Bash tool in workspace-write mode (file edits only)
  --disallowed-tool <rule>  Repeatable extra --disallowed-tools entry
  --keep-mcp                Omit --strict-mcp-config (load local MCP servers)
  --persist-session         Omit --no-session-persistence
  --json                    Write raw stdout directly to --out-file
  --log-file <file>         Custom stderr log path (default: <outStem>.stderr.log)
  --stdout-log <file>       Custom stdout log path (default: <outStem>.stdout.log)
  --extra-arg <arg>         Repeatable extra argument forwarded to qodercli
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

resolve_qoder_exe() {
  local found=""
  if found="$(command -v qodercli 2>/dev/null)" && [[ -x "$found" ]]; then
    printf '%s' "$found"
    return 0
  fi
  if found="$(command -v qoder 2>/dev/null)" && [[ -x "$found" ]]; then
    printf '%s' "$found"
    return 0
  fi
  local cand
  for cand in \
    "$HOME/.qoder/bin/qodercli" \
    "$HOME/.qoder/bin/qoder" \
    "/opt/homebrew/bin/qodercli" \
    "/usr/local/bin/qodercli" \
    "$HOME/.npm-global/bin/qodercli" \
    "$HOME/.local/bin/qodercli"; do
    if [[ -x "$cand" ]]; then
      printf '%s' "$cand"
      return 0
    fi
  done
  die "qodercli executable not found in PATH or standard macOS/Linux locations"
}

array_contains() {
  local needle="$1"
  shift
  local item
  for item in "$@"; do
    if [[ "$item" == "$needle" ]]; then
      return 0
    fi
  done
  return 1
}

PROMPT_FILE=""
OUT_FILE=""
WORK_DIR="$(pwd)"
SANDBOX="workspace-write"
MODEL="Kimi-K3.2-Flash"
EFFORT=""
THINKING=""
ADD_DIRS=()
NO_BASH=0
DISALLOWED_TOOLS=()
KEEP_MCP=0
PERSIST_SESSION=0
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
    --effort)
      [[ $# -ge 2 ]] || die "--effort requires a value"
      EFFORT="$2"; shift 2 ;;
    --effort=*)
      EFFORT="${1#*=}"; shift ;;
    --thinking)
      [[ $# -ge 2 ]] || die "--thinking requires a value"
      THINKING="$2"; shift 2 ;;
    --thinking=*)
      THINKING="${1#*=}"; shift ;;
    --add-dir)
      [[ $# -ge 2 ]] || die "--add-dir requires a value"
      ADD_DIRS+=("$2"); shift 2 ;;
    --add-dir=*)
      ADD_DIRS+=("${1#*=}"); shift ;;
    --no-bash)
      NO_BASH=1; shift ;;
    --disallowed-tool)
      [[ $# -ge 2 ]] || die "--disallowed-tool requires a value"
      DISALLOWED_TOOLS+=("$2"); shift 2 ;;
    --disallowed-tool=*)
      DISALLOWED_TOOLS+=("${1#*=}"); shift ;;
    --keep-mcp)
      KEEP_MCP=1; shift ;;
    --persist-session)
      PERSIST_SESSION=1; shift ;;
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

case "$THINKING" in
  ""|auto|adaptive|enabled|disabled) ;;
  *) die "Invalid --thinking: $THINKING (expected auto, adaptive, enabled, or disabled)" ;;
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

LAUNCHER_EXE="$(resolve_qoder_exe)"

ARGS=(-p --output-format json)

if [[ "$PERSIST_SESSION" -eq 0 ]]; then
  ARGS+=(--no-session-persistence)
fi
if [[ "$KEEP_MCP" -eq 0 ]]; then
  ARGS+=(--strict-mcp-config)
fi

EFFECTIVE_DISALLOWED=()
if [[ "$SANDBOX" == "read-only" ]]; then
  ARGS+=(--permission-mode plan --allowed-tools "Read,Grep,Glob")
  EFFECTIVE_DISALLOWED+=(Bash Write Edit NotebookEdit EnterWorktree ExitWorktree)
elif [[ "$SANDBOX" == "workspace-write" ]]; then
  ARGS+=(--permission-mode dont_ask)
  if [[ "$NO_BASH" -eq 1 ]]; then
    ARGS+=(--allowed-tools "Read,Write,Edit,Glob,Grep")
    EFFECTIVE_DISALLOWED+=(EnterWorktree ExitWorktree Bash)
  else
    ARGS+=(--allowed-tools "Read,Write,Edit,Glob,Grep,Bash")
    EFFECTIVE_DISALLOWED+=(
      EnterWorktree
      ExitWorktree
      "Bash(git add:*)"
      "Bash(git commit:*)"
      "Bash(git push:*)"
      "Bash(git merge:*)"
      "Bash(git rebase:*)"
      "Bash(git reset:*)"
      "Bash(git checkout:*)"
      "Bash(git switch:*)"
      "Bash(git branch:*)"
      "Bash(git worktree:*)"
      "Bash(npm install:*)"
      "Bash(pnpm install:*)"
      "Bash(composer install:*)"
      "Bash(composer update:*)"
    )
  fi
elif [[ "$SANDBOX" == "danger-full-access" ]]; then
  ARGS+=(--dangerously-skip-permissions)
fi

if [[ ${#DISALLOWED_TOOLS[@]} -gt 0 ]]; then
  for tool in "${DISALLOWED_TOOLS[@]}"; do
    if [[ -n "$tool" ]]; then
      if [[ ${#EFFECTIVE_DISALLOWED[@]} -eq 0 ]] || ! array_contains "$tool" "${EFFECTIVE_DISALLOWED[@]}"; then
        EFFECTIVE_DISALLOWED+=("$tool")
      fi
    fi
  done
fi

if [[ ${#EFFECTIVE_DISALLOWED[@]} -gt 0 ]]; then
  for tool in "${EFFECTIVE_DISALLOWED[@]}"; do
    ARGS+=(--disallowed-tools "$tool")
  done
fi

if [[ -n "$MODEL" ]]; then
  ARGS+=(--model "$MODEL")
fi
if [[ -n "$EFFORT" ]]; then
  ARGS+=(--reasoning-effort "$EFFORT")
fi
if [[ -n "$THINKING" ]]; then
  ARGS+=(--thinking "$THINKING")
fi
if [[ ${#ADD_DIRS[@]} -gt 0 ]]; then
  for dir in "${ADD_DIRS[@]}"; do
    [[ -n "$dir" ]] && ARGS+=(--add-dir "$(resolve_abs_path "$dir")")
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
  printf 'PROMPT_FILE: %s\n' "$PROMPT_FULL"
  printf 'OUT_FILE: %s\n' "$OUT_FULL"
  printf 'STDOUT_LOG: %s\n' "$STDOUT_FULL"
  printf 'STDERR_LOG: %s\n' "$STDERR_FULL"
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
  TEMP_PROMPT="$(mktemp "${TMPDIR:-/tmp}/qoder-prompt.XXXXXX")"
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
  "$LAUNCHER_EXE" "${ARGS[@]}" < "$STDIN_FILE" > "$STDOUT_FULL" 2> "$STDERR_FULL"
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
detected_model = ""
is_error = False
denials_count = 0
total_credits = ""

if json_mode:
    final_text = raw
elif raw.strip():
    items = []
    try:
        parsed = json.loads(raw)
        items = parsed if isinstance(parsed, list) else [parsed]
    except Exception:
        for line in raw.splitlines():
            s = line.strip()
            if s.startswith("{") and s.endswith("}"):
                try:
                    obj = json.loads(s)
                    if isinstance(obj, dict):
                        items.append(obj)
                except Exception:
                    pass

    result_obj = None
    last_assistant_text = ""
    for item in items:
        if not isinstance(item, dict):
            continue
        mu = item.get("modelUsage")
        if isinstance(mu, dict) and mu:
            detected_model = ",".join(str(k) for k in mu.keys())
        if item.get("type") == "result":
            result_obj = item
        if item.get("type") == "message" and item.get("role") == "assistant":
            content = item.get("content")
            if isinstance(content, list):
                parts = [str(c["text"]) for c in content if isinstance(c, dict) and c.get("text")]
                if parts:
                    last_assistant_text = "\n".join(parts)
            elif isinstance(content, str) and content:
                last_assistant_text = content

    if isinstance(result_obj, dict):
        if result_obj.get("is_error") is True:
            is_error = True
        denials = result_obj.get("permission_denials")
        if isinstance(denials, list):
            denials_count = len(denials)
        elif denials:
            denials_count = 1
        if result_obj.get("total_credits") is not None:
            try:
                total_credits = f"{float(result_obj['total_credits']):.4f}"
            except Exception:
                pass
        if result_obj.get("result") is not None:
            final_text = str(result_obj["result"])
        elif last_assistant_text:
            final_text = last_assistant_text
    elif last_assistant_text:
        final_text = last_assistant_text
    else:
        final_text = raw

if final_text:
    with open(out_path, "w", encoding="utf-8", newline="") as f:
        f.write(final_text)

print(detected_model)
print("true" if is_error else "false")
print(denials_count)
print(total_credits)
PY
)"

{
  IFS= read -r DETECTED_MODEL
  IFS= read -r IS_ERROR
  IFS= read -r DENIALS_COUNT
  IFS= read -r TOTAL_CREDITS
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

MODEL_LABEL="auto"
if [[ -n "$MODEL" ]]; then
  MODEL_LABEL="$MODEL"
elif [[ -n "$DETECTED_MODEL" ]]; then
  MODEL_LABEL="$DETECTED_MODEL"
fi

CREDITS_SUFFIX=""
if [[ -n "$TOTAL_CREDITS" ]]; then
  CREDITS_SUFFIX=" credits=$TOTAL_CREDITS"
fi

printf 'exit_code=%s elapsed_sec=%s sandbox=%s model=%s is_error=%s permission_denials=%s%s out_bytes=%s\n' \
  "$EFFECTIVE_EXIT" "$ELAPSED_SEC" "$SANDBOX" "$MODEL_LABEL" "$IS_ERROR" "$DENIALS_COUNT" "$CREDITS_SUFFIX" "$OUT_BYTES"
printf 'out_file=%s\n' "$OUT_FULL"
printf 'stdout_log=%s\n' "$STDOUT_FULL"
printf 'stderr_log=%s\n' "$STDERR_FULL"

if [[ "$EFFECTIVE_EXIT" -ne 0 && -s "$STDERR_FULL" ]]; then
  printf '%s\n' '--- stderr tail (last 20 lines) ---'
  tail -n 20 "$STDERR_FULL"
fi

exit "$EFFECTIVE_EXIT"
