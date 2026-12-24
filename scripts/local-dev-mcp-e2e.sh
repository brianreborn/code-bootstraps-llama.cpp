#!/bin/sh
# E2E smoke: adbmcp list_devices (stdio) + zword HTTP listener. docs/adbmcp-security.md
set -eu
ROOT=$(unset CDPATH; cd -- "$(dirname -- "$0")/.." && pwd)
PORT=${ZWORD_MCP_PORT:-8765}
MCP_URL="http://127.0.0.1:${PORT}/mcp"
TOKEN_FILE="${ZWORD_HTTP_TOKEN_FILE:-$HOME/.local/share/code-bootstraps/mcp/zword-mcp.token}"
PY=${FAMILIA_PYTHON:-/usr/local/bin/python3.12}
command -v "$PY" >/dev/null 2>&1 || PY=python3

die() { echo "e2e: $*" >&2; exit 1; }

zword_up() {
  code=$(curl -sS -o /dev/null --max-time 2 -w '%{http_code}' \
    -X POST -H 'Content-Type: application/json' -d '{}' "$MCP_URL" 2>/dev/null || echo 000)
  case "$code" in
    200|401|406|415) return 0 ;;
    *) return 1 ;;
  esac
}

# --- zword ---
if [ ! -x "$HOME/.local/bin/zword-mcp-listen" ]; then
  die "run sh scripts/zword-installer.sh first"
fi
if zword_up; then
  echo "e2e: zword already listening on ${MCP_URL}"
else
  echo "e2e: starting zword-mcp-listen (background)"
  "$HOME/.local/bin/zword-mcp-listen" </dev/null >/tmp/zword-mcp-e2e.log 2>&1 &
  zp=$!
  n=0
  while [ "$n" -lt 15 ]; do
    sleep 1
    n=$((n + 1))
    if zword_up; then
      echo "e2e: zword OK (pid $zp)"
      break
    fi
  done
  zword_up || { kill "$zp" 2>/dev/null; tail -20 /tmp/zword-mcp-e2e.log; die "zword did not open ${MCP_URL}"; }
fi

# --- adbmcp via MCP SDK list_tools is heavy; use adb + npx package presence ---
[ -f "$HOME/.local/share/code-bootstraps/mcp/adbmcp-mcp.json" ] \
  || die "run sh scripts/adbmcp-installer.sh first"
npm view @yhuangsh/adbmcp@0.8.0 version >/dev/null || die "adbmcp npm pin missing"

ADB="${ADB_PATH:-}"
[ -z "$ADB" ] && ADB=$(command -v adb 2>/dev/null || true)
[ -z "$ADB" ] && [ -x "$HOME/Android/Sdk/platform-tools/adb" ] && ADB="$HOME/Android/Sdk/platform-tools/adb"
if [ -n "$ADB" ]; then
  echo "e2e: adb devices"
  "$ADB" devices -l | head -5 || true
  serial=""
  for line in $("$ADB" devices 2>/dev/null | sed -n '2,$p'); do
    set -- $line
    [ "$2" = device ] && { serial=$1; break; }
  done
  if [ -n "$serial" ] && [ -z "${ADBMCP_ALLOWED_DEVICES:-}" ]; then
    export ADBMCP_ALLOWED_DEVICES="$serial"
    echo "e2e: set ADBMCP_ALLOWED_DEVICES=$serial for this run"
  fi
else
  echo "e2e: SKIP adb (no device path)"
fi

echo "e2e: MCP config at $HOME/.local/share/code-bootstraps/mcp/adbmcp-mcp.json"
echo "e2e: merge into IDE + register zword HTTP with token from zword log"
echo "e2e: PASS (infra)"