#!/usr/bin/env bash
set -euo pipefail

# Unified Codex CLI launcher for macOS / Linux (Bash 3.2+ compatible).
# Parity with scripts/invoke-codex.ps1:
# - Strips UTF-8 BOM from prompt file if present
# - Redirects prompt file to codex exec stdin (-)
# - Captures final message to --out-file and logs stdout/stderr separately

usage() {
  cat <<'EOF'
Usage: invoke-codex.sh --prompt-file <file> --out-file <file> [options] [-- <extra codex args>]

Required:
  --prompt-file <file>      Path to UTF-8 prompt file
  --out-file <file>         Path to write final Codex message (-o)

Optional:
  --work-dir <dir>          Working directory (default: current directory)
  --sandbox <mode>          read-only | workspace-write | danger-full-access (default: read-only)
  --model <name>            Model override (default: gpt-6.3-astra for read-only, gpt-6.1-sol for write; pass "" to inherit config.toml)
  --effort <level>          Reasoning effort override (e.g. low, medium, high, xhigh, ultra)
  --config <k=v>            Repeatable -c <key=value> override
  --add-dir <dir>           Repeatable --add-dir writable directory
  --image <file>            Repeatable -i image attachment
  --output-schema <file>    Path to JSON Schema file (--output-schema)
  --log-file <file>         Custom stderr log path (default: <outStem>.stderr.log)
  --stdout-log <file>       Custom stdout log path (default: <outStem>.stdout.log)
  --json                    Enable --json (JSONL event stream on stdout)
  --persist-session         Omit --ephemeral so session can be resumed
  --require-git-repo        Omit --skip-git-repo-check
  --extra-arg <arg>         Repeatable extra argument forwarded to codex exec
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

resolve_codex_exe() {
  local found=""
  if found="$(command -v codex 2>/dev/null)" && [[ -x "$found" ]]; then
    printf '%s' "$found"
    return 0
  fi
  local cand
  for cand in \
    "/opt/homebrew/bin/codex" \
    "/usr/local/bin/codex" \
    "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex"; do
    if [[ -x "$cand" ]]; then
      printf '%s' "$cand"
      return 0
    fi
  done
  die "codex executable not found in PATH or standard macOS locations"
}

PROMPT_FILE=""
OUT_FILE=""
WORK_DIR="$(pwd)"
SANDBOX="read-only"
MODEL=""
MODEL_SET=0
EFFORT=""
CONFIGS=()
ADD_DIRS=()
IMAGES=()
OUTPUT_SCHEMA=""
LOG_FILE=""
STDOUT_LOG=""
JSON_MODE=0
PERSIST_SESSION=0
REQUIRE_GIT_REPO=0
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
      MODEL="$2"; MODEL_SET=1; shift 2 ;;
    --model=*)
      MODEL="${1#*=}"; MODEL_SET=1; shift ;;
    --effort)
      [[ $# -ge 2 ]] || die "--effort requires a value"
      EFFORT="$2"; shift 2 ;;
    --effort=*)
      EFFORT="${1#*=}"; shift ;;
    --config)
      [[ $# -ge 2 ]] || die "--config requires a value"
      CONFIGS+=("$2"); shift 2 ;;
    --config=*)
      CONFIGS+=("${1#*=}"); shift ;;
    --add-dir)
      [[ $# -ge 2 ]] || die "--add-dir requires a value"
      ADD_DIRS+=("$2"); shift 2 ;;
    --add-dir=*)
      ADD_DIRS+=("${1#*=}"); shift ;;
    --image)
      [[ $# -ge 2 ]] || die "--image requires a value"
      IMAGES+=("$2"); shift 2 ;;
    --image=*)
      IMAGES+=("${1#*=}"); shift ;;
    --output-schema)
      [[ $# -ge 2 ]] || die "--output-schema requires a value"
      OUTPUT_SCHEMA="$2"; shift 2 ;;
    --output-schema=*)
      OUTPUT_SCHEMA="${1#*=}"; shift ;;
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
    --json)
      JSON_MODE=1; shift ;;
    --persist-session)
      PERSIST_SESSION=1; shift ;;
    --require-git-repo)
      REQUIRE_GIT_REPO=1; shift ;;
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
  read-only|workspace-write|danger-full-access) ;;
  *) die "Invalid --sandbox: $SANDBOX (expected read-only, workspace-write, or danger-full-access)" ;;
