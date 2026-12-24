# Android local dev stack (code-bootstraps)

**Entrypoint:**

```sh
sh scripts/android-local-dev-installer.sh --check
sh scripts/android-local-dev-installer.sh \
  --tensorfold-repo "$HOME/workspace/tensorfold-android" \
  --install-grok
```

Installs **adbmcp** + **zword**, writes harness snippets under  
`~/.local/share/code-bootstraps/mcp/android-local-dev/`, optionally `.vscode/mcp.json` in the tensorfold repo, runs host validate + e2e smoke.

## Components

| Piece | Role |
|-------|------|
| **tensorfold-android** | App under dev; host `gradlew-linux.sh` + adb install |
| **VSCodroid** | On-phone Copilot sandbox (see `docs/vscodroid-copilot-harness.md`) |
| **adbmcp** | Host → device `shell` user (not root; not Copilot sandbox) |
| **zword** | Host binary RE (HTTP loopback) |
| **Hermes** | Opt-in `hermes-graph-mcp.fragment.yaml` only |

## Profiles

- `ADBMCP_PROFILE=restricted` (default): shell prefix allowlist.
- `ADBMCP_PROFILE=dev-full`: prefixes cleared; blocklist only.

Source examples: `config/mcp-adb-restricted.env.example`, `config/mcp-adb-dev-full.env.example`.

## After install

```sh
. ~/.local/share/code-bootstraps/mcp/android-local-dev/env.host.sh
export ADBMCP_ALLOWED_DEVICES=<serial>   # adb devices -l

# zword listener + optional tensorfold APK (USB)
sh scripts/android-local-dev-develop.sh --start-zword
sh scripts/android-local-dev-develop.sh --build-apk --install-apk

# Device smoke (USB + debug APK)
sh scripts/adbmcp-android-dev-validate.sh

# Grok (tensorfold tree)
export PATH="/usr/local/bin:$PATH"
grok mcp doctor adb zword
```

VSCodroid: install **Copilot Chat** toolchain; open synced repo on phone. Host keeps adb MCP on the USB machine.

## Tensorfold app (on-device MCP)

In-chat MCP uses **`mcp_remote`** (one tool per chat). **adbmcp** and **zword** stay on the host for IDE/Grok. On the phone, prefer **`local://…`** MCP executed **in-process via Chaquopy** (`app/src/main/python/local_mcp.py`) — no `adb reverse`, no LAN port.

```sh
export ADBMCP_ALLOWED_DEVICES=<serial>
sh scripts/tensorfold-phone-mcp-bootstrap.sh --enable-tool get_current_time
```

Optional **HTTP** servers (`http://host:port/mcp`) still work for LAN zword when you choose that in **Settings → MCP servers**. After bootstrap, start a **new chat** and approve each `mcp_remote` call.