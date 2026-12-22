# code-bootstraps-llama.cpp

The models and the server for [FEELDZNUTTS](https://github.com/brianreborn/feeldznutts). You talk to **chat**. Work that is code goes to **coder**. **route** chooses.

**State of the art out of the box:** one command uses the pinned `brianreborn/llama.cpp` source (official `v1.1.1` / `b12977`, with the fork's router-auth, PID-log, and POSIX thread-link changes kept), auto-detects ONE backend (CUDA / Vulkan / Metal / CPU), fetches **LFM3-1.7B-Uncensored** (one 1.13 GB file, 256k context, trained for tool calling and agents) and serves it twice, as `general` (chat profile) and `coder` (coder profile), behind a stable per-instance API key.

<img src="https://github.com/brianreborn/feeldznutts/raw/main/logo.png" alt="FEELDZNUTTS" width="170">

## Install

Two steps. Run the command, then tap through the donation notice. You do not have to pay.

Linux, macOS, and Termux:

```sh
p=code-bootstraps-llama.cpp        && \
o=brianreborn                      && \
h=raw.githubusercontent.com        && \
u=https://$h/$o/$p/main/install.sh && \
curl -fsSLo install-$p.sh $u       && \
sh        ./install-$p.sh
```

```sh
p=code-bootstraps-llama.cpp && o=brianreborn && h=raw.githubusercontent.com && u=https://$h/$o/$p/main/install.sh && curl -fsSLo install-$p.sh $u && sh ./install-$p.sh
```

```sh
# Env options (read by install.sh):
#   INSTALL_PREFIX=DIR   (default ~/code-bootstraps-llama.cpp)
#   EXPECTED_SHA256=HEX  archive must match or it is not unpacked
#   INSTALL_NO_START=1   unpack only, do not run start.sh
# Already downloaded? Rerun, no new download:
INSTALL_NO_START=1 sh ./install-code-bootstraps-llama.cpp.sh
```

Windows PowerShell:

```powershell
$p="code-bootstraps-llama.cpp"
$o="brianreborn"
$h="raw.githubusercontent.com"
$u="https://$h/$o/$p/main/install.ps1"
Invoke-WebRequest -UseBasicParsing `
  -OutFile "install-$p.ps1" -Uri $u
if ($?) { powershell `
  -ExecutionPolicy Bypass `
  -File ".\install-$p.ps1" }
```

The page opens on chat: [http://127.0.0.1:9931/?model=chat](http://127.0.0.1:9931/?model=chat). The first visit asks for the key printed in the terminal. Paste it once.

If this folder is already on disk, `./start.sh` does the same job (`start.bat` on Windows). Set `INSTALL_ACK=yes` when nobody is there to tap the notice. On a phone, run the Linux command inside Termux and keep the folder in the Termux home directory, not on shared storage.

## Settings

Change the ordinary choices without editing a script. A value you already set in the shell wins over either of these. Start the server again after you save.

The form listens on [http://127.0.0.1:9932](http://127.0.0.1:9932):

```sh
python3 scripts/panel.py
```

The same questions, in the terminal:

```sh
sh scripts/configure.sh
```

```powershell
powershell -ExecutionPolicy Bypass -File scripts\configure.ps1
```

The names of those choices, and what they refuse, are under "Light tuning" below.

Everything after this is the detail: the pinned llama.cpp, the models, what was run, and what the server will not do.

## Diagrams

Mermaid diagrams of the launcher flow (llama.cpp pin `v1.1.1` / `b12977`), rendered by GitHub.

### Components

```mermaid
flowchart TB
  inst["install.sh / install.ps1<br/>download, EXPECTED_SHA256, notice"]
  start["start.sh / start.bat / start.command"]
  fl["scripts/fetch-llama.sh / .ps1<br/>config/llama-pin.env, llama-release.json"]
  build["scripts/build-*.sh / build-windows.ps1<br/>pinned fork source<br/>(FreeBSD: build-linux.sh, BUILD_DIR=build-freebsd)"]
  fm["scripts/fetch-models.sh / .ps1<br/>config/models-manifest.json"]
  store[("GGUF store<br/>GGUF_HOME or the model directory<br/>models/role/")]
  serve["scripts/serve.sh / .ps1<br/>llama-server router mode<br/>(local gateway)"]
  preset["config/models-preset.ini<br/>-> .cache/models-preset.effective.ini"]
  kids["model children (local model servers)<br/>general, coder, decision"]
  embed["embed server<br/>(local model server)"]
  cockpit["scripts/cockpit.py<br/>logs, recovery"]
  panel["scripts/panel.py<br/>settings"]
  key[("per-instance API key<br/>in the instance config directory")]

  inst --> start
  start --> fl
  fl -->|"no release binary fits<br/>(FreeBSD, Termux) or BUILD=1"| build
  start --> fm --> store
  start --> serve
  preset --> serve
  store --> serve
  serve -->|spawns| kids
  serve --> embed
  key --> serve
  start -->|"COCKPIT=1 and python3,<br/>before serve"| cockpit
  panel -.->|.cache/panel.env| start
```

### Request routing

```mermaid
sequenceDiagram
  participant C as Client (familia, Hermes desktop frontend, curl)
  participant R as llama-server router (local gateway)
  participant K as Child for "general" / "coder" / "decision"
  C->>R: POST /v1/chat/completions, Bearer API key, model = coder
  R->>R: check API key
  opt child for that model not loaded
    R->>K: spawn the child and wait for it,<br/>evicting the LRU child beyond --models-max
  end
  R->>K: forward to the child (children inherit LLAMA_API_KEY,<br/>patch 0001 adds the key to the router's own stream calls)
  Note over R,K: tools and MCP belong to the router only. router-child-no-tools<br/>is not implemented in the pinned fork yet, so serve.sh turns tools and MCP off<br/>when the binary lacks that marker
  K-->>R: completion (stream)
  R-->>C: completion
```

### Launcher flow (`start.sh`)

`install.sh` / `install.ps1` show the contribution notice first (`INSTALL_ACK=yes`, or a person types yes; `INSTALL_ACK=no` refuses). `start.sh` itself has no notice. On Windows, `start.bat` runs `scripts/start.ps1`, which uses the `.ps1` twins of these scripts.

```mermaid
stateDiagram-v2
  [*] --> Tools: curl, tar, awk, sha256 tool present
  Tools --> Failed: missing, install refused or failed
  Tools --> Runtime: AUTO_DEPS=1 + terminal, install confirmed and done
  Tools --> Runtime
  Runtime --> Named: LLAMA_SERVER= set by the user
  Runtime --> Reuse: existing build-*/bin/llama-server (unless BUILD=1)
  Runtime --> Release: sha256-checked b12977 release binary
  Runtime --> Build: no release binary fits (exit 3), or BUILD=1
  Runtime --> Failed: release download failed (not exit 3)
  Build --> Failed: cmake or sources missing, or no llama-server built
  Named --> Models
  Reuse --> Models
  Release --> Models
  Build --> Models
  Models --> PortPick: general present + sha256-checked (others download in background unless MODELS_BG=0)
  Models --> Failed: model fetch failed (exit 1 when the model host is unreachable)
  PortPick --> Cockpit: PORT free, or the next free port up to +20
  PortPick --> Failed: no free port
  Cockpit --> Serve: cockpit in background (COCKPIT=1 and python3), UI opener waits for serve.ready
  Serve --> Ready: serve.ready written (router /health + key probe ok)
  Serve --> Recovery: READY_TIMEOUT, or router exits before ready
  Recovery --> Serve: retry (menu or cockpit) re-execs serve.sh, stopping router and embed, or wait re-probes
  Recovery --> Recovery: no terminal, or leave running chosen: router kept, readiness not re-probed, serve.ready never written
  Recovery --> Failed: router exited and no retry chosen (or no terminal), exit with its status
  Ready --> Stopping: Ctrl-C / TERM forwarded to router and embed process groups
  Ready --> Stopping: router exited (serve.sh exits with its status)
  Stopping --> Stopped: TERM, wait up to 10 s, then KILL
  Failed --> [*]
  Stopped --> [*]
  note right of Ready
    Children are not checked here: general and coder
    load on demand, decision loads on startup only in
    PROFILE=default (and moderate with SIZING=distributed),
    and only after its download finishes,
    capped by --models-max (MODELS_MAX + resident).
  end note
```

By default (`DETACH_MODE=foreground`) the launcher execs `scripts/serve.sh` and lives as it until stopped; the `tmux`, `screen`, `screen-attached` and `nohup` modes detach it instead.

### Model download (`scripts/fetch-models.sh`)

```mermaid
stateDiagram-v2
  [*] --> Present: file exists in the store
  [*] --> Restore: file in models-inactive/ (or a checkout copy, used in place)
  [*] --> Download: missing
  Download --> Part: curl -C - into DEST.part (pinned revision URL)
  Download --> Failed: curl error, exit (set -e), .part kept for a later resume
  Part --> Check: transfer done
  Check --> Live: sha256 matches manifest, mv .part to DEST, stamp in .cache/verified
  Check --> Bad: mismatch, mv .part to DEST.bad, exit 1
  Present --> Verify: verified stamp skips the re-hash, else sha256 again
  Restore --> Verify
  Verify --> Live: sha256 matches
  Verify --> Bad: mismatch, mv to .bad, exit 1
  Live --> [*]
  Bad --> [*]
  Failed --> [*]
```

The resume uses `curl -C -` against a revision-pinned URL and relies on the final sha256 check. familia's cache-coherent fetch with `If-Range` validators is tracked in [familia#278](https://github.com/brianreborn/familia/issues/278).

### Manifest model

```mermaid
erDiagram
  MODEL_SET ||--o{ MANIFEST_ROW : "picks"
  MANIFEST_ROW ||--|| PRESET_SECTION : "role -> [general] / [coder] / [decision]"
  MANIFEST_ROW ||--o| CHAT_TEMPLATE : "pinned template"
  MANIFEST_ROW ||--o| MMPROJ : "LFM3 VL / Omni / Audio"
  LLAMA_PIN ||--o{ RELEASE_BINARY : "per OS/arch"
  MANIFEST_ROW {
    string role
    string repo
    string revision
    string file
    string sha256
    int bytes
    string license
  }
  LLAMA_PIN {
    string tag
    string source_sha256
  }
  RELEASE_BINARY {
    string os_arch
    string sha256
  }
```

## Pinned llama.cpp

The current source is pinned to a merge commit in the
[`brianreborn/llama.cpp`](https://github.com/brianreborn/llama.cpp) tracking fork. Branch
`integrate/v1.1.1-b12977` merges official [`ggml-org/llama.cpp` `v1.1.1`](https://github.com/ggml-org/llama.cpp/releases/tag/v1.1.1)
(`1579b02545274244eb159d204218d8dfab37baf0`, nightly tag `b12977`) and preserves the fork
patches. The router-auth, PID-log and POSIX thread-link changes remain committed in the fork;
builds do not apply a local patch stack. No fork patches were dropped. The official `b12977`
release binaries and web UI are pinned separately because the tracking fork does not publish
binaries. Upstream CUDA 13 assets use CUDA 13.5; the `cuda-13` variant name is unchanged.

| | |
|---|---|
| Release/UI tag | `b12977` (official `v1.1.1`) |
| Upstream source | `ggml-org/llama.cpp` `v1.1.1` at `1579b02545274244eb159d204218d8dfab37baf0` |
| Fork branch | `integrate/v1.1.1-b12977` |
| Fork commit | `f1ede44c26dfe03518d9e5502d28daa03653bf61` |
| Build number | `12977` (passed as `-DLLAMA_BUILD_NUMBER`; `-DLLAMA_BUILD_IS_DEV=OFF`; web UI pinned with `HF_UI_VERSION=b12977`) |
| Source tarball sha256 | `44f6a42d8881c6b36486ad6b5b574b80d9e67afb426c20db0ac9c5c3d0e677b7` |
| Web UI tarball sha256 | `5808e23802e2933cee37d8ac9a38acf1c6d1163620bb254b33df088af5956bf9` |
| Fork changes kept | Router forwards caller auth to child requests; `LLAMA_LOG_PID=1` adds `[pid]` / `[pid model:port]`; CMake package exports include POSIX Threads |
| Fork changes dropped | none |

The exact fork commit is recorded in `config/llama-pin.env`, which the build scripts read; both the
submodule and source tarball use it. **The launchers are prebuilt-first:** `start.sh` / `start.bat`
reuse an existing `build-*` llama-server, else download the sha256-checked official ggml-org b12977
release binary for this OS/arch from `config/llama-release.json` (Linux x64/arm64,
macOS, Windows), and build the pinned fork source only when no release binary fits (FreeBSD,
Termux) or it does not run here. `BUILD=1 start.sh` (`start.bat -Build`) forces a fork-source build.
The official release binary does not include fork changes; `serve.sh` keeps TOOLS/MCP off unless the
binary has the router-child-no-tools marker.

### Build prerequisites

Every build script checks these first (`scripts/lib/prereqs.sh`, `scripts/prereqs.ps1`) and prints
the install command when something is missing.

| Platform | Script | Needs |
|---|---|---|
| Linux (Debian/Ubuntu) | `scripts/build-linux.sh` | `sudo apt-get install -y build-essential cmake ninja-build git curl ca-certificates tar` |
| Linux (Fedora) | `scripts/build-linux.sh` | `sudo dnf install -y gcc gcc-c++ make cmake ninja-build git curl tar` |
| Linux (Arch) | `scripts/build-linux.sh` | `sudo pacman -S --needed base-devel cmake ninja git curl tar` |
| macOS | `scripts/build-macos.sh` (Metal) | `xcode-select --install`, then `brew install cmake ninja git` |
| Windows | `scripts\build-windows.ps1` | Visual Studio 2022 or Build Tools with "Desktop development with C++" (MSVC), CMake, Git (`winget install Kitware.CMake Git.Git Ninja-build.Ninja` + VS Build Tools). MinGW is not supported by the script. |
| Android (Termux) | `scripts/build-termux.sh` | `pkg install -y clang cmake ninja git curl tar binutils` |
| FreeBSD | `scripts/build-linux.sh` | `pkg install -y cmake ninja git curl` |

GPU builds additionally need CUDA (`nvcc`) or the Vulkan SDK (`glslc` + headers), see Settings.

### Pre-download (before going offline)

`scripts/predownload.sh` (`scripts\predownload.ps1` on Windows) fetches everything up front: the
toolchain packages above (download only, not installed), the pinned source tarball and web UI
(sha256-checked), the `llama.cpp` submodule (or unpacks the tarball when this is not a git
checkout), verifies the pinned fork revision, and downloads the default models (LFM3-1.7B-Uncensored first; one file serves both chat and coder).
After that, build and start work offline. `SKIP_PACKAGES=1` / `SKIP_MODELS=1` skip a step.

### GPU backend (auto-detected, one only)

`scripts/build-linux.sh` (and `build-windows.ps1`) build exactly ONE backend and print the choice and why
(`scripts/lib/backend.sh`): CUDA only with an NVIDIA GPU (`nvidia-smi`) AND the toolkit (`nvcc` on PATH,
`CUDA_PATH`/`CUDA_HOME`), with `CMAKE_CUDA_ARCHITECTURES` set to the detected compute capability only;
otherwise Vulkan only with a GPU, the Vulkan loader + headers, `glslc` and a working `vulkaninfo`; Metal on
macOS; CPU otherwise. Override with `FAMILIA_BACKEND=cpu|cuda|vulkan|metal` (`GPU=` still works).
Build trees are cached per backend and pin: `build-<os>-<arch>-<backend>-<tag>`. `predownload.sh` fetches
only the selected backend's packages. Tested: CPU path on x86_64 Debian.

### Logs and the cockpit

Nothing logs to `/dev/null`. serve.sh writes `.cache/logs.manifest` (name, path) for every process it
starts (router incl. each child's `[pid name:port]` lines, embed, recover, watchdog). `start.sh`
launches the cockpit (`scripts/cockpit.py`) and prints its URL, by default http://127.0.0.1:9933/ (next
free port if taken; `COCKPIT=0` turns it off, `COCKPIT_PORT` picks the port): a live view of every log
(all panels on, switch off what you do not want; optional synthetic heat map), loaded models and the
startup recovery controls. It never asks for the API key: the cockpit reads the instance key file itself
and attaches it server-side when it talks to llama-server. It binds 127.0.0.1, so only this machine can
open it. Every request except the page itself needs the cockpit's session token (not the API key; it
dies with the cockpit). On loopback the served page carries it; the full `?token=` URL is also in
`.cache/cockpit.token-url` (mode 0600) for scripts. `COCKPIT_HOST=0.0.0.0` (another device on the LAN)
does not put the token in the page: open the `?token=...` URL shown once on the terminal (never in
`.cache/cockpit.log`, which `start.sh` creates mode 0600; request lines there are logged as `token=REDACTED`). Requests whose `Host` or
`Origin` is not this cockpit are refused (403, DNS rebinding): accepted are 127.0.0.1, localhost, ::1,
the bind address and, when bound non-loopback, this machine's own interface IP addresses. To reach it
by a host name (e.g. `http://mybox.lan:9933/`), list it in `COCKPIT_ALLOWED_HOSTS=mybox.lan` (comma
separated). Only if the key file is
missing does the page offer a key field, and says so. familia adds its
own logs through `FAMILIA_LOG_MANIFEST`. Logs are never committed (see `.gitignore`).
The page is a self-contained mecha HUD (bezeled screens, scanlines, live status strip with line/error/warn counts, error-flash on panels); no network fonts or images.

## Getting started

```sh
git clone https://github.com/brianreborn/code-bootstraps-llama.cpp
cd code-bootstraps-llama.cpp
```

That is enough for the launchers below, which use release binaries. Without git, use GitHub's **Code > Download ZIP** and unpack it (see "Downloaded ZIP" below). To build llama.cpp yourself you also need the submodule (about 540 MB): clone with `--recursive`, or run `git submodule update --init --recursive` later; `start.sh` does that itself when it has to build.

### Quick start (click-and-go)

| System | Start with |
|---|---|
| Linux, Android (Termux) | `./start.sh` |
| macOS | double-click `start.command` (or `./start.sh`) |
| Windows | double-click `start.bat` |

The launcher uses the sha256-checked b12977 release binary for this machine (or an existing build; it builds the pinned fork source only when no release binary fits, or with `BUILD=1`; see Build prerequisites) and downloads the default models, checking every file's sha256. On Linux that same command also asks once, through sudo, for the right to lock model memory. On Windows, `start.bat` asks once through the administrator prompt. The server starts either way. The next launch does not ask again. `RAISE=1` asks again, and `RAISE=0` never asks. Sign in again before locking can succeed. Termux and macOS skip this step. If no release binary fits the machine, it builds from source when `cmake` is installed. It then starts `scripts/serve.sh` (`scripts\serve.ps1` on Windows) and opens the built-in web UI at **`http://127.0.0.1:9931/?model=chat`**, with chat selected (the general model; coder is a handoff) (another port if 9931 is taken: the launcher prints the URL it uses). Files the agent creates go to `workspace/`. Stop with Ctrl-C or by closing the terminal window; both stop the server and its model processes (tested on Linux by closing a pty: no `llama-server` was left; untested on macOS and Windows). The browser tab and URL are only opened once `serve.sh` / `serve.ps1` reports that its own server listens on the port and answers (it writes `.cache/serve.ready`, see Security; removed when the server stops, on Windows also when the console window is closed, and every launcher start removes an old one), so a failed start, or another program on the port, never opens the page. Without internet access the launcher says so; run it again later and a partial download resumes.

**API key.** The server only answers with the API key. There is **one stable key per instance (port)**, kept in **`${XDG_CONFIG_HOME:-~/.config}/familia/instances/<port>/api-keys`** (`%APPDATA%\familia\instances\<port>\api-keys` on Windows; one key per line, directory 700, file 600). `serve.sh` / `serve.ps1` create it atomically on the very first start (adopting an older `.secrets/api-keys`) and never rotate it; every client (familia, `snap.py`, `agent.py`, the launchers) reads the same file. See [docs/api-key-design.md](docs/api-key-design.md). The launcher prints the key when the server is ready. The first time you open the page, the UI says **"Server Connection Error / Access denied"**: that is expected, nothing is broken. Click the **Enter API Key** button, paste the key and press Enter. The b11374 UI has no way to receive the key through the URL (it reads only `model`, `q` and `load` from it), and a key in a URL would end up in the browser history anyway. The browser keeps it for later visits. `COPY_KEY=1` (`-CopyKey` on Windows) also copies it to the clipboard; that is off by default because clipboard managers keep a history.

The UI's agent uses the server's tools. In the test here it asked before `write_file` and `exec_shell_command` ("Allow once" / "Deny"); whether it asks for every tool, and its "always allow" choices, were not checked.

Prerequisites:

| System | Needs | Notes |
|---|---|---|
| Linux x86_64 / arm64 | `git` (or the ZIP), `/bin/sh`, `curl`, `tar`, `awk`, `sha256sum` (or `shasum` or `cksum`) | The release binary needs glibc 2.34+, `libgomp1`, `libssl3`, zlib and libzstd (Ubuntu 22.04+, Debian 12+); otherwise the launcher builds (needs `git`, `cmake`, a C++ compiler). Linux is the fully supported platform. |
| macOS | `git` (asks to install the Command Line Tools the first time) or the ZIP; `curl`, `tar`, `shasum` are built in | Untested. See "Downloaded ZIP" for Gatekeeper. |
| Windows 10 1803+ / 11 | `git` or the ZIP; PowerShell 5.1 and `curl.exe` are built in | Tested once (Windows 10, PowerShell 5.1, 2-core CPU without AVX, 2026-10-03; the fixes from that run are in, not yet re-tested). See "Downloaded ZIP" for SmartScreen. Group Policy that enforces `AllSigned` blocks the scripts. |
| Android (Termux) | `pkg install git python` (`curl`, `tar`, `awk` are in Termux already) | Ran on a Galaxy A57 (SM-A576U, Android 16, Termux). See "Android (Termux)" below. |
| Any, optional | `python3` (Termux: `pkg install python`; Windows: `python` or `py -3` from python.org) | Only for `scripts/agent.py` and the example MCP server (skipped without it). On Windows `python3` is often only the Microsoft Store placeholder; `serve.ps1` tries `python3`, `python` and `py -3` and uses the first that runs. |
| Disk | about 3 GB free | 2.4 GB of models, 17.6 MB for the Linux CPU release binary (GPU variants are larger), plus room for the `.part` files while downloading. |
| RAM | about 3.5 GB free for `PROFILE=lowram`, 5-6 GB for `default` | Measured on x86_64: lowram peaked at 3.1 GB (router + coder, repack on); in `default` the coder alone reached 3.6 GB with 4 slots, and a second model stays loaded (general 1.6 GB, decision 0.9 GB). |

**Downloaded ZIP.** Browsers mark downloaded files, and both desktop systems then warn about unsigned scripts:
- macOS: double-clicking `start.command` from a downloaded ZIP is blocked by Gatekeeper. Either remove the mark once in Terminal, `xattr -dr com.apple.quarantine ~/Downloads/code-bootstraps-llama.cpp-main` (your folder), or Control-click `start.command` > Open > Open (macOS 14 and older); on macOS 15 and later open System Settings > Privacy & Security and click "Open Anyway" after the first attempt. Running `sh start.sh` in Terminal avoids the prompt. `start.command` runs `start.sh` through `/bin/sh`, so a lost execute bit does not matter.
- Windows: before unpacking, right-click the ZIP > Properties > tick **Unblock** > OK (or `Unblock-File .\code-bootstraps-llama.cpp-main.zip` in PowerShell). Otherwise SmartScreen shows "Windows protected your PC" for `start.bat`: click "More info" > "Run anyway". The launcher runs its `.ps1` files with `-ExecutionPolicy Bypass` and unblocks the llama.cpp files it downloads.
- A `git clone` does not set these marks. The llama.cpp binaries the launchers download with `curl` are not marked either. None of these prompts were tested here.

No Python is needed otherwise. Settings: `PORT`, `VARIANT=auto|cpu|vulkan|cuda-12|cuda-13`, `NO_BROWSER=1`, `BUILD=1` (force the patched source build), `COPY_KEY=1`, `RAISE=0|1`, `DETACH_MODE=foreground|nohup|tmux|screen|screen-attached` (Windows: `-Port`, `-Variant`, `-NoBrowser`, `-Build`, `-CopyKey`; `RAISE` is an environment variable there too), plus everything `serve.sh` reads. `screen` detaches into the `familia-server` session; `screen-attached` starts there without detaching, with 10,000 lines of scrollback. Detach using `Ctrl-A`, then `D`; resume with `screen -r familia-server`; review history with `Ctrl-A`, then `[`. Foreground is the default. On Linux, `VARIANT=auto` fetches `cuda-12` when `nvidia-smi -L` works, otherwise `vulkan` when `/dev/dri/renderD128` exists, otherwise `cpu`. A CPU-only binary with a GPU present prints a warning; `--fit` does not invent a GPU backend. macOS stays on the `cpu` asset (Metal is built into it). Android stays on `cpu`.

One-line install:

```sh
p=code-bootstraps-llama.cpp        && \
o=brianreborn                      && \
h=raw.githubusercontent.com        && \
u=https://$h/$o/$p/main/install.sh && \
curl -fsSLo install-$p.sh $u       && \
sh        ./install-$p.sh
```

```sh
p=code-bootstraps-llama.cpp && o=brianreborn && h=raw.githubusercontent.com && u=https://$h/$o/$p/main/install.sh && curl -fsSLo install-$p.sh $u && sh ./install-$p.sh
```

```sh
# Env options (read by install.sh):
#   INSTALL_PREFIX=DIR   (default ~/code-bootstraps-llama.cpp)
#   EXPECTED_SHA256=HEX  archive must match or it is not unpacked
#   INSTALL_NO_START=1   unpack only, do not run start.sh
# Already downloaded? Rerun, no new download:
INSTALL_NO_START=1 sh ./install-code-bootstraps-llama.cpp.sh
```

```powershell
$p="code-bootstraps-llama.cpp"
$o="brianreborn"
$h="raw.githubusercontent.com"
$u="https://$h/$o/$p/main/install.ps1"
Invoke-WebRequest -UseBasicParsing `
  -OutFile "install-$p.ps1" -Uri $u
if ($?) { powershell `
  -ExecutionPolicy Bypass `
  -File ".\install-$p.ps1" }
```

The default directory is `~/code-bootstraps-llama.cpp` (`PREFIX` elsewhere; on Termux, `PREFIX` is the Termux usr tree, so the installer uses `INSTALL_PREFIX` or the home default and does not unpack over it). A second run downloads the archive again and unpacks only when its digest changes. `INSTALL_SHA256` or `EXPECTED_SHA256`, when set, refuses a different archive. `INSTALL_NO_START=1` stops before `start.sh`.

`python3 scripts/panel.py` serves a settings page on `127.0.0.1:9932` (`--open` opens the browser, `--port N` moves it) and writes `.cache/panel.env`. It is built for a keyboard alone, a single switch, a mouse or a screen reader: short pages, a label and hint on every setting, choices as large radio buttons, a thick focus outline, no time limits, no dragging and no JavaScript. Each save is shown as a list of changes first, and the start page can undo the last saves (`.cache/panel-undo/`). It answers only on 127.0.0.1 or localhost, and every form carries a per-run token. From another computer use `ssh -L 9932:127.0.0.1:9932 HOST`. `python3 scripts/panel.py --a11y-check` runs the stdlib accessibility check (`scripts/lib/a11y_check.py`) on every page. `PANEL_EXTRA=module.py` adds pages from another project (familia adds skills, licenses, hermes, Harness2 and models). An environment variable set in the shell still wins, and so does a Windows parameter (`-Port`, `-RamProfile`, ...). `start.sh`, `serve.sh`, `start.ps1`, and `serve.ps1` read that file. The start page also shows memory, whether a GPU device is present, and whether the server answers (the port in `.cache/serve.ready` when the launcher moved off 9931). Restart `start.sh` or `start.bat` after saving.

`sh scripts/configure.sh` asks those settings in the terminal (`powershell -ExecutionPolicy Bypass -File scripts\configure.ps1` on Windows): profile, models max, variant, tools, GPU layers, port, threads, context, reasoning, host, load mode, locale, language mode, and the other variables `start.sh` and `serve.sh` already read. Press Enter to keep a default; that key is left out of `.cache/panel.env`. A typed value is written only when it differs from the launcher default, as the same `: "${KEY:=value}"` line the form uses, so a variable already set in the environment still wins. An unknown value is refused and the file is left unchanged. `LANGUAGE_MODE=auto` is a legal answer; `serve.sh` maps it to `native`.

Launcher sentences follow `config/messages/<lang>` when that language is primary (`ja` is shipped; anything else stays English). Paths, model names, flags, hashes, JSON, tool names, and the line `serve.sh: listening on` stay as written. `python3 scripts/agent.py --localize FILE --to ja` translates sentences in that file the same way: code, paths, flags, URLs, and hashes are not rewritten. The banner shows the chosen profile (`lowram`, `moderate` or `default`, picked from the RAM that is free); see "Light tuning" to change it, the context sizes or `MODELS_MAX`. Windows: `start.bat -RamProfile lowram`.

On Linux x86_64, from a fresh clone, the first start took 35-80 s in tests here (17.6 MB binary plus 2.4 GB of models; mostly download time, so it depends on the link) and a restart takes about 2 s. If the download fails (no internet), the launcher says so and stops; it builds from source only when no release binary fits the machine or the binary does not run there. **Untested:** the launchers on macOS and Windows, the Gatekeeper and SmartScreen prompts, and this repository's own Android build (it was only cross-built and inspected). Termux ran `serve.sh` from the release binary, not `start.sh`. The Windows scripts were only parsed and partly run with PowerShell 7 on Linux.

Limits of the web UI path:
- It does not use `/v1/systemone` routing, so the decision model is not used, and it lists the decision model even though that model cannot chat.
- It has no interpreter mode (`LANGUAGE_MODE=interpret` is for `scripts/agent.py`). The coder answers in the user's language as far as it can.
- Its agent runs up to 10 tool turns, then asks whether to continue. Unlike `scripts/agent.py` it has no repeat guard (see "Run"). In router mode the UI ignores `--ui-config` defaults (it returns before applying them when `/props` has no generation settings, b11374), so this repo cannot preset a system message for it. You can set one yourself under Settings, for example: "When the task is done, stop calling tools and reply with a one-line summary."
- Closing the browser tab does not stop the server.
- Fixed in the pinned fork: router mode forwards the caller's auth headers on `/v1/streams/lookup` and `DELETE /v1/stream` requests to children, which otherwise reject them with `unauthorized: Invalid API Key` and stream resume/stop silently fail. That error is **not** harmless: a rejected keyless call was read elsewhere as "no server" and triggered re-bootstraps (docs/api-key-design.md). An `Invalid API Key` line in the log now always means a misconfigured caller and should be reported.

### Android (Termux)

CPU only. On a Galaxy A57 (SM-A576U, Android 16, 7430 MB RAM, 4 KB pages) the `android-b11374-1` binary ran: `llama-cli` on the default general model generated at 28 t/s, and `serve.sh` chose `moderate`, `--threads 5` from the big cores, loaded decision as a child process, and answered `chat` (`Hello! How can I help you today`, 8 tokens, cold). `start.sh` itself and Vulkan were not run. `serve.sh` took the Termux wake lock, and the Termux app accepted it. In Termux (F-Droid or the GitHub termux-app build; NewTermux also works but uses the same public test key as GitHub builds):

```sh
pkg install git python
git clone https://github.com/brianreborn/code-bootstraps-llama.cpp ~/cbl
cd ~/cbl && ./start.sh
```

- **Clone with git, not the ZIP**, and keep the folder in `$HOME` (`/data/data/com.termux/files/home`), not on `/sdcard`: shared storage is mounted noexec (the binaries cannot run there) and slow to read models from. About 3 GB free are needed (4-5 GB more for a source build).
- The tested `android-b11374-1` build described above is historical. The upstream Android asset disables subprocess support required by router mode and server tools, so Termux builds the pinned v1.1.1 source instead (`pkg install git clang cmake ninja`; 30-90 min, `JOBS=2` if clang gets killed). `scripts/build-android-release.sh` can create a custom subprocess-enabled archive for maintainers.
- `start.sh` takes a Termux wake lock (`termux-wake-lock`, released when the server stops; `WAKE_LOCK=0` skips it) and opens the UI with `termux-open-url`. Android gets the `moderate` profile with 6.9 GB of RAM or more (Galaxy A57: general, coder and decision all loaded), `lowram` below that (note9).
- When Termux is in the background, Android may run it on the slow cores only, or stop it. Keep Termux visible (split screen), or view the UI from a PC through an SSH tunnel: in Termux `pkg install openssh`, set a password with `passwd`, run `sshd` (port 8022), then on the PC `ssh -p 8022 -L 9931:127.0.0.1:9931 <phone-ip>` and open `http://127.0.0.1:9931/?model=chat` there.
- Android 12 and later (for example a Galaxy A57 on Android 16) kill "phantom" child processes, which the router and its model processes are. In Developer options turn on **Disable child process restrictions** and reboot. On Samsung phones also turn **Auto Blocker** off (Settings > Security and privacy) to install a Termux APK from GitHub or use USB debugging, and set Termux's battery use to **Unrestricted**. Android 10 (for example a Galaxy Note 9) has neither restriction.
- GPU: none. Vulkan 1.1 drivers (Android 10 and older, Mali-G72 for example) cannot run llama.cpp's Vulkan backend, which needs 1.2. A Samsung Xclipse GPU (RDNA) is the only Android GPU worth an experiment, with `GPU=vulkan scripts/build-termux.sh` (untested).

### Release binaries (no build)

`scripts/fetch-llama.sh` downloads the official llama.cpp **v1.1.1 (b12977)** release binary for this machine instead of building: Linux x64/arm64 (CPU, Vulkan, CUDA 12/13 on x64), macOS arm64 (Metal) and x64, Windows x64/arm64. Each archive's sha256 is pinned in `config/llama-release.json` (copied from the digest GitHub reports for the release asset) and checked before unpacking into `bin/llama-b12977-<platform>-<variant>/` (git-ignored). Termux builds from the pinned source because the upstream Android asset disables subprocess support. The web UI is embedded in `llama-server`. If the binary cannot run (for example a Linux without glibc 2.34, `libgomp1` or `libssl3`), the script removes it and exits 3: build instead.

FreeBSD has no upstream release archive here. `start.sh` builds natively with
`scripts/build-linux.sh` (CPU backend) into `build-freebsd/`. For a local build
check, run `sh tests/test-freebsd.sh`; it checks the pinned source build and
`llama-server --version` without downloading model weights. To also load a model
already on disk and make a small inference request on loopback only, run
`MODEL=/path/to/local-model.gguf sh tests/test-freebsd.sh`. `PORT` can select a
different loopback port. The graph records `angel` as the FreeBSD test host and
keeps it unmeasured until its hardware is recorded.

```sh
scripts/fetch-llama.sh                    # CPU build for this machine (prints the llama-server path)
scripts/fetch-llama.sh --variant vulkan   # or cuda-12 / cuda-13 where listed
```

`scripts/serve.sh` uses your own build when there is one, else the binary `fetch-llama.sh` verified last; set `LLAMA_SERVER` to choose. Tested on Linux x86_64 only (CPU and Vulkan archives unpack and run `--version`; the CPU one served the full stack).

### Build

| Host | Command | Output |
|---|---|---|
| Linux (x86_64, aarch64) | `scripts/build-linux.sh` | `build-linux-<arch>/bin/` |
| FreeBSD (native CPU) | `GPU=off BUILD_DIR=build-freebsd scripts/build-linux.sh` | `build-freebsd/bin/` |
| Android, Termux (arm64) | `pkg install git clang cmake ninja` (plus `python` for the agent and the example MCP server), then `scripts/build-termux.sh` (builds `llama-server` only) | `build-termux-<arch>/bin/` |
| Android release asset (maintainers, on Linux x86_64) | `ANDROID_NDK=/path/to/android-ndk-r29 scripts/build-android-release.sh` | `dist/llama-b11374-bin-android-arm64-cbl<REV>.tar.gz`, `SHA256SUMS`, `BUILDINFO` |
| macOS (Apple silicon / Intel) | `scripts/build-macos.sh` (same options as `build-linux.sh`) | `build-macos-<arch>/bin/` |
| Windows (x64, VS 2022 or Build Tools) | `powershell -ExecutionPolicy Bypass -File scripts\build-windows.ps1` | `build-windows-x64\bin\Release\` |

Parallelism is bounded: `-j "$(nproc)"` on Linux (override with `JOBS=`), `-j 4` by default on Termux (phones throttle and run out of RAM with more), and the processor count on Windows. Ninja is used when it is installed.

The builds are **portable** by default: `-DGGML_NATIVE=OFF -DGGML_BACKEND_DL=ON -DGGML_CPU_ALL_VARIANTS=ON`. All CPU variants (SSE4.2 up to AVX-512/AMX on x86, armv8.0 up to SME on arm64) are built as `libggml-cpu-*` libraries next to the binaries, and the best one for the running CPU is loaded at startup. That way the same build can be copied to another machine. Use `NATIVE=ON scripts/build-linux.sh` (or `-Native` on Windows) for a build tuned to one machine only.

Notes:
- Termux: upstream turns `LLAMA_SUBPROCESS` off on Android. Router mode (one child process per model), `exec_shell_command` and stdio MCP servers all need it, so `build-termux.sh` (and `build-android-release.sh`) set `-DLLAMA_SUBPROCESS=ON` with `-DSUBPROCESS_SPAWN_VIA_FORK=1`: the vendored `subprocess.h` otherwise calls `posix_spawn_file_actions_addchdir_np`, which Android's libc only has from API 34 (Android 14), and the build fails. They also link with `-Wl,-rpath,$ORIGIN`, because CMake's Android platform ignores `CMAKE_INSTALL_RPATH` and Android's linker does not look next to the executable. Cross-built with NDK r29 at API 28 here: `libllama-common.so` imports `fork`, `execvpe`, `chdir`, `waitpid` and `pipe2`, and every binary has `RUNPATH [$ORIGIN]`. On a Galaxy A57 the router did start a child for the decision model. A tool call from that child was not run. If they do not, run a single model with `llama-server -m models/coder/*.gguf` instead of the router, or set `TOOLS=""`. Tests and examples are skipped there.
- Windows: Visual Studio is a multi-config generator, so the build type is chosen at build time: `cmake --build build-windows-x64 --config Release`.

#### GPU backends (opt-in)

GPU support uses only stock llama.cpp backends and is off by default, except Metal on macOS:

| Script | Option | Backends | `auto` picks |
|---|---|---|---|
| `build-linux.sh` | `GPU=off\|auto\|vulkan\|cuda\|metal` | Vulkan, CUDA | CUDA if `nvcc` is found (`PATH`, `$CUDA_HOME/bin`, `/usr/local/cuda/bin`), else Vulkan if `glslc` and the `vulkan` pkg-config module are found, else CPU only |
| `build-macos.sh` | `GPU=metal` (default) or `GPU=off` | Metal | Metal |
| `build-termux.sh` | `GPU=off\|auto\|vulkan` | Vulkan after `pkg install vulkan-headers vulkan-loader-android shaderc`; needs a Vulkan 1.2 driver (not Mali-G72 or other Android 10 era GPUs), Samsung Xclipse is the one worth trying (untested) | Vulkan if `glslc` and the `vulkan` pkg-config module are found |
| `build-windows.ps1` | `-Gpu off\|auto\|vulkan\|cuda` | Vulkan, CUDA | CUDA if `nvcc` is found (`PATH`, `CUDA_PATH`, `CUDA_HOME`), else Vulkan if `VULKAN_SDK` is set |

On Linux, Termux and Windows every GPU build uses `GGML_BACKEND_DL=ON`: the portable builds always do, and `NATIVE=ON` (`-Native`) builds turn it on when a GPU backend is selected. The GPU backend is then one more loadable module (`libggml-vulkan.so`, `ggml-cuda.dll`, ...) next to the CPU backend(s). At startup llama.cpp loads every module. If the GPU module finds no usable device, or its driver is missing, the CPU backend is used, so one package works with or without a GPU. On macOS, Metal is linked in (upstream default); macOS has no `GGML_CPU_ALL_VARIANTS`.

The build scripts stop when the `llama.cpp` submodule is not at the pinned commit (`git submodule update --init` fixes that); set `ALLOW_UNPINNED=1` (`-AllowUnpinned` on Windows) to build another commit on purpose. `EXTRA_CMAKE_ARGS` is split on whitespace only (no glob expansion). The Windows script uses the `Visual Studio 17 2022` generator for x64 and stops on the first failing step.

**The GPU paths are untested on real GPUs.** The box this repo was prepared on has no GPU. Tested there: `GPU=auto` with the Vulkan toolchain installed (Mesa, Vulkan 1.4.309, no `nvcc`) picked Vulkan and built `libggml-vulkan.so` with 0 warnings. At runtime it reported `ggml_vulkan: No devices found` and ran on the CPU (`llama-bench -ngl 99`: LFM2.5-1.2B, 564 t/s pp64, 42.8 t/s tg16). Not tested: CUDA, Metal, Vulkan on a real GPU (desktop, Adreno or Mali), and Windows.

Manual equivalent (Linux):

```sh
HF_UI_VERSION=b11374 cmake -S llama.cpp -B build-linux-x86_64 -DCMAKE_BUILD_TYPE=Release \
  -DLLAMA_BUILD_NUMBER=11374 -DGGML_NATIVE=OFF -DGGML_BACKEND_DL=ON -DGGML_CPU_ALL_VARIANTS=ON
cmake --build build-linux-x86_64 --config Release -j "$(nproc)"
```

### Models

Model weights are **not** stored in git. Each role has its own directory under `models/` (git-ignored):

```
models/general/   generic chat model
models/coder/     coding agent model (tool calling)
models/decision/  decision model for POST /v1/systemone
```

`scripts/fetch-models.sh` downloads the 3 default models listed in `config/models-manifest.json` (about 2.3 GB in total). Each file comes from the Hugging Face commit pinned in the manifest (`revision`), over HTTPS only (`curl --proto '=https' --proto-redir '=https'`). Its sha256 is checked on the `.part` file **before** it is moved into place; a mismatching download is kept as `<file>.bad` and the script fails. After a file has been checked once, later runs skip re-hashing it while its size, modification time, change time (ctime) and inode are unchanged (stamp in `.cache/verified/<sha256>`; on Windows size, last-write, creation and change times and the NTFS file index). A file rewritten in place or swapped for another one with the same size and modification time is therefore re-hashed. `FULL_VERIFY=1` (also `$env:FULL_VERIFY=1` on Windows) re-hashes everything, e.g. on a file system whose ctime or inode numbers are not reliable. The script needs only `curl`, `awk` and `sha256sum` (or `shasum`), no Python; `scripts/check-manifests.sh` (developers, needs Python) checks that its small manifest reader sees the same entries as a JSON parser.

| Role | Model | File (Hugging Face repo) | Size | sha256 | License | Context |
|---|---|---|---|---|---|---|
| general + coder | **LFM3-1.7B-Uncensored Q4_K_M** (default, one file, two profiles) | `LFM3-1.7B-Uncensored-AD-Q4_K_M.gguf` ([AtomicChat/LFM3-1.7B-Uncensored-GGUF](https://huggingface.co/AtomicChat/LFM3-1.7B-Uncensored-GGUF)) | 1.13 GB | `b22df656…04544827d` | `lfm1.0` (base LiquidAI license, see note) | 256k |
| general | **LFM3-1.7B Q4_K_M** (opt-in `--pick lfm3`) | `LFM3-1.7B-Q4_K_M.gguf` ([LiquidAI/LFM3-1.7B-GGUF](https://huggingface.co/LiquidAI/LFM3-1.7B-GGUF)) | 1.10 GB | `3793e1e6…3b05c93c4` | `lfm1.0` (LiquidAI custom, see note) | 256k (preset: 8k per slot) |
| general (fallback) | LFM2.5-1.2B-Instruct Q4_K_M | `LFM2.5-1.2B-Instruct-Q4_K_M.gguf` ([LiquidAI/LFM2.5-1.2B-Instruct-GGUF](https://huggingface.co/LiquidAI/LFM2.5-1.2B-Instruct-GGUF)) | 731 MB | `b1b3de11…b19b4f5` | `lfm1.0` (LiquidAI custom, see note) | 128k (preset: 8k per slot) |
| coder (opt-in `--pick coder-qwen`) | Qwen3.5-2B Q4_K_M | `Qwen3.5-2B-Q4_K_M.gguf` ([unsloth/Qwen3.5-2B-GGUF](https://huggingface.co/unsloth/Qwen3.5-2B-GGUF)) | 1.28 GB | `aaf42c8b…e914699223` | Apache-2.0 | 256k (preset: 16k per slot) |
| decision | Laya Q8_0 | `Laya-Q8_0.gguf` ([ggml-org/Laya-GGUF](https://huggingface.co/ggml-org/Laya-GGUF)) | 449 MB | `c06528c5…ed0bb066d2` | Apache-2.0 | 8k (preset: 4k per prompt) |

**Model catalog.** The default is deliberately not a "safe"-tuned model: LFM3-1.7B-Uncensored (AtomicChat finetune of LiquidAI LFM3-1.7B) on every platform, downloaded once and served as `general` (temp 0.4) and `coder` (temp 0.1); tested on `b11944` (loads, tool call with the API key on returns `get_weather({"city":"Paris"})`). It has no safety tuning; you are responsible for its output. Opt-in picks (`scripts/fetch-models.sh --pick NAME`, every repo/revision/sha256 verified on Hugging Face):

| pick | model | size | tested on b11944 |
|---|---|---|---|
| `lfm3` | LiquidAI LFM3-1.7B Q4_K_M (official) | 1.10 GB | yes (tool call) |
| `lfm3-qad` | LiquidAI LFM3-1.7B QAD Q4_0 | 1.05 GB | yes (tool call, ~20% faster prompt eval on CPU) |
| `lfm3-vl` | LiquidAI LFM3-VL-2B Q4_K_M + mmproj Q8_0 (images) | 1.10 + 0.20 GB | yes (image prompt via router) |
| `lfm3-omni` | LiquidAI LFM3-Omni-2B Q4_K_M + mmproj Q8_0 (images + audio) | 1.10 + 0.54 GB | partial (image yes; audio loads, reply untested) |
| `lfm3-audio` | LiquidAI LFM3-Audio-2B Q4_K_M + mmproj Q8_0 (audio) | 1.10 + 0.34 GB | partial (loads; audio reply untested) |
| `nemotron` | unsloth NVIDIA-Nemotron-3.5-Bolt-E4B UD-Q4_K_XL (automation; NVIDIA's own GGUF is 6.18 GB, ggml-org has only Q8_0+) | 5.06 GB | yes (tool call; ~6.9 GB RSS at 4k ctx, too big for 7-8 GB devices) |
| `nemotron-nano` | NVIDIA Nemotron-3-Nano-4B Q4_K_M (official NVIDIA GGUF; automation) | 2.84 GB | yes (tool call; ~4.3 GB RSS at 4k ctx) |
| `nemotron-embed` | Nemotron-3.5-Embed-1B Q8_0 (embed specialist; community GGUF by mradermacher, text only) | 1.22 GB | yes (related vs unrelated cosine 0.63 vs -0.02) |
| `nemotron-guard` | Nemotron-3.5-Content-Safety Q4_K_M (guard: `User Safety: safe/unsafe`; community GGUF by mradermacher, text only) | 2.49 GB | yes (safe/unsafe sanity pair) |
| `saluki` | Kujira Underdog-Saluki-27B-1.0 IQ2-mix MTP | 8.35 GB | not yet |
| `coder-qwen` | unsloth Qwen3.5-2B Q4_K_M (previous coder default) | 1.28 GB | yes (earlier pins) |

**NVIDIA Nemotron.** Official NVIDIA models only; NVIDIA's own GGUF when it ships one, else a labelled community GGUF. They are opt-in downloads into `models-optional/<pick>/`; serve.sh does not start them as roles yet (use `MODEL_GENERAL=...`, or run `llama-server` by hand with `--embeddings --pooling mean` for embed, `--jinja` for guard). Licenses: Bolt-E4B, Embed and Content-Safety are OpenMDW-1.1 (Content-Safety also carries the Gemma Terms of Use); Nano-4B is the NVIDIA Nemotron Open Model License. Not shipped: `llama-nemotron-rerank-1b-v2` (no GGUF loads on b11944: tensor-count error), Nemotron-Labs-Dory1.0-4B (`dory` architecture not in llama.cpp), and NVIDIA's speech models (Nemotron-3-Diarization `sortformer`, Nemotron 3.5 ASR / speech-streaming / Parakeet `asr`, multitalker Parakeet, unified ASR, Canary): llama.cpp cannot load them, so they are listed with repo, revision, sha256 and license under `unplaced_options` in the manifest as *tracked, needs a non-llama.cpp runtime*.

**LFM3 family (vision / omni / audio).** Try them: `scripts/fetch-models.sh --pick lfm3-vl` (or `lfm3-omni`, `lfm3-audio`) downloads the model and its `mmproj` projector, both sha256-pinned, next to each other in `models-optional/<pick>/`. They are never fetched by default. On the next `scripts/serve.sh` start, each installed pick is served as its own model alias (`lfm3-vl`, …) with `--mmproj`, so OpenAI-style `image_url` / `input_audio` messages work; `MEDIA_MODELS=0` turns this off. The b11944 prebuilt and source builds both load them (libmtmd). License: LFM Open License v1.0 (lfm1.0), commercial use only below US$10M annual revenue. **Linux/macOS only for now**: `fetch-models.ps1` / `serve.ps1` do not fetch or pass the mmproj yet (TODO, familia #190).

LFM2.5-1.2B stays as `--fallback`. Any role can share another role's file with `"dir": "models/<role>"` in the manifest (no second download).

The full hashes are in the manifest. **License note:** the LFM2.5 models use LiquidAI's LFM Open License v1.0 (`lfm1.0`), not an OSI license: commercial use is licensed only for organisations below US$10 million annual revenue ([license](https://huggingface.co/LiquidAI/LFM2.5-1.2B-Instruct/blob/main/LICENSE)). `fetch-models` prints this notice when it downloads or restores an LFM file. Read the license before you use or redistribute them. The Qwen3.5 models and the decision models are Apache-2.0.

Optional entries, fetched only on request:

| Flag | Role | Model | Size | Status |
|---|---|---|---|---|
| `--fallback` | general | LFM2.5-350M Q4_K_M | 229 MB | untested |
| `--fallback` | coder | Qwen3.5-0.8B Q4_K_M | 533 MB | untested, tool-calling reliability not verified |
| `--fallback` | decision | Julia-1 Q8_0 | 168 MB | tested once: 2/3 sanity routes right, probabilities not calibrated (no `decision.temperature.*` keys) |
| `--step-up` | coder | Qwen3.5-4B Q4_K_M | 2.74 GB | tested once, for 8 GB+ devices: 8.6-12 tok/s, 5.8 GB peak RSS at 16k context on x86 (includes the repacked weights, see Hardware use) |
| `--language` | language (`LANGUAGE_MODE=interpret`, opt-in) | HY-MT1.5-1.8B Q4_K_M, into `models-optional/language/` | 1.13 GB | tested on x86 only; **license not valid in the EU, UK and South Korea; extra terms above 100M MAU** (see Languages) |
| `--language-small` | language (interpret) | Qwen3.5-0.8B Q4_K_M, into `models-optional/language/` | 533 MB | tested on x86 only; weak translation quality |
| `--locale ja` | general in `LANGUAGE_MODE=swap` | Qwen3.5-0.8B-Japanese-SFT-v2 Q4_K_M, into `models-optional/locale/ja/` | 529 MB | tested on x86 only; no tool calls, so not for the coder (see Languages) |
| `--pick agenthorse` | coder | AgentHorse-4B Q4_K_M, `mradermacher/AgentHorse-4B-GGUF` | 2.71 GB | untested. Parks the previous coder file. `lowram` loads this file alone. `moderate` and `default` keep Laya loaded and can load the general model with it. License is not stated on the card. Tool calling was not run. Not the default. |
| `--pick jev` | not a router role | Qwen3-0.6B Q8_0 into `models-optional/jev/` | 639 MB | untested. Small brain named by [Meanblock/JEV-CPU](https://huggingface.co/Meanblock/JEV-CPU) (MIT code, commit `759fa60603a0e312cda38824e63e58f18445c14a`). That repo ships no weights. The 4B brain is too big here, so this is the smaller file. `serve.sh` does not start the JEV scorer and does not replace Laya. |

```sh
scripts/fetch-models.sh                        # the 3 defaults
scripts/fetch-models.sh --fallback             # the smaller models
scripts/fetch-models.sh --step-up --role coder # just the 4B coder
scripts/fetch-models.sh --locale ja            # Japanese model for LANGUAGE_MODE=swap
scripts/fetch-models.sh --language             # opt-in interpreter (license: not EU/UK/South Korea)
scripts/fetch-models.sh --pick agenthorse      # optional untested coder, Q4_K_M; parks the previous coder
scripts/fetch-models.sh --pick jev             # optional Qwen3-0.6B for JEV-CPU; does not replace Laya
scripts/fetch-models.sh --ask                  # ask which one extra to add; empty or unknown downloads nothing
scripts/fetch-models.sh --dry-run              # print each file, size, sha256, license, template: present or would download; writes nothing
scripts/fetch-models.sh --damp-run             # fetch only the pinned chat templates; list the skipped weights with size and sha256
```

`--dry-run` and `--damp-run` work with every pick option above. `--dry-run` makes no request and writes nothing. `--damp-run` fetches only the small pieces (the pinned chat templates, capped by `--max-file-mb`, default 50) and never a weight; it prints each skipped weight with its size and sha256 and a total. The full run, without either flag, stays the default. The PowerShell `fetch-models.ps1` does not have these modes yet.

`scripts/fetch-models.sh --ask` (Windows: `scripts\fetch-models.ps1 -Ask`) reads one name from stdin. It does not open a terminal. The list is only manifest rows that already have a sha256, except the default general and coder files, so AgentHorse and JEV are offered only because their hashes are already in the manifest. There is no default extra. An empty line, or a name that is not one listed row (`pick/file`, or a pick or file name that matches a single row), downloads nothing. The chosen file uses the same download and sha256 check as the other picks; a mismatch is kept as `*.bad` and is not the live file. Rows with an empty sha256 are not offered and are not fetched. The default general and coder files are not replaced, moved, or downloaded again as a side effect.

**Which file each role serves.** `serve.sh` / `serve.ps1` pin every role to exactly one file in the preset they write (`model = <absolute path>` in `[general]`, `[coder]`, `[decision]`): the first file of that role in `config/models-manifest.json` (manifest order: default, then fallback, then step-up) that is present in `models/<role>/`, checked against its manifest sha256 (re-hashed only when its size, modification time, ctime or inode changed; `FULL_VERIFY=1` always). The router gets no `--models-dir`, so any other `.gguf` in `models/` (an mmproj or mtp file, a stray download, a `.part`) is never listed, loaded or attached; `serve` mentions such files once. To serve a file of your own for a role, set `model = path/to/file.gguf` in that role's section of `config/models-preset.ini` (or a copy named by `MODELS_PRESET`); relative paths are relative to the repository, a manifest file is sha256-checked and any other file gets a warning. The interpreter for `LANGUAGE_MODE=interpret` is chosen the same way (manifest `language` entries in `models-optional/language/`), and the swap model by its `[locale.<lang>.<role>]` section. Models from the Hugging Face cache are kept out too, see Security.

When you install another pick for a role, the previous file is moved to `models-inactive/<role>/` (git-ignored), only after the new file has passed its sha256 check, so a failed download never leaves a role empty. `--ask` is the exception: it leaves the default general and coder files where they are. The language and locale models go to `models-optional/` (git-ignored) and replace nothing in `models/`. Nothing is deleted. Running the script again with the other pick moves the file back instead of downloading it again. Restart the server to serve the newly installed file.

### Run

```sh
scripts/serve.sh          # Windows: scripts\serve.ps1
```

This starts `llama-server` in router mode on `127.0.0.1:9931` with:

`HOST` defaults to `127.0.0.1`. `HOST=0.0.0.0` or `HOST=::` also accepts other machines on this port. A LAN address such as `HOST=192.168.1.20` is bound together with `127.0.0.1`, so the Web UI and agent on this machine keep working. The API key is still plain HTTP. `scripts/agent.py` will not send that key to an `http://` URL that is not loopback.
- the preset `.cache/models-preset.effective.ini`, which `serve.sh` writes from `config/models-preset.ini` (profile overlay, language settings, and each role's pinned model file, see Models). The models are named `general`, `coder` and `decision` after their preset sections.
- `--models-max 3` on the default and moderate profiles (two general/coder slots, plus the decision model) and `--models-max 2` on lowram (general and coder; decision is not pinned). The least recently used model is unloaded when a slot is needed.
- the API key from `.secrets/api-keys` (generated on the first run, git-ignored, directory mode 700, file mode 600), passed as the `LLAMA_API_KEY` environment variable (see Security below).
- the built-in tools (`read_file`, `file_glob_search`, `grep_search`, `exec_shell_command`, `write_file`, `edit_file`, `get_info`), the MCP servers in `config/mcp-servers.json` (skipped with a note when Python 3 is missing, since the example server is a Python script), and a tools runtime (see below). `TOOLS=lean` keeps only `read_file`, `write_file`, `edit_file` and `exec_shell_command` and turns the example MCP server off; the `lowram` profile does this by default. See "Prompt size" below for why. `TOOLS=full`, a comma-separated list, or `TOOLS=""` (no built-in tools) are the other choices.
- the tools directory set to `WORKDIR` (default `./workspace`). With a container, only that directory is mounted, at `/work`, and the server starts with its cwd at `/` so the container can see `/work`. With the host runtime the server starts in `WORKDIR`.

Extra arguments to `serve.sh` (and `start.sh`) go to `llama-server`, and the router copies them into **every** role, e.g. `--ctx-size 8192` sets 8k for general, coder and decision alike (so per-role sizes belong in the preset). Flags that would pick or download a model or point at model files are refused, see Security. On Windows the same goes for `start.bat` / `serve.ps1`; their own settings are `-Name value` parameters, and `--name` spellings of those (`--tools`, `--port`, ...) are refused because PowerShell would bind them to the script's parameter. `serve.ps1` also reads the same environment variables as `serve.sh` (`PORT`, `PROFILE`, `MODELS_MAX`, `TOOLS`, `LOCALE`, `LANGUAGE_MODE`, ...); a parameter on the command line wins.

**Profile.** `PROFILE=auto` (the default) picks the most conservative profile that fits, see "Light tuning" below. On a slow CPU (2 cores or fewer, or x86 without AVX2: such a CPU reads prompts at 1-3 tokens/s, so a full-tools first answer takes many minutes; about 18 min on a 2-core Athlon II in the Windows test) it picks `lowram` and prints a note; another `PROFILE` keeps those settings and warns.

Then run the minimal agent against a project directory:

```sh
python3 scripts/agent.py --cwd ./workspace "create hello.py that prints hi, then run it"   # Windows: python (or py -3) instead of python3
```

`--tools lean` (or a list) offers the model fewer of the server's tools, which shortens every prompt. **Repeat guard:** Qwen3.5-2B sometimes calls the same tool with the same arguments again and again after the task is done (seen on a laptop as `python3 hello.py` repeated until the step limit, and reproduced here in 1 of 25 runs). `agent.py` runs an identical call (same tool, same arguments) only once until a file changes: `write_file`, `edit_file` and MCP tools start a new round, so run, edit, run, edit, run works; shell commands do not, because repeating a command is the loop seen in practice. A skipped call gets a short note instead ("no file was written or edited since; look at its earlier result"). If the model repeats again, its next step gets `tool_choice: none` and a request for a one-line summary. The last allowed step (`--max-steps`, default 12) always works that way, so a stuck run still prints a summary. That summary exits 1. `/remote on` then sends one terse brief to the attached login. `tool_choice: none` keeps the tool definitions in the prompt, so the cached prompt prefix is still used. Measured here on the hello task (`--max-steps 8`): without the guard, 1 of 25 runs repeated `python3 hello.py` until the limit, and sampling changes (Qwen's non-thinking settings with `presence_penalty` 2.0, or `presence_penalty` 1.5 alone) made no clear difference over 5 runs each, so the preset keeps its values. With the guard, all 22 runs ended with a summary after 3-5 tool calls, except one that kept repeating and was ended by the forced last step (that run was before the forced answer after a second repeat was added; a mock server test covers that path). 13 of the 22 runs had one repeat skipped. With the current per-round rule and the forced answer after a second repeat, 12 more runs (6 with the full tool list, 6 with `--tools lean`, 3 threads) all ended with a summary after 3-5 tool calls in 24-58 s; 7 had one repeat skipped and 1 had two. Calls to a tool that was not offered (`--tools`) are refused, and a tool runs without asking only when the server lists it as a built-in (`type: server`) without the write permission; `python3 tests/test_agent.py` checks this and the guard against a fake server.

`python3 scripts/agent.py "/remote"` prints the attached login. A login is an `https://` URL plus a model name, or a local client: `grok`, `agy`, `claude`, `codex`, or `exec <bin>`. The first local call starts a session (`grok` and `claude` take `--session-id`; `agy -p` and `codex exec` start without one). A later call resumes it (`--resume`, `agy --conversation`, `codex exec resume`). Image, audio, video, and pdf files go across as paths. An HTTP brief is at most 1600 characters and the reply is capped at 384 tokens. Auto handoff stays off until `/remote on`.

### Light tuning

The banner prints the profile it chose and why. Change it, or one of a few settings, with environment variables. They work the same in `start.sh`, `serve.sh`, `start.bat` and `serve.ps1`: on Windows run `set NAME=value` in the same window first, or use `start.bat -RamProfile moderate -ModelsMax 2`.

| Setting | Values (default) | What it does | Example |
|---|---|---|---|
| `PROFILE` | `auto` \| `lowram` \| `moderate` \| `default` | auto: `lowram` under 6.9 GB of RAM, on a slow CPU, or with under 2 GB free; `moderate` on Android or with under 6.5 GB free; else `default` | `PROFILE=moderate ./start.sh` |
| `SIZING` | `monolithic` \| `distributed` (monolithic) | how the context is sized, see below | `SIZING=distributed ./start.sh` |
| `MODELS_MAX` | 1-8 (monolithic: default 2, moderate 4, lowram 2; distributed: 2) | cap on nonresident model children; the resident decision model adds one to the router cap when enabled. This limits model count, not host CPU RAM | `MODELS_MAX=2 ./start.sh` |
| `CTX_SIZE` (or `CTX`) | tokens (16384 suggested default) | convenience: sets general and coder context together. `CTX_SIZE` wins over `CTX` at the same source. Hosts may choose a larger or smaller value | `CTX_SIZE=32768 ./start.sh` |
| `CODER_CTX`, `GENERAL_CTX` | tokens (16384 suggested default) | per-role context pool (wins over `CTX_SIZE` / `CTX` at the same source). CLI flags `--coder-ctx` / `--general-ctx` / `--ctx-size` (or `--ctx`) beat env, which beats `.cache/panel.env`, which beats the preset default. Capped only at the model's `n_ctx_train` | `CODER_CTX=65536 ./start.sh` |
| `PARALLEL` | 1-16 (lowram/moderate 1, default 1) | coder slots; each slot retains the configured per-request context, so more slots can raise KV memory substantially | `PARALLEL=1 ./start.sh` |
| `CACHE_RAM` | MiB, 0 = off (lowram 768, moderate 1024, default 2048 per generation role; combined defaults capped at a quarter of free RAM) | prompt-cache limit for general and coder; decision caching stays off unless explicitly enabled | `CACHE_RAM=1024 ./start.sh` |
| `READY_TIMEOUT` | seconds, 0 = no limit (1800; 3600 on Android, lowram or 2 CPUs or fewer) | how long `serve.sh` / `serve.ps1` poll the server's own `/health` before saying "not ready after …" (the server keeps running); a "still starting" line every `READY_EVERY` (30) s. The launcher opens the web UI as soon as the server is ready, with no cap of its own (`OPEN_UI_TIMEOUT` sets one) | `READY_TIMEOUT=0 ./start.sh` |
| `STARTUP_LOG` | `live` (default), `quiet`, `follow` | `live` streams every llama-server log line (and background download progress) to the terminal while it starts, prefixed `  \| `; `quiet` keeps only the "still starting" lines; `follow` keeps streaming after it is ready. The cockpit streams the same logs | `STARTUP_LOG=quiet ./start.sh` |
| `STARTUP_RECOVER` | `1` (default), `0` | when the start is slow (READY_TIMEOUT) or llama-server exits before it is ready, a terminal gets a menu: keep waiting, model (`MODEL_GENERAL`), `SIZING`, `CTX`, `REASONING`, `PROFILE`, backend (`LLAMA_SERVER` / `GPU_LAYERS=0`), `READY_TIMEOUT`; retry restarts only llama-server (downloads, launcher and cockpit keep running). The cockpit has the same controls (POST `/recover`, cockpit session token required, JSON only, whitelisted keys). Without a terminal it stays automatic | `STARTUP_RECOVER=0 ./start.sh` |
| `MODELS_BG` | `1` (default), `0` | `start.sh` downloads the general model first and starts chat with it; the other roles download in the background (`.cache/fetch-models.log`, shown live) and hot-add when their file lands (the router opens a model file only when it loads it). `0` = download everything before starting | `MODELS_BG=0 ./start.sh` |
| `MODEL_SET` (also `--set NAME`, Windows `-ModelSet NAME`) | `unimpeded` (default) \| `official` | which of the two default model sets `fetch-models` downloads and `serve` pins, per role (`config/model-sets.json`, shown in the banner as `model set: …`). `official` = each vendor's own GGUF (or ggml-org's conversion when the vendor ships none) and never falls back to an uncensored file: a missing one stops `serve`. `unimpeded` = the least-restricted variant that passes our checks; a role with none serves the official model, marked `fallback` in that file. An unknown value stops every launcher. See "Model sets" | `MODEL_SET=official ./start.sh` |
| `MODEL_GENERAL`, `MODEL_CODER`, `MODEL_DECISION` | a GGUF path | serve that file for the role instead of the preset / manifest choice (sha256 checked when the manifest knows it) | `MODEL_GENERAL=~/m.gguf ./start.sh` |
| `THREADS` | number (auto: big/physical cores) | generation threads | `THREADS=4 ./start.sh` |
| `TOOLS` | `auto` \| `full` \| `lean` \| list \| `""` | tools offered to the model; lean = 4 tools, half the prompt (auto: lean in lowram) | `TOOLS=lean ./start.sh` |

Reasoning is a per-role toggle (`on`, `off`, `auto`). `config/models-preset.ini` sets `reasoning = off` for `general` (LFM3-1.7B chat stays fast) and `coder` (tool calling, "Repeat guard"); language and decision never reason. At serve start, `REASONING` sets both roles, and `REASONING_GENERAL` / `REASONING_CODER` override one role (`REASONING=on REASONING_CODER=off` thinks in chat only). The value goes into the effective preset, so it takes effect on the next start; an unknown value stops `serve.sh` / `serve.ps1`. The cockpit header shows the current value per role (`THINK GEN …/CODER …`, display only). `scripts/agent.py` sends `chat_template_kwargs.enable_thinking` only when `REASONING=on` (that one request, no restart). Thinking tokens are printed on stderr as they arrive, prefixed `[think]`.

Sizing is a per-host choice, available on every local host (`start.sh`/`serve.sh` on Linux, macOS and Termux, `start.bat`/`serve.ps1` on Windows). `monolithic` (the default) favors fewer loaded models and one slot per role; `distributed` favors more concurrent slots with the same per-slot context. Both use a suggested general/coder context of 16384 tokens, a starting point for memory-constrained hosts, with `MODELS_MAX` default 2 (moderate 4). That context is a host-level knob, not a hard cap: set `--ctx-size 65536` (or `--coder-ctx` / `--general-ctx`), or `CTX_SIZE` / `CODER_CTX` / `GENERAL_CTX` in the environment or `.cache/panel.env`. Precedence is CLI flag, then env, then `panel.env`, then the preset default. Values are capped only at the model's `n_ctx_train`. There is no launcher floor. The embed server stays at 8192 (the EmbeddingGemma 2 card limit, not the 262144 GGUF header). Set sizing and context once per host in the cockpit's settings panel or in the environment; the banner and the cockpit header (`SIZING …`) show the sizing in use. An unknown `SIZING` value stops the launcher.

**Model sets.** `unimpeded` is the default because it is today's behaviour: LFM3-1.7B-Uncensored stays the promoted general and coder model, and it passed the same checks as the official file (2+3, a tool call, a small Python function). Switch with `MODEL_SET=official`; files of the other set are parked in `models-inactive/`, not deleted, so switching back does not download again. Role hierarchy: the coder can do everything, the general (chat) model usually can but may be weak at development, and a specialist (decision, embed, language, media, automation, guard, audit, pentest) only does its own task but is preferred for it.

| Role | `official` | `unimpeded` |
|---|---|---|
| general | LiquidAI/LFM3-1.7B-GGUF `LFM3-1.7B-Q4_K_M` | AtomicChat/LFM3-1.7B-Uncensored-GGUF `AD-Q4_K_M` |
| coder | the official general file, coder profile | the unimpeded general file, coder profile |
| decision | ggml-org/Laya-GGUF `Q8_0` | fallback: official |
| embed | ggml-org/embeddinggemma-2-GGUF `Q8_0` (`models/embed-official/`) | unsloth/embeddinggemma-2-GGUF `Q8_0` (fallback: same Google weights, the current default) |
| language | tencent/HY-MT1.5-1.8B-GGUF | fallback: official |
| media | LiquidAI/LFM3-VL-2B-GGUF | fallback: official |
| jev | Qwen/Qwen3-0.6B-GGUF | fallback: official |
| automation | nvidia/NVIDIA-Nemotron-3-Nano-4B-GGUF (opt-in `--pick nemotron-nano`) | fallback: official |
| guard | Nemotron-3.5-Content-Safety `Q4_K_M` (community GGUF; NVIDIA and ggml-org ship none), enforcing | the same model, advisory only |
| rerank | none: no Nemotron rerank GGUF loads in llama.cpp | none |
| audit | fdtn-ai Foundation-Sec-8B-Reasoning `Q4_K_M` (opt-in, partial tested) | fallback: official |
| pentest | WhiteRabbitNeo-V3-7B `Q4_K_M` (community GGUF; opt-in, guard-gated, partial tested) | fallback: official |

Guard: in `official` the guard model enforces; in `unimpeded` it stays in the set and runs **advisory only**: it labels prompts and replies but blocks nothing. It is never removed silently. The Nemotron picks (automation, guard) are opt-in downloads that `serve.sh` does not start as roles yet, so today this column records the intent (`guard` key in `config/model-sets.json`); the guard mode takes effect when the guard role is wired in.

Less RAM: use `PROFILE=lowram`, reduce `MODELS_MAX`, or reduce `PARALLEL`; these preserve configured per-request context while reducing how many models or requests are resident. If a host still runs out of memory, select a smaller model. Do not assume `--fit` or the model-count cap limits host CPU RAM. Beyond `MODEL_SET`, model choice and role pinning are not tunable here (see Models and Security).

### Hardware use

`serve.sh` and `serve.ps1` set these flags on the router command line. The router copies them to every model instance. All of them are stock llama.cpp options:

| Flag | Value | Why |
|---|---|---|
| `--threads` | physical cores (Linux: unique package/core pairs in `/sys/devices/system/cpu/*/topology`; macOS: performance cores, `hw.perflevel0.physicalcpu`, else `hw.physicalcpu`; Windows: `Win32_Processor.NumberOfCores`; otherwise the logical count). On Android and arm64 Linux with big.LITTLE cores: the big cores only (see below) | Generation is mostly memory-bound, and SMT siblings share one core's execution units. The box used here has no SMT (physical = logical = 8), so this split is not measured. |
| `--threads-batch` | logical CPUs (big cores only on big.LITTLE) | Prompt processing is compute-bound and can use every hardware thread. |
| `--n-gpu-layers auto` + `--fit on` | | Offloads as many layers as fit on a usable GPU and keeps the rest on the CPU. With no GPU, llama.cpp prints a warning and runs on the CPU. |
| `--load-mode` | `auto` (mmap) | `LOAD_MODE=mlock` or `mmap+mlock` pins the weights in RAM. That fails without a large enough `RLIMIT_MEMLOCK` (common on Termux and for non-root users) and takes RAM away from other apps on 4-8 GB devices, so it is opt-in. It was not benchmarked. |
| repack | on (upstream default), `REPACK=off` adds `--no-repack` | In the table below, repack made no consistent difference for Qwen3.5-2B and was faster for LFM2.5-1.2B at 8 threads (657 vs 507 t/s prompt, 45.9 vs 39.6 t/s generation), so the upstream default stays. The repacked weights are an extra buffer (about 2.6 GB for the 4B coder with AMX), so `REPACK=off` is there for tight devices. Repack on arm64 is untested. |

Override with `THREADS=`, `THREADS_BATCH=`, `GPU_LAYERS=`, `REPACK=` and `LOAD_MODE=` (`-Threads`, `-ThreadsBatch`, `-GpuLayers`, `-Repack`, `-LoadMode` on Windows). If you have several builds, choose one with `LLAMA_SERVER=build-.../bin/llama-server` (`-LlamaServer` on Windows; the default there is `build-windows-x64\bin\Release\llama-server.exe`).

**big.LITTLE (Android, arm64 Linux).** Every thread of an op waits for the slowest one, so little cores slow the big ones down. `serve.sh` reads `/sys/devices/system/cpu/cpu*/cpu_capacity` (or `cpufreq/cpuinfo_max_freq` when the kernel does not export capacities) and counts the cores that reach at least 75% of the highest value. If fewer than 2 cores pass (a single prime core on a 3-cluster SoC such as 1+3+4), every core outside the slowest cluster is used; if that is still 1, all physical cores are. Homogeneous CPUs keep the physical-core rule. On macOS, `--threads` counts only the performance cores (`sysctl hw.perflevel0.physicalcpu`, untested), and `fetch-llama.sh` picks the arm64 build on Apple silicon even in a Terminal running under Rosetta. `sh tests/test_cpu.sh` covers the A57 (1+4+3), a 1+3+4 and a 4+4 layout with synthetic sysfs data. No device names are used.

**Android baseline: Samsung Galaxy A57.** Exynos 1680 (4 nm): 1× Cortex-A720 at 2.9 GHz, 4× Cortex-A720 at 2.6 GHz, 3× Cortex-A520 at 1.95 GHz; Xclipse 550 GPU; 8 or 12 GB LPDDR5X (sources: [GSMArena](https://www.gsmarena.com/samsung_galaxy_a57_5g-14379.php), [Notebookcheck](https://www.notebookcheck.net/Samsung-Exynos-1680-Processor-Benchmarks-and-Specs.1339461.0.html), [Samsung US](https://www.samsung.com/us/smartphones/galaxy-a57-5g/)). With the 75% rule, both frequencies of the A720 cores pass (2.6/2.9 = 90%) and the A520 cores do not (1.95/2.9 = 67%), so the expected result is `--threads 5 --threads-batch 5`. On SM-A576U the kernel reported `cpu_capacity` 358, 358, 358, 914, 914, 914, 914, 1024 and `serve.sh` used `--threads 5 --threads-batch 5`. The Xclipse 550 would need the Vulkan build (`GPU=vulkan scripts/build-termux.sh`), which is untested.

**Profiles.** The suggested per-request context is 16,384 tokens for the general and coder roles (override per host as above), 8,192 for decision, and 8,192 for EmbeddingGemma 2. Monolithic profiles use one slot per model by default. `lowram` reduces prompt-cache limits and does not keep decision resident; `moderate` permits a larger nonresident model set and keeps decision resident; `default` caps the nonresident set at two and keeps decision resident, for a router cap of three. Optional models may be unloaded as the router reaches its model-count cap. That cap does not bound CPU memory for a loaded model.

**Concurrency.** `config/models-preset.ini` turns on `cont-batching` and `kv-unified`. KV is shared among slots inside one model server process; separate model processes still have separate KV allocations. The monolithic default uses one slot per model at the full configured context. The distributed profile opts into two slots per model, each retaining the full context, and can therefore need roughly twice the KV capacity. The distributed low-memory variant uses one slot. `kv-unified` does not share KV between model processes.

| Model | parallel (monolithic / distributed) | configured per-request context |
|---|---|---|---|
| coder | 1 / 2 | 16384 suggested default; overridable per host |
| general | 1 / 2 | 16384 suggested default; overridable per host |
| decision | 1 / 2 (distributed default; lowram/moderate use 1) | 8192 |

The monolithic profile has one active slot per role. The distributed default permits two active requests per role, and continuous batching interleaves their tokens. Additional slots can increase KV memory; do not infer exact resident memory from context token counts alone because model architecture and backend affect the allocation.

**Measurements** (x86_64 cloud VM: 8 vCPU Xeon, 1 thread per core, AVX-512 + AMX, 15 GB RAM shared with other work, so expect noise; portable b11374 build; `llama-bench -r 2`, t/s):

| Model | repack | test | t=1 | t=2 | t=4 | t=6 | t=8 |
|---|---|---|---|---|---|---|---|
| Qwen3.5-2B Q4_K_M | off | pp512 | 59.3 | 115.0 | 209.7 | 255.9 | 342.9 ± 43.5 |
| Qwen3.5-2B Q4_K_M | off | tg128 | 4.31 | 8.36 | 15.42 | 21.58 | 21.02 ± 3.69 |
| Qwen3.5-2B Q4_K_M | on | pp512 | 58.7 | 114.3 | 204.2 | 299.5 | 309.5 ± 19.0 |
| Qwen3.5-2B Q4_K_M | on | tg128 | 4.72 | 8.94 | 15.37 | 16.91 | 21.28 ± 2.64 |
| LFM2.5-1.2B Q4_K_M | off | pp512 | 101.0 | 206.6 | 404.9 | 546.7 | 507.3 ± 31.6 |
| LFM2.5-1.2B Q4_K_M | off | tg128 | 7.11 | 13.88 | 27.70 | 38.59 | 39.56 |
| LFM2.5-1.2B Q4_K_M | on | pp512 | 101.5 | 208.6 | 391.9 | 506.1 | 656.6 ± 59.9 |
| LFM2.5-1.2B Q4_K_M | on | tg128 | 8.92 | 17.09 | 29.98 | 39.71 | 45.88 ± 3.75 |

Everything scales almost linearly up to 4 threads. From 6 to 8 threads the results are mixed: 8 threads won in most cells, but 6 threads beat 8 in two (Qwen3.5-2B generation without repack, 21.6 vs 21.0 t/s; LFM2.5-1.2B prompt without repack, 547 vs 507 t/s), both by less than the ± spread of the 8-thread runs. Generation for Qwen3.5-2B is level from 6 to 8 threads. With no clear gain from leaving cores idle, `--threads` stays at the physical core count. Concurrency, from `llama-batched-bench` (Qwen3.5-2B, `-c 16384 -kvu -t 8 -tb 8`, 512 prompt + 128 generated tokens per sequence):

| parallel | prompt t/s | generation t/s (aggregate) | total t/s |
|---|---|---|---|
| 1 | 290 | 18.1 | 72.5 |
| 2 | 336 | 25.0 | 96.2 |
| 4 | 324 | 55.9 | 165.4 |

Through `serve.sh` with the preset above, 4 concurrent coder requests produced 547 tokens in 14.3 s (38 tok/s aggregate, about 11.7 tok/s per stream). A single stream ran at about 17 tok/s. The coder instance peaked at 3.6 GB RSS with 4 slots, the decision instance at 0.92 GB.

### Prompt size on slow CPUs

Every tool definition is part of every prompt. With the Qwen3.5 chat template (counted with `/apply-template` and `/tokenize`):

| Tools offered | Tool section of the prompt (tokens) |
|---|---|
| 7 built-ins + 2 example MCP tools (default) | 1732 |
| 7 built-ins, MCP off | 1608 |
| `lean`: `read_file`, `write_file`, `edit_file`, `exec_shell_command` | 843 |
| `write_file`, `exec_shell_command` | 444 |

The template's fixed tool instructions take about 220 tokens. The largest definitions are `file_glob_search` (about 340 tokens) and `grep_search` (about 330); `get_info` and each example MCP tool take 30-50. Within one conversation, llama-server reuses the cached prefix, so only new tokens are processed. A new conversation with the same system prompt reuses the tool section too (18 new tokens in a test here). With a different system prompt, prompt processing restarts from the last context checkpoint, about 510 tokens before the end of the shared prefix (Qwen3.5 is a hybrid model, so its cache can only roll back to checkpoints). The first request after a start pays for the whole prompt. On an i5-7200U laptop throttled to 400 MHz, that first step took 615 s with the default tools. `TOOLS=lean` roughly halves it (estimate from the token counts; not measured on that laptop). The tool descriptions are built into llama-server and cannot be shortened by configuration.

### Tool isolation, and the host fallback

General and coder use file-backed `mmap` by default. When separate processes map the same read-only GGUF, the operating system can share its clean file pages; each process still has its own KV and runtime state. `mlock` is not needed for that sharing and can compete with the rest of the system for locked memory; set `LOAD_MODE` explicitly if pinning is desired. Decision and interpreter weights also use `mmap`. `scripts/agent.py`, `scripts/panel.py`, and the example MCP server lock their own process the same way and warn if the account is not allowed to. `start.sh` and `start.bat` run `scripts/raise.sh` or `scripts/raise.ps1` once and, after it succeeds, record `.cache/raise.stamp` so the next launch does not ask while this login still has the old limit. `RAISE=1` runs it again. `RAISE=0` skips it. `INSTALL_RAISE=1` together with `INSTALL_NO_START=1` runs only that step. Sign in again afterwards. It does not stay privileged. `scripts/raise.sh --chroot` is the only setuid install, and the normal launch does not pass `--chroot`: `/usr/local/libexec/code-bootstraps-llama/chroot-drop` becomes the invoking user before it runs the command. `scripts/recover.py` watches the router and loads general or coder again when that child dies with a non-zero status. A clean stop is left alone. Three deaths of the same model inside two minutes stop the retries.

`TOOLS_RUNTIME=auto` (the default) checks for a working `podman`, then `docker`. If it finds one, it starts a container from `TOOLS_IMAGE`, mounts `WORKDIR` at `/work`, and passes `--tools-runtime <engine>-container:<id>`. Before the server starts, `serve.sh` checks from cwd `/` that `podman exec -w /work` can see `/` and `/work`. If that check fails, the server does not start and does not fall back to the host. `serve.sh` writes `.cache/tools.json`. `scripts/agent.py` sends `x-tool-cwd` from that file when `--cwd` is omitted, so an empty `CWD` is not the same as "no directory". A relative `--cwd` is joined under `/work`. A host path outside the mount is refused. To edit this repository, start with `WORKDIR="$PWD" scripts/serve.sh` and restart after changing it. The tools only see the mounted directory. `TOOLS=full` and `TOOLS=auto` use the same container; `auto` becomes `lean` only on the `lowram` profile.

**If neither podman nor docker works (the usual case on Termux and on many laptops), the tools run on the host** with the permissions of the user running the server. The model can then read, write and run anything that account can. Paths are resolved against `WORKDIR`, but absolute paths are not confined to it. `serve.sh` prints a short note when this happens (`TOOLS=lean` offers fewer tools). To turn the tools off, use `TOOLS="" MCP_CONFIG=""`. To pick a runtime yourself, set `TOOLS_RUNTIME` to `host`, `podman:<image>`, `docker:<image>`, `podman-container:<id>`, `docker-container:<id>` or `ssh:<target>`.

### Languages

The default is **native**: the coder and general models work in the user's language directly, with no extra model and no translation. Nothing changes for English. The swap and interpret modes are opt-in. Tested on x86_64 CPU only (llama.cpp b11374).

**Locale and detection.** `serve.sh` reads `LOCALE` (default `auto`): `getprop persist.sys.locale` on Android/Termux, `defaults read -g AppleLocale` on macOS, otherwise `LC_ALL` / `LC_MESSAGES` / `LANG` (`C` and `POSIX` count as English). `serve.ps1` uses `Get-Culture` (`-Locale` overrides). Only the primary code is used (`ja_JP.UTF-8` → `ja`). `agent.py` detects each prompt's language from its Unicode script and common words, and falls back to the system locale when that gives no clue (Latin letters with a non-Latin-script locale count as English; kanji-only text with a Japanese locale counts as Japanese). An English prompt gets no language handling.

**Modes** (`LANGUAGE_MODE`, `serve.ps1 -LanguageMode`):

| Mode | What happens | Extra download / RAM |
|---|---|---|
| `native` (default) | no model changes; `agent.py` asks the coder to answer in the user's language | none |
| `swap` | the `general` role is replaced by a language-native model from the `[locale.<lang>.general]` section of `config/models-preset.ini` (the coder too with `SWAP_CODER=1`, not recommended, see below) | `fetch-models.sh --locale <lang>`; the model takes the role's place |
| `interpret` | opt-in: an extra `language` model translates each non-English prompt to English for the coder and the answer back | `fetch-models.sh --language`; HY-MT1.5-1.8B, about 2.6 GB more RSS |
| `off` | no language handling; forced for any English locale | none |

> **HY-MT1.5-1.8B license:** the interpreter is under the Tencent HY Community License Agreement. It is **not licensed for use in the European Union, the United Kingdom or South Korea**, and use above **100 million monthly active users** needs additional terms from Tencent. `fetch-models.sh` downloads it only with `--language` (and prints this notice); nothing selects it by default. `--language-small` (Qwen3.5-0.8B, Apache-2.0) is the license-safe but weaker interpreter.

`serve.sh` writes the result into `.cache/models-preset.effective.ini` and `.cache/language.json`, which `agent.py` reads (`--language-mode` overrides it). In interpret mode, code spans and fenced blocks are replaced by placeholders before translation and restored byte for byte, and any paragraph whose placeholders get lost stays in English (marked) instead of risking changed code.

```sh
scripts/serve.sh                                                   # native (default), nothing extra
scripts/fetch-models.sh --locale ja && LOCALE=ja LANGUAGE_MODE=swap scripts/serve.sh
scripts/fetch-models.sh --language  && LOCALE=ja LANGUAGE_MODE=interpret scripts/serve.sh   # license above
python3 scripts/agent.py --localize docs/guide.md --to ja > docs/guide.ja.md   # needs the interpreter
```

To add a locale, add a manifest entry with `"pick": "locale-<lang>"` and `"dir": "models-optional/locale/<lang>"`, and a `[locale.<lang>.general]` section with its `model =` path and sampling.

#### Swap vs interpret for Japanese (measured)

Two agent tasks written in Japanese (create and run `hello.py`; write and test `total(xs)` in `calc.py`), 3 repetitions each per configuration in the main run (6 runs) plus an earlier run of the same harness (6 more), through `serve.sh` and `agent.py --yes`, host tool runtime, 8 threads, x86_64 CPU. "Done" means the file in the work directory gives the expected output afterwards. Peak RSS is the sum over the router and all its model instances.

| Configuration | Coder model | Done | Tool calls | Median time per task | Coder gen tok/s | Peak RSS |
|---|---|---|---|---|---|---|
| `swap`, `SWAP_CODER=1` | Qwen3.5-0.8B-Japanese-SFT-v2 | **0/12** | **0** | 5.7 s (no work done) | 26.5 | 1.7 GB |
| `swap` (general only) | Qwen3.5-2B, prompt in Japanese, "reply in Japanese" | 12/12 | 2-5 per task | 15.1 s | 18.9 | 3.4 GB |
| `interpret` | Qwen3.5-2B, prompt via HY-MT1.5-1.8B | 10/12 | 2-7 per task | 26.8 s | 17.9 | 6.1 GB |
| no language handling (control; `native` adds only the reply instruction, as in the swap row) | Qwen3.5-2B, prompt in Japanese | 12/12 | 2-8 per task | 16.9 s | 18.0 | 3.5 GB |

- **The Japanese model does not handle the coder's tool calls.** Its chat template declares tool support, but in every agent run it answered with a code block instead of calling a tool. A direct probe (2 tools, 5 seeds each) gave 0/10 tool calls for a Japanese request with `tool_choice` `auto` or `required`, and 3/10 for an English request, all malformed (template tags leaked into the arguments). So `SWAP_CODER=1` is not recommended; `serve.sh` warns when it is set.
- **Qwen3.5-2B already works in Japanese.** With the prompt in Japanese it finished every task and answered in Japanese, with or without the "reply in Japanese" instruction, so swapping only the `general` role costs the coder nothing. This is why `native` is the default.
- **Interpret was worse for Japanese**: slower (two translations per task), 2.6 GB more RAM, and less reliable. HY-MT turned 「`hello.py` を作成して」 into "create a translation for `hello.py`" in 3 of 9 inbound translations of that prompt, and the 2 failed runs followed from that. With greedy decoding the output still varied between runs. In an earlier version, which translated the whole answer in one piece, 4 of 6 answers came back in English because placeholders were lost; the paragraph-wise version above lost one paragraph in 6 answers.
- **General role, Japanese** (4 questions, one sample each, judged by hand): neither model is good. LFM2.5-1.2B (current general): 2/4 acceptable (capital with reason, 3 rainy-day ideas), 43 tok/s, 1.6 GB peak. The Japanese model, at its card's sampling (temp 1.0): 1/4 (correct capital, but invented reasons); at temp 0.3: 2/4, again with an invented "fact"; 34-39 tok/s, 1.5 GB peak. Both failed on 猫に小判 and the polite-form rewrite. Qwen3.5-2B (coder, thinking off): 1/4, 14-20 tok/s. At this size there is no clear quality gain from the swap; the gain is fluent Japanese at the same memory.
- One `interpret` run was OOM-killed: the coder ran `grep_search` over the parent of the work directory (27 GB, models included) and the router grew to 9.7 GB. `agent.py` now refuses file-tool paths outside `--cwd` (`--allow-outside` to permit); `exec_shell_command` is still not confined, use the container runtime for that.

#### Interpreter models (translation test)

8 requests (es, zh, hi, ar, ja, pt-BR, de, ru) with `code` spans, plus an English agent reply translated into each, greedy decoding, x86_64 CPU, 8 threads. "Adj chrF" is the chrF of the round trip, counted as 0 when the forward output is in the wrong language (a model that doesn't translate otherwise scores 100). "Code kept" means the backticked span appears byte-exact in the translation.

| Model (Q4_K_M unless noted) | Size | License | Adj chrF to English | Adj chrF from English | Code kept | Gen tok/s |
|---|---|---|---|---|---|---|
| **HY-MT1.5-1.8B** (system prompt) | 1.13 GB | Tencent HY Community: **not valid in the EU, UK and South Korea** | 78.8 | 80.7 | 93/95 | 23 |
| Qwen3.5-2B (current coder) | 1.28 GB | Apache-2.0 | 56.3 (left ja and de untranslated) | 79.3 | 95/95 | 18 |
| LFM2.5-1.2B (current general) | 0.73 GB | lfm1.0 | 59.8 | 70.1 (paraphrases) | 87/95 | 44 |
| Qwen3.5-0.8B (with placeholders) | 0.53 GB | Apache-2.0 | 48.9 | 64.3 | 73/95 | 36 |
| gemma-3-1b-it | 0.81 GB | Gemma | 51.6 | 40.4 | 78/95 | 36 |
| granite-4.0-h-1b | 0.90 GB | Apache-2.0 | 13.4 | 74.1 | 66/95 | 27 |
| tiny-aya-global q4_0 | 2.03 GB | CC-BY-NC-4.0 | 6.3 | 42.6 | 58/95 | 16 |
| Qwen3.5-0.8B-Japanese-SFT-v2 | 0.53 GB | Apache-2.0 | 8.4 | 0.0 | 41/95 | 36 |

HY-MT is the best interpreter we tested, but **its license excludes the EU, the UK and South Korea** (and adds terms above 100M monthly users), so `--language` must not be the default. `--language-small` (Qwen3.5-0.8B, Apache-2.0) is the license-safe fallback, at clearly lower quality. The Japanese SFT model is not a translator: it answered or wrote code instead.

**Language detection.** Asking the decision model (Laya, `/v1/systemone`) to pick the language got 3/20 right (2-6/20 with other option wordings), so it is not used. The built-in heuristic (Unicode script, then function words for Latin scripts) got 20/20 on the same items, but its word lists were written while looking at them; on 16 items written afterwards it got 14/16 (French read as Spanish once; one-word "listo" gave no answer, which falls back to the locale).

**Not tested:** Windows, macOS, locale swap on Termux, GPU backends, the container tool runtime with these modes, locales other than Japanese for swap, larger Japanese models.

### Security

The router passes its own command-line flags to every model instance it starts, and the instances listen on random 127.0.0.1 ports. `serve.sh` and `serve.ps1` therefore:
- pass the API key as `LLAMA_API_KEY` in the environment instead of `--api-key-file`. The instances inherit it, so they answer 401 to anything without the key (except `/health`). The router forwards the client's `Authorization` header, so requests through the router still work.
- give the tools and MCP config to the router only, through `LLAMA_ARG_*` environment variables. The pinned fork does not yet isolate these settings from child processes; therefore `serve.sh` / `serve.ps1` turn tools and MCP off with a warning unless the binary has the `router-child-no-tools` marker. The preset has no `tools` key on purpose: the old `tools = get_info` workaround injected `get_info` into every model's prompt.
- clear every inherited `LLAMA_ARG_*` and `LLAMA_API_KEY` variable (for example `LLAMA_ARG_MCP_SERVERS_JSON`, `LLAMA_ARG_AGENT`, `LLAMA_ARG_UI_MCP_PROXY`), plus `LLAMA_APP_CMD`, `LLAMA_SERVER_ROUTER_PORT`, `LLAMA_SERVER_CHILD_MODE`, `LLAMA_SERVER_SLOTS_DEBUG`, `LLAMA_TRACE`, `HF_ENDPOINT` and `MODEL_ENDPOINT`, and set only their own.
- refuse extra arguments that would widen what the model can do (`--tools`, `--tools-runtime`, `-ag`/`--agent`, `--mcp-*`, `--ui-mcp-proxy`/`--webui-mcp-proxy`, `--api-key`, `--api-key-file`, `--rpc`), because the router overlays extra flags on every preset, flags that would break the ready check (`--host`, `--port`, `--reuse-port`: use `HOST=` / `PORT=`, `-BindHost` / `-Port` on Windows; `--log-file`, `--log-disable`, `-lv`/`--verbosity`/`--log-verbosity`: `serve` reads the server's log, `.cache/server.log`), and arguments that pick, download or attach a model or point at model or file locations: `-m`/`--model`, `-mu`/`--model-url`, `-dr`/`--docker-repo`, `-hf`/`-hfr`/`--hf-repo`, `-hff`/`--hf-file`, the draft variants (`-hfd`, `-hfrd`, `--hf-repo-draft`, `-md`, `--model-draft`, `--spec-draft-model`, `--spec-draft-hf`), `--models-dir`, `--models-preset`, `--lora*`, `--control-vector*`, `-mm`/`--mmproj`, `-mmu`/`--mmproj-url`, `-a`/`--alias`, `--path`, `--media-path` and the built-in model presets (`--fim-*`, `--gpt-oss-*`, `--vision-*`, `--embd-*-default`). Matching ignores case and treats `_` as `-` (`--API_KEY`, `--Hf_Repo`, `--model=x`). Other flags are allowed and apply to every role (see Run); `serve` says so when it gets any.
- pin every role to one file in the preset and pass no `--models-dir` (see Models), and point `LLAMA_CACHE` at a new, empty directory on every start (`.cache/llama-cache.<pid>.<random>`, deleted when `serve` stops; older ones from a crashed start and a legacy `.cache/llama-cache` are deleted first, a symlink or junction only as the link): the router always adds the GGUFs of the Hugging Face cache (`~/.cache/huggingface/hub`, `%USERPROFILE%\.cache\huggingface\hub`, or `HF_HUB_CACHE` / `HF_HOME`) to its model list, with no flag to turn that off, and `LLAMA_CACHE` takes precedence over all of those (`common/hf-cache.cpp`). Without this, a model downloaded earlier with `llama-server -hf` showed up in the web UI's model list (Windows test), and (round-5 review) a Hugging Face-layout model placed in a reused `.cache/llama-cache` was listed and loaded with `--hf-repo`, without a sha256 check. `serve` also sets `LLAMA_ARG_OFFLINE=1` and `MODEL_ENDPOINT=https://offline.invalid/` (a name that never resolves), so the router cannot download a model at run time either: a model requested through `POST /models` or the UI's model picker that is not in the preset is not fetched (tested: without offline mode, `bartowski/SmolLM2-135M-Instruct-GGUF:Q2_K` was downloaded into the cache; with it, the router's own check of the request still queried Hugging Face and wrote the repository's `refs/main`, because that check ignores offline mode in b11374; with the endpoint as well, nothing). `tests/test_serve_ready.sh` and the model-selection matrix cover a populated, stale and symlinked cache. **`GET /models?reload=1` is not supported:** a reload makes the router scan `LLAMA_CACHE` again, so a Hugging Face-layout model written into the per-start directory while the server runs would then be listed (`[cache]`) and could be loaded without a sha256 check (found on Windows; it needs write access to `.cache\` as your user and the API key). Restart `serve` instead of reloading.
- start `llama-server` in its own process group and forward exactly one signal on Ctrl-C or `kill`, so it shuts down cleanly. A `serve.sh` started in the background by a non-interactive shell (`./scripts/serve.sh &` in a script) ignores SIGINT, as all background jobs there do; stop it with `kill -TERM <pid>`. Once its own server answers, `serve.sh` prints `serve.sh: listening on http://HOST:PORT` and writes `.cache/serve.ready` (`<port> <pid>`). "Its own" is required on every platform as: the server it started (still running) wrote its own `listening on http://HOST:PORT` line to `.cache/server.log` (always passed as `--log-file`; the old log is deleted before the start), and `/health` answers. Where sockets are visible, the process listening on the port must also be that server: `ss -ltnp` shows its pid (Linux), else `lsof -a -p <pid> -iTCP:<port> -sTCP:LISTEN` (macOS); `serve.ps1` checks that the `Get-NetTCPConnection` owner is the `llama-server.exe` it started (compared by volume and file index, so a `subst` drive or junction path matches). On Android 10 and later apps cannot see sockets at all (SELinux denies `/proc/net/tcp*` and sock_diag, so `ss`, `lsof` and reading `/proc/net` show nothing), so there the log line is what tells its own server from another program on the port: the round-5 review showed that "pid alive + `/health`" alone was fooled by a decoy on the port while a slow `llama-server` was still starting (it then failed to bind); `tests/test_serve_ready.sh` reproduces that. If another program answers on the port, `serve.sh` says so and no ready file is written. The launchers' UI helper waits for that file and does not send the API key anywhere to find out. `start.sh` takes a port as busy unless `curl telnet://127.0.0.1:<port>` gets "connection refused".

The default tools image is pinned by digest (`python:3.12-slim@sha256:dddfd7e0…`, the multi-arch index as of 2026-10-03); set `TOOLS_IMAGE` to change it.

`scripts/agent.py` asks before running any tool that is not a read-only built-in (`type` `server` with `permissions.write` false in the server's `/tools` list, e.g. `read_file`, `file_glob_search`, `grep_search`, `get_info`), so write tools and all MCP tools need a confirmation unless `--yes`; with stdin closed the answer is no. It decides this from the server's full tool list, not from the `--tools` subset, and it rejects a call to a tool it did not offer. It refuses to send the API key over plain `http://` to a host that is not loopback. It also refuses file-tool paths (`path`, `file_path`, ...) that resolve outside `--cwd`, unless `--allow-outside`; this keeps the model in the project but is not a sandbox, since `exec_shell_command` can reach anything the account can (use the container runtime).

## License

MIT, see `LICENSE`. llama.cpp is MIT-licensed by the ggml authors, see `NOTICE`. Each model has its own license, listed in `config/models-manifest.json`. The graph around this checkout is Light-ware and lives in [feeldznutts](https://github.com/brianreborn/feeldznutts).

## Issues

A search of this repository misses the other trackers. The full list is at the end of the [FEELDZNUTTS README](https://github.com/brianreborn/feeldznutts#issues).

Still open on this checkout: a live `/remote` with Claude or Codex ([#1](https://github.com/brianreborn/code-bootstraps-llama.cpp/issues/1)), the advisor limits ([#2](https://github.com/brianreborn/code-bootstraps-llama.cpp/issues/2), [#3](https://github.com/brianreborn/code-bootstraps-llama.cpp/issues/3), [#4](https://github.com/brianreborn/code-bootstraps-llama.cpp/issues/4)), keeping route available ([#9](https://github.com/brianreborn/code-bootstraps-llama.cpp/issues/9)), the other operating systems ([#11](https://github.com/brianreborn/code-bootstraps-llama.cpp/issues/11)), launch time ([#12](https://github.com/brianreborn/code-bootstraps-llama.cpp/issues/12)), the Android leftovers ([#13](https://github.com/brianreborn/code-bootstraps-llama.cpp/issues/13)), and `install.ps1` never having been run ([#14](https://github.com/brianreborn/code-bootstraps-llama.cpp/issues/14)).

## GeForce 8600 GT

The FreeBSD 15 build of the NVIDIA 340.108 kernel module, including the `kmem_alloc_contig` argument fix, is `Projects/cuda-8600gt/freebsd15-kmod.patch` in [brianreborn/angel-freebsd](https://github.com/brianreborn/angel-freebsd/blob/master/Projects/cuda-8600gt/freebsd15-kmod.patch). familia's angel decision node uses that module with the sm11 backend.

