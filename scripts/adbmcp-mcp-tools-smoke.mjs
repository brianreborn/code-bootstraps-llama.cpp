#!/usr/bin/env node
/**
 * Stdio MCP smoke for @yhuangsh/adbmcp: list_devices, get_device_info, shell, list_packages.
 * Env: same as adbmcp-mcp.json (ADB_PATH, ADBMCP_ALLOWED_DEVICES, ADBMCP_SHELL_ALLOWED_PREFIXES).
 */
import { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { StdioClientTransport } from "@modelcontextprotocol/sdk/client/stdio.js";
import { spawn } from "node:child_process";
const PKG = process.env.ANDROID_PACKAGE || "com.thinkoff.tensorfold.lab";
const npx = process.env.NPX_PATH || "npx";

function die(msg) {
  console.error(`adbmcp-smoke: FAIL — ${msg}`);
  process.exit(1);
}
function ok(msg) {
  console.log(`adbmcp-smoke: OK — ${msg}`);
}

const transport = new StdioClientTransport({
  command: npx,
  args: ["-y", "@yhuangsh/adbmcp@0.8.0"],
  env: { ...process.env },
  stderr: "pipe",
});

const client = new Client({ name: "adbmcp-smoke", version: "1.0.0" });
await client.connect(transport);

const tools = await client.listTools();
const names = new Set(tools.tools.map((t) => t.name));
for (const need of ["list_devices", "get_device_info", "shell", "list_packages"]) {
  if (!names.has(need)) die(`tool missing: ${need}`);
}
ok(`tools listed (${tools.tools.length} total)`);

const devRes = await client.callTool({ name: "list_devices", arguments: {} });
const devText = String(devRes.content?.[0]?.text ?? "");
if (!/device\b/i.test(devText)) die(`list_devices: ${devText.slice(0, 200)}`);
ok("list_devices");

const infoRes = await client.callTool({ name: "get_device_info", arguments: {} });
const infoText = String(infoRes.content?.[0]?.text ?? "");
if (!/android_version|model/i.test(infoText)) die(`get_device_info: ${infoText.slice(0, 200)}`);
ok("get_device_info");

const propRes = await client.callTool({
  name: "shell",
  arguments: { command: "getprop ro.product.model" },
});
const propText = String(propRes.content?.[0]?.text ?? "");
if (propText.trim().length < 2) die(`shell getprop: ${propText.slice(0, 200)}`);
ok("shell getprop ro.product.model");

const runAsRes = await client.callTool({
  name: "shell",
  arguments: { command: `run-as ${PKG} id` },
});
const runAsText = String(runAsRes.content?.[0]?.text ?? "");
if (!/uid=/.test(runAsText)) die(`shell run-as: ${runAsText.slice(0, 200)}`);
ok(`shell run-as ${PKG}`);

const dsRes = await client.callTool({
  name: "shell",
  arguments: { command: `dumpsys package ${PKG} | head -5` },
});
const dsText = String(dsRes.content?.[0]?.text ?? "");
if (!dsText.includes(PKG)) die(`shell dumpsys package: ${dsText.slice(0, 200)}`);
ok(`shell dumpsys package ${PKG}`);

const pkgRes = await client.callTool({
  name: "list_packages",
  arguments: { filter: "thinkoff.tensorfold" },
});
const pkgText = String(pkgRes.content?.[0]?.text ?? "");
if (!pkgText.includes(PKG)) die(`list_packages filter: ${pkgText.slice(0, 200)}`);
ok("list_packages (tensorfold filter)");

const blockRes = await client.callTool({ name: "shell", arguments: { command: "reboot" } }).catch((e) => ({
  isError: true,
  content: [{ text: String(e) }],
}));
const blockText = String(blockRes.content?.[0]?.text ?? "");
if (!/refused|blocked|guardrail|not allowed|denied/i.test(blockText)) {
  die(`expected reboot blocked, got: ${blockText.slice(0, 200)}`);
}
ok("shell guardrail blocks reboot");

await client.close();
console.log("adbmcp-smoke: PASS");
process.exit(0);