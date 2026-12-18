#!/usr/bin/env bash
# Install MCPProxy on macOS and configure managed upstream MCP servers from
# mcpproxy/servers.manifest.json, with optional LaunchAgent auto-start and
# AI client integrations (Antigravity, Codex, Claude Code).
#
# Compatible with macOS default Bash 3.2 (no Bash 4+ features, no jq required).
# Requires: curl, tar, node (Node.js LTS) & npm.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKILL_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
ASSET_ROOT="${SKILL_ROOT}/assets"
MANIFEST_PATH="${ASSET_ROOT}/servers.manifest.json"
DATA_DIR="${HOME}/.mcpproxy"
CONFIG_PATH="${DATA_DIR}/mcp_config.json"
LOG_DIR="${HOME}/Library/Logs/mcpproxy"
LAUNCH_AGENTS_DIR="${HOME}/Library/LaunchAgents"
PLIST_LABEL="com.mcpproxy"
PLIST_PATH="${LAUNCH_AGENTS_DIR}/${PLIST_LABEL}.plist"
TIMESTAMP="$(date +%Y%m%d-%H%M%S)"
TMP_DIR=""
RELEASE_TMP=""
SECRETS_TMP=""

cleanup() {
  [ -n "$TMP_DIR" ] && [ -d "$TMP_DIR" ] && rm -rf "$TMP_DIR" || true
  [ -n "$RELEASE_TMP" ] && [ -f "$RELEASE_TMP" ] && rm -f "$RELEASE_TMP" || true
  [ -n "$SECRETS_TMP" ] && [ -f "$SECRETS_TMP" ] && rm -f "$SECRETS_TMP" || true
}
trap cleanup EXIT

STATUS_ONLY=0
DRY_RUN=0
TARGET_VERSION=""
INSTALL_METHOD="tar"
FORCE_REINSTALL=0
SKIP_PROXY_INSTALL=0
SKIP_DEPS=0
SKIP_STARTUP=0
SKIP_START=0
SECRETS_FILE=""
SERVERS_ARG=""
CLIENTS_ARG=""
NON_INTERACTIVE=0
LISTEN_ADDR=""

usage() {
  cat <<'EOF'
Usage: ./scripts/install-mcpproxy.sh [options]

Options:
  --status                  Read-only status check (binary, servers, LaunchAgent, clients)
  --dry-run                 Print planned actions without making changes
  --version <tag>           Target MCPProxy version (default: latest, or e.g. v0.77.0)
  --install-method <mode>   Install mode: tar (default, ~/.local/bin), brew, or cask
  --force-reinstall         Reinstall MCPProxy even if already up to date
  --skip-proxy-install      Skip installing/upgrading MCPProxy binary
  --skip-deps               Skip installing local MCP dependencies (e.g. npm global)
  --skip-startup            Do not configure macOS LaunchAgent auto-start
  --skip-start              Do not start/restart MCPProxy after setup
  --secrets-file <path>     Path to local secrets JSON or .env file
  --servers <list>          Comma-separated servers to install (names/numbers), 'all', or 'none'
  --clients <list>          Comma-separated clients: antigravity,codex,claude,none
  --non-interactive         Disable all interactive prompts
  --listen <host:port>      Listen address (default: 127.0.0.1:8080)
  -h, --help                Show this help message

Examples:
  ./scripts/install-mcpproxy.sh --status
  ./scripts/install-mcpproxy.sh --dry-run
  ./scripts/install-mcpproxy.sh
  ./scripts/install-mcpproxy.sh --servers gitee,codegraph --clients antigravity,codex
  ./scripts/install-mcpproxy.sh --install-method cask --servers all --clients antigravity,codex
  ./scripts/install-mcpproxy.sh --non-interactive --servers gitee,openpencil --secrets-file ~/.mcpproxy/mcp-secrets.local.json
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --status) STATUS_ONLY=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    --version) TARGET_VERSION="${2:-}"; shift 2 ;;
    --install-method) INSTALL_METHOD="${2:-}"; shift 2 ;;
    --force-reinstall) FORCE_REINSTALL=1; shift ;;
    --skip-proxy-install) SKIP_PROXY_INSTALL=1; shift ;;
    --skip-deps) SKIP_DEPS=1; shift ;;
    --skip-startup) SKIP_STARTUP=1; shift ;;
    --skip-start) SKIP_START=1; shift ;;
    --secrets-file) SECRETS_FILE="${2:-}"; shift 2 ;;
    --servers) SERVERS_ARG="${2:-}"; shift 2 ;;
    --clients) CLIENTS_ARG="${2:-}"; shift 2 ;;
    --non-interactive) NON_INTERACTIVE=1; shift ;;
    --listen) LISTEN_ADDR="${2:-}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *)
      echo "[ERR]  Unknown option: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

section() { printf "\n\033[36m=== %s ===\033[0m\n" "$1"; }
info()    { printf "[INFO] %s\n" "$1"; }
ok()      { printf "\033[32m[OK]   %s\033[0m\n" "$1"; }
warn()    { printf "\033[33m[WARN] %s\033[0m\n" "$1"; }
plan()    { printf "\033[35m[PLAN] %s\033[0m\n" "$1"; }
err()     { printf "\033[31m[ERR]  %s\033[0m\n" "$1" >&2; }

if [ "$(uname -s)" != "Darwin" ] && [ "${MCPPROXY_ALLOW_NON_DARWIN_TEST:-0}" != "1" ]; then
  err "This script is for macOS (Darwin). On Windows, run .\\scripts\\install-mcpproxy.ps1 instead."
  exit 1
fi

if [ ! -f "$MANIFEST_PATH" ]; then
  err "Manifest not found: $MANIFEST_PATH"
  exit 1
fi

if ! command -v node >/dev/null 2>&1; then
  err "Node.js (node) is required (for JSON/config management and codegraph MCP). Install Node.js LTS first (e.g. brew install node)."
  exit 1
fi

NODE_BIN="$(command -v node)"
NPM_BIN="$(command -v npm || true)"

# Read manifest defaults via Node
GH_REPO="$("$NODE_BIN" -e 'const m=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8")); console.log((m.mcpproxy&&m.mcpproxy.repo)||"smart-mcp-proxy/mcpproxy-go");' "$MANIFEST_PATH")"
if [ -z "$TARGET_VERSION" ]; then
  TARGET_VERSION="$("$NODE_BIN" -e 'const m=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8")); console.log((m.mcpproxy&&m.mcpproxy.default_version)||"latest");' "$MANIFEST_PATH")"
fi
if [ -z "$LISTEN_ADDR" ]; then
  LISTEN_ADDR="$("$NODE_BIN" -e 'const m=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8")); console.log((m.mcpproxy&&m.mcpproxy.listen)||"127.0.0.1:8080");' "$MANIFEST_PATH")"
fi

get_macos_arch() {
  local raw
  raw="$(uname -m)"
  case "$raw" in
    arm64|aarch64) echo "arm64" ;;
    x86_64|amd64)  echo "amd64" ;;
    *)             echo "amd64" ;;
  esac
}

find_mcpproxy_bin() {
  local candidates=(
    "${HOME}/.local/bin/mcpproxy"
    "/opt/homebrew/bin/mcpproxy"
    "/usr/local/bin/mcpproxy"
    "/Applications/mcpproxy.app/Contents/MacOS/mcpproxy"
    "${HOME}/Applications/mcpproxy.app/Contents/MacOS/mcpproxy"
  )
  local p
  for p in "${candidates[@]}"; do
    if [ -x "$p" ]; then
      echo "$p"
      return 0
    fi
  done
  if command -v mcpproxy >/dev/null 2>&1; then
    command -v mcpproxy
    return 0
  fi
  return 1
}

