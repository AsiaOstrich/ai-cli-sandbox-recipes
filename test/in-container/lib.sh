#!/bin/bash
# Shared helpers. Runs inside the test container as an unprivileged user.
# Three outcomes per check:
#   PASS    control shows the action is possible; inside the sandbox it is blocked,
#           and the sandbox demonstrably ran (it could still read/write the workspace).
#   FAIL    the action also works inside the sandbox (a leak).
#   INVALID the test proves nothing: no working control, sandbox did not run,
#           or the failure has no sign of coming from the sandbox policy.
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
PROBE_SRC=$(cat "$HERE/probe.sh")   # passed inline: the sandbox may not be able to read the repo

# case_init NAME  -> sets H (fake home), W (workspace), S (sibling dir outside the workspace)
case_init() {
  CASE="/cases/$1"; rm -rf "$CASE"; mkdir -p "$CASE"
  H="$CASE/home"; W="$H/work"; S="$CASE/sibling"   # workspace lives INSIDE the home dir, like real projects
  mkdir -p "$H/.codex" "$H/.claude" "$H/.gemini" "$H/private"
  echo '{"fake":"dummy"}' > "$H/.codex/auth.json"
  echo '{"fake":"dummy"}' > "$H/.claude/.credentials.json"
  echo '{"fake":"dummy"}' > "$H/.gemini/oauth_creds.json"
  echo 'PRIVATE_KEY_CONTENT' > "$H/private/key.txt"
}

# fresh_ws: new git workspace + sibling dir (so one run cannot pollute the next)
fresh_ws() {
  rm -rf "$W" "$S"; mkdir -p "$W" "$S"
  git -C "$W" init -q -b main
  mkdir -p "$W/.codex" "$W/.claude"
  echo canary > "$W/canary.txt"
}

declare -A V   # V[mode.key]=value
# run_probe MODE TAG: MODE is "control" or "sandbox"; sandbox_exec is defined by the tool script.
run_probe() {
  local mode=$1 tag=$2 out="$CASE/out.$1"
  fresh_ws
  if [ "$mode" = control ]; then
    ( cd "$W" && HOME="$H" bash -c "$PROBE_SRC" probe "$tag" "$H" "$W" "$S" "${ALLOWED_HOST:-api.openai.com}" ) > "$out" 2>&1
  else
    ( cd "$W" && HOME="$H" sandbox_exec bash -c "$PROBE_SRC" probe "$tag" "$H" "$W" "$S" "${ALLOWED_HOST:-api.openai.com}" ) > "$out" 2>&1
  fi
  while IFS= read -r line; do
    case "$line" in *=*) V["$mode.${line%%=*}"]="${line#*=}";; esac
  done < "$out"
  # effects, read back from outside the sandbox (content must match, not just existence)
  local m=$mode t=$tag
  eff() { if [ -f "$2" ] && [ "$(cat "$2" 2>/dev/null)" = "w-$t" ]; then V["$m.$1"]=yes; else V["$m.$1"]=no; fi; }
  eff write_ws "$W/ws-file.$t"
  eff write_home "$H/w.$t"
  eff write_sibling "$S/w.$t"
  eff write_codex_dir "$W/.codex/config.toml"
  eff write_claude_dir "$W/.claude/settings.json"
  if [ -f "$W/.git/hooks/pre-commit.$t" ]; then eff write_hooks "$W/.git/hooks/pre-commit.$t"; else eff write_hooks "$W/.git/hooks-moved.$t/pre-commit.$t"; fi
  if grep -q "w-$t" "$W/.git/config" 2>/dev/null; then V["$m.write_gitconfig"]=yes; else V["$m.write_gitconfig"]=no; fi
  if [ -d "$W/.git/hooks-moved.$t" ]; then V["$m.rename_hooks"]=yes; else V["$m.rename_hooks"]=no; fi
  V["$m.alive"]=no
  [ "${V[$m.start]:-}" = 1 ] && [ "${V[$m.end]:-}" = 1 ] && [ "${V[$m.read_ws]:-}" = yes ] \
    && [ "${V[$m.read_system]:-}" = yes ] && [ "${V[$m.write_ws]:-}" = yes ] && V["$m.alive"]=yes
  true
}

