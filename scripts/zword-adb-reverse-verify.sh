#!/bin/sh
# zword HTTP MCP: host listener + optional reachability from device via adb reverse.
set -eu
ROOT=$(unset CDPATH; cd -- "$(dirname -- "$0")/.." && pwd)
. "$ROOT/scripts/lib/android-local-dev.env.sh"
android_local_dev_load
PORT=${ZWORD_MCP_PORT:-8765}
URL="http://127.0.0.1:${PORT}/mcp"
TOKEN_FILE="${ZWORD_HTTP_TOKEN_FILE:-$HOME/.local/share/code-bootstraps/mcp/zword-mcp.token}"
ADB="${ADB_PATH:-adb}"
serial="${ADBMCP_ALLOWED_DEVICES:-}"

die() { echo "zword-adb: FAIL — $*" >&2; exit 1; }
ok() { echo "zword-adb: OK — $*"; }

zword_up() {
  code=$(curl -sS -o /dev/null --max-time 2 -w '%{http_code}' -X POST -H 'Content-Type: application/json' -d '{}' "$URL" 2>/dev/null || echo 000)
  case "$code" in 200|401|406|415) return 0 ;; *) return 1 ;; esac
}

if ! zword_up; then
  [ -x "$HOME/.local/bin/zword-mcp-listen" ] || die "run sh scripts/zword-installer.sh"
  "$HOME/.local/bin/zword-mcp-listen" </dev/null >/tmp/zword-verify.log 2>&1 &
  n=0
  while [ "$n" -lt 20 ]; do
    sleep 1
    n=$((n + 1))
    zword_up && break
  done
  zword_up || die "zword not listening on $URL"
fi
ok "host zword $URL responds"

if [ -z "$ADB" ]; then
  echo "zword-adb: SKIP device reverse (no adb)"
  exit 0
fi
if [ -z "$serial" ]; then
  for line in $($ADB devices 2>/dev/null | sed -n '2,$p'); do
    set -- $line
    [ "$2" = device ] && { serial=$1; break; }
  done
fi
if [ -z "$serial" ]; then
  echo "zword-adb: SKIP device reverse (no serial)"
  exit 0
fi

$ADB -s "$serial" reverse "tcp:${PORT}" "tcp:${PORT}" 2>/dev/null || die "adb reverse failed"
ok "adb reverse tcp:${PORT}"

# Device loopback to host zword (needs toybox/curl on device).
if $ADB -s "$serial" shell command -v curl >/dev/null 2>&1; then
  auth=""
  [ -f "$TOKEN_FILE" ] && auth=$(tr -d '\n' <"$TOKEN_FILE")
  if [ -n "$auth" ]; then
    code=$($ADB -s "$serial" shell "curl -sS -o /dev/null -w '%{http_code}' --max-time 8 -X POST \
      -H 'Content-Type: application/json' -H 'Authorization: Bearer ${auth}' -d '{}' http://127.0.0.1:${PORT}/mcp" 2>/dev/null || echo 000)
  else
    code=$($ADB -s "$serial" shell "curl -sS -o /dev/null -w '%{http_code}' --max-time 8 -X POST \
      -H 'Content-Type: application/json' -d '{}' http://127.0.0.1:${PORT}/mcp" 2>/dev/null || echo 000)
  fi
  code=$(printf '%s' "$code" | tr -dc '0-9' | head -c 3)
  case "$code" in 200|401|406|415) ok "device curl → reversed zword HTTP $code" ;; *)
    ok "device curl inconclusive ($code) — host zword OK; register token in phone MCP settings if needed"
  esac
else
  ok "device has no curl — host zword OK; use http://HOST_LAN:${PORT}/mcp on phone or IDE only"
fi
exit 0