esac

if [[ "$MODEL_SET" -eq 0 ]]; then
  if [[ "$SANDBOX" == "read-only" ]]; then
    MODEL="gpt-6.3-astra"
  else
    MODEL="gpt-6.1-sol"
  fi
fi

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

CODEX_EXE="$(resolve_codex_exe)"

ARGS=(
  exec
  --sandbox "$SANDBOX"
  --color never
  -C "$WORK_DIR_FULL"
  -o "$OUT_FULL"
)

if [[ "$PERSIST_SESSION" -eq 0 ]]; then
  ARGS+=(--ephemeral)
fi
if [[ "$REQUIRE_GIT_REPO" -eq 0 ]]; then
  ARGS+=(--skip-git-repo-check)
fi
if [[ "$JSON_MODE" -eq 1 ]]; then
  ARGS+=(--json)
fi
if [[ -n "$MODEL" ]]; then
  ARGS+=(-m "$MODEL")
fi
if [[ -n "$EFFORT" ]]; then
  ARGS+=(-c "model_reasoning_effort=\"${EFFORT}\"")
fi
if [[ ${#CONFIGS[@]} -gt 0 ]]; then
  for kv in "${CONFIGS[@]}"; do
    [[ -n "$kv" ]] && ARGS+=(-c "$kv")
  done
fi
if [[ ${#ADD_DIRS[@]} -gt 0 ]]; then
  for dir in "${ADD_DIRS[@]}"; do
    [[ -n "$dir" ]] && ARGS+=(--add-dir "$(resolve_abs_path "$dir")")
  done
fi
if [[ ${#IMAGES[@]} -gt 0 ]]; then
  for img in "${IMAGES[@]}"; do
    if [[ -n "$img" ]]; then
      [[ -f "$img" ]] || die "Image file not found: $img"
      ARGS+=(-i "$(resolve_existing_path "$img")")
    fi
  done
fi
if [[ -n "$OUTPUT_SCHEMA" ]]; then
  [[ -f "$OUTPUT_SCHEMA" ]] || die "OutputSchema not found: $OUTPUT_SCHEMA"
  ARGS+=(--output-schema "$(resolve_existing_path "$OUTPUT_SCHEMA")")
fi
if [[ ${#EXTRA_ARGS[@]} -gt 0 ]]; then
  for extra in "${EXTRA_ARGS[@]}"; do
    [[ -n "$extra" ]] && ARGS+=("$extra")
  done
fi
ARGS+=(-)

MODEL_LABEL="${MODEL:-<config.toml>}"

if [[ "$DRY_RUN" -eq 1 ]]; then
  printf 'DRY_RUN: true\n'
  printf 'CODEX_EXE: %s\n' "$CODEX_EXE"
  printf 'MODEL: %s\n' "$MODEL_LABEL"
  printf 'WORKDIR: %s\n' "$WORK_DIR_FULL"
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
  TEMP_PROMPT="$(mktemp "${TMPDIR:-/tmp}/codex-prompt.XXXXXX")"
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
  "$CODEX_EXE" "${ARGS[@]}" < "$STDIN_FILE" > "$STDOUT_FULL" 2> "$STDERR_FULL"
)
EXIT_CODE=$?
set -e

ELAPSED_SEC="$(python3 -c 'import sys, time; print(f"{max(0.0, time.time() - float(sys.argv[1])):.1f}")' "$START_TS")"

if [[ -f "$OUT_FULL" ]]; then
  OUT_BYTES="$(wc -c < "$OUT_FULL" | tr -d ' ')"
else
  OUT_BYTES="-1"
fi

printf 'exit_code=%s elapsed_sec=%s sandbox=%s model=%s out_bytes=%s\n' "$EXIT_CODE" "$ELAPSED_SEC" "$SANDBOX" "$MODEL_LABEL" "$OUT_BYTES"
printf 'out_file=%s\n' "$OUT_FULL"
printf 'stdout_log=%s\n' "$STDOUT_FULL"
printf 'stderr_log=%s\n' "$STDERR_FULL"

if [[ "$EXIT_CODE" -ne 0 && -s "$STDERR_FULL" ]]; then
  printf '%s\n' '--- stderr tail (last 20 lines) ---'
  tail -n 20 "$STDERR_FULL"
fi

exit "$EXIT_CODE"
