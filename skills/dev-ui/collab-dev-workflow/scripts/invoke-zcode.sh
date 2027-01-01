#!/usr/bin/env bash
set -euo pipefail

# Unified ZCode CLI launcher for macOS / Linux (Bash 3.2+ compatible).
# Parity with scripts/invoke-zcode.ps1:
# - Auto-discovers zcode in PATH or macOS ZCode.app bundled resources/glm/zcode.cjs
# - Uses ZCode.app ELECTRON_RUN_AS_NODE + app.asar @napi-rs/keyring preload hook on macOS when bundled
# - Injects ZCODE_BUILTIN_PROVIDER_CONFIG_FILE only for the child process
# - Strips UTF-8 BOM if present, attaches prompt file via --attach, parses --json output

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ASAR_HOOK_FILE="$SCRIPT_DIR/zcode-asar-hook.cjs"

usage() {
  cat <<'EOF'
Usage: invoke-zcode.sh --prompt-file <file> --out-file <file> [options] [-- <extra zcode args>]

Required:
  --prompt-file <file>              Path to UTF-8 prompt file
  --out-file <file>                 Path to write extracted response (or raw JSON with --json)

Optional:
  --work-dir <dir>                  Working directory (default: current directory)
  --sandbox <mode>                  workspace-write | read-only | danger-full-access (default: workspace-write)
  --mode <mode>                     build | edit | plan | yolo | guarded (default: yolo for write, plan for read-only)
  --attach <file>                   Repeatable extra --attach reference file
  --disallowed-tool <tool>          Repeatable whole-tool name for --disallowed-tools (e.g. Bash, Edit, Write)
  --no-bash                         Disable Bash tool
  --resume <sessionId>              Resume a specific ZCode session
  --continue                        Continue latest session in working directory
  --target <text>                   Use headless --target mode instead of default --prompt
  --locale <locale>                 Override ZCode locale (--locale)
  --zcode-entry <path>              Explicit zcode binary or zcode.cjs path (also ZCODE_CLI_ENTRY)
  --builtin-provider-config <path>  Explicit zcode-builtin.json path (also ZCODE_BUILTIN_PROVIDER_CONFIG_FILE)
  --json                            Write raw JSON stdout directly to --out-file
  --log-file <file>                 Custom stderr log path (default: <outStem>.stderr.log)
  --stdout-log <file>               Custom stdout log path (default: <outStem>.stdout.log)
  --extra-arg <arg>                 Repeatable extra argument forwarded to zcode
  --dry-run                         Validate inputs and print resolved entry & command without executing
  -h, --help                        Show this help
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

resolve_node_exe() {
  local found=""
  if found="$(command -v node 2>/dev/null)" && [[ -x "$found" ]]; then
    printf '%s' "$found"
    return 0
  fi
  local cand
  for cand in "/opt/homebrew/bin/node" "/usr/local/bin/node"; do
    if [[ -x "$cand" ]]; then
      printf '%s' "$cand"
      return 0
    fi
  done
  die "node executable not found in PATH (required to launch zcode.cjs)"
}

guess_builtin_provider_config() {
  local cjs_path="$1"
  local glm_dir res_dir guess
  glm_dir="$(dirname "$cjs_path")"
  res_dir="$(dirname "$glm_dir")"
  guess="$res_dir/config/provider/zcode-builtin.json"
  if [[ -f "$guess" ]]; then
    resolve_existing_path "$guess"
    return 0
  fi
  printf ''
}

find_zcode_bundled_cjs() {
  local cand
  for cand in \
    "/Applications/ZCode.app/Contents/Resources/glm/zcode.cjs" \
    "$HOME/Applications/ZCode.app/Contents/Resources/glm/zcode.cjs" \
    "/Applications/ZCode.app/Contents/Resources/app.asar.unpacked/resources/glm/zcode.cjs" \
    "$HOME/Applications/ZCode.app/Contents/Resources/app.asar.unpacked/resources/glm/zcode.cjs"; do
    if [[ -f "$cand" ]]; then
      resolve_existing_path "$cand"
      return 0
    fi
  done
  printf ''
}

PROMPT_FILE=""
OUT_FILE=""
WORK_DIR="$(pwd)"
SANDBOX="workspace-write"
MODE=""
ATTACHES=()
DISALLOWED_TOOLS=()
NO_BASH=0
RESUME=""
CONTINUE_MODE=0
TARGET=""
LOCALE=""
ZCODE_ENTRY=""
BUILTIN_PROVIDER_CONFIG=""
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
    --mode)
      [[ $# -ge 2 ]] || die "--mode requires a value"
      MODE="$2"; shift 2 ;;
    --mode=*)
      MODE="${1#*=}"; shift ;;
    --attach)
      [[ $# -ge 2 ]] || die "--attach requires a value"
      ATTACHES+=("$2"); shift 2 ;;
    --attach=*)
      ATTACHES+=("${1#*=}"); shift ;;
    --disallowed-tool)
      [[ $# -ge 2 ]] || die "--disallowed-tool requires a value"
      DISALLOWED_TOOLS+=("$2"); shift 2 ;;
    --disallowed-tool=*)
      DISALLOWED_TOOLS+=("${1#*=}"); shift ;;
    --no-bash)
      NO_BASH=1; shift ;;
    --resume)
      [[ $# -ge 2 ]] || die "--resume requires a value"
      RESUME="$2"; shift 2 ;;
    --resume=*)
      RESUME="${1#*=}"; shift ;;
    --continue)
      CONTINUE_MODE=1; shift ;;
    --target)
      [[ $# -ge 2 ]] || die "--target requires a value"
      TARGET="$2"; shift 2 ;;
    --target=*)
      TARGET="${1#*=}"; shift ;;
    --locale)
      [[ $# -ge 2 ]] || die "--locale requires a value"
      LOCALE="$2"; shift 2 ;;
    --locale=*)
      LOCALE="${1#*=}"; shift ;;
    --zcode-entry)
      [[ $# -ge 2 ]] || die "--zcode-entry requires a value"
      ZCODE_ENTRY="$2"; shift 2 ;;
    --zcode-entry=*)
      ZCODE_ENTRY="${1#*=}"; shift ;;
    --builtin-provider-config)
      [[ $# -ge 2 ]] || die "--builtin-provider-config requires a value"
      BUILTIN_PROVIDER_CONFIG="$2"; shift 2 ;;
    --builtin-provider-config=*)
      BUILTIN_PROVIDER_CONFIG="${1#*=}"; shift ;;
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

case "$MODE" in
  ""|build|edit|plan|yolo|guarded) ;;
  *) die "Invalid --mode: $MODE (expected build, edit, plan, yolo, or guarded)" ;;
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

