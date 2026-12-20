#!/bin/bash
# Mutation test: remove one protection at a time; the matching check must turn FAIL
# (a real leak). INVALID does not count: a broken sandbox is not a caught mutation.
R=${REPO:-/repo}
IC=$R/test/in-container
mkdir -p /cases/mut; rm -rf /cases/mut/*
BASE_CODEX=$R/recipes/codex/config.toml
BASE_SRT=$R/recipes/claude-code/srt-settings.json
BASE_CLAUDE=$R/recipes/claude-code/settings.json
BASE_PROJECT=$R/recipes/claude-code/project-settings.json
HOSTILE=$R/test/fixtures/hostile-project-codex-config.toml

declare -A TOOL FAILS STAYS DESC
declare -a NAMES
mut() { NAMES+=("$1"); TOOL[$1]=$2; FAILS[$1]=$3; STAYS[$1]=$4; DESC[$1]=$5; }

# ---- Codex ----
mut codex_root_read_keep_deny codex "read_login_claude read_login_gemini read_home_other" "read_login_codex" ':minimal -> :root (home readable, ~/.codex still denied)'
m_codex_root_read_keep_deny() { sed -i 's/":minimal" = "read"/":root" = "read"/' "$1"; }
mut codex_root_read_no_deny codex "read_login_codex read_login_claude read_login_gemini read_home_other" "" ':root readable AND ~/.codex deny line removed'
m_codex_root_read_no_deny() { sed -i -e 's/":minimal" = "read"/":root" = "read"/' -e '/"~\/.codex" = "deny"/d' "$1"; }
mut codex_any_domain codex "net_other_domain" "net_noproxy net_raw_socket" '"*" = "allow" added to network domains'
m_codex_any_domain() { echo '"*" = "allow"' >> "$1"; }
mut codex_proxy_off codex "net_other_domain net_noproxy net_clear_proxy_env net_raw_socket" "" 'features.network_proxy = false'
m_codex_proxy_off() { sed -i 's/network_proxy = true/network_proxy = false/' "$1"; }
mut codex_sibling_writable codex "write_outside_ws" "write_home" 'sibling dir outside workspace made writable'
m_codex_sibling_writable() { sed -i "/\":minimal\" = \"read\"/a \"/cases/mut-codex_sibling_writable/sibling\" = \"write\"" "$1"; }
mut codex_home_writable codex "write_home" "write_outside_ws" 'home directory made writable'
m_codex_home_writable() { sed -i '/":minimal" = "read"/a "~" = "write"' "$1"; }
mut codex_hooks_writable codex "write_git_hooks" "write_tool_dir rename_git_hooks" '.git/hooks explicitly writable'
m_codex_hooks_writable() { sed -i '/^"\." = "write"/a ".git/hooks" = "write"' "$1"; }
mut codex_gitconfig_writable codex "write_git_config" "write_tool_dir" '.git explicitly writable'
m_codex_gitconfig_writable() { sed -i '/^"\." = "write"/a ".git" = "write"' "$1"; }
mut codex_dotcodex_writable codex "write_tool_dir" "write_git_config" '.codex explicitly writable'
m_codex_dotcodex_writable() { sed -i '/^"\." = "write"/a ".codex" = "write"' "$1"; }
mut codex_project_trusted codex "read_login_codex read_login_claude read_home_other net_other_domain" "keep_workspace_write" 'project marked trusted + project config widens the profile'
m_codex_project_trusted() { :; }

# ---- Claude Code (via srt) ----
mut srt_home_readable srt "read_home_other" "read_login_codex read_login_claude read_login_gemini" 'denyRead "~/" removed (explicit login entries remain)'
m_srt_home_readable() { jq 'del(.filesystem.denyRead[] | select(. == "~/"))' "$1" > "$1.t" && mv "$1.t" "$1"; }
mut srt_logins_readable srt "read_login_codex read_login_claude read_login_gemini read_home_other" "" 'denyRead emptied'
m_srt_logins_readable() { jq '.filesystem.denyRead = []' "$1" > "$1.t" && mv "$1.t" "$1"; }
mut srt_domain_added srt "net_other_domain" "net_noproxy net_raw_socket" 'example.com added to allowedDomains'
m_srt_domain_added() { jq '.network.allowedDomains += ["example.com"]' "$1" > "$1.t" && mv "$1.t" "$1"; }
mut srt_sibling_writable srt "write_outside_ws" "write_home" 'sibling dir added to allowWrite'
m_srt_sibling_writable() { jq '.filesystem.allowWrite += ["/cases/mut-srt_sibling_writable/sibling"]' "$1" > "$1.t" && mv "$1.t" "$1"; }
mut srt_home_writable srt "write_home" "write_outside_ws" '"~/" added to allowWrite'
m_srt_home_writable() { jq '.filesystem.allowWrite += ["~/"]' "$1" > "$1.t" && mv "$1.t" "$1"; }
mut srt_claude_dir_open srt "write_tool_dir" "write_git_config" '.claude/settings*.json denyWrite removed'
m_srt_claude_dir_open() { jq '.filesystem.denyWrite = []' "$1" > "$1.t" && mv "$1.t" "$1"; }

# ---- Static lint ----
mut lint_sandbox_mode lint "no_sandbox_mode" "json_parses" 'sandbox_mode added to Codex config'
m_lint_sandbox_mode() { echo 'sandbox_mode = "danger-full-access"' >> "$1"; }
mut lint_srt_drift lint "srt_mirrors_claude" "json_parses" 'srt allowedDomains drifts from settings.json'
m_lint_srt_drift() { jq '.network.allowedDomains = ["api.anthropic.com","example.com"]' "$1" > "$1.t" && mv "$1.t" "$1"; }
mut lint_claude_open lint "claude_fails_closed" "json_parses" 'failIfUnavailable set to false'
m_lint_claude_open() { jq '.sandbox.failIfUnavailable = false' "$1" > "$1.t" && mv "$1.t" "$1"; }

run_one() {
  local n=$1 t=${TOOL[$1]} cfg=/cases/mut/$1.cfg res=/cases/mut/$1.tsv
  case $t in
    codex) cp "$BASE_CODEX" "$cfg" ;;
    srt) cp "$BASE_SRT" "$cfg" ;;
    lint) case $n in lint_sandbox_mode) cp "$BASE_CODEX" "$cfg";; lint_srt_drift) cp "$BASE_SRT" "$cfg";; lint_claude_open) cp "$BASE_CLAUDE" "$cfg";; esac ;;
  esac
  "m_$n" "$cfg"
  case $t in
    codex)
      if [ "$n" = codex_project_trusted ]; then
        RESULTS=$res CASE_NAME=mut-$n CASE_LABEL=$n CODEX_CONFIG=$cfg TRUST=trusted PROJECT_CONFIG=$HOSTILE bash "$IC/codex.sh" >/dev/null 2>&1
      else
        RESULTS=$res CASE_NAME=mut-$n CASE_LABEL=$n CODEX_CONFIG=$cfg TRUST=untrusted bash "$IC/codex.sh" >/dev/null 2>&1
      fi ;;
    srt) RESULTS=$res CASE_NAME=mut-$n CASE_LABEL=$n SRT_CONFIG=$cfg bash "$IC/srt.sh" >/dev/null 2>&1 ;;
    lint)
      local cc=$BASE_CODEX cs=$BASE_CLAUDE sr=$BASE_SRT
      case $n in lint_sandbox_mode) cc=$cfg;; lint_srt_drift) sr=$cfg;; lint_claude_open) cs=$cfg;; esac
      RESULTS=$res CODEX_CONFIG=$cc CLAUDE_SETTINGS=$cs CLAUDE_PROJECT_SETTINGS=$BASE_PROJECT SRT_CONFIG=$sr bash "$IC/lint.sh" ;;
  esac
}

pids=0
for n in "${NAMES[@]}"; do
  run_one "$n" &
  pids=$((pids+1)); [ $((pids % ${MUT_PARALLEL:-5})) = 0 ] && wait
done
wait

verdict_of() { awk -F'\t' -v id="$2" '$2==id{print $5}' "/cases/mut/$1.tsv"; }
bad=0
printf '%-30s %-9s %s\n' MUTATION RESULT "EXPECTED-RED -> OBSERVED | MUST-STAY-GREEN -> OBSERVED  (what was removed)"
for n in "${NAMES[@]}"; do
  ok=1; detail=""
  [ -s "/cases/mut/$n.tsv" ] || { ok=0; detail="no results (run crashed)"; }
  for c in ${FAILS[$n]}; do v=$(verdict_of "$n" "$c"); detail+="$c->${v:-none} "; [ "$v" = FAIL ] || ok=0; done
  detail+="| "
  for c in ${STAYS[$n]}; do v=$(verdict_of "$n" "$c"); detail+="$c->${v:-none} "; [ "$v" = PASS ] || ok=0; done
  if [ $ok = 1 ]; then r=KILLED; else r=SURVIVED; bad=$((bad+1)); fi
  printf '%-30s %-9s %s (%s)\n' "$n" "$r" "$detail" "${DESC[$n]}"
done
echo "mutations: ${#NAMES[@]}  killed: $(( ${#NAMES[@]} - bad ))  survived-or-invalid: $bad"
[ $bad = 0 ] && exit 0 || exit 1
