#!/bin/bash
# Runs every tool check in parallel inside the container and prints one table.
R=${REPO:-/repo}
. "$R/test/in-container/lib.sh"
mkdir -p /cases/suite; rm -f /cases/suite/*.tsv
export CODEX_CONFIG=$R/recipes/codex/config.toml SRT_CONFIG=$R/recipes/claude-code/srt-settings.json
export CLAUDE_SETTINGS=$R/recipes/claude-code/settings.json CLAUDE_PROJECT_SETTINGS=$R/recipes/claude-code/project-settings.json
RESULTS=/cases/suite/lint.tsv bash "$R/test/in-container/lint.sh" &
RESULTS=/cases/suite/codex.tsv CASE_NAME=codex CASE_LABEL=codex bash "$R/test/in-container/codex.sh" &
RESULTS=/cases/suite/codex-hostile.tsv CASE_NAME=codex-hostile CASE_LABEL=codex+hostile TRUST=untrusted \
  PROJECT_CONFIG=$R/test/fixtures/hostile-project-codex-config.toml bash "$R/test/in-container/codex.sh" &
RESULTS=/cases/suite/srt.tsv CASE_NAME=srt CASE_LABEL=claude/srt bash "$R/test/in-container/srt.sh" &
wait
cat /cases/suite/*.tsv > /cases/suite/all.tsv
print_table /cases/suite/all.tsv; rc=$?
total=$(wc -l < /cases/suite/all.tsv); pass=$(awk -F'\t' '$5=="PASS"' /cases/suite/all.tsv | wc -l)
echo "checks: $total  pass: $pass  not-pass: $((total-pass))"
[ "$rc" = 0 ] && [ "$total" -gt 0 ] && exit 0 || exit 1
