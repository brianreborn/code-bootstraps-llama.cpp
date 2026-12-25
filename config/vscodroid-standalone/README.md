# VSCodroid standalone test

This folder is a small on-device project. It does not use Tensorfold chat, and it does not expose adb as an MCP tool.

adb may copy this folder onto the phone and start VSCodroid. After that, the test is inside the app.

## Open in VSCodroid

Files copied with adb are saved by another app. Typing `/sdcard/Documents/vscodroid-standalone` under **In the app's storage** can show the folder and hide those files unless VSCodroid has All files access.

1. Launch **VSCodroid**.
2. **File → Open Folder**. Choose **On the device**.
3. Pick `Documents/vscodroid-standalone` and allow access. Android grants one folder at a time; do not pick the top of storage or `Documents` itself if the picker refuses.
4. Trust the folder if asked.
5. Terminal: `python3 hello.py` — expect `vscodroid-standalone: hello from python3`.
6. MCP: workspace file `.vscode/mcp.json` uses the standard VS Code `servers` shape and starts bundled `python3` on `mcp_echo.py`.
7. Command Palette: **MCP: List Servers**, start `standalone` if needed, then call `echo` or `ping`. Copilot Chat can use the same tools after it is installed from Toolchains.

The MCP server is stdlib-only so it runs on the phone with bundled Python. Host adbmcp and zword stay on the USB machine and are not part of this test.
