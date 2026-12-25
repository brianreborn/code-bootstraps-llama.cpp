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
sh scripts/mcp-stack-verify.sh --skip-ui   # adbmcp stdio + zword reverse + local MCP probe

# Grok (tensorfold tree)
export PATH="/usr/local/bin:$PATH"
grok mcp doctor adb zword
```

VSCodroid: install **Copilot Chat** toolchain; open synced repo on phone. Host keeps adb MCP on the USB machine.

Standalone phone test, separate from Tensorfold chat MCP. adb only copies files and starts the app:

```sh
export ADBMCP_ALLOWED_DEVICES=<serial>
sh scripts/vscodroid-standalone-setup.sh
sh scripts/vscodroid-standalone-verify.sh
```

Then in VSCodroid: **File → Open Folder → On the device → `Documents/vscodroid-standalone`**. Run `python3 hello.py`. The workspace `.vscode/mcp.json` starts stdio `python3` with `mcp_echo.py` (`echo`, `ping`). Do not copy the host `vscode-mcp.json` (adbmcp + loopback zword) onto the phone.

## Tensorfold app (on-device MCP)

In-chat MCP uses the **real tool name** for the one tool enabled per chat (e.g. `get_current_time`). **adbmcp** and **zword** stay on the host for IDE/Grok. On the phone, the built-in server is stdio config **`command`: `python`, `args`: [`local_mcp.py`]**, executed in-process via Chaquopy — no `adb reverse`, no LAN port.

```sh
export ADBMCP_ALLOWED_DEVICES=<serial>
sh scripts/tensorfold-phone-mcp-bootstrap.sh --enable-tool get_current_time
```

Optional **HTTP** servers (`url`: `http://host:port/mcp`) still work for LAN zword when you choose that in **Settings → MCP servers**. After bootstrap, start a **new chat** and approve each MCP call by tool name. Suite probe: `scripts/tensorfold-phone-mcp-suite-probe.sh`.

### UI automation (`adb shell input text`)

`input text` is **not** URL encoding: use **`%s` for each space**. Writing `%20` types the four characters `%`, `2`, `0` into the chat box (easy to miss when driving Tensorfold from the host). Literal `%` → `%%`.

```sh
# Wrong — shows "%20" in the message field
adb shell input text 'hello%20world'

# Right
adb shell input text 'hello%sworld'
# Or helper (same rules):
sh scripts/adb-input-text.sh "hello world"
```

Non-ASCII needs an ADB Keyboard / broadcast path; stick to ASCII for smoke typing. **adbmcp** `type_text` follows the `%s` convention — prefer it over raw shell when automating from MCP.