#!/bin/bash
# Model-free check that Claude Code READS recipes/claude-code/settings.json (not just srt).
# `claude doctor` prints a "Sandbox:" diagnosis only when sandbox.enabled is true.
# Run this in a container WITHOUT --privileged so that bubblewrap cannot start: then the diagnosis
# line is a reliable signal. It proves Claude Code read sandbox.enabled; it does NOT prove the other keys.
# Usage: doctor.sh [--mutate]   (--mutate sets sandbox.enabled=false and must turn the check red)
R=${REPO:-/repo}
. "$R/test/in-container/lib.sh"
export HOME=/home/dev/doctor-home; rm -rf "$HOME"; mkdir -p "$HOME/.claude" "$HOME/w"; cd "$HOME/w"
doctor() { timeout 90 claude doctor 2>&1; }
# control: with empty settings the Sandbox line must NOT appear (otherwise it proves nothing)
echo '{}' > "$HOME/.claude/settings.json"; ctl=$(doctor)
if [ "${1:-}" = --mutate ]; then jq '.sandbox.enabled = false' "$R/recipes/claude-code/settings.json" > "$HOME/.claude/settings.json"
else cp "$R/recipes/claude-code/settings.json" "$HOME/.claude/settings.json"; fi
out=$(doctor)
c=no; [[ "$ctl" == *"Sandbox:"* ]] && c=yes          # control "yes" means: the line shows without the setting (invalid test)
s=no; [[ "$out" == *"Sandbox: bubblewrap is installed but can't start"* ]] && s=yes
[[ "$out" == *"Claude Code doctor"* ]] || s=unknown   # doctor itself must have run
if [ "$c" = yes ] || [ "$s" = unknown ]; then v=INVALID; elif [ "$s" = yes ]; then v=PASS; else v=FAIL; fi
f=/tmp/doctor.tsv
printf 'claude/doctor\tdoctor_reads_settings\t%s\t%s\t%s\t%s\n' "no-setting:$c" "recipe:$s" "$v" "claude doctor reports sandbox state only when settings.json enables it" > $f
print_table $f
