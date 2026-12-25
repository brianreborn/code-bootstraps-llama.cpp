#!/bin/sh
# Real stdio MCP calls into @yhuangsh/adbmcp (not raw adb only).
set -eu
ROOT=$(unset CDPATH; cd -- "$(dirname -- "$0")/.." && pwd)
. "$ROOT/scripts/lib/android-local-dev.env.sh"
android_local_dev_load

_home=$( ( cd ~ 2>/dev/null && pwd ) || printf '%s' "${HOME:-/home/green}" )
SMOKE_DIR="${ADBMCP_SMOKE_NODE_DIR:-$_home/.cache/adbmcp-mcp-smoke}"
CFG="${ADBMCP_MCP_JSON:-$HOME/.local/share/code-bootstraps/mcp/adbmcp-mcp.json}"

die() { echo "adbmcp-mcp-smoke: FAIL — $*" >&2; exit 1; }

[ -f "$CFG" ] || die "missing $CFG — run scripts/adbmcp-installer.sh"
[ -n "${ADBMCP_ALLOWED_DEVICES:-}" ] || die "no device — adb connect, then sh scripts/android-local-dev-set-device.sh"

if [ ! -d "$SMOKE_DIR/node_modules/@modelcontextprotocol/sdk" ]; then
  mkdir -p "$SMOKE_DIR"
  ( cd "$SMOKE_DIR" && npm init -y >/dev/null 2>&1 \
    && npm install --no-audit --no-fund @modelcontextprotocol/sdk@1.12.1 @yhuangsh/adbmcp@0.8.0 >/dev/null 2>&1 ) \
    || die "npm install for MCP client failed"
fi

cp "$ROOT/scripts/adbmcp-mcp-tools-smoke.mjs" "$SMOKE_DIR/run.mjs"
( cd "$SMOKE_DIR" && node run.mjs )