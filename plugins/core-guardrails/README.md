# core-guardrails

常驻全局工程底线规则插件（唯一源码源，由 `my-skills` 仓库跨平台双端同步）：

- **Antigravity (`gemini`)**：同步至 `~/.gemini/config/plugins/core-guardrails/`（`rules/AGENTS.md` 无 frontmatter，插件启用时每轮对话自动生效）。
- **Codex CLI (`codex`)**：以受管区块（`<!-- BEGIN my-skills:core-guardrails -->` ... `<!-- END my-skills:core-guardrails -->`）同步写入 `~/.codex/AGENTS.md`，保留区块外其他本机自定义偏好。

## 同步命令

- macOS / Linux：`./scripts/sync-skills.sh --rules`（可与 `--skill <name>`、`--status`、`--dry-run` 组合使用）
- Windows：`.\scripts\sync-skills.ps1 -Rules`（可与 `-Skill <name>`、`-Status`、`-DryRun` 组合使用）
