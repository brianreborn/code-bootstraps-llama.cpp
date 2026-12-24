#!/bin/sh
# Day-to-day android local dev on the host: env, zword listener, optional tensorfold APK build/install.
#
#   . ~/.local/share/code-bootstraps/mcp/android-local-dev/env.host.sh
#   sh scripts/android-local-dev-develop.sh --start-zword
#   sh scripts/android-local-dev-develop.sh --build-apk --install-apk
#   sh scripts/android-local-dev-develop.sh --install-apk --force-reinstall  # sig mismatch → uninstall -k + install
#
# Env: TENSORFOLD_REPO, ANDROID_PACKAGE, ZWORD_MCP_PORT, PREFIX
set -eu
ROOT=$(unset CDPATH; cd -- "$(dirname -- "$0")/.." && pwd)
PREFIX=${PREFIX:-$HOME/.local}
BUNDLE="$PREFIX/share/code-bootstraps/mcp/android-local-dev"
TENSORFOLD_REPO=${TENSORFOLD_REPO:-$HOME/workspace/tensorfold-android}
PKG=${ANDROID_PACKAGE:-com.thinkoff.tensorfold.lab}
APK="$TENSORFOLD_REPO/app/build/outputs/apk/github/debug/app-github-debug.apk"
start_z=0 build_apk=0 install_apk=0 force_reinstall=0

die() { echo "develop: $*" >&2; exit 1; }
note() { echo "develop: $*"; }

while [ $# -gt 0 ]; do
  case "$1" in
    --start-zword) start_z=1; shift ;;
    --build-apk) build_apk=1; shift ;;
    --install-apk) install_apk=1; shift ;;
    --force-reinstall) force_reinstall=1; shift ;;
    -h|--help)
      echo "usage: android-local-dev-develop.sh [--start-zword] [--build-apk] [--install-apk] [--force-reinstall]"
      exit 0 ;;
    *) die "unknown: $1" ;;
  esac
done

[ -f "$BUNDLE/env.host.sh" ] || die "run scripts/android-local-dev-installer.sh first"
# shellcheck disable=SC1090
. "$BUNDLE/env.host.sh"

if [ "$start_z" = 1 ]; then
  if ! curl -fsS -o /dev/null --max-time 1 -X POST -H 'Content-Type: application/json' \
    -d '{}' "http://127.0.0.1:${ZWORD_MCP_PORT:-8765}/mcp" 2>/dev/null; then
    note "starting zword-mcp-listen"
    [ -x "$PREFIX/bin/zword-mcp-listen" ] || die "zword-mcp-listen missing"
    nohup "$PREFIX/bin/zword-mcp-listen" >>/tmp/zword-mcp-develop.log 2>&1 &
    sleep 2
  fi
  note "zword at http://127.0.0.1:${ZWORD_MCP_PORT:-8765}/mcp"
fi

if [ "$build_apk" = 1 ]; then
  [ -d "$TENSORFOLD_REPO" ] || die "TENSORFOLD_REPO missing: $TENSORFOLD_REPO"
  note "building githubDebug (may take a while)"
  ( cd "$TENSORFOLD_REPO" && sh scripts/assemble-github-debug.sh --skip-native ) || die "assemble failed"
  [ -f "$APK" ] || die "APK missing: $APK"
  sh "$TENSORFOLD_REPO/scripts/verify-hmx-packaging.sh" "$APK" || die "SM8850 lab APK missing libhmx_prefill_skel.so (see README build-native + Hexagon skel)"
  note "built $APK"
fi

if [ "$install_apk" = 1 ]; then
  [ -f "$APK" ] || die "no APK at $APK (run --build-apk first)"
  ADB="${ADB_PATH:-$(command -v adb 2>/dev/null || true)}"
  [ -n "$ADB" ] || die "adb not found"
  serial="${ADBMCP_ALLOWED_DEVICES:-}"
  if [ -z "$serial" ]; then
    for line in $($ADB devices 2>/dev/null | sed -n '2,$p'); do
      set -- $line
      [ "$2" = device ] && { serial=$1; break; }
    done
  fi
  [ -n "$serial" ] || die "no device; set ADBMCP_ALLOWED_DEVICES"
  if ! $ADB -s "$serial" install -r -t -d "$APK" 2>/tmp/adb-install.err; then
    if [ "$force_reinstall" = 1 ] || grep -q 'INSTALL_FAILED_UPDATE_INCOMPATIBLE\|signatures do not match' /tmp/adb-install.err 2>/dev/null; then
      note "replace existing $PKG (uninstall -k for cert mismatch)"
      $ADB -s "$serial" uninstall -k "$PKG" 2>/dev/null || $ADB -s "$serial" uninstall "$PKG"
      $ADB -s "$serial" install -r -t -d "$APK" || die "adb install failed after uninstall"
    else
      cat /tmp/adb-install.err >&2
      die "adb install failed (try --force-reinstall)"
    fi
  fi
  note "installed $PKG (verify: adb -s $serial shell pm path $PKG)"
fi

note "Copilot/VSCodroid: clone repo on phone; host agents use adb + zword from env.host.sh"
note "validate: sh scripts/adbmcp-android-dev-validate.sh"