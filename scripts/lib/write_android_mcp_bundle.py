#!/usr/bin/env python3
"""Write android-local-dev MCP JSON bundle (vscode + cursor)."""
import json
import pathlib
import sys


def main() -> None:
    adbmcp_path, bundle_dir, npx, adb, port, token_file = sys.argv[1:7]
    bundle = pathlib.Path(bundle_dir)
    bundle.mkdir(parents=True, exist_ok=True)

    adb_block = json.load(open(adbmcp_path))["mcpServers"]["adb"]
    adb_block["command"] = npx

    servers = {
        "adb": {"type": "stdio", **adb_block},
        "zword": {
            "type": "http",
            "url": f"http://127.0.0.1:{port}/mcp",
            "headers": {"Authorization": "Bearer ${env:ZWORD_MCP_HTTP_TOKEN}"},
        },
    }
    vscode_doc = {
        "servers": servers,
        "_comment": f"Source token: {token_file}. On phone/VSCodroid point zword url at host LAN IP if needed.",
    }
    (bundle / "vscode-mcp.json").write_text(json.dumps(vscode_doc, indent=2) + "\n")

    (bundle / "cursor-mcp.json").write_text(
        json.dumps({"mcpServers": {"adb": adb_block, "zword": servers["zword"]}}, indent=2) + "\n"
    )

    env_sh = f"""# Source before Copilot / Grok / llama-ui sessions (android local dev)
export ZWORD_MCP_HTTP_TOKEN="$(tr -d '\\n' < {token_file})"
export ADB_PATH="${{ADB_PATH:-{adb}}}"
export ADBMCP_ALLOWED_DEVICES="${{ADBMCP_ALLOWED_DEVICES:-}}"
export ADBMCP_SHELL_ALLOWED_PREFIXES="{adb_block.get('env', {}).get('ADBMCP_SHELL_ALLOWED_PREFIXES', '')}"
export ZWORD_MCP_PORT="{port}"
"""
    (bundle / "env.host.sh").write_text(env_sh)


if __name__ == "__main__":
    main()