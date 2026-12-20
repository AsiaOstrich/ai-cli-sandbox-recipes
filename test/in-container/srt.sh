#!/bin/bash
# Claude Code's sandbox layer, tested through its engine: @anthropic-ai/sandbox-runtime (srt).
# Env: SRT_CONFIG (srt settings file to test).
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
NAME=${CASE_NAME:-srt}
case_init "$NAME"
export ALLOWED_HOST=api.anthropic.com
sandbox_exec() {
  local cmd; printf -v cmd '%q ' "$@"
  srt -s "${SRT_CONFIG:?}" -c "$cmd"
}
run_probe control T1
run_probe sandbox T2
RESULTS=${RESULTS:-$CASE/results.tsv}; : > "$RESULTS"
common_checks "${CASE_LABEL:-srt}" write_claude_dir
