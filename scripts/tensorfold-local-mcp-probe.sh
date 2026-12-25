#!/bin/sh
# Critical: verify Chaquopy local_mcp via adb (am start MCP_PROBE → cache/mcp-probe.json).
# Requires githubDebug with LocalMcpProbe (tensorfold-android main).
set -eu
ROOT=$(unset CDPATH; cd -- "$(dirname -- "$0")/.." && pwd)
. "$ROOT/scripts/lib/android-local-dev.env.sh"
android_local_dev_load
PKG="${ANDROID_PACKAGE:-com.thinkoff.tensorfold.lab}"
ADB="${ADB_PATH:-adb}"
serial="${ADBMCP_ALLOWED_DEVICES:-}"

die() { echo "local-mcp-probe: FAIL — $*" >&2; exit 1; }
ok() { echo "local-mcp-probe: OK — $*"; }

[ -n "$serial" ] || die "no device — copy config/android-dev.local.env.example to .local/android-dev.env or run android-local-dev-set-device.sh"

$ADB -s "$serial" shell am force-stop "$PKG" >/dev/null 2>&1 || true
$ADB -s "$serial" shell am start -a com.thinkoff.tensorfold.MCP_PROBE \
  -n "$PKG/com.thinkoff.tensorfold.ChatActivity" >/dev/null 2>&1 \
  || die "am start MCP_PROBE failed — install githubDebug APK with LocalMcpProbe"

i=0
json=
while [ "$i" -lt 30 ]; do
  json=$($ADB -s "$serial" exec-out run-as "$PKG" cat cache/mcp-probe.json 2>/dev/null) && break
  i=$((i + 1))
  sleep 1
done
[ -n "$json" ] || die "no cache/mcp-probe.json — rebuild/install githubDebug from current tensorfold main"

echo "$json"
if command -v jq >/dev/null 2>&1; then
  printf '%s' "$json" | jq -e '.ok == true' >/dev/null || die "probe JSON ok=false"
  printf '%s' "$json" | jq -e '.sample | contains("UTC")' >/dev/null || die "probe sample missing UTC"
  printf '%s' "$json" | jq -e '.tools | index("get_current_time")' >/dev/null || die "get_current_time missing"
  for tool in get_current_time read_engine_stderr app_build_info; do
    printf '%s' "$json" | jq -e --arg t "$tool" '.calls[$t] != null' >/dev/null \
      || die "calls.$tool missing (rebuild githubDebug LocalMcpProbe)"
  done
  printf '%s' "$json" | jq -e '.calls.app_build_info | contains("com.thinkoff.tensorfold")' >/dev/null \
    || die "app_build_info unexpected"
  n=$(printf '%s' "$json" | jq '.tools | length')
  echo "tools $n (all local calls exercised)"
else
  PY="${LOCAL_MCP_PROBE_PYTHON:-}"
  if [ -z "$PY" ]; then
    for candidate in /usr/local/bin/python3.12 /usr/local/bin/python3; do
      if "$candidate" -c "import json" >/dev/null 2>&1; then PY=$candidate; break; fi
    done
  fi
  [ -n "$PY" ] || die "need jq or working python3 (set LOCAL_MCP_PROBE_PYTHON)"
  printf '%s' "$json" | "$PY" -c "
import json,sys
o=json.load(sys.stdin)
assert o.get('ok'), o.get('error','probe failed')
assert 'UTC' in o.get('sample',''), o
assert 'get_current_time' in o.get('tools',[]), o
print('tools', len(o['tools']))
" || die "probe JSON invalid"
fi

ok "local://python Chaquopy (get_current_time)"
exit 0