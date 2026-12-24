# zword MCP CORS for IDE agents (llama-ui, Grok, extensions)

zword HTTP MCP accepts **only exact** `--cors-origin` values (no wildcards). Browser-based agents send a cross-origin `Origin` when the MCP URL is not the same host/port as the UI page.

## Agents and origins

| Agent | Page origin (typical) | zword setting |
|-------|----------------------|---------------|
| **llama-ui** (`npx @ggml-org/llama-chat`, default `--port 3000`) | `http://127.0.0.1:3000`, `http://localhost:3000` | Add both `--cors-origin` values (installer: `ZWORD_CORS_LLAMA_UI=1`, default). |
| **llama-ui dev** (Vite/SvelteKit) | Often `http://localhost:5173` / `5180` | Set `ZWORD_CORS_LLAMA_UI_PORTS=5173,5180` or `ZWORD_CORS_ORIGINS=…` on `zword-installer.sh`. |
| **Grok Build** (`grok mcp` HTTP) | Usually **no** `Origin` (native client) | CORS not required; loopback + bearer token. |
| **Cursor / extensions** | `chrome-extension://…` or `moz-extension://…` | Append exact ID via `ZWORD_CORS_ORIGINS`. |

## llama-ui: direct MCP vs cors-proxy

1. **Direct** — MCP server URL `http://127.0.0.1:8765/mcp` in llama-ui settings. The browser preflights to zword; **zword must list the UI origin** (table above).

2. **Via llama-server** — Enable **useProxy** in llama-ui MCP settings when `cors_proxy_enabled` is on (`/props`). The browser talks only to llama-server's `/cors-proxy`; zword often sees **no** browser `Origin`. You still need llama-server `--cors-origins` for the UI page; zword CORS may be unnecessary for that path.

If direct MCP fails in the browser but `curl` works, add the missing origin to zword and restart `zword-mcp-listen`. If the origin is legitimate but awkward to maintain, fix **upstream zword** (`brianreborn/zword`) or use the llama-server proxy path.

## Installer

```sh
# Defaults: loopback zword port + localhost + llama-ui :3000 (+ dev ports 5173,5180)
sh scripts/zword-installer.sh

# Extra origins (comma-separated, exact match)
ZWORD_CORS_ORIGINS='chrome-extension://YOUR_ID' sh scripts/zword-installer.sh

# Disable llama-ui preset
ZWORD_CORS_LLAMA_UI=0 sh scripts/zword-installer.sh
```

Env: `ZWORD_MCP_PORT`, `ZWORD_CORS_LLAMA_UI_PORTS` (comma ports to expand as `http://127.0.0.1:PORT` and `http://localhost:PORT`).

See also `docs/adbmcp-security.md` (adb MCP is stdio; separate from zword CORS).