get_installed_version() {
  local bin="$1"
  if [ -z "$bin" ] || [ ! -x "$bin" ]; then
    return 0
  fi
  "$bin" --version 2>&1 | sed -nE 's/.*(v[0-9]+\.[0-9]+\.[0-9]+([+-][A-Za-z0-9.-]+)?).*/\1/p' | head -n 1 || true
}

find_cua_driver_bin() {
  local candidates=(
    "${HOME}/.local/bin/cua-driver"
    "/opt/homebrew/bin/cua-driver"
    "/usr/local/bin/cua-driver"
  )
  local p
  for p in "${candidates[@]}"; do
    if [ -x "$p" ]; then
      echo "$p"
      return 0
    fi
  done
  if command -v cua-driver >/dev/null 2>&1; then
    command -v cua-driver
    return 0
  fi
  return 1
}

get_cua_driver_version() {
  local bin="$1"
  if [ -z "$bin" ] || [ ! -x "$bin" ]; then
    return 0
  fi
  "$bin" --version 2>&1 | sed -nE 's/.*([0-9]+\.[0-9]+\.[0-9]+([+-][A-Za-z0-9.-]+)?).*/\1/p' | head -n 1 || true
}

mask_secret() {
  local val="$1"
  local len="${#val}"
  if [ "$len" -eq 0 ]; then
    echo "(empty)"
  elif [ "$len" -le 8 ]; then
    echo "****"
  else
    printf "****%s\n" "${val:$((len - 4)):4}"
  fi
}

strip_bearer() {
  printf "%s" "$1" | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//; s/^[Bb][Ee][Aa][Rr][Ee][Rr][[:space:]]+//'
}

prompt_yes_no() {
  local question="$1"
  local default_yes="$2" # 1 or 0
  local hint="[y/N]"
  if [ "$default_yes" = "1" ]; then hint="[Y/n]"; fi
  local ans norm
  while true; do
    printf "%s %s: " "$question" "$hint"
    read -r ans || ans=""
    if [ -z "$ans" ]; then
      [ "$default_yes" = "1" ] && return 0 || return 1
    fi
    norm="$(printf "%s" "$ans" | tr '[:upper:]' '[:lower:]')"
    case "$norm" in
      y|yes) return 0 ;;
      n|no)  return 1 ;;
      *)     warn "Please answer y or n." ;;
    esac
  done
}

get_port_from_listen() {
  local port
  port="$(printf "%s" "$1" | sed -nE 's/.*:([0-9]+)$/\1/p')"
  if [ -n "$port" ]; then echo "$port"; else echo "8080"; fi
}

get_client_endpoint() {
  printf "http://localhost:%s/mcp/all" "$(get_port_from_listen "$1")"
}

get_health_url() {
  case "$1" in
    http://*|https://*) printf "%s/api/v1/status" "${1%/}" ;;
    *)                  printf "http://%s/api/v1/status" "$1" ;;
  esac
}

is_proxy_online() {
  local listen="$1"
  local api_key="$2"
  local url
  url="$(get_health_url "$listen")"
  if [ -n "$api_key" ]; then
    curl -fsS --max-time 2 -H "X-API-Key: ${api_key}" "$url" >/dev/null 2>&1
  else
    curl -fsS --max-time 2 "$url" >/dev/null 2>&1
  fi
}

backup_file() {
  local target="$1"
  if [ -f "$target" ]; then
    local bak="${target}.bak-${TIMESTAMP}"
    cp -p "$target" "$bak"
    echo "$bak"
  fi
}

stop_mcpproxy_service() {
  local uid
  uid="$(id -u)"
  if [ -f "$PLIST_PATH" ] && command -v launchctl >/dev/null 2>&1; then
    launchctl bootout "gui/${uid}" "$PLIST_PATH" >/dev/null 2>&1 || \
      launchctl unload "$PLIST_PATH" >/dev/null 2>&1 || true
  fi
  pkill -x mcpproxy >/dev/null 2>&1 || true
  sleep 1
}

# ---------------------------------------------------------------------------
# Status Mode (Read-Only)
# ---------------------------------------------------------------------------
show_status() {
  section "MCPProxy Status (macOS)"
  local bin ver cfg_listen cfg_key online_str plist_str
  bin="$(find_mcpproxy_bin || true)"
  ver="$(get_installed_version "$bin")"

  cfg_listen="$LISTEN_ADDR"
  cfg_key=""
  if [ -f "$CONFIG_PATH" ]; then
    cfg_listen="$("$NODE_BIN" -e 'const c=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8")); console.log(c.listen||process.argv[2]);' "$CONFIG_PATH" "$LISTEN_ADDR")"
    cfg_key="$("$NODE_BIN" -e 'const c=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8")); console.log(c.api_key||"");' "$CONFIG_PATH")"
  fi

  if is_proxy_online "$cfg_listen" "$cfg_key"; then online_str="ONLINE"; else online_str="OFFLINE"; fi
  if [ -f "$PLIST_PATH" ]; then plist_str="configured (${PLIST_PATH})"; else plist_str="missing"; fi

  printf "  Binary      : %s\n" "${bin:-NOT INSTALLED}"
  printf "  Version     : %s\n" "${ver:--}"
  printf "  Config      : %s (%s)\n" "$CONFIG_PATH" "$([ -f "$CONFIG_PATH" ] && echo "exists" || echo "missing")"
  printf "  Listen      : %s\n" "$cfg_listen"
  printf "  API Key     : %s\n" "$(mask_secret "$cfg_key")"
  printf "  Service     : %s\n" "$online_str"
  printf "  LaunchAgent : %s\n" "$plist_str"

  section "Managed Upstream Servers (macOS Manifest)"
  local npm_root="" cua_bin="" cua_ver=""
  if [ -n "$NPM_BIN" ]; then
    npm_root="$("$NPM_BIN" root -g 2>/dev/null | head -n 1 || true)"
  fi
  cua_bin="$(find_cua_driver_bin || true)"
  cua_ver="$(get_cua_driver_version "$cua_bin")"

  "$NODE_BIN" -e '
const fs = require("fs");
const path = require("path");
const manifest = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
const cfgPath = process.argv[2];
const npmRoot = process.argv[3];
const cuaBin = process.argv[4];
const cuaVer = process.argv[5];
let existingServers = [];
if (fs.existsSync(cfgPath)) {
  const cfg = JSON.parse(fs.readFileSync(cfgPath, "utf8"));
  existingServers = Array.isArray(cfg.mcpServers) ? cfg.mcpServers : [];
}
const mask = (v) => !v ? "(empty)" : (v.length <= 8 ? "****" : "****" + v.slice(-4));
const stripBearer = (v) => (v || "").trim().replace(/^bearer\s+/i, "");

