#!/bin/sh
# One entrypoint: host MCP (adbmcp + zword), harness snippets (Grok / VS Code / Hermes opt-in),
# tensorfold-android repo wiring. See docs/android-local-dev-stack.md
#
#   sh scripts/android-local-dev-installer.sh --check
#   sh scripts/android-local-dev-installer.sh
#   sh scripts/android-local-dev-installer.sh --tensorfold-repo ~/workspace/tensorfold-android
#
# Env: PREFIX, ADBMCP_PROFILE (restricted|dev-full), TENSORFOLD_REPO, ZWORD_REPO,
#      ADB_PATH, ADBMCP_ALLOWED_DEVICES, ANDROID_PACKAGE, SKIP_E2E=1, SKIP_VALIDATE=1,
#      FORCE_VSCODE_MCP=1, INSTALL_GROK_PROJECT=1 (writes .grok/config.toml in TENSORFOLD_REPO or cwd)
set -eu
ROOT=$(unset CDPATH; cd -- "$(dirname -- "$0")/.." && pwd)
PREFIX=${PREFIX:-$HOME/.local}
BUNDLE="$PREFIX/share/code-bootstraps/mcp/android-local-dev"
PROFILE=${ADBMCP_PROFILE:-restricted}
TENSORFOLD_REPO=${TENSORFOLD_REPO:-$HOME/workspace/tensorfold-android}
check_only=0
force_vscode=0
install_grok=0
force_grok=0

die() { echo "android-local-dev: $*" >&2; exit 1; }
note() { echo "android-local-dev: $*"; }

while [ $# -gt 0 ]; do
  case "$1" in
    --check) check_only=1; shift ;;
    --profile) PROFILE=$2; shift 2 ;;
    --tensorfold-repo) TENSORFOLD_REPO=$2; shift 2 ;;
    --force-vscode-mcp) force_vscode=1; shift ;;
    --install-grok) install_grok=1; shift ;;
    --force-grok) force_grok=1; install_grok=1; shift ;;
    -h|--help)
      echo "usage: android-local-dev-installer.sh [--check] [--profile restricted|dev-full]"
      echo "       [--tensorfold-repo PATH] [--force-vscode-mcp] [--install-grok]"
      exit 0 ;;
    *) die "unknown arg: $1" ;;
  esac
done

export ADBMCP_PROFILE="$PROFILE"
# Stale login env must not override profile defaults (use explicit non-empty ADBMCP_SHELL_ALLOWED_PREFIXES only).
unset ADBMCP_SHELL_ALLOWED_PREFIXES 2>/dev/null || true

if [ "$check_only" = 1 ]; then
  sh "$ROOT/scripts/adbmcp-installer.sh" --check
  sh "$ROOT/scripts/zword-installer.sh" --check
  [ -d "$TENSORFOLD_REPO" ] && note "tensorfold repo: $TENSORFOLD_REPO" || note "SKIP tensorfold repo (set TENSORFOLD_REPO)"
  note "check OK"
  exit 0
fi

note "profile=$PROFILE"
TOKEN_FILE="${ZWORD_HTTP_TOKEN_FILE:-$PREFIX/share/code-bootstraps/mcp/zword-mcp.token}"
if [ ! -f "$TOKEN_FILE" ]; then
  mkdir -p "$(dirname "$TOKEN_FILE")"
  if command -v openssl >/dev/null 2>&1; then
    openssl rand -hex 32 >"$TOKEN_FILE"
    chmod 600 "$TOKEN_FILE"
  fi
fi
env -u ADBMCP_SHELL_ALLOWED_PREFIXES sh "$ROOT/scripts/adbmcp-installer.sh"
ZWORD_HTTP_TOKEN_FILE="$TOKEN_FILE" sh "$ROOT/scripts/zword-installer.sh"

mkdir -p "$BUNDLE"
ADBMCP_JSON="$PREFIX/share/code-bootstraps/mcp/adbmcp-mcp.json"
[ -f "$ADBMCP_JSON" ] || die "missing $ADBMCP_JSON"

NPX=$(command -v npx 2>/dev/null || echo npx)
ADB=$(grep -o '"ADB_PATH": "[^"]*"' "$ADBMCP_JSON" | head -1 | sed 's/.*": "//;s/"$//' || true)
[ -n "$ADB" ] || ADB="${ADB_PATH:-adb}"
PORT=${ZWORD_MCP_PORT:-8765}

