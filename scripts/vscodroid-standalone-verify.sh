#!/bin/sh
# Standalone VSCodroid smoke: package, pushed project, host MCP handshake, app launch.
# Does not run Tensorfold chat MCP. adb is setup/inspection only.
#   sh scripts/vscodroid-standalone-verify.sh
set -eu
ROOT=$(unset CDPATH; cd -- "$(dirname -- "$0")/.." && pwd)
. "$ROOT/scripts/lib/android-local-dev.env.sh"
android_local_dev_load
android_local_dev_note_device

PKG=com.vscodroid
REMOTE=${VSCODROID_REMOTE_DIR:-/sdcard/Documents/vscodroid-standalone}
ADB="${ADB_PATH:-adb}"
serial="${ADBMCP_ALLOWED_DEVICES:-}"
PY=${FAMILIA_PYTHON:-/usr/local/bin/python3.12}
command -v "$PY" >/dev/null 2>&1 || PY=python3

die() { echo "vscodroid-verify: FAIL — $*" >&2; exit 1; }
ok() { echo "vscodroid-verify: OK — $*"; }

[ -n "$serial" ] || die "no device"
"$ADB" -s "$serial" shell pm path "$PKG" 2>/dev/null | grep -q '^package:' || die "$PKG not installed"
ok "package $PKG"

"$ADB" -s "$serial" shell "test -f $REMOTE/mcp_echo.py && test -f $REMOTE/.vscode/mcp.json && test -f $REMOTE/hello.py" \
  || die "standalone project missing at $REMOTE (run vscodroid-standalone-setup.sh)"
cfg=$("$ADB" -s "$serial" shell cat "$REMOTE/.vscode/mcp.json" | tr -d '\r')
echo "$cfg" | grep -q '"servers"' || die "device mcp.json is not VS Code servers shape"
echo "$cfg" | grep -q '"command": "python3"' || die "device mcp.json is not stdio python3"
if echo "$cfg" | grep -E -q 'adbmcp|mcpServers|local://|zword'; then
  die "device mcp.json still has host MCP"
fi
ok "project files on device"

"$PY" - "$ROOT/config/vscodroid-standalone/mcp_echo.py" <<'PY'
import json, subprocess, sys

def send(proc, obj):
    data = json.dumps(obj).encode()
    proc.stdin.write(f"Content-Length: {len(data)}\r\n\r\n".encode() + data)
    proc.stdin.flush()

def recv(proc):
    headers = {}
    while True:
        line = proc.stdout.readline()
        if not line:
            raise SystemExit("mcp server closed")
        if line in (b"\r\n", b"\n"):
            break
        k, _, v = line.decode().partition(":")
        headers[k.strip().lower()] = v.strip()
    n = int(headers["content-length"])
    return json.loads(proc.stdout.read(n))

proc = subprocess.Popen([sys.executable, sys.argv[1]], stdin=subprocess.PIPE, stdout=subprocess.PIPE)
send(proc, {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {
    "protocolVersion": "2024-11-05", "capabilities": {}, "clientInfo": {"name": "verify", "version": "0"}}})
init = recv(proc)
assert init["result"]["serverInfo"]["name"] == "vscodroid-standalone", init
send(proc, {"jsonrpc": "2.0", "method": "notifications/initialized"})
send(proc, {"jsonrpc": "2.0", "id": 2, "method": "tools/list"})
listed = recv(proc)
names = [t["name"] for t in listed["result"]["tools"]]
assert names == ["echo", "ping"], names
send(proc, {"jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": {"name": "echo", "arguments": {"text": "standalone"}}})
called = recv(proc)
assert called["result"]["content"][0]["text"] == "standalone", called
proc.kill()
print("host mcp handshake")
PY
ok "stdio MCP handshake (echo/ping)"

"$ADB" -s "$serial" shell am start -n "$PKG/.SplashActivity" >/dev/null
sleep 4
focus=$("$ADB" -s "$serial" shell dumpsys activity activities | grep -E 'topResumedActivity|mResumedActivity' | head -1 | tr -d '\r')
echo "$focus" | grep -q "$PKG" || die "VSCodroid is not the foreground activity: $focus"
ok "VSCodroid is in the foreground"
ok "standalone setup ready — File → Open Folder → On the device → Documents/vscodroid-standalone, then python3 hello.py"