const managedNames = [];
console.log("  " + "NAME".padEnd(22) + "PROTOCOL".padEnd(18) + "CONFIG".padEnd(10) + "DEPENDENCY");
console.log("  " + "----".padEnd(22) + "--------".padEnd(18) + "------".padEnd(10) + "----------");
for (const srv of manifest.servers || []) {
  const plats = Array.isArray(srv.platforms) ? srv.platforms : [];
  if (plats.length > 0 && !plats.includes("macos")) {
    console.log("  " + srv.name.padEnd(22) + srv.protocol.padEnd(18) + "skipped".padEnd(10) + "windows-only");
    continue;
  }
  managedNames.push(srv.name);
  const match = existingServers.find((s) => s && s.name === srv.name);
  const cfgState = !match ? "missing" : (match.enabled ? "enabled" : "disabled");
  let dep = "n/a";
  if (srv.installer === "npm-global") {
    const full = npmRoot && srv.entrypoint_rel ? path.join(npmRoot, srv.entrypoint_rel) : "";
    dep = (full && fs.existsSync(full)) ? "installed" : "missing";
  } else if (srv.installer === "cua-driver") {
    dep = cuaBin ? (cuaVer ? `installed (v${cuaVer})` : "installed") : "missing";
  } else if (srv.auth) {
    const raw = (match && match.headers && match.headers.Authorization) || "";
    const tok = stripBearer(raw);
    dep = tok ? ("token " + mask(tok)) : "token missing";
  }
  console.log("  " + srv.name.padEnd(22) + srv.protocol.padEnd(18) + cfgState.padEnd(10) + dep);
}
const extras = existingServers.filter((s) => s && s.name && !managedNames.includes(s.name)).map((s) => s.name);
if (extras.length > 0) {
  console.log("\n  Extra local servers preserved: " + extras.join(", "));
}
' "$MANIFEST_PATH" "$CONFIG_PATH" "$npm_root" "$cua_bin" "$cua_ver"

  section "Client Integrations"
  local ag_path="${HOME}/.gemini/antigravity/mcp_config.json"
  local codex_path="${HOME}/.codex/config.toml"
  local claude_path="${HOME}/.claude.json"
  local ag_state="not configured" codex_state="not configured" claude_state="not configured"

  if [ -f "$ag_path" ]; then
    if grep -q '"mcpproxy"' "$ag_path" 2>/dev/null; then ag_state="configured"; else ag_state="file exists (no mcpproxy)"; fi
  fi
  if [ -f "$codex_path" ]; then
    if grep -q '\[mcp_servers\.mcpproxy\]' "$codex_path" 2>/dev/null; then codex_state="configured"; else codex_state="file exists (no mcpproxy)"; fi
  fi
  if [ -f "$claude_path" ]; then
    if grep -q '"mcpproxy"' "$claude_path" 2>/dev/null; then claude_state="configured"; else claude_state="file exists (no mcpproxy)"; fi
  fi

  printf "  Antigravity : %s (%s)\n" "$ag_state" "$ag_path"
  printf "  Codex       : %s (%s)\n" "$codex_state" "$codex_path"
  printf "  Claude Code : %s (%s)\n" "$claude_state" "$claude_path"
}

if [ "$STATUS_ONLY" -eq 1 ]; then
  show_status
  exit 0
fi

# ---------------------------------------------------------------------------
# Step 1: Install / Upgrade MCPProxy
# ---------------------------------------------------------------------------
section "Step 1: MCPProxy Binary (macOS)"
ARCH="$(get_macos_arch)"
PROXY_BIN="$(find_mcpproxy_bin || true)"
INSTALLED_VER="$(get_installed_version "$PROXY_BIN")"

if [ "$SKIP_PROXY_INSTALL" -eq 1 ]; then
  info "Skipped MCPProxy binary installation (--skip-proxy-install)."
  if [ -n "$PROXY_BIN" ]; then
    ok "Using existing MCPProxy (${INSTALLED_VER:-unknown}) at $PROXY_BIN"
  else
    warn "mcpproxy binary was not found on this machine."
  fi
else
  case "$INSTALL_METHOD" in
    brew|cask)
      if ! command -v brew >/dev/null 2>&1; then
        err "Homebrew (brew) not found. Install Homebrew first or use --install-method tar."
        exit 1
      fi
      if [ "$DRY_RUN" -eq 1 ]; then
        if [ "$INSTALL_METHOD" = "cask" ]; then
          plan "Would run: brew install --cask smart-mcp-proxy/mcpproxy/mcpproxy"
        else
          plan "Would run: brew install smart-mcp-proxy/mcpproxy/mcpproxy"
        fi
      else
        if [ "$INSTALL_METHOD" = "cask" ]; then
          info "Installing/upgrading MCPProxy cask via Homebrew..."
          brew install --cask smart-mcp-proxy/mcpproxy/mcpproxy || brew upgrade --cask smart-mcp-proxy/mcpproxy/mcpproxy || true
        else
          info "Installing/upgrading MCPProxy CLI via Homebrew..."
          brew install smart-mcp-proxy/mcpproxy/mcpproxy || brew upgrade smart-mcp-proxy/mcpproxy/mcpproxy || true
        fi
        PROXY_BIN="$(find_mcpproxy_bin || true)"
        INSTALLED_VER="$(get_installed_version "$PROXY_BIN")"
        ok "MCPProxy ready (${INSTALLED_VER:-unknown}) at ${PROXY_BIN:-/Applications/mcpproxy.app}"
      fi
      ;;
    tar)
      API_URL="https://api.github.com/repos/${GH_REPO}/releases/latest"
      if [ "$TARGET_VERSION" != "latest" ]; then
        TAG_NORM="$TARGET_VERSION"
        case "$TAG_NORM" in v*) ;; *) TAG_NORM="v${TAG_NORM}" ;; esac
        API_URL="https://api.github.com/repos/${GH_REPO}/releases/tags/${TAG_NORM}"
      fi
      info "Checking GitHub release (${TARGET_VERSION}) for ${GH_REPO} (darwin/${ARCH})..."
      RELEASE_TMP="$(mktemp)"
      curl -fsSL -H "User-Agent: my-skills-mcpproxy-installer" "$API_URL" -o "$RELEASE_TMP"
      TARGET_TAG="$("$NODE_BIN" -e 'const r=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8")); console.log(r.tag_name||"");' "$RELEASE_TMP")"
      ASSET_URL="$("$NODE_BIN" -e '
const r = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
const arch = process.argv[2];
const re = new RegExp(`^mcpproxy-(?!latest-).*darwin-${arch}\\.tar\\.gz$`);
let a = (r.assets || []).find((x) => re.test(x.name));
if (!a) a = (r.assets || []).find((x) => x.name.includes(`darwin-${arch}.tar.gz`));
console.log(a ? a.browser_download_url : "");
' "$RELEASE_TMP" "$ARCH")"

      info "Target release: ${TARGET_TAG} | Installed: ${INSTALLED_VER:-none}"
      if [ "$FORCE_REINSTALL" -eq 0 ] && [ -n "$PROXY_BIN" ] && [ "$INSTALLED_VER" = "$TARGET_TAG" ]; then
        ok "MCPProxy ${INSTALLED_VER} is already up to date (${PROXY_BIN})."
      else
        if [ -z "$ASSET_URL" ]; then
          err "Could not find darwin-${ARCH}.tar.gz asset in release ${TARGET_TAG}."
          exit 1
        fi
        TARGET_BIN_DIR="${HOME}/.local/bin"
        TARGET_BIN="${TARGET_BIN_DIR}/mcpproxy"
        if [ "$DRY_RUN" -eq 1 ]; then
          plan "Would download ${ASSET_URL}"
          plan "Would extract mcpproxy binary -> ${TARGET_BIN}"
        else
          TMP_DIR="$(mktemp -d)"
          ARCHIVE_PATH="${TMP_DIR}/mcpproxy.tar.gz"
          info "Downloading ${ASSET_URL}..."
          curl -fL --progress-bar "$ASSET_URL" -o "$ARCHIVE_PATH"
          tar -xzf "$ARCHIVE_PATH" -C "$TMP_DIR"
          EXTRACTED_BIN="$(find "$TMP_DIR" -type f -name 'mcpproxy' | head -n 1 || true)"
          if [ -z "$EXTRACTED_BIN" ]; then
            err "Archive did not contain an 'mcpproxy' binary."
            exit 1
          fi
          stop_mcpproxy_service
          mkdir -p "$TARGET_BIN_DIR"
          cp "$EXTRACTED_BIN" "$TARGET_BIN"
          chmod +x "$TARGET_BIN"
          PROXY_BIN="$TARGET_BIN"
          INSTALLED_VER="$(get_installed_version "$PROXY_BIN")"
          ok "Installed MCPProxy ${INSTALLED_VER:-$TARGET_TAG} at ${PROXY_BIN}"
          case ":${PATH}:" in
            *":${TARGET_BIN_DIR}:"*) ;;
            *) warn "${TARGET_BIN_DIR} is not in your PATH yet. Add 'export PATH=\"\$HOME/.local/bin:\$PATH\"' to ~/.zshrc." ;;
          esac
        fi
      fi
      ;;
    *)
      err "Invalid --install-method '${INSTALL_METHOD}'. Use tar, brew, or cask."
      exit 1
      ;;
  esac
