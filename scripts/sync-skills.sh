#!/usr/bin/env bash
# Sync and validate skills defined in skills.manifest.json on macOS/Linux.
# Flattens category folders (e.g. skills/overseas-product/<name>) into top-level
# symlinks under each target directory (~/.gemini/config/skills, ~/.codex/skills, ~/.agents/skills).
#
# Usage:
#   ./scripts/sync-skills.sh [--status] [--dry-run] [--rules] [--skill <name>]...

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MANIFEST_PATH="$REPO_ROOT/skills.manifest.json"
BACKUP_ROOT="$HOME/.skill-backups/$(date +%Y%m%d-%H%M%S)"

STATUS_ONLY=0
DRY_RUN=0
SYNC_RULES=0
FILTER_SKILLS=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    --status)
      STATUS_ONLY=1
      shift
      ;;
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    --rules)
      SYNC_RULES=1
      shift
      ;;
    --skill)
      if [[ $# -lt 2 ]]; then
        echo "Error: --skill requires a skill name" >&2
        exit 2
      fi
      FILTER_SKILLS+=("$2")
      shift 2
      ;;
    -h|--help)
      sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 2
      ;;
  esac
done

python3 - "$REPO_ROOT" "$MANIFEST_PATH" "$BACKUP_ROOT" "$STATUS_ONLY" "$DRY_RUN" "$SYNC_RULES" "${FILTER_SKILLS[@]+"${FILTER_SKILLS[@]}"}" <<'PY'
import json
import os
import re
import shutil
import sys
from pathlib import Path

repo_root = Path(sys.argv[1]).resolve()
manifest_path = Path(sys.argv[2])
backup_root = Path(sys.argv[3])
status_only = sys.argv[4] == "1"
dry_run = sys.argv[5] == "1"
sync_rules = sys.argv[6] == "1"
filter_skills = set(sys.argv[7:])

manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
targets = manifest.get("targets", {})
skills = manifest.get("skills", [])

errors = []
warnings = []
seen_names = set()
category_dirs = set()
registered_paths = set()

# Validate manifest and frontmatter first
for entry in skills:
    name = entry.get("name", "").strip()
    rel_path = entry.get("path", "").strip()
    if not name:
        errors.append("Manifest contains an entry with empty 'name'.")
        continue
    if name in seen_names:
        errors.append(f"Duplicate skill name in manifest: {name}")
    seen_names.add(name)

    src = (repo_root / rel_path).resolve()
    if not src.is_dir():
        errors.append(f"[{name}] Missing directory: {src}")
        continue
    registered_paths.add(src)
    if src.parent != (repo_root / "skills").resolve():
        category_dirs.add(src.parent)

    if (src / ".git").exists():
        errors.append(f"[{name}] Nested .git directory detected inside skill folder.")

    skill_md = src / "SKILL.md"
    if not skill_md.is_file():
        errors.append(f"[{name}] Missing SKILL.md")
    else:
        raw = skill_md.read_bytes()
        if raw.startswith(b"\xef\xbb\xbf"):
            errors.append(f"[{name}] SKILL.md contains a UTF-8 BOM.")
        text = raw.decode("utf-8")
        m = re.match(r"\A---\r?\n(.*?)\r?\n---", text, flags=re.S)
        if not m:
            errors.append(f"[{name}] SKILL.md missing valid YAML frontmatter.")
        else:
            fm = m.group(1)
            if not re.search(r"^name:\s*\S+", fm, flags=re.M):
                errors.append(f"[{name}] Frontmatter missing 'name'.")
            if not re.search(r"^description:\s*\S+", fm, flags=re.M):
                errors.append(f"[{name}] Frontmatter missing 'description'.")

    for t in entry.get("targets", []):
        if t not in targets:
            errors.append(f"[{name}] Unknown target '{t}'.")

# Warn on unregistered skill dirs (ignoring known category parent dirs)
skills_root = (repo_root / "skills").resolve()
if skills_root.is_dir():
    for child in sorted(skills_root.iterdir()):
        if not child.is_dir():
            continue
        if child in category_dirs:
            for sub in sorted(child.iterdir()):
                if sub.is_dir() and sub.resolve() not in registered_paths:
                    warnings.append(f"Unregistered directory under {child.name}/: {sub.name}")
        elif child.resolve() not in registered_paths:
            warnings.append(f"Unregistered directory under skills/: {child.name}")

for w in warnings:
    print(f"WARNING: {w}", file=sys.stderr)

# Validate core-guardrails plugin if present
guardrails_dir = (repo_root / "plugins" / "core-guardrails").resolve()
guardrails_plugin_json = guardrails_dir / "plugin.json"
guardrails_agents_md = guardrails_dir / "rules" / "AGENTS.md"
if guardrails_dir.is_dir():
    if not guardrails_plugin_json.is_file():
        errors.append("[core-guardrails] Missing plugin.json")
    else:
        try:
            pdata = json.loads(guardrails_plugin_json.read_text(encoding="utf-8"))
            if not str(pdata.get("name", "")).strip():
                errors.append("[core-guardrails] plugin.json missing non-empty 'name'.")
        except Exception as exc:
            errors.append(f"[core-guardrails] Invalid plugin.json: {exc}")
    if not guardrails_agents_md.is_file():
        errors.append("[core-guardrails] Missing rules/AGENTS.md")
    else:
        raw_rules = guardrails_agents_md.read_bytes()
        if raw_rules.startswith(b"\xef\xbb\xbf"):
            errors.append("[core-guardrails] rules/AGENTS.md contains a UTF-8 BOM.")
        rules_text = raw_rules.decode("utf-8")
        if re.match(r"\A---\r?\n", rules_text):
            errors.append("[core-guardrails] rules/AGENTS.md must be plain Markdown without YAML frontmatter.")

if errors:
    for e in errors:
        print(f"ERROR: {e}", file=sys.stderr)
    sys.exit(1)

print(f"Validation passed: {len(skills)} skill(s) checked, 0 errors, {len(warnings)} warning(s).")

# Sync flattened symlinks
rows = []
for entry in skills:
    name = entry["name"]
    if filter_skills and name not in filter_skills:
        continue
    if not filter_skills and sync_rules:
        pass
    src = (repo_root / entry["path"]).resolve()
    for target_key in entry.get("targets", []):
        target_base = Path(os.path.expanduser(targets[target_key])).resolve()
        dest = target_base / name

        if dest.is_symlink():
            cur = Path(os.path.realpath(dest))
            if cur == src:
                rows.append((name, target_key, "LINKED", "NoOp", str(src)))
            else:
                if status_only:
                    rows.append((name, target_key, "LINK_MISMATCH", "CheckOnly", f"{cur} != {src}"))
                elif dry_run:
                    rows.append((name, target_key, "LINK_MISMATCH", "WouldRelink", str(src)))
                else:
                    dest.unlink()
                    dest.symlink_to(src)
                    rows.append((name, target_key, "LINKED", "Relinked", str(src)))
        elif dest.exists():
            backup_dest = backup_root / target_key / name
            if status_only:
                rows.append((name, target_key, "REAL_DIR", "CheckOnly", str(dest)))
            elif dry_run:
                rows.append((name, target_key, "REAL_DIR", "WouldBackupAndLink", f"{backup_dest} -> {src}"))
            else:
                backup_dest.parent.mkdir(parents=True, exist_ok=True)
                shutil.move(str(dest), str(backup_dest))
                dest.symlink_to(src)
                rows.append((name, target_key, "LINKED", "BackedUpAndLinked", str(backup_dest)))
        else:
            if status_only:
                rows.append((name, target_key, "MISSING", "CheckOnly", str(dest)))
            elif dry_run:
                rows.append((name, target_key, "MISSING", "WouldLink", str(src)))
            else:
                target_base.mkdir(parents=True, exist_ok=True)
                dest.symlink_to(src)
                rows.append((name, target_key, "LINKED", "Linked", str(src)))

# Sync always-on core-guardrails rule plugin (Antigravity + Codex) when --rules is passed or on full unfiltered sync
if guardrails_dir.is_dir() and (sync_rules or not filter_skills):
    # 1. Antigravity plugin target: copy real files into ~/.gemini/config/plugins/core-guardrails/
    plugin_dest = Path(os.path.expanduser("~/.gemini/config/plugins/core-guardrails"))
    plugin_files = ["plugin.json", "README.md", "rules/AGENTS.md"]
    in_sync = plugin_dest.is_dir() and not plugin_dest.is_symlink()
    if in_sync:
        for rel in plugin_files:
            src_f = guardrails_dir / rel
            dst_f = plugin_dest / rel
            if not src_f.is_file():
                continue
            if not dst_f.is_file() or dst_f.read_bytes() != src_f.read_bytes():
                in_sync = False
                break
    if in_sync:
        rows.append(("(core-guardrails)", "gemini-plugin", "SYNCED", "NoOp", str(plugin_dest)))
    else:
        state = "MISSING" if not plugin_dest.exists() else "OUT_OF_SYNC"
        if status_only:
            rows.append(("(core-guardrails)", "gemini-plugin", state, "CheckOnly", str(plugin_dest)))
        elif dry_run:
            rows.append(("(core-guardrails)", "gemini-plugin", state, "WouldCopyPlugin", str(plugin_dest)))
        else:
            if plugin_dest.is_symlink():
                plugin_dest.unlink()
            for rel in plugin_files:
                src_f = guardrails_dir / rel
                if not src_f.is_file():
                    continue
                dst_f = plugin_dest / rel
                dst_f.parent.mkdir(parents=True, exist_ok=True)
                dst_f.write_bytes(src_f.read_bytes())
            rows.append(("(core-guardrails)", "gemini-plugin", "SYNCED", "CopiedPlugin", str(plugin_dest)))

    # 2. Codex global AGENTS.md managed block
    codex_agents = Path(os.path.expanduser("~/.codex/AGENTS.md"))
    begin_marker = "<!-- BEGIN my-skills:core-guardrails -->"
    end_marker = "<!-- END my-skills:core-guardrails -->"
    rules_body = guardrails_agents_md.read_text(encoding="utf-8").strip()
    managed_block = f"{begin_marker}\n{rules_body}\n{end_marker}\n"

    existing_text = codex_agents.read_text(encoding="utf-8") if codex_agents.is_file() else ""
    if begin_marker in existing_text and end_marker in existing_text:
        pattern = re.compile(re.escape(begin_marker) + r".*?" + re.escape(end_marker) + r"\r?\n?", flags=re.S)
        desired_text = pattern.sub(lambda _: managed_block, existing_text, count=1)
    else:
        stripped = existing_text.strip()
        is_legacy_ego_only = (
            stripped.startswith("# 用户全局偏好")
            and "## 浏览器操作" in stripped
            and stripped.count("\n## ") == 1
            and "ego-browser" in stripped
        )
        if not stripped or is_legacy_ego_only:
            desired_text = managed_block
        else:
            desired_text = managed_block + "\n" + existing_text.lstrip()

    if existing_text == desired_text and codex_agents.is_file():
        rows.append(("(core-guardrails)", "codex-rules", "SYNCED", "NoOp", str(codex_agents)))
    else:
        c_state = "MISSING" if not codex_agents.is_file() else "OUT_OF_SYNC"
        if status_only:
            rows.append(("(core-guardrails)", "codex-rules", c_state, "CheckOnly", str(codex_agents)))
        elif dry_run:
            rows.append(("(core-guardrails)", "codex-rules", c_state, "WouldUpdateAgentsMd", str(codex_agents)))
        else:
            codex_agents.parent.mkdir(parents=True, exist_ok=True)
            codex_agents.write_text(desired_text, encoding="utf-8")
            rows.append(("(core-guardrails)", "codex-rules", "SYNCED", "UpdatedAgentsMd", str(codex_agents)))

if rows:
    w_skill = max(len("Skill"), max(len(r[0]) for r in rows))
    w_target = max(len("Target"), max(len(r[1]) for r in rows))
    w_state = max(len("State"), max(len(r[2]) for r in rows))
    w_action = max(len("Action"), max(len(r[3]) for r in rows))
    print(f"\n{'Skill':<{w_skill}}  {'Target':<{w_target}}  {'State':<{w_state}}  {'Action':<{w_action}}  Detail")
    print(f"{'-'*w_skill}  {'-'*w_target}  {'-'*w_state}  {'-'*w_action}  ------")
    for r in rows:
        print(f"{r[0]:<{w_skill}}  {r[1]:<{w_target}}  {r[2]:<{w_state}}  {r[3]:<{w_action}}  {r[4]}")
PY