# VS Code / VSCodroid (servers key)
python3 - "$ADBMCP_JSON" "$BUNDLE/vscode-mcp.json" "$NPX" "$ADB" "$PORT" <<'PY'
import json, sys, pathlib
adbmcp_path, out, npx, adb, port = sys.argv[1:6]
adb_block = json.load(open(adbmcp_path))["mcpServers"]["adb"]
adb_block["command"] = npx
servers = {"adb": {"type": "stdio", **adb_block}}
doc = {"servers": servers, "_comment_zword": f"Add HTTP server zword: url http://127.0.0.1:{port}/mcp, Authorization Bearer from ZWORD_HTTP_TOKEN"}
pathlib.Path(out).write_text(json.dumps(doc, indent=2) + "\n")
PY

# Cursor / Grok merge format (mcpServers)
python3 - "$ADBMCP_JSON" "$BUNDLE/cursor-mcp.json" "$NPX" <<'PY'
import json, sys, pathlib
adbmcp_path, out, npx = sys.argv[1:4]
adb_block = json.load(open(adbmcp_path))["mcpServers"]["adb"]
adb_block["command"] = npx
pathlib.Path(out).write_text(json.dumps({"mcpServers": {"adb": adb_block}}, indent=2) + "\n")
PY

# Grok TOML fragment
cat >"$BUNDLE/grok-mcp.fragment.toml" <<EOF
# Merge into project .grok/config.toml (host adb + zword). Export token before sessions:
#   export ZWORD_MCP_HTTP_TOKEN=\$(tr -d '\\n' < $TOKEN_FILE)

[mcp_servers.adb]
command = "$NPX"
args = ["-y", "@yhuangsh/adbmcp@0.8.0"]
enabled = true

[mcp_servers.adb.env]
ADB_PATH = "$ADB"
ADBMCP_ALLOWED_DEVICES = "${ADBMCP_ALLOWED_DEVICES:-}"
ADBMCP_SHELL_ALLOWED_PREFIXES = "$(grep -o '"ADBMCP_SHELL_ALLOWED_PREFIXES": "[^"]*"' "$ADBMCP_JSON" | sed 's/.*": "//;s/"$//' || true)"

[mcp_servers.zword]
url = "http://127.0.0.1:${PORT}/mcp"
enabled = true

[mcp_servers.zword.headers]
Authorization = "Bearer \${ZWORD_MCP_HTTP_TOKEN}"
EOF

cp "$ROOT/config/android-local-dev/hermes-graph-mcp.fragment.yaml" "$BUNDLE/" 2>/dev/null || true
cp "$ROOT/docs/vscodroid-copilot-harness.md" "$BUNDLE/README-vscodroid.md" 2>/dev/null || true

note "wrote bundle $BUNDLE"

# tensorfold-android: .vscode/mcp.json + docs pointer
if [ -d "$TENSORFOLD_REPO" ]; then
  vscode_dir="$TENSORFOLD_REPO/.vscode"
  vscode_mcp="$vscode_dir/mcp.json"
  mkdir -p "$vscode_dir"
  if [ ! -f "$vscode_mcp" ] || [ "$force_vscode" = 1 ]; then
    cp "$BUNDLE/vscode-mcp.json" "$vscode_mcp"
    note "wrote $vscode_mcp"
  else
    note "keep existing $vscode_mcp (use --force-vscode-mcp to replace)"
  fi
  if [ "$install_grok" = 1 ]; then
    grok_dir="$TENSORFOLD_REPO/.grok"
    mkdir -p "$grok_dir"
    if [ ! -f "$grok_dir/config.toml" ] || [ "$force_grok" = 1 ]; then
      cp "$BUNDLE/grok-mcp.fragment.toml" "$grok_dir/config.toml"
      note "wrote $grok_dir/config.toml"
    else
      note "merge manually: $BUNDLE/grok-mcp.fragment.toml -> $grok_dir/config.toml (or --force-grok)"
    fi
  fi
  note "tensorfold build (host): cd $TENSORFOLD_REPO && sh scripts/gradlew-linux.sh assembleGithubDebug"
  note "debug package: com.thinkoff.tensorfold.lab (ANDROID_PACKAGE for validate)"
else
  note "SKIP tensorfold repo ($TENSORFOLD_REPO)"
fi

note "--- VSCodroid (phone): install Copilot Chat toolchain; clone repo to ~/projects; host adb stays on USB PC ---"
note "--- Hermes: opt-in only — $BUNDLE/hermes-graph-mcp.fragment.yaml (not merged automatically) ---"

[ "${SKIP_VALIDATE:-}" = 1 ] || sh "$ROOT/scripts/adbmcp-android-dev-validate.sh" --host
if [ "${SKIP_E2E:-}" != 1 ]; then
  sh "$ROOT/scripts/local-dev-mcp-e2e.sh"
fi

note "DONE — docs/android-local-dev-stack.md"