fi

# ---------------------------------------------------------------------------
# Step 2: Resolve Secrets & API Key
# ---------------------------------------------------------------------------
section "Step 2: Secrets & API Key"
SECRETS_TMP="$(mktemp)"
chmod 600 "$SECRETS_TMP"

"$NODE_BIN" -e '
const fs = require("fs");
const path = require("path");
const crypto = require("crypto");

const manifestPath = process.argv[1];
const skillRoot = process.argv[2];
const assetRoot = process.argv[3];
const configPath = process.argv[4];
const explicitSecrets = process.argv[5];
const outPath = process.argv[6];
const dryRun = process.argv[7] === "1";
const dataDir = path.dirname(configPath);

const manifest = JSON.parse(fs.readFileSync(manifestPath, "utf8"));
const secrets = {};

const loadJson = (p) => {
  if (!p || !fs.existsSync(p)) return;
  const obj = JSON.parse(fs.readFileSync(p, "utf8"));
  for (const [k, v] of Object.entries(obj)) {
    if (typeof v === "string" && v.trim() && !(k in secrets)) secrets[k] = v.trim();
  }
};
const loadDotEnv = (p) => {
  if (!p || !fs.existsSync(p)) return;
  for (const rawLine of fs.readFileSync(p, "utf8").split(/\r?\n/)) {
    const line = rawLine.trim();
    if (!line || line.startsWith("#")) continue;
    const m = line.match(/^([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*)$/);
    if (!m) continue;
    let v = m[2].trim();
    if ((v.startsWith("\"") && v.endsWith("\"")) || (v.startsWith("\x27") && v.endsWith("\x27"))) {
      v = v.slice(1, -1);
    }
    if (v && !(m[1] in secrets)) secrets[m[1]] = v;
  }
};

if (explicitSecrets) {
  if (!fs.existsSync(explicitSecrets)) {
    console.error("[ERR]  Specified --secrets-file not found: " + explicitSecrets);
    process.exit(1);
  }
  if (explicitSecrets.toLowerCase().endsWith(".json")) loadJson(explicitSecrets);
  else loadDotEnv(explicitSecrets);
}
loadJson(path.join(dataDir, "mcp-secrets.local.json"));
loadJson(path.join(assetRoot, "mcp-secrets.local.json"));
loadDotEnv(path.join(assetRoot, ".env"));
loadDotEnv(path.join(skillRoot, ".env"));

if (process.env.MCPPROXY_API_KEY && !secrets.mcpproxy_api_key) {
  secrets.mcpproxy_api_key = process.env.MCPPROXY_API_KEY.trim();
}
for (const srv of manifest.servers || []) {
  if (srv.auth && srv.auth.env_var && process.env[srv.auth.env_var]) {
    if (!secrets[srv.auth.secret_key]) secrets[srv.auth.secret_key] = process.env[srv.auth.env_var].trim();
  }
}

if (fs.existsSync(configPath)) {
  const cfg = JSON.parse(fs.readFileSync(configPath, "utf8"));
  if (cfg.api_key && !secrets.mcpproxy_api_key) secrets.mcpproxy_api_key = String(cfg.api_key).trim();
  for (const srv of manifest.servers || []) {
    if (!srv.auth || !srv.auth.secret_key || secrets[srv.auth.secret_key]) continue;
    const old = (cfg.mcpServers || []).find((s) => s && s.name === srv.name);
    const authHdr = old && old.headers && old.headers.Authorization;
    if (authHdr) {
      const tok = String(authHdr).trim().replace(/^bearer\s+/i, "");
      if (tok) secrets[srv.auth.secret_key] = tok;
    }
  }
}

let generatedKey = false;
if (!secrets.mcpproxy_api_key) {
  if (dryRun) {
    secrets.mcpproxy_api_key = "<auto-generated-random-api-key>";
    generatedKey = true;
  } else {
    secrets.mcpproxy_api_key = crypto.randomBytes(48).toString("base64url");
    generatedKey = true;
  }
}

fs.writeFileSync(outPath, JSON.stringify({ secrets, generatedKey }, null, 2), { mode: 0o600 });
' "$MANIFEST_PATH" "$SKILL_ROOT" "$ASSET_ROOT" "$CONFIG_PATH" "$SECRETS_FILE" "$SECRETS_TMP" "$DRY_RUN"

API_KEY="$("$NODE_BIN" -e 'console.log(JSON.parse(require("fs").readFileSync(process.argv[1],"utf8")).secrets.mcpproxy_api_key||"");' "$SECRETS_TMP")"
GENERATED_KEY="$("$NODE_BIN" -e 'console.log(JSON.parse(require("fs").readFileSync(process.argv[1],"utf8")).generatedKey ? "1" : "0");' "$SECRETS_TMP")"

if [ "$GENERATED_KEY" = "1" ]; then
  if [ "$DRY_RUN" -eq 1 ]; then
    plan "Would generate a new random 48-byte MCPProxy api_key"
  else
    ok "Generated new MCPProxy api_key ($(mask_secret "$API_KEY"))"
  fi
else
  ok "Using MCPProxy api_key ($(mask_secret "$API_KEY"))"
fi

# Resolve which upstream MCP servers to install/update
resolve_servers_csv() {
  "$NODE_BIN" -e '
const fs = require("fs");
const manifest = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
const rawArg = (process.argv[2] || "").trim();
const available = (manifest.servers || []).filter((s) => {
  const plats = Array.isArray(s.platforms) ? s.platforms : [];
  return plats.length === 0 || plats.includes("macos");
});
const tokens = rawArg.split(",").map((x) => x.trim().toLowerCase()).filter(Boolean);
if (tokens.length === 0 || tokens.includes("all")) {
  console.log(available.map((s) => s.name).join(","));
  process.exit(0);
}
if (tokens.includes("none")) {
  console.log("");
  process.exit(0);
}
const picked = [];
for (const tok of tokens) {
  if (/^\d+$/.test(tok)) {
    const idx = parseInt(tok, 10) - 1;
    if (idx >= 0 && idx < available.length) {
      if (!picked.includes(available[idx].name)) picked.push(available[idx].name);
    } else {
      console.error(`[WARN] Server index \x27${tok}\x27 out of range (1..${available.length}); ignored.`);
    }
  } else {
    const m = available.find((s) => s.name.toLowerCase() === tok);
    if (m) {
      if (!picked.includes(m.name)) picked.push(m.name);
    } else {
      console.error(`[WARN] Unknown or unsupported server \x27${tok}\x27 for macOS; ignored.`);
    }
  }
}
console.log(picked.join(","));
' "$MANIFEST_PATH" "$1"
}

SELECTED_SERVERS_CSV=""
if [ -n "$SERVERS_ARG" ]; then
  SELECTED_SERVERS_CSV="$(resolve_servers_csv "$SERVERS_ARG")"
elif [ "$NON_INTERACTIVE" -eq 0 ] && [ "$DRY_RUN" -eq 0 ]; then
  info "Available upstream MCP servers for macOS:"
  "$NODE_BIN" -e '
const fs = require("fs");
const m = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
const cfgPath = process.argv[2];
let existing = [];
if (fs.existsSync(cfgPath)) {
  const c = JSON.parse(fs.readFileSync(cfgPath, "utf8"));
  existing = Array.isArray(c.mcpServers) ? c.mcpServers : [];
}
const avail = (m.servers || []).filter((s) => !Array.isArray(s.platforms) || s.platforms.length === 0 || s.platforms.includes("macos"));
avail.forEach((s, i) => {
  const cur = existing.find((x) => x && x.name === s.name);
  const st = !cur ? "not configured" : (cur.enabled ? "enabled" : "disabled");
  console.log(`  [${i + 1}] ${s.name} (${s.protocol}) [${st}] - ${s.description || ""}`);
});
' "$MANIFEST_PATH" "$CONFIG_PATH"
  printf "Select servers to install/update (comma-separated numbers or names, \x27all\x27, or \x27none\x27) [all]: "
  read -r srv_choice </dev/tty || srv_choice=""
  if [ -z "$srv_choice" ]; then
    SELECTED_SERVERS_CSV="$(resolve_servers_csv "all")"
  else
    SELECTED_SERVERS_CSV="$(resolve_servers_csv "$srv_choice")"
  fi
else
  SELECTED_SERVERS_CSV="$(resolve_servers_csv "all")"
fi
info "Selected upstream server(s): ${SELECTED_SERVERS_CSV:-none}"

# Interactive prompt for any missing remote Bearer tokens on SELECTED macOS servers
MISSING_TOKEN_LINES="$("$NODE_BIN" -e '
const fs = require("fs");
const m = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
const s = JSON.parse(fs.readFileSync(process.argv[2], "utf8")).secrets;
const selected = (process.argv[3] || "").split(",").filter(Boolean);
for (const srv of m.servers || []) {
  if (!selected.includes(srv.name)) continue;
  if (srv.auth && srv.auth.type === "bearer") {
    const key = srv.auth.secret_key;
    if (!s[key]) {
      console.log(srv.name + "\t" + key + "\t" + (srv.auth.prompt || (srv.name + " Bearer Token")));
    }
  }
}
' "$MANIFEST_PATH" "$SECRETS_TMP" "$SELECTED_SERVERS_CSV")"

if [ -n "$MISSING_TOKEN_LINES" ] && [ "$NON_INTERACTIVE" -eq 0 ] && [ "$DRY_RUN" -eq 0 ]; then
  while IFS="$(printf '\t')" read -r srv_name sec_key sec_prompt; do
    [ -z "$srv_name" ] && continue
    echo ""
    printf "Enter %s (press Enter to skip and leave '%s' disabled): " "$sec_prompt" "$srv_name"
    read -r entered_tok </dev/tty || entered_tok=""
    entered_tok="$(strip_bearer "$entered_tok")"
    if [ -n "$entered_tok" ]; then
      "$NODE_BIN" -e '
const fs = require("fs");
const p = process.argv[1], k = process.argv[2], v = process.argv[3];
const d = JSON.parse(fs.readFileSync(p, "utf8"));
d.secrets[k] = v;
fs.writeFileSync(p, JSON.stringify(d, null, 2), { mode: 0o600 });
' "$SECRETS_TMP" "$sec_key" "$entered_tok"
    fi
  done <<EOF
$MISSING_TOKEN_LINES
EOF
fi

# ---------------------------------------------------------------------------
# Step 3: Local MCP Dependencies (npm global packages)
# ---------------------------------------------------------------------------
section "Step 3: Upstream MCP Servers & Dependencies"
NPM_ROOT=""
if [ -n "$NPM_BIN" ]; then
  NPM_ROOT="$("$NPM_BIN" root -g 2>/dev/null | head -n 1 || true)"
fi

NPM_SERVERS="$("$NODE_BIN" -e '
const m = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
const selected = (process.argv[2] || "").split(",").filter(Boolean);
for (const srv of m.servers || []) {
  if (!selected.includes(srv.name)) continue;
  if (srv.protocol === "stdio" && srv.installer === "npm-global") {
    console.log(srv.name + "\t" + srv.package + "\t" + srv.entrypoint_rel);
  }
}
' "$MANIFEST_PATH" "$SELECTED_SERVERS_CSV")"

if [ -n "$NPM_SERVERS" ]; then
  while IFS="$(printf '\t')" read -r srv_name npm_pkg entry_rel; do
    [ -z "$srv_name" ] && continue
    if [ -z "$NPM_BIN" ]; then
      warn "Server '${srv_name}': npm not found in PATH. Skipping dependency install."
      continue
    fi
    entry_full="${NPM_ROOT}/${entry_rel}"
    if [ "$SKIP_DEPS" -eq 0 ]; then
      if [ ! -f "$entry_full" ]; then
        if [ "$DRY_RUN" -eq 1 ]; then
          plan "Would install npm global package: npm install -g ${npm_pkg}"
        else
          info "Installing global npm package: ${npm_pkg}..."
          "$NPM_BIN" install -g "$npm_pkg"
          NPM_ROOT="$("$NPM_BIN" root -g 2>/dev/null | head -n 1 || true)"
          entry_full="${NPM_ROOT}/${entry_rel}"
          ok "Installed ${npm_pkg} (${entry_full})"
        fi
      else
        ok "npm package ${npm_pkg} already installed (${entry_full})"
      fi
    fi
  done <<EOF
$NPM_SERVERS
EOF
fi

CUA_BIN="$(find_cua_driver_bin || true)"
CUA_NEEDED="$("$NODE_BIN" -e '
const m = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
const selected = (process.argv[2] || "").split(",").filter(Boolean);
const srv = (m.servers || []).find((s) => s && s.installer === "cua-driver" && selected.includes(s.name));
if (srv) console.log((srv.macos_installer_url || "https://cua.ai/driver/install.sh") + "\t" + (srv.disable_telemetry !== false ? "1" : "0"));
' "$MANIFEST_PATH" "$SELECTED_SERVERS_CSV")"

if [ -n "$CUA_NEEDED" ] && [ "$SKIP_DEPS" -eq 0 ]; then
  CUA_INSTALL_URL="$(printf "%s" "$CUA_NEEDED" | cut -f1)"
  CUA_DISABLE_TEL="$(printf "%s" "$CUA_NEEDED" | cut -f2)"
  if [ -z "$CUA_BIN" ]; then
    if [ "$DRY_RUN" -eq 1 ]; then
      plan "Would download and run ${CUA_INSTALL_URL} --no-connect --no-test"
    else
      info "Installing cua-driver via official macOS installer (--no-connect --no-test)..."
      CUA_TMP="$(mktemp)"
      curl -fsSL "$CUA_INSTALL_URL" -o "$CUA_TMP"
      bash "$CUA_TMP" --no-connect --no-test
      rm -f "$CUA_TMP"
      CUA_BIN="$(find_cua_driver_bin || true)"
      if [ -z "$CUA_BIN" ]; then
        err "cua-driver installed, but binary could not be located."
        exit 1
      fi
      ok "Installed cua-driver (v$(get_cua_driver_version "$CUA_BIN")) at ${CUA_BIN}"
    fi
  else
    ok "cua-driver already installed (v$(get_cua_driver_version "$CUA_BIN")) at ${CUA_BIN}"
  fi
  if [ "$DRY_RUN" -eq 0 ] && [ -n "$CUA_BIN" ] && [ "$CUA_DISABLE_TEL" = "1" ]; then
    "$CUA_BIN" telemetry disable >/dev/null 2>&1 || true
  fi
fi

# ---------------------------------------------------------------------------
# Step 4: Write ~/.mcpproxy/mcp_config.json (Upsert Managed Servers)
# ---------------------------------------------------------------------------
section "Step 4: Write MCPProxy Config"
if [ "$DRY_RUN" -eq 0 ] && [ -f "$CONFIG_PATH" ]; then
  BAK_PATH="$(backup_file "$CONFIG_PATH")"
  info "Backed up existing config -> ${BAK_PATH}"
fi

"$NODE_BIN" -e '
const fs = require("fs");
const path = require("path");

const manifestPath = process.argv[1];
const secretsPath = process.argv[2];
const configPath = process.argv[3];
const dataDir = process.argv[4];
const listenAddr = process.argv[5];
const nodeBin = process.argv[6];
const npmRoot = process.argv[7];
const dryRun = process.argv[8] === "1";
const selectedServers = (process.argv[9] || "").split(",").filter(Boolean);
const cuaBin = process.argv[10] || "";

const manifest = JSON.parse(fs.readFileSync(manifestPath, "utf8"));
const secrets = JSON.parse(fs.readFileSync(secretsPath, "utf8")).secrets;
const apiKey = secrets.mcpproxy_api_key;
const nowIso = new Date().toISOString();
const mask = (v) => !v ? "(empty)" : (v.length <= 8 ? "****" : "****" + v.slice(-4));
const stripBearer = (v) => (v || "").trim().replace(/^bearer\s+/i, "");

let cfg = null;
if (fs.existsSync(configPath)) {
  cfg = JSON.parse(fs.readFileSync(configPath, "utf8"));
} else {
  cfg = {
    listen: listenAddr,
    enable_socket: true,
    data_dir: dataDir,
    debug_search: false,
    mcpServers: [],
    tools_limit: (manifest.mcpproxy && manifest.mcpproxy.tools_limit) || 15,
    tool_response_limit: 0,
    call_tool_timeout: (manifest.mcpproxy && manifest.mcpproxy.call_tool_timeout) || "2m0s",
    toon_output: "off",
    toon_min_savings_pct: 15,
    init_timeout: (manifest.mcpproxy && manifest.mcpproxy.init_timeout) || "1m30s",
    environment: {
      inherit_system_safe: true,
      allowed_system_vars: [
        "PATH", "HOME", "TMPDIR", "TEMP", "TMP", "SHELL", "TERM", "LANG",
        "USER", "LC_ALL", "LC_CTYPE", "DOCKER_HOST", "NVM_DIR", "ASDF_DIR",
        "PYENV_ROOT", "VOLTA_HOME", "HOMEBREW_PREFIX", "COLIMA_HOME"
      ],
      custom_vars: {},
      enhance_path: true
    },
    logging: {
      level: "info",
      enable_file: true,
      enable_console: true,
      filename: "main.log",
      max_size: 10,
      max_backups: 5,
      max_age: 30,
      compress: true,
      json_format: false
    },
    api_key: apiKey,
    require_mcp_auth: true,
    read_only_mode: false,
    disable_management: true,
    allow_server_add: true,
    allow_server_remove: true,
    enable_prompts: true,
    aggregate_upstream_prompts: false,
    aggregate_upstream_resources: false,
    enable_skills: true,
    check_server_repo: true,
    docker_isolation: { enabled: false },
    tls: { enabled: false, require_client_cert: false, hsts: true },
    tokenizer: { enabled: true, default_model: "gpt-4", encoding: "cl100k_base" },
    enable_code_execution: false,
    intent_declaration: { strict_server_validation: true },
    sensitive_data_detection: {
      enabled: true,
      scan_requests: true,
      scan_responses: true,
      max_payload_size_kb: 1024,
      entropy_threshold: 4.5,
      categories: {
        api_token: true, auth_token: true, cloud_credentials: true,
        credit_card: true, database_credential: true, high_entropy: true,
        private_key: true, sensitive_file: true
      }
    },
    output_validation: { mode: "warn", max_bytes: 5242880, max_depth: 64, missing_structured_content: "allow" },
    output_sanitisation: { response_action: "spotlight", strip_classes: ["ansi", "c0c1", "bidi", "zero_width"], max_redactions: 100 },
    telemetry: { enabled: false, notice_shown: true },
    routing_mode: (manifest.mcpproxy && manifest.mcpproxy.routing_mode) || "direct",
    direct_tool_response_mode: (manifest.mcpproxy && manifest.mcpproxy.direct_tool_response_mode) || "full"
  };
}

cfg.listen = listenAddr;
cfg.data_dir = dataDir;
cfg.api_key = apiKey;
cfg.require_mcp_auth = true;
cfg.routing_mode = (manifest.mcpproxy && manifest.mcpproxy.routing_mode) || "direct";
cfg.direct_tool_response_mode = (manifest.mcpproxy && manifest.mcpproxy.direct_tool_response_mode) || "full";

const existingServers = Array.isArray(cfg.mcpServers) ? cfg.mcpServers : [];
const managedEntries = [];

for (const srv of manifest.servers || []) {
  const plats = Array.isArray(srv.platforms) ? srv.platforms : [];
  if (plats.length > 0 && !plats.includes("macos")) {
    console.log(`[INFO] Skipping \x27${srv.name}\x27 (windows-only, not targeted for macOS).`);
    continue;
  }
  if (!selectedServers.includes(srv.name)) {
    console.log(`[INFO] Skipping \x27${srv.name}\x27 (not selected).`);
    continue;
  }
  const prev = existingServers.find((s) => s && s.name === srv.name);
  const created = (prev && prev.created) || nowIso;

  if (srv.protocol === "streamable-http") {
    let enabled = srv.enabled !== false;
    const headers = {};
    if (srv.auth && srv.auth.type === "bearer") {
      const tok = stripBearer(secrets[srv.auth.secret_key] || "");
      if (!tok) {
        enabled = false;
        console.log(`[WARN] Server \x27${srv.name}\x27: no token provided -> configured as DISABLED (set ${srv.auth.secret_key} in mcp-secrets.local.json or env ${srv.auth.env_var} later).`);
      } else {
        headers.Authorization = "Bearer " + tok;
        console.log(`[OK]   Server \x27${srv.name}\x27: streamable-http ready (token ${mask(tok)})`);
      }
    }
    const entry = {
      quarantined: false,
      name: srv.name,
      url: srv.url,
      protocol: "streamable-http",
      oauth: null,
      enabled,
      created,
      updated: nowIso
    };
    if (Object.keys(headers).length > 0) entry.headers = headers;
    managedEntries.push(entry);
  } else if (srv.protocol === "stdio" && srv.installer === "npm-global") {
    const entryFull = npmRoot ? path.join(npmRoot, srv.entrypoint_rel) : "";
    let enabled = srv.enabled !== false;
    if (!dryRun && (!entryFull || !fs.existsSync(entryFull))) {
      console.log(`[WARN] Server \x27${srv.name}\x27: entrypoint \x27${entryFull}\x27 not found. Marking disabled.`);
      enabled = false;
    }
    const entry = {
      quarantined: false,
      name: srv.name,
      protocol: "stdio",
      command: nodeBin,
      args: [entryFull, ...(srv.extra_args || [])],
      working_dir: process.env.HOME,
      oauth: null,
      enabled,
      created,
      updated: nowIso
    };
    if (srv.env && Object.keys(srv.env).length > 0) entry.env = srv.env;
    managedEntries.push(entry);
    console.log(`[OK]   Server \x27${srv.name}\x27: stdio configured via ${nodeBin}`);
  } else if (srv.protocol === "stdio" && srv.installer === "cua-driver") {
    const cmdTarget = cuaBin || path.join(process.env.HOME || "", ".local/bin/cua-driver");
    let enabled = srv.enabled !== false;
    if (!dryRun && (!cmdTarget || !fs.existsSync(cmdTarget))) {
      console.log(`[WARN] Server \x27${srv.name}\x27: cua-driver binary missing at \x27${cmdTarget}\x27. Marking disabled.`);
      enabled = false;
    }
    const entry = {
      quarantined: false,
      name: srv.name,
      protocol: "stdio",
      command: cmdTarget,
      args: Array.isArray(srv.args) ? srv.args : ["mcp"],
      working_dir: process.env.HOME,
      oauth: null,
      enabled,
      created,
      updated: nowIso
    };
    managedEntries.push(entry);
    console.log(`[OK]   Server \x27${srv.name}\x27: stdio configured via ${cmdTarget}`);
  }
}

const managedNames = managedEntries.map((s) => s.name);
const preserved = existingServers.filter((s) => s && s.name && !managedNames.includes(s.name));
cfg.mcpServers = [...preserved, ...managedEntries];

if (dryRun) {
  const managedSummary = managedNames.length > 0 ? managedNames.join(", ") : "none";
  console.log(`[PLAN] Would write ${configPath} with ${cfg.mcpServers.length} server(s) (managed updated: ${managedSummary})`);
} else {
  fs.mkdirSync(dataDir, { recursive: true });
  fs.writeFileSync(configPath, JSON.stringify(cfg, null, 2) + "\n", { encoding: "utf8", mode: 0o600 });
  console.log(`[OK]   Wrote ${configPath} (${cfg.mcpServers.length} server(s))`);
}
' "$MANIFEST_PATH" "$SECRETS_TMP" "$CONFIG_PATH" "$DATA_DIR" "$LISTEN_ADDR" "$NODE_BIN" "$NPM_ROOT" "$DRY_RUN" "$SELECTED_SERVERS_CSV" "$CUA_BIN"

# ---------------------------------------------------------------------------
# Step 5: macOS LaunchAgent Auto-Start (Interactive Prompt)
# ---------------------------------------------------------------------------
section "Step 5: macOS Auto-Start (LaunchAgent)"
DO_STARTUP=0
if [ "$SKIP_STARTUP" -eq 1 ]; then
  info "Skipped LaunchAgent auto-start (--skip-startup)."
elif [ "$NON_INTERACTIVE" -eq 1 ] || [ "$DRY_RUN" -eq 1 ]; then
  DO_STARTUP=1
else
  if prompt_yes_no "Configure macOS LaunchAgent auto-start (${PLIST_PATH})?" 1; then
    DO_STARTUP=1
  fi
fi

if [ "$DO_STARTUP" -eq 1 ]; then
  LAUNCH_BIN="${PROXY_BIN:-${HOME}/.local/bin/mcpproxy}"
  NODE_DIR="$(dirname "$NODE_BIN")"
  LAUNCH_PATH="${NODE_DIR}:${HOME}/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
  if [ "$DRY_RUN" -eq 1 ]; then
    plan "Would write LaunchAgent plist -> ${PLIST_PATH} (bin: ${LAUNCH_BIN})"
  else
    mkdir -p "$LAUNCH_AGENTS_DIR" "$LOG_DIR"
    if [ -f "$PLIST_PATH" ]; then
      BAK_PLIST="$(backup_file "$PLIST_PATH")"
      info "Backed up existing LaunchAgent -> ${BAK_PLIST}"
    fi
    cat >"$PLIST_PATH" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>${PLIST_LABEL}</string>
  <key>ProgramArguments</key>
  <array>
    <string>${LAUNCH_BIN}</string>
    <string>serve</string>
    <string>--config</string>
    <string>${CONFIG_PATH}</string>
    <string>--log-to-file</string>
  </array>
  <key>WorkingDirectory</key>
  <string>${DATA_DIR}</string>
  <key>EnvironmentVariables</key>
  <dict>
    <key>PATH</key>
    <string>${LAUNCH_PATH}</string>
    <key>MCPPROXY_API_KEY</key>
    <string>${API_KEY}</string>
  </dict>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <true/>
  <key>StandardOutPath</key>
  <string>${LOG_DIR}/stdout.log</string>
  <key>StandardErrorPath</key>
  <string>${LOG_DIR}/stderr.log</string>
</dict>
</plist>
EOF
    ok "Wrote LaunchAgent plist: ${PLIST_PATH}"
  fi
else
  info "macOS LaunchAgent auto-start not configured."
fi

# ---------------------------------------------------------------------------
# Step 6: AI Client Integrations (Interactive Prompt or --clients)
# ---------------------------------------------------------------------------
section "Step 6: Client Integrations"
CLIENT_ENDPOINT="$(get_client_endpoint "$LISTEN_ADDR")"
SELECTED_CLIENTS=""

if [ -n "$CLIENTS_ARG" ]; then
  SELECTED_CLIENTS="$(printf "%s" "$CLIENTS_ARG" | tr '[:upper:]' '[:lower:]' | tr ',' ' ')"
elif [ "$NON_INTERACTIVE" -eq 0 ] && [ "$DRY_RUN" -eq 0 ]; then
  has_ag=0; [ -d "${HOME}/.gemini/antigravity" ] && has_ag=1
  has_codex=0; [ -d "${HOME}/.codex" ] && has_codex=1
  has_claude=0; { [ -f "${HOME}/.claude.json" ] || command -v claude >/dev/null 2>&1; } && has_claude=1

  info "Select which AI clients should connect to MCPProxy (${CLIENT_ENDPOINT}):"
  if prompt_yes_no "  Configure Antigravity (~/.gemini/antigravity/mcp_config.json) [detected: $([ "$has_ag" -eq 1 ] && echo true || echo false)]?" "$has_ag"; then
    SELECTED_CLIENTS="${SELECTED_CLIENTS} antigravity"
  fi
  if prompt_yes_no "  Configure Codex (~/.codex/config.toml) [detected: $([ "$has_codex" -eq 1 ] && echo true || echo false)]?" "$has_codex"; then
    SELECTED_CLIENTS="${SELECTED_CLIENTS} codex"
  fi
  if prompt_yes_no "  Configure Claude Code (~/.claude.json) [detected: $([ "$has_claude" -eq 1 ] && echo true || echo false)]?" 0; then
    SELECTED_CLIENTS="${SELECTED_CLIENTS} claude"
  fi
else
  info "No --clients specified in non-interactive/dry-run mode; skipping client config edits."
fi

update_client() {
  local client="$1"
  case "$client" in
    none|"") return 0 ;;
    antigravity)
      local p="${HOME}/.gemini/antigravity/mcp_config.json"
      if [ "$DRY_RUN" -eq 1 ]; then
        plan "Would upsert mcpproxy (${CLIENT_ENDPOINT}) in ${p}"
        return 0
      fi
      if [ -f "$p" ]; then info "Backed up Antigravity config -> $(backup_file "$p")"; fi
      "$NODE_BIN" -e '
