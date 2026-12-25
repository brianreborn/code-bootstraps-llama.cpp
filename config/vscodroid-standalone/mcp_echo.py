#!/usr/bin/env python3
"""Minimal MCP stdio server for the VSCodroid standalone test.

Uses only the Python standard library so the phone can run it with bundled python3.
Transport is the MCP Content-Length framing used by VS Code.
"""
from __future__ import annotations

import json
import sys

PROTOCOL = "2024-11-05"


def read_msg():
    headers = {}
    while True:
        line = sys.stdin.buffer.readline()
        if not line:
            return None
        if line in (b"\r\n", b"\n"):
            break
        key, _, value = line.decode("utf-8", "replace").partition(":")
        headers[key.strip().lower()] = value.strip()
    length = int(headers.get("content-length", "0"))
    if length <= 0:
        return None
    return json.loads(sys.stdin.buffer.read(length))


def write_msg(payload: dict) -> None:
    data = json.dumps(payload, separators=(",", ":")).encode("utf-8")
    sys.stdout.buffer.write(f"Content-Length: {len(data)}\r\n\r\n".encode("ascii") + data)
    sys.stdout.buffer.flush()


def result(msg_id, body):
    write_msg({"jsonrpc": "2.0", "id": msg_id, "result": body})


def error(msg_id, code, message):
    write_msg({"jsonrpc": "2.0", "id": msg_id, "error": {"code": code, "message": message}})


TOOLS = [
    {
        "name": "echo",
        "description": "Return the given text. Standalone VSCodroid MCP smoke tool.",
        "inputSchema": {
            "type": "object",
            "properties": {"text": {"type": "string"}},
            "required": ["text"],
        },
    },
    {
        "name": "ping",
        "description": "Return pong. No arguments.",
        "inputSchema": {"type": "object", "properties": {}},
    },
]


def handle(msg: dict) -> None:
    method = msg.get("method")
    msg_id = msg.get("id")
    if method == "initialize":
        result(
            msg_id,
            {
                "protocolVersion": PROTOCOL,
                "capabilities": {"tools": {}},
                "serverInfo": {"name": "vscodroid-standalone", "version": "1.0.0"},
            },
        )
        return
    if method == "notifications/initialized" or msg_id is None:
        return
    if method == "ping":
        result(msg_id, {})
        return
    if method == "tools/list":
        result(msg_id, {"tools": TOOLS})
        return
    if method == "tools/call":
        params = msg.get("params") or {}
        name = params.get("name")
        args = params.get("arguments") or {}
        if name == "echo":
            text = str(args.get("text", ""))
            result(msg_id, {"content": [{"type": "text", "text": text}]})
            return
        if name == "ping":
            result(msg_id, {"content": [{"type": "text", "text": "pong"}]})
            return
        error(msg_id, -32601, f"unknown tool {name}")
        return
    if msg_id is not None:
        error(msg_id, -32601, f"unknown method {method}")


def main() -> None:
    while True:
        msg = read_msg()
        if msg is None:
            return
        handle(msg)


if __name__ == "__main__":
    main()
