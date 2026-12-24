# adbmcp security review (familia / code-bootstraps)

**Version reviewed:** `@yhuangsh/adbmcp@0.8.0` (upstream [yhuangsh/adbmcp](https://github.com/yhuangsh/adbmcp), MIT).  
**Verdict:** **acceptable for local IDE dev** when hardened as below. Not a sandbox. On the device, authorized adb is **`shell` user** access—wide operator reach on the phone (not root, but far beyond any single-app sandbox such as VSCodroid Copilot). On the host, push/pull/install touch **host disk** too.

## Threat model

| Surface | Risk |
|---------|------|
| **`shell` tool** | Device-wide **`shell` user** commands (not app-sandboxed). Regex guardrails only (reboot, `rm -rf /`, `\| sh`, `su`, …). **Obfuscation can bypass.** Distinct from on-device Copilot/IDE terminals, which stay inside the app UID. |
| **`install_apk` / `push_file`** | Malware install or data exfil to/from device paths allowed by policy. |
| **`connect` / `wireless_pair`** | Attacker model with network access could attach new devices if host adb accepts them. |
| **`grant_permission` / `uninstall_package` / `clear_app_data`** | Marked destructive; package clear is **allowlist-only** (`ADBMCP_CLEAR_ALLOWED_PACKAGES`, default deny-all). |
| **HTTP mode (`--http`)** | Shared adb host; use **stdio only** for our installers. If ever enabled: bearer token + loopback only. |
| **stdio subprocess** | Inherits only env vars the **MCP host** passes (`env_from` in familia terms). |

## Built-in controls (authoritative server-side)

- `ADBMCP_ALLOWED_DEVICES` — serial allowlist; **set on every shared host**.
- `ADBMCP_SHELL_ALLOWED_PREFIXES` — optional prefix allowlist (tighten `shell` beyond default blocks).
- `ADBMCP_PUSH_ALLOWED_ROOTS` — limits `push_file` destinations (defaults: `/sdcard`, emulated storage, `/data/local/tmp`).
- `ADBMCP_CLEAR_ALLOWED_PACKAGES` — empty = refuse all `clear_app_data`.
- Output caps, timeouts, typed adb errors.

## Required operator settings (code-bootstraps installer)

1. **Stdio only** — launcher is `npx @yhuangsh/adbmcp@0.8.0` or `adbmcp-mcp`; **do not** pass `--http`.
2. **`ADBMCP_ALLOWED_DEVICES`** — set to your phone/emulator serial before enabling in the IDE.
3. **`ADB_PATH`** — absolute path to platform-tools `adb`.
4. **Shell prefixes:** installer default includes `run-as ` for debuggable-app files without on-device Termux. Tighten with `ADBMCP_SHELL_ALLOWED_PREFIXES` if needed. Validate: `sh scripts/adbmcp-android-dev-validate.sh`.
5. **Do not** run adbmcp on a machine whose MCP client auto-approves all tools without confirmation.
6. Pin **`0.8.0`** (npm integrity in `mcp-servers/catalog.json`); bump only after re-review.

## Out of scope / accepted

- No automatic `adb root`.
- zword HTTP MCP is separate; protect its bearer token like any local API key.
- familia Hermes graph wiring is **not** required for this pack (#407 inventory if agents adopt it later).

## References

- Upstream design §6: `docs/design/product-design-v0.md` in adbmcp repo.
- familia #407 (MCP inventory and allowlist).