# VSCodroid + Copilot harness (MCP and Android sandboxes)

**VSCodroid** ([rmyndharis/VSCodroid](https://github.com/rmyndharis/VSCodroid)) is **Code - OSS on Android**: real workbench, PTY terminal, Node/npm, optional **GitHub Copilot Chat** and **Codex** toolchains. The **Copilot harness** here means that stack: chat agent, built-in tool use (edit files, run terminal commands), plus **VS Code MCP** when you add `.vscode/mcp.json` / user MCP config.

This doc is **not** tensorfold-specific. Tensorfold/local Android work uses the same presets as any other repo.

## Copilot sandbox vs adb (different power, both useful)

**GitHub Copilot / Codex on VSCodroid** runs inside the **app’s own sandbox**: files and processes the VSCodroid UID may touch (project dirs, bundled runtimes, terminals started through the app’s program loader). It cannot see other apps’ private data, cannot freely drive the whole device, and is appropriate for everyday editing and local scripts.

**Host adb (adbmcp on your PC)** is a different trust boundary. With USB debugging authorized, `adb shell` is the **device `shell` user**—broad access across the phone (packages, `/sdcard`, `logcat`, install/uninstall with consent flows, most paths short of **root**). That is effectively **full-device operator access** for development, not the Copilot app jail. adbmcp does **not** escalate to `su`/`adb root` by design; blocklists catch obvious foot-guns, but **`shell` is still not a sandbox**.

| | Copilot (VSCodroid) | adbmcp → adb |
|--|---------------------|--------------|
| Runs on | Phone | Host; commands execute **on device** |
| Identity | App UID | `shell` user (non-root) |
| Reach | App projects + allowed storage/sync | Device-wide dev surface (pm, push, logcat, …) |
| Default in our pack | On-device only (you install Copilot) | **Off** until MCP + serial allowlist |

Pair them deliberately: Copilot for code in the pocket; host agent + **restricted** adbmcp for flash, logs, and `run-as` on debug APKs. Enable **dev-full** adb prefixes only when you accept wider `shell` on the device.

## Execution contexts (do not confuse)

| Context | Who runs commands | Typical use |
|---------|-------------------|-------------|
| **VSCodroid / Copilot** | App sandbox terminal & agent tools | `~/projects`, `npm`, `git` on device |
| **`adb shell`** (host MCP) | Device `shell` user | `pm`, `logcat`, push, global device ops |
| **`run-as <debug-package>`** | Host `shell` invoking debug app data | App cache/logs without NewTermux |

Copilot does **not** inherit adb. adb does **not** inherit Copilot’s consent UI—your MCP host (Grok, VS Code, Hermes) governs adb tools separately.

**NewTermux** is **not** required for: VSCodroid terminal work, or host `run-as` for debug builds.

## What works today

### On the phone (VSCodroid)

1. Install **GitHub Copilot Chat** from VSCodroid **Toolchains**; restart server when prompted.
2. Open a folder (`~/projects/…` or SAF-synced tree).
3. Agent uses **workspace files + integrated terminal** (bash under the app UID).

VS Code **MCP** on device follows upstream rules: add `.vscode/mcp.json` (`servers` key). Stdio servers must be commands the **app can execute** (bundled `python3`/`node`/`npx`, no desktop-only binaries). Many MCP servers are written for Linux x86_64 and **will not** run on arm64 Android; test each server.

**Standalone test (phone only, no Tensorfold chat):** copy `config/vscodroid-standalone/` with `sh scripts/vscodroid-standalone-setup.sh`, then open `Documents/vscodroid-standalone` with **On the device** so the adb-copied files are visible. adb is setup only. The phone config is ordinary VS Code MCP:

```json
{
  "servers": {
    "standalone": {
      "type": "stdio",
      "command": "python3",
      "args": ["${workspaceFolder}/mcp_echo.py"],
      "cwd": "${workspaceFolder}"
    }
  }
}
```

Do not put host **adbmcp** or `127.0.0.1` zword in that phone file.

### On the host (angel / laptop) — recommended for adb + zword

Pair with [zword + adbmcp](zword-cors-agents.md) in **Grok Build**, **llama-ui**, or desktop VS Code/Cursor on the **computer that has USB adb**:

- **adbmcp** (stdio): device install, logcat, `shell`, `run-as` (with prefix policy).
- **zword** (HTTP loopback): binary RE on the host.

Phone and host together: edit in VSCodroid, flash/test via host agent MCP, or run Gradle/adb from host terminal.

## MCP policy: restricted (default) vs full dev (opt-in)

Ship **restricted** by default; **full dev** is an explicit operator choice. No tensorfold code paths — only env / JSON presets.

| Profile | Env / file | Shell |
|---------|------------|--------|
| **restricted** | `scripts/adbmcp-installer.sh` with `ADBMCP_SHELL_ALLOWED_PREFIXES` unset → uses **tight** default, or set `ADBMCP_PROFILE=restricted` | Prefix allowlist: `pm:`, `logcat`, `run-as `, …; blocklist still blocks `reboot`, `rm -rf /`, pipe-to-shell |
| **dev-full** | `ADBMCP_PROFILE=dev-full` or copy `config/mcp-adb-dev-full.env.example` | **Unset** `ADBMCP_SHELL_ALLOWED_PREFIXES` (adbmcp default blocklist only) — still **not** a sandbox |

Always set `ADBMCP_ALLOWED_DEVICES` on shared hosts. Pin `@yhuangsh/adbmcp@0.8.0`. See [adbmcp-security.md](adbmcp-security.md).

## Tool approval (“always allow”)

Approval is **owned by the harness**, not adbmcp:

| Harness | Behavior |
|---------|----------|
| **Grok Build** | Permission / admission in `.grok/config.toml`; can allow per tool or broader rules |
| **llama-ui** | Server/tool gates + MCP connection UI |
| **VS Code / Copilot** | Copilot tool consent UI; MCP tools follow VS Code MCP approval where enabled |
| **Tensorfold app** (LocalFrontier) | Per-tool **Deny** / **Allow once** / **Always allow**; a tap in the first 500 ms asks again. Local stdio still wraps calls as `mcp_remote` until that path is realigned to real tool names. |

adbmcp only sets MCP **annotations** (`openWorldHint` on `shell`); the client decides confirm vs remember.

## Proof checklist (show system value with VSCodroid)

0. **Standalone VSCodroid:** `sh scripts/vscodroid-standalone-setup.sh` then `sh scripts/vscodroid-standalone-verify.sh`; in the app open the device folder, run `python3 hello.py`, start MCP server `standalone`.
1. **Phone-only loop:** Copilot Chat edits a small JS/Python project in `~/projects`; terminal `node`/`python3` runs tests.
2. **Host adb loop:** Same repo synced (git); host `grok mcp doctor adb`; install debug APK, `list_devices`, `logcat`.
3. **`run-as` loop:** Debug tensorfold (or any debuggable) APK; host adbmcp `shell` → `run-as <pkg> cat cache/engine-stderr.log` (see `scripts/adbmcp-android-dev-validate.sh`).
4. **zword loop (host):** HTTP MCP from llama-ui/Grok with [CORS](zword-cors-agents.md); analyze a host-built `.so` while editing JNI on phone or host.

## VSCodroid `.vscode/mcp.json` starter

On the phone, use a server the app can run: bundled `python3`/`node`, workspace scripts, or HTTP the phone can reach. The standalone folder is the first check. Host **adbmcp** stays on the USB machine; on-device stdio **adbmcp** only makes sense after **platform-tools adb** is available inside VSCodroid and policy is reviewed.

Example for a repo opened on **desktop** VS Code (same JSON shape on VSCodroid only when the command exists on the phone):

```json
{
  "servers": {
    "adb": {
      "type": "stdio",
      "command": "/path/to/npx",
      "args": ["-y", "@yhuangsh/adbmcp@0.8.0"],
      "env": {
        "ADB_PATH": "/path/to/adb",
        "ADBMCP_ALLOWED_DEVICES": "SERIAL",
        "ADBMCP_SHELL_ALLOWED_PREFIXES": "pm:,logcat,run-as ,getprop,"
      }
    }
  }
}
```

Point **zword** at `http://HOST_LAN_IP:8765/mcp` only with bearer token and zword `--cors-origin` for the page origin if using a browser UI.

## References

- VSCodroid user guide: terminal = app loader, not adb: [guide.html](https://rmyndharis.github.io/VSCodroid/guide.html)
- familia operator doc: `docs/local-dev-zword-adbmcp.md`
- Validate adb policy: `sh scripts/adbmcp-android-dev-validate.sh`