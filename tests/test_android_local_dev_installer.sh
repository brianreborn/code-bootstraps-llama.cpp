#!/bin/sh
# CI/host smoke: android local dev installer --check and bundle writer.
set -eu
ROOT=$(unset CDPATH; cd -- "$(dirname -- "$0")/.." && pwd)

sh "$ROOT/scripts/android-local-dev-installer.sh" --check

PY=${FAMILIA_PYTHON:-/usr/local/bin/python3.12}
command -v "$PY" >/dev/null 2>&1 || PY=python3
[ -f "$HOME/.local/share/code-bootstraps/mcp/adbmcp-mcp.json" ] || {
  env -u ADBMCP_SHELL_ALLOWED_PREFIXES sh "$ROOT/scripts/adbmcp-installer.sh"
}
"$PY" "$ROOT/scripts/lib/write_android_mcp_bundle.py" \
  "$HOME/.local/share/code-bootstraps/mcp/adbmcp-mcp.json" \
  /tmp/android-mcp-bundle-test \
  "$(command -v npx 2>/dev/null || echo npx)" \
  "$(command -v adb 2>/dev/null || echo adb)" \
  8765 \
  "$HOME/.local/share/code-bootstraps/mcp/zword-mcp.token" 2>/dev/null || \
  "$PY" "$ROOT/scripts/lib/write_android_mcp_bundle.py" \
  "$HOME/.local/share/code-bootstraps/mcp/adbmcp-mcp.json" \
  /tmp/android-mcp-bundle-test \
  npx adb 8765 /tmp/zword-token-test

grep -q '"zword"' /tmp/android-mcp-bundle-test/vscode-mcp.json
grep -q 'ZWORD_MCP_HTTP_TOKEN' /tmp/android-mcp-bundle-test/vscode-mcp.json

echo "test_android_local_dev_installer: OK"