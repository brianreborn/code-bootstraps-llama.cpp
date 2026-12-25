# Android local dev config fragments

Generated bundle path after `sh scripts/android-local-dev-installer.sh`:

`~/.local/share/code-bootstraps/mcp/android-local-dev/`

| File | Use |
|------|-----|
| `vscode-mcp.json` | Desktop VS Code / Cursor (`servers` top-level). Host adbmcp + loopback zword; do not copy this onto the phone. VSCodroid standalone uses `config/vscodroid-standalone/.vscode/mcp.json`. |
| `cursor-mcp.json` | Cursor / Copilot desktop merge |
| `grok-mcp.fragment.toml` | Grok Build `.grok/config.toml` |
| `hermes-graph-mcp.fragment.yaml` | Opt-in `graph.yaml` `agents.*.mcp` |

Env examples: `../mcp-adb-restricted.env.example`, `../mcp-adb-dev-full.env.example`.