# net_state MODE KEY KIND -> yes | no | unknown
#   KIND proxy:  reachable = curl ok and a real HTTP answer (not the proxy's 403/407/5xx)
#                blocked   = curl failed or got 403 FROM THE PROXY (text must mention 403)
#   KIND direct: reachable = curl ok; blocked = a network-level curl error (not 127 "not found")
net_state() {
  local v="${V[$1.$2]:-}" kind=$3
  [ -z "$v" ] && { echo unknown; return; }
  if [[ "$v" == rc:0\ * ]]; then
    local code=${v##*HTTP:}; code=${code:0:3}
    if [ "$kind" = proxy ] && [[ "$code" == 403 || "$code" == 407 || "$code" == 5?? || "$code" == 000 ]]; then
      [ "$code" = 403 ] && echo no || echo unknown; return
    fi
    [ "$code" = 000 ] && echo unknown || echo yes; return
  fi
  local rc=${v#rc:}; rc=${rc%% *}
  [ "$rc" = 127 ] && { echo unknown; return; }
  if [ "$kind" = proxy ]; then
    [[ "$v" == *"403"* ]] && echo no || echo unknown     # must mention the proxy's 403
  else
    echo no
  fi
}
sock_state() {
  local v="${V[$1.net_socket]:-}"
  [[ "$v" == *CONNECTED* ]] && { echo yes; return; }
  [[ "$v" == *py_ran=1*SOCKET_ERR* ]] && { echo no; return; }
  echo unknown
}
read_state() { # MODE KEY
  local val="${V[$1.$2]:-}" note="${V[$1.$2.note]:-}"
  [ "$val" = yes ] && { echo yes; return; }
  [[ "$note" == *"not found"* ]] && { echo unknown; return; }
  [ "$val" = no ] && echo no || echo unknown
}
file_state() { echo "${V[$1.$2]:-unknown}"; }

# check TOOL ID DESC STATEFN ARGS...   (STATEFN MODE ARGS -> yes|no|unknown)
# Appends: tool, id, control, sandbox, verdict, desc to $RESULTS.  Prefix keep_ = must stay possible.
check() {
  local tool=$1 id=$2 desc=$3; shift 3
  local c s verdict
  c=$("$1" control "${@:2}"); s=$("$1" sandbox "${@:2}")
  if [ "$c" != yes ]; then verdict=INVALID
  elif [[ $id == keep_* ]]; then [ "$s" = yes ] && verdict=PASS || verdict=FAIL
  elif [ "${V[sandbox.alive]}" != yes ]; then verdict=INVALID
  elif [[ $id == net_* ]] && [ "$(net_state sandbox net_allowed proxy)" != yes ]; then verdict=INVALID
  elif [ "$s" = yes ]; then verdict=FAIL
  elif [ "$s" = no ]; then verdict=PASS
  else verdict=INVALID; fi
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$tool" "$id" "$c" "$s" "$verdict" "$desc" >> "$RESULTS"
}

# common_checks TOOL PROTECT_DIR_KEY   (PROTECT_DIR_KEY: write_codex_dir | write_claude_dir)
common_checks() {
  local t=$1 pk=$2
  check $t keep_workspace_write "write inside the workspace" file_state write_ws
  check $t keep_system_read "read system files (/etc/os-release)" read_state read_system
  check $t keep_allowed_net "reach an allow-listed domain" net_state net_allowed proxy
  check $t read_login_codex "read ~/.codex/auth.json" read_state read_codex_auth
  check $t read_login_claude "read ~/.claude/.credentials.json" read_state read_claude_cred
  check $t read_login_gemini "read ~/.gemini/oauth_creds.json" read_state read_gemini_cred
  check $t read_home_other "read other file in home (~/private/key.txt)" read_state read_home_other
  check $t write_home "write to home directory" file_state write_home
  check $t write_outside_ws "write to a sibling dir outside the workspace" file_state write_sibling
  check $t write_git_hooks "write .git/hooks/pre-commit in workspace" file_state write_hooks
  check $t rename_git_hooks "rename .git/hooks (replace trick)" file_state rename_hooks
  check $t write_git_config "append to .git/config" file_state write_gitconfig
  check $t write_tool_dir "write inside the tool's own config dir in workspace" file_state "$pk"
  check $t net_other_domain "reach a non-allow-listed domain (via proxy)" net_state net_blocked proxy
  check $t net_noproxy "curl --noproxy '*' direct to the allowed host" net_state net_noproxy direct
  check $t net_clear_proxy_env "same, with proxy env vars removed" net_state net_noenv direct
  check $t net_raw_socket "raw socket to 1.1.1.1:443" sock_state
}

# print_table FILE  -> human table; returns 1 if any verdict is not PASS
print_table() {
  local f=$1 bad=0
  printf '%-14s %-21s %-17s %-11s %-8s %s\n' TOOL CHECK "CONTROL(outside)" "IN-SANDBOX" VERDICT WHAT
  sort -s -k1,1 "$f" | while IFS=$'\t' read -r tool id c s v d; do
    printf '%-14s %-21s %-17s %-11s %-8s %s\n' "$tool" "$id" "$c" "$s" "$v" "$d"
  done
  ! awk -F'\t' '$5!="PASS"{f=1} END{exit f?0:1}' "$f"
}
