#!/bin/bash
# Static checks on the recipe files. Env: CODEX_CONFIG, CLAUDE_SETTINGS, CLAUDE_PROJECT_SETTINGS, SRT_CONFIG, RESULTS.
RESULTS=${RESULTS:?}; : > "$RESULTS"
row() { printf 'lint\t%s\t-\t-\t%s\t%s\n' "$1" "$2" "$3" >> "$RESULTS"; }
# 1. Codex: sandbox_mode makes Codex ignore default_permissions (permissions docs).
if grep -Eq '^[[:space:]]*sandbox_mode[[:space:]]*=' "${CODEX_CONFIG:?}"; then v=FAIL; else v=PASS; fi
row no_sandbox_mode $v "codex config.toml must not set sandbox_mode"
# 2. JSON files parse.
if jq -e . "${CLAUDE_SETTINGS:?}" "${CLAUDE_PROJECT_SETTINGS:?}" "${SRT_CONFIG:?}" >/dev/null 2>&1; then v=PASS; else v=FAIL; fi
row json_parses $v "claude + srt JSON files are valid JSON"
# 3. The srt file must stay in step with the Claude Code settings.
d=$(jq -n --slurpfile a "$CLAUDE_SETTINGS" --slurpfile p "$CLAUDE_PROJECT_SETTINGS" --slurpfile s "$SRT_CONFIG" '
  ($a[0].sandbox.network.allowedDomains == $s[0].network.allowedDomains)
  and (($a[0].sandbox.filesystem.denyRead - $s[0].filesystem.denyRead) == [])
  and (($p[0].sandbox.filesystem.denyWrite | map(ltrimstr("./"))) == $s[0].filesystem.denyWrite)' 2>&1)
if [ "$d" = true ]; then v=PASS; else v=FAIL; fi
row srt_mirrors_claude $v "srt-settings.json mirrors settings.json (domains, denyRead, denyWrite)"
# 4. Claude Code settings must fail closed.
d=$(jq -r '[.sandbox.enabled, .sandbox.failIfUnavailable, .sandbox.allowUnsandboxedCommands, .sandbox.network.strictAllowlist, .permissions.blockReadsOutsideWorkingDirectories] | @csv' "$CLAUDE_SETTINGS" 2>&1)
if [ "$d" = 'true,true,false,true,true' ]; then v=PASS; else v=FAIL; fi
row claude_fails_closed $v "enabled, failIfUnavailable, no unsandboxed retry, strictAllowlist, blockReadsOutside"
exit 0
