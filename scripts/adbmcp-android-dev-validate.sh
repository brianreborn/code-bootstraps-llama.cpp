#!/bin/sh
# Validate adb shell / run-as for tensorfold-style local dev (no on-device Termux).
#   sh scripts/adbmcp-android-dev-validate.sh           # host + device checks
#   sh scripts/adbmcp-android-dev-validate.sh --host  # guardrails only (no device)
# Env: ADB_PATH, ANDROID_PACKAGE (default com.thinkoff.tensorfold.lab debug github flavor),
#      ADBMCP_SHELL_ALLOWED_PREFIXES (same as installer; used in host guardrail test)
set -eu
ROOT=$(unset CDPATH; cd -- "$(dirname -- "$0")/.." && pwd)
. "$ROOT/scripts/lib/android-local-dev.env.sh"
host_only=0
[ "${1:-}" = --host ] && host_only=1

die() { echo "adb-dev-validate: $*" >&2; exit 1; }
ok() { echo "adb-dev-validate: OK $*"; }
skip() { echo "adb-dev-validate: SKIP $*"; }

android_local_dev_load
PKG="${ANDROID_PACKAGE:-com.thinkoff.tensorfold.lab}"
ADB="${ADB_PATH:-}"
[ -z "$ADB" ] && ADB=$(command -v adb 2>/dev/null || true)
[ -z "$ADB" ] && [ -x "$HOME/Android/Sdk/platform-tools/adb" ] && ADB="$HOME/Android/Sdk/platform-tools/adb"
[ -n "$ADB" ] || die "adb not found (set ADB_PATH in .local/android-dev.env)"
export ADB_PATH="$ADB"

# Same default as adbmcp-installer.sh (debuggable-app diagnostics without a device shell app).
DEFAULT_PREFIXES='pm:,am:,logcat,dumpsys,ls,cat,getprop,run-as ,chmod ,cp ,mkdir ,id,pwd,test,wc,head,tail,grep:,stat,du,find,settings,content,input,'
# Guardrail self-test uses installer defaults unless you override for a custom policy check.
GUARD_PREFIXES="${ADBMCP_ANDROID_DEV_VALIDATE_PREFIXES:-$DEFAULT_PREFIXES}"
PREFIXES="${ADBMCP_SHELL_ALLOWED_PREFIXES:-$DEFAULT_PREFIXES}"

# --- host: adbmcp shell guardrails accept run-as / deny rm -rf / ---
guardrail_dir=""
if [ -d /tmp/adbmcp-review/dist ]; then
  guardrail_dir=/tmp/adbmcp-review
elif [ -d "$HOME/.cache/adbmcp-guardrail-test/node_modules/@yhuangsh/adbmcp/dist" ]; then
  guardrail_dir="$HOME/.cache/adbmcp-guardrail-test/node_modules/@yhuangsh/adbmcp"
else
  mkdir -p "$HOME/.cache/adbmcp-guardrail-test"
  ( cd "$HOME/.cache/adbmcp-guardrail-test" && npm install --no-audit --no-fund "@yhuangsh/adbmcp@0.8.0" >/dev/null 2>&1 ) \
    && guardrail_dir="$HOME/.cache/adbmcp-guardrail-test/node_modules/@yhuangsh/adbmcp"
fi
if [ -n "$guardrail_dir" ] && [ -f "$guardrail_dir/dist/config.js" ]; then
  GUARD_PREFIXES="$GUARD_PREFIXES" node --input-type=module -e "
import { loadConfig, assertShellCommandAllowed, GuardrailError } from 'file://$guardrail_dir/dist/config.js';
const cfg = loadConfig({ ADBMCP_SHELL_ALLOWED_PREFIXES: process.env.GUARD_PREFIXES });
const ok = (cmd) => assertShellCommandAllowed(cmd, cfg.shell);
const no = (cmd) => { try { ok(cmd); process.exit(2); } catch (e) { if (!(e instanceof GuardrailError)) throw e; } };
ok('run-as ${PKG} id');
ok('run-as ${PKG} cat cache/engine-stderr.log');
ok('dumpsys package ${PKG} | head -5');
no('reboot');
no('rm -rf /');
console.log('guardrails');
" && ok "adbmcp shell guardrails (run-as allowed, reboot/rm -rf / blocked)" \
  || die "adbmcp guardrail test failed"
else
  skip "adbmcp npm package unavailable for guardrail test"
fi

[ "$host_only" = 1 ] && { echo "adb-dev-validate: PASS (host-only)"; exit 0; }

serial="${ADBMCP_ALLOWED_DEVICES:-}"
if [ -z "$serial" ]; then
  serial=$("$ADB" devices | while read -r a b _; do
    [ "$b" = device ] && { printf '%s' "$a"; break; }
  done)
  export ADBMCP_ALLOWED_DEVICES="$serial"
fi
[ -n "$serial" ] || die "no authorized device (adb devices); see .local/android-dev.env"
"$ADB" -s "$serial" get-state 2>/dev/null | grep -q '^device$' \
  || die "device $serial not online; adb connect … and run android-local-dev-set-device.sh"
ok "device $serial"

adb_sh() {
  "$ADB" -s "$serial" shell "$@"
}

# Non-root shell (always available on userdebug/debuggable builds).
adb_sh id >/dev/null || die "adb shell id failed"
ok "adb shell id"

# run-as: requires debuggable app installed; replaces NewTermux for app-private files.
if adb_sh run-as "$PKG" id >/dev/null 2>&1; then
  ok "run-as $PKG id"
  if adb_sh run-as "$PKG" ls cache 2>/dev/null | head -3 | grep -q .; then
    ok "run-as $PKG ls cache"
  else
    skip "run-as ls cache (empty or no cache yet — launch debug APK once)"
  fi
  if adb_sh run-as "$PKG" sh -c 'test -f cache/engine-stderr.log && wc -c cache/engine-stderr.log' 2>/dev/null; then
    ok "run-as engine-stderr.log readable"
  else
    skip "engine-stderr.log not present (debug build after native load)"
  fi
else
  die "run-as $PKG failed — install debug APK (githubDebug) or set ANDROID_PACKAGE; device must be userdebug/emulator or app debuggable"
fi

# Mirror adbmcp prefix policy on device via raw adb (what the MCP shell tool runs).
for cmd in \
  "pm path $PKG" \
  "dumpsys activity activities | head -3" \
  "logcat -d -t 3" \
; do
  adb_sh "$cmd" >/dev/null 2>&1 || die "shell failed: $cmd"
done
ok "pm/dumpsys/logcat smoke"

echo "adb-dev-validate: PASS (device shell + run-as; adbmcp shell with prefixes: ${PREFIXES%%*,}…)"
echo "adb-dev-validate: re-run adbmcp-installer after changing ADBMCP_SHELL_ALLOWED_PREFIXES"