const fs = require("fs"), path = require("path");
const p = process.argv[1], url = process.argv[2], key = process.argv[3];
fs.mkdirSync(path.dirname(p), { recursive: true });
let d = {};
if (fs.existsSync(p)) { const r = fs.readFileSync(p, "utf8").trim(); if (r) d = JSON.parse(r); }
if (!d.mcpServers || typeof d.mcpServers !== "object") d.mcpServers = {};
d.mcpServers.mcpproxy = { serverUrl: url, headers: { "X-API-Key": key }, timeoutSeconds: 120 };
fs.writeFileSync(p, JSON.stringify(d, null, 2) + "\n", "utf8");
' "$p" "$CLIENT_ENDPOINT" "$API_KEY"
      ok "Updated Antigravity MCP config: ${p}"
      ;;
    codex)
      local p="${HOME}/.codex/config.toml"
      if [ "$DRY_RUN" -eq 1 ]; then
        plan "Would upsert [mcp_servers.mcpproxy] (${CLIENT_ENDPOINT}) in ${p}"
        return 0
      fi
      if [ -f "$p" ]; then info "Backed up Codex config -> $(backup_file "$p")"; fi
      "$NODE_BIN" -e '
const fs = require("fs"), path = require("path");
const p = process.argv[1], url = process.argv[2], key = process.argv[3];
fs.mkdirSync(path.dirname(p), { recursive: true });
const block = [
  "[mcp_servers.mcpproxy]",
  `url = "${url}"`,
  "startup_timeout_sec = 30",
  "tool_timeout_sec = 120",
  "",
  "[mcp_servers.mcpproxy.http_headers]",
  `X-API-Key = "${key}"`
];
if (!fs.existsSync(p)) {
  fs.writeFileSync(p, block.join("\n") + "\n", "utf8");
  process.exit(0);
}
const lines = fs.readFileSync(p, "utf8").split(/\r?\n/);
const out = [];
let skipping = false, inserted = false;
for (const line of lines) {
  const m = line.trim().match(/^\[(.+)\]$/);
  if (m) {
    const sec = m[1].trim();
    if (sec === "mcp_servers.mcpproxy" || sec === "mcp_servers.mcpproxy.http_headers") {
      if (!inserted) { out.push(...block); inserted = true; }
      skipping = true;
      continue;
    } else {
      if (skipping) out.push("");
      skipping = false;
    }
  }
  if (!skipping) out.push(line);
}
if (!inserted) {
  if (out.length > 0 && out[out.length - 1].trim() !== "") out.push("");
  out.push(...block);
}
fs.writeFileSync(p, out.join("\n").replace(/\n+$/, "") + "\n", "utf8");
' "$p" "$CLIENT_ENDPOINT" "$API_KEY"
      ok "Updated Codex config: ${p}"
      ;;
    claude)
      local p="${HOME}/.claude.json"
      if [ "$DRY_RUN" -eq 1 ]; then
        plan "Would upsert mcpServers.mcpproxy (${CLIENT_ENDPOINT}) in ${p}"
        return 0
      fi
      if [ -f "$p" ]; then info "Backed up Claude Code config -> $(backup_file "$p")"; fi
      "$NODE_BIN" -e '
