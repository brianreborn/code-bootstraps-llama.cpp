#!/bin/sh
# Install adbmcp for IDE / llama-ui MCP (stdio). No Hermes graph changes.
#   sh scripts/adbmcp-installer.sh              install + write config snippet
#   sh scripts/adbmcp-installer.sh --check      prerequisites only
# Env: PREFIX (default ~/.local), ADB_PATH, ADBMCP_ALLOWED_DEVICES, ADBMCP_VERSION (default 0.8.0),
#      ADBMCP_PROFILE (restricted|dev-full), ADBMCP_SHELL_ALLOWED_PREFIXES (overrides profile)
set -eu
ROOT=$(unset CDPATH; cd -- "$(dirname -- "$0")/.." && pwd)
PREFIX=${PREFIX:-$HOME/.local}
VER=${ADBMCP_VERSION:-0.8.0}
PKG="@yhuangsh/adbmcp@${VER}"
check_only=0
[ "${1:-}" = --check ] && check_only=1

die() { echo "adbmcp-installer: $*" >&2; exit 1; }
note() { echo "adbmcp-installer: $*"; }

need_node() {
  command -v node >/dev/null 2>&1 || die "node not on PATH (need >= 20)"
  major=$(node -p 'process.versions.node.split(".")[0]' 2>/dev/null || echo 0)
  [ "$major" -ge 20 ] 2>/dev/null || die "node $major < 20"
  command -v npm >/dev/null 2>&1 || die "npm not on PATH"
}

find_adb() {
  if [ -n "${ADB_PATH:-}" ] && [ -x "$ADB_PATH" ]; then
    echo "$ADB_PATH"
    return
  fi
  if command -v adb >/dev/null 2>&1; then
    command -v adb
    return
  fi
  for c in "$HOME/Android/Sdk/platform-tools/adb" /usr/local/bin/adb; do
    [ -x "$c" ] && { echo "$c"; return; }
  done
  echo ""
}

need_node
NPX=$(command -v npx 2>/dev/null || echo npx)
adb=$(find_adb)
[ -n "$adb" ] || note "warning: adb not found; set ADB_PATH before using MCP tools"

if [ "$check_only" = 1 ]; then
  npm view "$PKG" version >/dev/null || die "npm cannot resolve $PKG"
  note "check OK ($PKG)"
  exit 0
fi

note "resolve $PKG"
resolved=$(npm view "$PKG" version) || die "npm cannot resolve $PKG"
note "npm version $resolved"

mkdir -p "$PREFIX/share/code-bootstraps/mcp" "$PREFIX/bin"
out="$PREFIX/share/code-bootstraps/mcp/adbmcp-mcp.json"
allowed="${ADBMCP_ALLOWED_DEVICES:-}"
# Profiles: restricted (default) vs dev-full (no prefix list). See docs/vscodroid-copilot-harness.md.
default_shell_prefixes='pm:,am:,logcat,dumpsys,ls,cat,getprop,run-as ,chmod ,cp ,mkdir ,id,pwd,test,wc,head,tail,grep:,stat,du,find,settings,content,input,'
profile="${ADBMCP_PROFILE:-restricted}"
if [ "$profile" = dev-full ] || [ "$profile" = full ]; then
  shell_prefixes="${ADBMCP_SHELL_ALLOWED_PREFIXES:-}"
elif [ -n "${ADBMCP_SHELL_ALLOWED_PREFIXES:-}" ]; then
  shell_prefixes="${ADBMCP_SHELL_ALLOWED_PREFIXES}"
else
  shell_prefixes="$default_shell_prefixes"
fi

# shellcheck disable=SC2016
cat >"$out" <<EOF
{
  "mcpServers": {
    "adb": {
      "command": "$NPX",
      "args": ["-y", "$PKG"],
      "env": {
        "ADB_PATH": "$adb",
        "ADBMCP_ALLOWED_DEVICES": "$allowed",
        "ADBMCP_SHELL_ALLOWED_PREFIXES": "$shell_prefixes"
      }
    }
  }
}
EOF

cat >"$PREFIX/bin/adbmcp-mcp" <<WRAP
#!/bin/sh
exec npx -y "$PKG"
WRAP
chmod +x "$PREFIX/bin/adbmcp-mcp"

note "wrote $out"
note "security: read docs/adbmcp-security.md — set ADBMCP_ALLOWED_DEVICES before use"
note "merge into config/mcp-servers.json or IDE MCP settings (stdio only; no --http)"
note "optional stdio entrypoint: $PREFIX/bin/adbmcp-mcp"
[ -n "$adb" ] && "$adb" version 2>/dev/null | head -1 || true