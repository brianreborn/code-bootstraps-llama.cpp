#!/bin/sh
# Host-only: standalone VSCodroid MCP config shape and stdio handshake.
set -eu
ROOT=$(unset CDPATH; cd -- "$(dirname -- "$0")/.." && pwd)
PY=${FAMILIA_PYTHON:-/usr/local/bin/python3.12}
command -v "$PY" >/dev/null 2>&1 || PY=python3
CFG="$ROOT/config/vscodroid-standalone/.vscode/mcp.json"
SRV="$ROOT/config/vscodroid-standalone/mcp_echo.py"

grep -q '"servers"' "$CFG"
grep -q '"command": "python3"' "$CFG"
grep -q 'mcp_echo.py' "$CFG"
if grep -E -q 'adbmcp|mcpServers|local://|zword' "$CFG"; then
  echo "test_vscodroid_standalone: FAIL host MCP leaked into phone config" >&2
  exit 1
fi

"$PY" - "$SRV" <<'PY'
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
    "protocolVersion": "2024-11-05", "capabilities": {}, "clientInfo": {"name": "test", "version": "0"}}})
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
PY

echo "test_vscodroid_standalone: OK"