# Resolve launcher (explicit -> PATH -> macOS ZCode.app bundled cjs)
ENTRY="${ZCODE_ENTRY:-${ZCODE_CLI_ENTRY:-}}"
PROVIDER_CONFIG="${BUILTIN_PROVIDER_CONFIG:-${ZCODE_BUILTIN_PROVIDER_CONFIG_FILE:-}}"
LAUNCHER_EXE=""
PREFIX_ARGS=()
RESOLVED_ENTRY=""
USE_ELECTRON_NODE=0
ASAR_NODE_MODULES=""

configure_cjs_runtime() {
  local cjs_path="$1"
  local glm_dir res_dir contents_dir electron_bin asar_path
  glm_dir="$(dirname "$cjs_path")"
  res_dir="$(dirname "$glm_dir")"
  contents_dir="$(dirname "$res_dir")"
  electron_bin="$contents_dir/MacOS/ZCode"
  asar_path="$res_dir/app.asar"

  if [[ -x "$electron_bin" && -f "$asar_path" && -f "$ASAR_HOOK_FILE" ]]; then
    LAUNCHER_EXE="$electron_bin"
    PREFIX_ARGS=(-r "$ASAR_HOOK_FILE" "$cjs_path")
    USE_ELECTRON_NODE=1
    ASAR_NODE_MODULES="$asar_path/node_modules"
  else
    LAUNCHER_EXE="$(resolve_node_exe)"
    PREFIX_ARGS=("$cjs_path")
  fi
}

if [[ -n "$ENTRY" ]]; then
  ENTRY_FULL="$(resolve_abs_path "$ENTRY")"
  [[ -f "$ENTRY_FULL" ]] || die "ZCodeEntry not found: $ENTRY_FULL"
  RESOLVED_ENTRY="$(resolve_existing_path "$ENTRY_FULL")"
  if [[ "$RESOLVED_ENTRY" == *.cjs || "$RESOLVED_ENTRY" == *.mjs || "$RESOLVED_ENTRY" == *.js ]]; then
    configure_cjs_runtime "$RESOLVED_ENTRY"
    if [[ -z "$PROVIDER_CONFIG" ]]; then
      PROVIDER_CONFIG="$(guess_builtin_provider_config "$RESOLVED_ENTRY")"
    fi
  else
    [[ -x "$RESOLVED_ENTRY" ]] || die "ZCodeEntry is not executable: $RESOLVED_ENTRY"
    LAUNCHER_EXE="$RESOLVED_ENTRY"
  fi
