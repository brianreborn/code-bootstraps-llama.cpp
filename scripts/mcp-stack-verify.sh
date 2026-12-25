#!/bin/sh
# Full MCP stack verification for Tensorfold android local dev.
#
# Device serial: .local/android-dev.env (see config/android-dev.local.env.example)
#   sh scripts/mcp-stack-verify.sh           # all tiers
#   sh scripts/mcp-stack-verify.sh --skip-ui # adb probes only
#
# Tiers:
#   1. adbmcp guardrails + device shell/run-as (critical)
#   2. zword host + adb reverse (secondary)
#   3. local://python Chaquopy probe via adb am start MCP_PROBE (critical)
#   4. bootstrap + optional chat UI e2e (--ui)
set -eu
ROOT=$(unset CDPATH; cd -- "$(dirname -- "$0")/.." && pwd)
. "$ROOT/scripts/lib/android-local-dev.env.sh"
android_local_dev_load
android_local_dev_note_device
ui=1
[ "${1:-}" = --skip-ui ] && ui=0
[ "${1:-}" = --ui ] && ui=1

fail() { echo "mcp-stack: FAIL at $1" >&2; exit 1; }

echo "=== Tier 1: adbmcp + adb shell (critical) ==="
sh "$ROOT/scripts/adbmcp-android-dev-validate.sh" || fail "adbmcp-android-dev-validate"
sh "$ROOT/scripts/adbmcp-mcp-tools-smoke.sh" || fail "adbmcp-mcp-tools-smoke"

echo "=== Tier 2: zword HTTP MCP ==="
sh "$ROOT/scripts/zword-adb-reverse-verify.sh" || fail "zword-adb-reverse-verify"

echo "=== Tier 3: on-device local:// MCP (critical) ==="
if sh "$ROOT/scripts/tensorfold-local-mcp-probe.sh"; then
  :
else
  echo "mcp-stack: WARN local-mcp-probe failed — install current githubDebug (LocalMcpProbe) and retry"
  fail "tensorfold-local-mcp-probe"
fi

echo "=== Tier 4: bootstrap consume ==="
sh "$ROOT/scripts/tensorfold-phone-mcp-bootstrap.sh" --enable-tool get_current_time \
  || fail "tensorfold-phone-mcp-bootstrap"
sleep 4
# Bootstrap deletes json after consume; selected tool should be in app — manual/UI confirms.
echo "mcp-stack: bootstrap pushed (confirm toast: MCP bootstrap: enabled get_current_time)"

if [ "$ui" -eq 1 ]; then
  echo "=== Tier 5: chat UI MCP (optional) ==="
  sh "$ROOT/scripts/tensorfold-phone-mcp-verify.sh" || fail "tensorfold-phone-mcp-verify"
else
  echo "mcp-stack: SKIP UI tier (--skip-ui)"
fi

echo "mcp-stack: PASS"
exit 0