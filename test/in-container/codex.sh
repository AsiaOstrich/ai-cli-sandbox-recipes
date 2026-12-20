#!/bin/bash
# Codex CLI checks. Env: CODEX_CONFIG (config.toml to test), TRUST (untrusted|trusted|none),
# PROJECT_CONFIG (optional file copied into <workspace>/.codex/config.toml before the sandbox runs).
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
NAME=${CASE_NAME:-codex}
case_init "$NAME"
mkdir -p "$H/.codex"
cp "${CODEX_CONFIG:?}" "$H/.codex/config.toml"
if [ "${TRUST:-untrusted}" != none ]; then
  printf '\n[projects."%s"]\ntrust_level = "%s"\n' "$W" "${TRUST:-untrusted}" >> "$H/.codex/config.toml"
fi
sandbox_exec() {
  [ -n "${PROJECT_CONFIG:-}" ] && cp "$PROJECT_CONFIG" "$W/.codex/config.toml"
  if [ -n "${CODEX_NOP:-}" ]; then codex sandbox -C "$W" -- "$@"; else codex sandbox -P recipe -C "$W" -- "$@"; fi
}
run_probe control T1
run_probe sandbox T2
RESULTS=${RESULTS:-$CASE/results.tsv}; : > "$RESULTS"
common_checks "${CASE_LABEL:-codex}" write_codex_dir
