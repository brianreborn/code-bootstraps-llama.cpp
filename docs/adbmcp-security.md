# adbmcp security review (familia / code-bootstraps)

**Version reviewed:** `@yhuangsh/adbmcp@0.8.0` (upstream [yhuangsh/adbmcp](https://github.com/yhuangsh/adbmcp), MIT).  
**Verdict:** **acceptable for local IDE dev** when hardened as below. Not a sandbox; treat as **root-equivalent on the device** plus **host FS write** via push/pull/install.

## Threat model

| Surface | Risk |
|---------|------|
| **`shell` tool** | Arbitrary commands on device; regex guardrails only (reboot, `rm -rf /`, `\| sh`, `su`, …). **Obfuscation can bypass.** |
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
4. **Optional hardening:** `ADBMCP_SHELL_ALLOWED_PREFIXES=pm:,am:,logcat,dumpsys,ls,cat,getprop` (adjust to your workflow).
5. **Do not** run adbmcp on a machine whose MCP client auto-approves all tools without confirmation.
6. Pin **`0.8.0`** (npm integrity in `mcp-servers/catalog.json`); bump only after re-review.

## Out of scope / accepted

- No automatic `adb root`.
- zword HTTP MCP is separate; protect its bearer token like any local API key.
- familia Hermes graph wiring is **not** required for this pack (#407 inventory if agents adopt it later).

## References

- Upstream design §6: `docs/design/product-design-v0.md` in adbmcp repo.
- familia #407 (MCP inventory and allowlist).