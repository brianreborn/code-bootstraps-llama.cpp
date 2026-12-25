#!/bin/sh
# Load adb/MCP device env for tensorfold local dev scripts. Source once per script:
#   ROOT=…; . "$ROOT/scripts/lib/android-local-dev.env.sh"
#   android_local_dev_load
#
# Order: repo .local/android-dev.env → share/config fallbacks → adbmcp-mcp.json (non-device keys;
# device serial only if that device is online) → first adb device in "device" state.

android_local_dev_repo_root() {
  if [ -n "${ANDROID_LOCAL_DEV_ROOT:-}" ]; then
    printf '%s' "$ANDROID_LOCAL_DEV_ROOT"
    return 0
  fi
  _ald_here=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
  CDPATH= cd -- "$_ald_here/../.." && pwd
}

android_local_dev__read_file() {
  _f=$1
  [ -f "$_f" ] || return 0
  # shellcheck disable=SC1090
  . "$_f"
}

android_local_dev_load() {
  _root=$(android_local_dev_repo_root)
  _from_local=
  for _f in \
    "$_root/.local/android-dev.env" \
    "${ANDROID_LOCAL_DEV_ENV:-}" \
    "$HOME/.local/share/code-bootstraps/mcp/android-local-dev.env" \
    "$HOME/.config/code-bootstraps/android-dev.local.env"
  do
    [ -n "$_f" ] || continue
    if [ -f "$_f" ]; then
      android_local_dev__read_file "$_f"
      _from_local=1
      break
    fi
  done

  if [ -z "${ADB_PATH:-}" ]; then
    ADB=$(command -v adb 2>/dev/null || true)
    [ -z "$ADB" ] && [ -x "$HOME/Android/Sdk/platform-tools/adb" ] && ADB="$HOME/Android/Sdk/platform-tools/adb"
    [ -n "$ADB" ] && export ADB_PATH="$ADB"
  fi
  export ADB="${ADB_PATH:-adb}"

  _CFG="${ADBMCP_MCP_JSON:-$HOME/.local/share/code-bootstraps/mcp/adbmcp-mcp.json}"
  if [ -f "$_CFG" ] && command -v jq >/dev/null 2>&1; then
    for _key in ADB_PATH ADBMCP_SHELL_ALLOWED_PREFIXES; do
      eval "cur=\${$_key:-}"
      [ -n "$cur" ] && continue
      _val=$(jq -r --arg k "$_key" '.mcpServers.adb.env[$k] // empty' "$_CFG")
      [ -n "$_val" ] && export "$_key=$_val"
    done
    if [ -z "${ADBMCP_ALLOWED_DEVICES:-}" ]; then
      _json_dev=$(jq -r '.mcpServers.adb.env.ADBMCP_ALLOWED_DEVICES // empty' "$_CFG")
      if [ -n "$_json_dev" ] && "$ADB" -s "$_json_dev" get-state 2>/dev/null | grep -q '^device$'; then
        export ADBMCP_ALLOWED_DEVICES="$_json_dev"
      fi
    fi
  fi

  if [ -z "${ADBMCP_ALLOWED_DEVICES:-}" ]; then
    for _line in $($ADB devices 2>/dev/null | sed -n '2,$p'); do
      set -- $_line
      [ "$2" = device ] && { export ADBMCP_ALLOWED_DEVICES="$1"; break; }
    done
  fi

  export ANDROID_PACKAGE="${ANDROID_PACKAGE:-com.thinkoff.tensorfold.lab}"
}

android_local_dev_note_device() {
  if [ -n "${ADBMCP_ALLOWED_DEVICES:-}" ]; then
    echo "android-local-dev: device $ADBMCP_ALLOWED_DEVICES" >&2
  fi
}