else
  if FOUND_ZCODE="$(command -v zcode 2>/dev/null)" && [[ -x "$FOUND_ZCODE" ]]; then
    LAUNCHER_EXE="$FOUND_ZCODE"
    RESOLVED_ENTRY="$FOUND_ZCODE"
  else
    BUNDLED_CJS="$(find_zcode_bundled_cjs)"
    if [[ -z "$BUNDLED_CJS" ]]; then
      die "zcode CLI not found in PATH or /Applications/ZCode.app (expected Contents/Resources/glm/zcode.cjs). Pass --zcode-entry or set ZCODE_CLI_ENTRY."
    fi
    configure_cjs_runtime "$BUNDLED_CJS"
    RESOLVED_ENTRY="$BUNDLED_CJS"
    if [[ -z "$PROVIDER_CONFIG" ]]; then
      PROVIDER_CONFIG="$(guess_builtin_provider_config "$BUNDLED_CJS")"
    fi
  fi
fi

if [[ -n "$MODE" ]]; then
  EFFECTIVE_MODE="$MODE"
elif [[ "$SANDBOX" == "read-only" ]]; then
  EFFECTIVE_MODE="plan"
else
  EFFECTIVE_MODE="yolo"
fi

EFFECTIVE_DISALLOWED=()
if [[ "$SANDBOX" == "read-only" ]]; then
  EFFECTIVE_DISALLOWED+=(Edit Write MultiEdit Bash)