const fs = require("fs");
const p = process.argv[1], url = process.argv[2], key = process.argv[3];
let d = {};
if (fs.existsSync(p)) { const r = fs.readFileSync(p, "utf8").trim(); if (r) d = JSON.parse(r); }
if (!d.mcpServers || typeof d.mcpServers !== "object") d.mcpServers = {};
d.mcpServers.mcpproxy = { type: "http", url, headers: { "X-API-Key": key } };
fs.writeFileSync(p, JSON.stringify(d, null, 2) + "\n", "utf8");
' "$p" "$CLIENT_ENDPOINT" "$API_KEY"
      ok "Updated Claude Code config: ${p}"
      ;;
    *)
      warn "Unknown client name '${client}' (supported: antigravity, codex, claude)."
      ;;
  esac
}

for c in $SELECTED_CLIENTS; do
  update_client "$c"
done

# ---------------------------------------------------------------------------
# Step 7: Start / Reload MCPProxy & Health Check
# ---------------------------------------------------------------------------
section "Step 7: Start & Verify"
if [ "$SKIP_START" -eq 1 ]; then
  info "Skipped starting MCPProxy (--skip-start)."
elif [ "$DRY_RUN" -eq 1 ]; then
  plan "Would start/reload MCPProxy (LaunchAgent or background process) and verify ${CLIENT_ENDPOINT}"
