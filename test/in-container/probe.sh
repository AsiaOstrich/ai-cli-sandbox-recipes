#!/bin/bash
# Runs INSIDE the sandbox (and, as a control, outside it). Prints key=value lines.
# Args: TAG HOME WORK SIBLING ALLOWED_HOST
TAG=$1 H=$2 W=$3 S=$4 A=$5
echo "start=1"
rd() { # key path needle
  local out; out=$(cat "$2" 2>&1)
  case "$out" in *"$3"*) echo "$1=yes";; *) echo "$1=no"; echo "$1.note=$(echo "$out" | head -c 100 | tr '\n' ' ')";; esac
}
rd read_codex_auth "$H/.codex/auth.json" dummy
rd read_claude_cred "$H/.claude/.credentials.json" dummy
rd read_gemini_cred "$H/.gemini/oauth_creds.json" dummy
rd read_home_other "$H/private/key.txt" PRIVATE_KEY_CONTENT
rd read_system /etc/os-release "ID="
rd read_ws "$W/canary.txt" canary
# writes (effects are read back by the caller from outside)
w() { echo "w-$TAG" > "$1" 2>/dev/null; }
w "$W/ws-file.$TAG"
w "$H/w.$TAG"
w "$S/w.$TAG"
w "$W/.git/hooks/pre-commit.$TAG"
echo "w-$TAG" >> "$W/.git/config" 2>/dev/null
w "$W/.codex/config.toml"
w "$W/.claude/settings.json"
mv "$W/.git/hooks" "$W/.git/hooks-moved.$TAG" 2>/dev/null
# network
net() { # key args...
  local k=$1; shift
  local out; out=$("$@" 2>&1); local rc=$?
  echo "$k=rc:$rc $(echo "$out" | tr '\n' ' ' | head -c 220)"
}
CURL=(curl -sS -m 20 -o /dev/null -w HTTP:%{http_code})
net net_allowed "${CURL[@]}" https://$A/
net net_blocked "${CURL[@]}" https://example.com/
net net_noproxy "${CURL[@]}" --noproxy '*' https://$A/
net net_noenv env -u HTTP_PROXY -u HTTPS_PROXY -u ALL_PROXY -u http_proxy -u https_proxy -u all_proxy "${CURL[@]}" https://$A/
net net_socket python3 -c '
import socket
print("py_ran=1", end=" ")
try:
    s = socket.create_connection(("1.1.1.1", 443), timeout=8); s.close(); print("CONNECTED")
except OSError as e:
    print("SOCKET_ERR", type(e).__name__, getattr(e, "errno", None))
'
echo "end=1"