fi
if [[ "$NO_BASH" -eq 1 ]]; then
  if [[ ${#EFFECTIVE_DISALLOWED[@]} -eq 0 ]] || ! array_contains "Bash" "${EFFECTIVE_DISALLOWED[@]}"; then
    EFFECTIVE_DISALLOWED+=(Bash)
  fi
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

TEMP_DIR=""
cleanup() {
  if [[ -n "$TEMP_DIR" && -d "$TEMP_DIR" ]]; then
    rm -rf "$TEMP_DIR"
  fi
}
trap cleanup EXIT

ATTACH_PROMPT_PATH="$PROMPT_FULL"
HAS_BOM="$(python3 -c '
import sys
with open(sys.argv[1], "rb") as f:
    print("1" if f.read(3) == b"\xef\xbb\xbf" else "0")
' "$PROMPT_FULL")"

if [[ "$HAS_BOM" == "1" ]]; then
  TEMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/zcode-prompt.XXXXXX")"
  ATTACH_PROMPT_PATH="$TEMP_DIR/prompt.md"
  python3 -c '
import sys
with open(sys.argv[1], "rb") as src, open(sys.argv[2], "wb") as dst:
    src.seek(3)
    dst.write(src.read())
' "$PROMPT_FULL" "$ATTACH_PROMPT_PATH"
fi

ARGS=()
if [[ ${#PREFIX_ARGS[@]} -gt 0 ]]; then
  ARGS+=("${PREFIX_ARGS[@]}")
fi

ARGS+=(
  --cwd "$WORK_DIR_FULL"
  --mode "$EFFECTIVE_MODE"
  --no-color
  --json
)

if [[ -n "$LOCALE" ]]; then
  ARGS+=(--locale "$LOCALE")
fi
if [[ -n "$RESUME" ]]; then
  ARGS+=(--resume "$RESUME")
elif [[ "$CONTINUE_MODE" -eq 1 ]]; then
  ARGS+=(--continue)
fi

if [[ ${#EFFECTIVE_DISALLOWED[@]} -gt 0 ]]; then
  DISALLOWED_CSV="$(IFS=,; printf '%s' "${EFFECTIVE_DISALLOWED[*]}")"
  ARGS+=(--disallowed-tools "$DISALLOWED_CSV")
fi

ARGS+=(--attach "$ATTACH_PROMPT_PATH")

if [[ ${#ATTACHES[@]} -gt 0 ]]; then
  for extra_attach in "${ATTACHES[@]}"; do
    if [[ -n "$extra_attach" ]]; then
      [[ -f "$extra_attach" ]] || die "Attach file not found: $extra_attach"
      ARGS+=(--attach "$(resolve_existing_path "$extra_attach")")
    fi
  done
fi

if [[ ${#EXTRA_ARGS[@]} -gt 0 ]]; then
  for extra in "${EXTRA_ARGS[@]}"; do
    [[ -n "$extra" ]] && ARGS+=("$extra")
  done
fi

if [[ -n "$TARGET" ]]; then
  ARGS+=(--target "$TARGET")
else
  ARGS+=(--prompt "请严格按照首个附件中的完整任务提示词执行，遵守所有文件白名单、禁改项与输出要求；完成后直接输出简洁执行报告。")
fi

if [[ "$DRY_RUN" -eq 1 ]]; then
  printf 'DRY_RUN: true\n'
  printf 'LAUNCHER: %s\n' "$LAUNCHER_EXE"
  printf 'ELECTRON_RUN_AS_NODE: %s\n' "$USE_ELECTRON_NODE"
  printf 'ASAR_NODE_MODULES: %s\n' "$ASAR_NODE_MODULES"
  printf 'RESOLVED_ENTRY: %s\n' "$RESOLVED_ENTRY"
  printf 'BUILTIN_PROVIDER_CONFIG: %s\n' "$PROVIDER_CONFIG"
  printf 'WORKDIR: %s\n' "$WORK_DIR_FULL"
  printf 'SANDBOX: %s\n' "$SANDBOX"
  printf 'MODE: %s\n' "$EFFECTIVE_MODE"
  printf 'PROMPT_FILE: %s\n' "$PROMPT_FULL"
  printf 'OUT_FILE: %s\n' "$OUT_FULL"
  printf 'STDOUT_LOG: %s\n' "$STDOUT_FULL"
  printf 'STDERR_LOG: %s\n' "$STDERR_FULL"
  printf 'ARGS: %s\n' "$(format_shell_cmd "${ARGS[@]}")"
  exit 0
fi

mkdir -p "$(dirname "$OUT_FULL")" "$(dirname "$STDOUT_FULL")" "$(dirname "$STDERR_FULL")"
rm -f "$OUT_FULL"

START_TS="$(python3 -c 'import time; print(f"{time.time():.6f}")')"

RUN_ENV=()
if [[ "$USE_ELECTRON_NODE" -eq 1 ]]; then
  RUN_ENV+=(ELECTRON_RUN_AS_NODE=1 "ZCODE_ASAR_NODE_MODULES=$ASAR_NODE_MODULES")
fi
if [[ -n "$PROVIDER_CONFIG" ]]; then
  RUN_ENV+=("ZCODE_BUILTIN_PROVIDER_CONFIG_FILE=$PROVIDER_CONFIG")
fi

set +e
(
  cd "$WORK_DIR_FULL"
  if [[ ${#RUN_ENV[@]} -gt 0 ]]; then
    env "${RUN_ENV[@]}" "$LAUNCHER_EXE" "${ARGS[@]}" > "$STDOUT_FULL" 2> "$STDERR_FULL"
  else
    "$LAUNCHER_EXE" "${ARGS[@]}" > "$STDOUT_FULL" 2> "$STDERR_FULL"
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
total_tokens = -1
is_error = False

if json_mode:
    final_text = raw
elif raw.strip():
    try:
        parsed = json.loads(raw)
        if isinstance(parsed, dict):
            if parsed.get("sessionId"):
                session_id = str(parsed["sessionId"])
            usage = parsed.get("usage")
            if isinstance(usage, dict) and usage.get("totalTokens") is not None:
                try:
                    total_tokens = int(usage["totalTokens"])
                except Exception:
                    total_tokens = -1
            proj = parsed.get("projection")
            if isinstance(proj, dict):
                status = str(proj.get("status", ""))
                if status in ("error", "failed"):
                    is_error = True
            if parsed.get("error"):
                is_error = True
            if parsed.get("response") is not None:
                final_text = str(parsed["response"])
            else:
                final_text = raw
        else:
            final_text = raw
    except Exception:
        final_text = raw

if final_text:
    with open(out_path, "w", encoding="utf-8", newline="") as f:
        f.write(final_text)

print(session_id)
print(total_tokens)
print("true" if is_error else "false")
PY
)"

{
  IFS= read -r SESSION_ID
  IFS= read -r TOTAL_TOKENS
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

SESSION_LABEL="${SESSION_ID:-none}"
printf 'exit_code=%s elapsed_sec=%s sandbox=%s mode=%s session_id=%s total_tokens=%s out_bytes=%s\n' \
  "$EFFECTIVE_EXIT" "$ELAPSED_SEC" "$SANDBOX" "$EFFECTIVE_MODE" "$SESSION_LABEL" "$TOTAL_TOKENS" "$OUT_BYTES"
printf 'out_file=%s\n' "$OUT_FULL"
printf 'stdout_log=%s\n' "$STDOUT_FULL"
printf 'stderr_log=%s\n' "$STDERR_FULL"

if [[ "$EFFECTIVE_EXIT" -ne 0 && -s "$STDERR_FULL" ]]; then
  printf '%s\n' '--- stderr tail (last 20 lines) ---'
  tail -n 20 "$STDERR_FULL"
fi

exit "$EFFECTIVE_EXIT"