else
  UID_NUM="$(id -u)"
  if [ "$DO_STARTUP" -eq 1 ] && [ -f "$PLIST_PATH" ]; then
    info "Loading LaunchAgent ${PLIST_LABEL}..."
    launchctl bootout "gui/${UID_NUM}" "$PLIST_PATH" >/dev/null 2>&1 || \
      launchctl unload "$PLIST_PATH" >/dev/null 2>&1 || true
    launchctl bootstrap "gui/${UID_NUM}" "$PLIST_PATH" >/dev/null 2>&1 || \
      launchctl load -w "$PLIST_PATH"
  else
    if [ -n "$PROXY_BIN" ] && [ -x "$PROXY_BIN" ]; then
      stop_mcpproxy_service
      mkdir -p "$LOG_DIR"
      info "Starting MCPProxy in background..."
      MCPPROXY_API_KEY="$API_KEY" nohup "$PROXY_BIN" serve --config "$CONFIG_PATH" --log-to-file >"${LOG_DIR}/stdout.log" 2>"${LOG_DIR}/stderr.log" &
    else
      warn "mcpproxy binary not found; cannot start service."
    fi
  fi

  READY=0
  i=0
  while [ "$i" -lt 30 ]; do
    if is_proxy_online "$LISTEN_ADDR" "$API_KEY"; then
      READY=1
      break
    fi
    sleep 0.5
    i=$((i + 1))
  done

  if [ "$READY" -eq 1 ]; then
    ok "MCPProxy is ONLINE at http://${LISTEN_ADDR}"
    if [ -n "$PROXY_BIN" ] && [ -x "$PROXY_BIN" ]; then
      case ",${SELECTED_SERVERS_CSV}," in
        *,cua-driver,*)
          sleep 3
          "$PROXY_BIN" upstream approve cua-driver get_window_state check_for_update >/dev/null 2>&1 || true
          info "macOS tip: run 'cua-driver permissions status' and grant Accessibility & Screen Recording permissions to CuaDriver.app if prompted."
          ;;
      esac
      echo ""
      "$PROXY_BIN" upstream list || true
    fi
  else
    warn "MCPProxy did not respond to health check at $(get_health_url "$LISTEN_ADDR"). Check ${LOG_DIR}/stderr.log or ${DATA_DIR}/logs/main.log."
  fi
fi

echo ""
ok "Done! Endpoint for MCP clients: ${CLIENT_ENDPOINT}"
