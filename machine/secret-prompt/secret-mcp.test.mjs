import test from "node:test";
import assert from "node:assert/strict";
import { spawn, spawnSync } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import readline from "node:readline";
import { PassThrough } from "node:stream";
import { fileURLToPath } from "node:url";

import {
  DEFAULT_TTL_MS,
  createMcpServer,
  sweepExpiredFiles,
} from "./secret-mcp.mjs";

function makeTempDir(t) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "secret-mcp-test-"));
  t.after(() => {
    fs.rmSync(dir, { recursive: true, force: true });
  });
  return dir;
}

function writeExecutableNodeStub(dir, name, jsBody) {
  const jsPath = path.join(dir, `${name}.mjs`);
  const shPath = path.join(dir, name);
  fs.writeFileSync(jsPath, jsBody, { mode: 0o600 });
  const wrapper = `#!/bin/sh\nexec "${process.execPath}" "${jsPath}" "$@"\n`;
  fs.writeFileSync(shPath, wrapper, { mode: 0o700 });
  return shPath;
}

function writeSleepingStub(dir, name, pidFile) {
  const shPath = path.join(dir, name);
  const script = [
    "#!/bin/sh",
    `printf '%s\\n' "$$" > ${JSON.stringify(pidFile)}`,
    "exec sleep 30",
    "",
  ].join("\n");
  fs.writeFileSync(shPath, script, { mode: 0o700 });
  return shPath;
}

function startTestClient(t, options = {}) {
  const input = new PassThrough();
  const output = new PassThrough();
  const server = createMcpServer({
    input,
    output,
    ...options,
  });
  server.start();

  const pending = new Map();
  const lines = [];
  const rl = readline.createInterface({ input: output, crlfDelay: Infinity });
  rl.on("line", (line) => {
    if (!line.trim()) return;
    lines.push(line);
    const parsed = JSON.parse(line);
    if (parsed.id !== undefined && pending.has(parsed.id)) {
      const resolve = pending.get(parsed.id);
      pending.delete(parsed.id);
      resolve({ raw: line, message: parsed });
    }
  });

  let nextId = 1;

  t.after(() => {
    rl.close();
    server.close();
    if (!input.destroyed) input.end();
  });

  return {
    input,
    output,
    server,
    lines,
    request(method, params, explicitId) {
      const id = explicitId ?? nextId++;
      return new Promise((resolve) => {
        pending.set(id, resolve);
        input.write(JSON.stringify({ jsonrpc: "2.0", id, method, params }) + "\n");
      });
    },
    notify(method, params) {
      input.write(JSON.stringify({ jsonrpc: "2.0", method, params }) + "\n");
    },
  };
}

function isPidAlive(pid) {
  if (!Number.isInteger(pid) || pid <= 0) return false;
  try {
    process.kill(pid, 0);
    return true;
  } catch (err) {
    return err.code === "EPERM";
  }
}

async function waitForFile(filePath, timeoutMs = 3000) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    if (fs.existsSync(filePath)) {
      const content = fs.readFileSync(filePath, "utf8").trim();
      if (content.length > 0) return content;
    }
    await new Promise((r) => setTimeout(r, 15));
  }
  throw new Error(`Timed out waiting for marker file: ${filePath}`);
}

async function waitForPidDead(pid, timeoutMs = 2000) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    if (!isPidAlive(pid)) return;
    await new Promise((r) => setTimeout(r, 15));
  }
  assert.equal(isPidAlive(pid), false, `Expected PID ${pid} to terminate within ${timeoutMs}ms`);
}

test("handshake_and_tools_list", async (t) => {
  const tmpDir = makeTempDir(t);
  const client = startTestClient(t, {
    uiBin: path.join(tmpDir, "unused-ui"),
    filesDir: path.join(tmpDir, "files"),
  });

  const init = await client.request("initialize", {
    protocolVersion: "2025-03-26",
    capabilities: {},
    clientInfo: { name: "test-harness", version: "1.0.0" },
  });
  assert.equal(init.message.result.protocolVersion, "2025-03-26");
  assert.equal(typeof init.message.result.capabilities.tools, "object");
  assert.equal(init.message.result.serverInfo.name, "secret-prompt");

  client.notify("notifications/initialized", {});
  const ping = await client.request("ping", {});
  assert.deepEqual(ping.message.result, {});

  const list = await client.request("tools/list", {});
  assert.equal(list.message.result.tools.length, 1);
  const tool = list.message.result.tools[0];
  assert.equal(tool.name, "request_secret");
  assert.equal(typeof tool.description, "string");
  assert.ok(tool.description.length > 0);

  const props = tool.inputSchema.properties;
  for (const key of ["label", "reason", "placeholder", "url", "fields", "value", "timeoutMs"]) {
    assert.ok(key in props, `Missing schema property: ${key}`);
  }
  assert.deepEqual(tool.inputSchema.required, ["label", "reason"]);
});

test("single_field_save_writes_0600_and_hides_value", async (t) => {
  const tmpDir = makeTempDir(t);
  const filesDir = path.join(tmpDir, "files");
  const capturePath = path.join(tmpDir, "capture.json");

  const uiBin = writeExecutableNodeStub(
    tmpDir,
    "ui-single",
    `import fs from "node:fs";
const chunks = [];
for await (const c of process.stdin) chunks.push(c);
const stdinJson = JSON.parse(Buffer.concat(chunks).toString("utf8"));
fs.writeFileSync(${JSON.stringify(capturePath)}, JSON.stringify({
  argv: process.argv.slice(2),
  stdin: stdinJson,
}));
process.stdout.write(JSON.stringify({ action: "save", value: "demo-val-1" }) + "\\n");
`
  );

  const client = startTestClient(t, { uiBin, filesDir });
  const res = await client.request("tools/call", {
    name: "request_secret",
    arguments: {
      label: "Staging Token",
      reason: "Authenticate staging smoke call",
      placeholder: "Paste value",
      url: "https://example.com/tokens",
    },
  });

  assert.equal(Boolean(res.message.result.isError), false);
  assert.equal(res.raw.includes("demo-val-1"), false);

  const payload = JSON.parse(res.message.result.content[0].text);
  assert.equal(payload.status, "saved");
  assert.equal(payload.expiresInHours, 24);
  assert.equal(typeof payload.usageHint, "string");
  assert.ok(payload.usageHint.length > 0);
  assert.equal(path.dirname(payload.file), filesDir);
  assert.match(path.basename(payload.file), /^[0-9a-f]{32}$/);

  assert.equal(fs.statSync(filesDir).mode & 0o777, 0o700);
  assert.equal(fs.statSync(payload.file).mode & 0o777, 0o600);
  assert.equal(fs.readFileSync(payload.file, "utf8"), "demo-val-1");

  const captured = JSON.parse(fs.readFileSync(capturePath, "utf8"));
  assert.deepEqual(captured.argv, []);
  assert.deepEqual(captured.stdin, {
    label: "Staging Token",
    reason: "Authenticate staging smoke call",
    placeholder: "Paste value",
    url: "https://example.com/tokens",
  });
});

test("multi_field_save_writes_separate_0600_files", async (t) => {
  const tmpDir = makeTempDir(t);
  const filesDir = path.join(tmpDir, "files");
  const capturePath = path.join(tmpDir, "capture.json");

  const uiBin = writeExecutableNodeStub(
    tmpDir,
    "ui-multi",
    `import fs from "node:fs";
const chunks = [];
for await (const c of process.stdin) chunks.push(c);
const stdinJson = JSON.parse(Buffer.concat(chunks).toString("utf8"));
fs.writeFileSync(${JSON.stringify(capturePath)}, JSON.stringify(stdinJson));
process.stdout.write(JSON.stringify({
  action: "save",
  values: { email: "a@b.co", pass: "demo-val-2" },
}) + "\\n");
`
  );

  const client = startTestClient(t, { uiBin, filesDir });
  const res = await client.request("tools/call", {
    name: "request_secret",
    arguments: {
      label: "Service Login",
      reason: "Authenticate CLI",
      fields: [
        { name: "email", label: "Email", secret: false },
        { name: "pass", label: "Pass" },
      ],
    },
  });

  assert.equal(Boolean(res.message.result.isError), false);
  assert.equal(res.raw.includes("a@b.co"), false);
  assert.equal(res.raw.includes("demo-val-2"), false);

  const payload = JSON.parse(res.message.result.content[0].text);
  assert.equal(payload.status, "saved");
  assert.equal(payload.expiresInHours, 24);
  assert.equal(typeof payload.usageHint, "string");
  assert.equal(typeof payload.files.email, "string");
  assert.equal(typeof payload.files.pass, "string");
  assert.notEqual(payload.files.email, payload.files.pass);

  assert.equal(fs.statSync(payload.files.email).mode & 0o777, 0o600);
  assert.equal(fs.statSync(payload.files.pass).mode & 0o777, 0o600);
  assert.equal(fs.readFileSync(payload.files.email, "utf8"), "a@b.co");
  assert.equal(fs.readFileSync(payload.files.pass, "utf8"), "demo-val-2");

  const captured = JSON.parse(fs.readFileSync(capturePath, "utf8"));
  assert.deepEqual(captured.fields, [
    { name: "email", label: "Email", secret: false },
    { name: "pass", label: "Pass", secret: true },
  ]);
});

test("value_quarantine_mode_skips_ui", async (t) => {
  const tmpDir = makeTempDir(t);
  const filesDir = path.join(tmpDir, "files");
  const client = startTestClient(t, {
    uiBin: path.join(tmpDir, "does-not-exist-ui"),
    filesDir,
  });

  const res = await client.request("tools/call", {
    name: "request_secret",
    arguments: {
      label: "Pasted Value",
      reason: "Quarantine into 0600 file",
      value: "demo-val-3",
    },
  });

  assert.equal(Boolean(res.message.result.isError), false);
  assert.equal(res.raw.includes("demo-val-3"), false);

  const payload = JSON.parse(res.message.result.content[0].text);
  assert.equal(payload.status, "saved");
  assert.equal(payload.expiresInHours, 24);
  assert.equal(fs.statSync(payload.file).mode & 0o777, 0o600);
  assert.equal(fs.readFileSync(payload.file, "utf8"), "demo-val-3");
});

test("decline_returns_note_without_files", async (t) => {
  const tmpDir = makeTempDir(t);
  const filesDir = path.join(tmpDir, "files");
  const uiBin = writeExecutableNodeStub(
    tmpDir,
    "ui-decline",
    `process.stdin.resume();
process.stdout.write(JSON.stringify({ action: "decline" }) + "\\n");
`
  );

  const client = startTestClient(t, { uiBin, filesDir });
  const res = await client.request("tools/call", {
    name: "request_secret",
    arguments: {
      label: "Optional Key",
      reason: "Needed for optional feature",
    },
  });

  assert.equal(Boolean(res.message.result.isError), false);
  const payload = JSON.parse(res.message.result.content[0].text);
  assert.equal(payload.status, "declined");
  assert.equal(typeof payload.note, "string");
  assert.ok(payload.note.length > 0);
  const files = fs.existsSync(filesDir) ? fs.readdirSync(filesDir) : [];
  assert.equal(files.length, 0);
});

test("timeout_kills_ui_and_returns_timed_out", async (t) => {
  const tmpDir = makeTempDir(t);
  const filesDir = path.join(tmpDir, "files");
  const pidFile = path.join(tmpDir, "ui.pid");
  const uiBin = writeSleepingStub(tmpDir, "ui-sleep", pidFile);

  const client = startTestClient(t, { uiBin, filesDir, minTimeoutMs: 50 });
  const res = await client.request("tools/call", {
    name: "request_secret",
    arguments: {
      label: "Timeout Prompt",
      reason: "Testing timeout cancellation",
      timeoutMs: 450,
    },
  });

  assert.equal(Boolean(res.message.result.isError), false);
  const payload = JSON.parse(res.message.result.content[0].text);
  assert.equal(payload.status, "timed_out");
  assert.equal(typeof payload.note, "string");
  assert.ok(payload.note.length > 0);

  const pid = Number(await waitForFile(pidFile));
  await waitForPidDead(pid, 1500);
  const files = fs.existsSync(filesDir) ? fs.readdirSync(filesDir) : [];
  assert.equal(files.length, 0);
});

test("cancel_notification_kills_ui_immediately", async (t) => {
  const tmpDir = makeTempDir(t);
  const filesDir = path.join(tmpDir, "files");
  const pidFile = path.join(tmpDir, "cancel-ui.pid");
  const uiBin = writeSleepingStub(tmpDir, "ui-sleep-cancel", pidFile);

  const client = startTestClient(t, { uiBin, filesDir });
  // Fire request with id 42 (intentionally do not await; cancelled via notification)
  void client.request(
    "tools/call",
    {
      name: "request_secret",
      arguments: {
        label: "Cancel Prompt",
        reason: "Testing notifications/cancelled",
      },
    },
    42
  );

  const pid = Number(await waitForFile(pidFile));
  assert.equal(isPidAlive(pid), true);

  client.notify("notifications/cancelled", { requestId: 42 });
  await waitForPidDead(pid, 2000);

  const files = fs.existsSync(filesDir) ? fs.readdirSync(filesDir) : [];
  assert.equal(files.length, 0);

  // Server remains responsive after cancellation
  const ping = await client.request("ping", {}, 43);
  assert.deepEqual(ping.message.result, {});
});

test("stdin_eof_kills_active_ui_child", async (t) => {
  const tmpDir = makeTempDir(t);
  const filesDir = path.join(tmpDir, "files");
  const pidFile = path.join(tmpDir, "eof-ui.pid");
  const uiBin = writeSleepingStub(tmpDir, "ui-sleep-eof", pidFile);

  const client = startTestClient(t, { uiBin, filesDir });
  void client.request("tools/call", {
    name: "request_secret",
    arguments: {
      label: "EOF Prompt",
      reason: "Testing parent stdin EOF",
    },
  });

  const pid = Number(await waitForFile(pidFile));
  assert.equal(isPidAlive(pid), true);

  client.input.end();
  await waitForPidDead(pid, 2000);
});

test("validation_rejects_bad_inputs", async (t) => {
  const tmpDir = makeTempDir(t);
  const filesDir = path.join(tmpDir, "files");
  const spawnMarker = path.join(tmpDir, "ui-was-spawned");

  const sentinelBin = writeExecutableNodeStub(
    tmpDir,
    "ui-sentinel",
    `import fs from "node:fs";
fs.writeFileSync(${JSON.stringify(spawnMarker)}, "spawned");
process.stdout.write(JSON.stringify({ action: "save", value: "should-not-run" }) + "\\n");
`
  );

  const client = startTestClient(t, { uiBin: sentinelBin, filesDir });

  const invalidCases = [
    { reason: "Missing label" },
    { label: "Missing reason" },
    {
      label: "Both fields and value",
      reason: "Invalid combo",
      fields: [{ name: "key", label: "Key" }],
      value: "v1",
    },
    {
      label: "Duplicate fields",
      reason: "Invalid dup",
      fields: [
        { name: "dup", label: "First" },
        { name: "dup", label: "Second" },
      ],
    },
    {
      label: "Bad field name",
      reason: "Invalid chars",
      fields: [{ name: "bad name!", label: "Bad" }],
    },
    {
      label: "Whitespace value",
      reason: "Invalid whitespace",
      value: "   ",
    },
    {
      label: "Javascript URL",
      reason: "Unsafe scheme",
      url: "javascript:alert(1)",
    },
    {
      label: "File URL",
      reason: "Unsafe scheme",
      url: "file:///etc/passwd",
    },
  ];

  for (const args of invalidCases) {
    const res = await client.request("tools/call", {
      name: "request_secret",
      arguments: args,
    });
    assert.equal(res.message.result.isError, true, `Expected isError for ${JSON.stringify(args)}`);
  }

  assert.equal(fs.existsSync(spawnMarker), false, "UI binary must never be spawned for invalid inputs");

  // Also reject whitespace-only value returned by UI without writing any file
  const whitespaceUiBin = writeExecutableNodeStub(
    tmpDir,
    "ui-whitespace",
    `process.stdin.resume();
process.stdout.write(JSON.stringify({ action: "save", value: "   \\t  " }) + "\\n");
`
  );
  const client2 = startTestClient(t, { uiBin: whitespaceUiBin, filesDir });
  const wsRes = await client2.request("tools/call", {
    name: "request_secret",
    arguments: { label: "Whitespace UI", reason: "Check rejection" },
  });
  assert.equal(wsRes.message.result.isError, true);
  const files = fs.existsSync(filesDir) ? fs.readdirSync(filesDir) : [];
  assert.equal(files.length, 0);
});

test("missing_binary_and_malformed_ui_output", async (t) => {
  const tmpDir = makeTempDir(t);
  const filesDir = path.join(tmpDir, "files");

  // (a) Missing UI binary
  const missingClient = startTestClient(t, {
    uiBin: path.join(tmpDir, "nonexistent-secret-prompt-ui"),
    filesDir,
  });
  const missingRes = await missingClient.request("tools/call", {
    name: "request_secret",
    arguments: { label: "Missing Bin", reason: "Check ENOENT handling" },
  });
  assert.equal(missingRes.message.result.isError, true);
  assert.ok(missingRes.message.result.content[0].text.includes("setup-secret-prompt.sh"));
  const pingAfterMissing = await missingClient.request("ping", {});
  assert.deepEqual(pingAfterMissing.message.result, {});

  // (b) Malformed UI stdout must never be echoed in error message
  const malformedUiBin = writeExecutableNodeStub(
    tmpDir,
    "ui-malformed",
    `process.stdin.resume();
process.stdout.write("not-json-sensitive\\n");
`
  );
  const malformedClient = startTestClient(t, { uiBin: malformedUiBin, filesDir });
  const malformedRes = await malformedClient.request("tools/call", {
    name: "request_secret",
    arguments: { label: "Malformed UI", reason: "Check non-JSON stdout" },
  });
  assert.equal(malformedRes.message.result.isError, true);
  assert.equal(malformedRes.raw.includes("not-json-sensitive"), false);
  assert.equal(malformedRes.message.result.content[0].text.includes("not-json-sensitive"), false);
  const pingAfterMalformed = await malformedClient.request("ping", {});
  assert.deepEqual(pingAfterMalformed.message.result, {});
});

test("sweep_expired_files_preserves_fresh_unrelated_and_symlinks", (t) => {
  const tmpDir = makeTempDir(t);
  const filesDir = path.join(tmpDir, "files");
  const outsideDir = path.join(tmpDir, "outside");
  fs.mkdirSync(filesDir, { mode: 0o700 });
  fs.mkdirSync(outsideDir, { mode: 0o700 });

  const nowMs = Date.now();
  const expiredDate = new Date(nowMs - 25 * 60 * 60 * 1000);
  const freshDate = new Date(nowMs - 1 * 60 * 60 * 1000);

  const expiredHex = path.join(filesDir, "a".repeat(32));
  const expiredPartial = path.join(filesDir, `${"b".repeat(32)}.partial`);
  const freshHex = path.join(filesDir, "c".repeat(32));
  const keepTxt = path.join(filesDir, "keep.txt");
  const outsideTarget = path.join(outsideDir, "outside-secret.txt");
  const symlinkHex = path.join(filesDir, "d".repeat(32));

  fs.writeFileSync(expiredHex, "old", { mode: 0o600 });
  fs.utimesSync(expiredHex, expiredDate, expiredDate);

  fs.writeFileSync(expiredPartial, "old-partial", { mode: 0o600 });
  fs.utimesSync(expiredPartial, expiredDate, expiredDate);

  fs.writeFileSync(freshHex, "fresh", { mode: 0o600 });
  fs.utimesSync(freshHex, freshDate, freshDate);

  fs.writeFileSync(keepTxt, "keep", { mode: 0o600 });
  fs.utimesSync(keepTxt, expiredDate, expiredDate);

  fs.writeFileSync(outsideTarget, "outside", { mode: 0o600 });
  fs.utimesSync(outsideTarget, expiredDate, expiredDate);

  fs.symlinkSync(outsideTarget, symlinkHex);
  fs.lutimesSync(symlinkHex, expiredDate, expiredDate);

  const removed = sweepExpiredFiles(filesDir, nowMs, DEFAULT_TTL_MS);
  assert.equal(removed, 2);

  assert.equal(fs.existsSync(expiredHex), false);
  assert.equal(fs.existsSync(expiredPartial), false);
  assert.equal(fs.existsSync(freshHex), true);
  assert.equal(fs.existsSync(keepTxt), true);
  assert.equal(fs.lstatSync(symlinkHex).isSymbolicLink(), true);
  assert.equal(fs.readFileSync(outsideTarget, "utf8"), "outside");
});

test("serialized_queue_prevents_overlapping_dialogs", async (t) => {
  const tmpDir = makeTempDir(t);
  const filesDir = path.join(tmpDir, "files");
  const logFile = path.join(tmpDir, "queue.log");

  const uiBin = writeExecutableNodeStub(
    tmpDir,
    "ui-delayed",
    `import fs from "node:fs";
const chunks = [];
for await (const c of process.stdin) chunks.push(c);
const req = JSON.parse(Buffer.concat(chunks).toString("utf8"));
fs.appendFileSync(${JSON.stringify(logFile)}, JSON.stringify({ label: req.label, event: "start", ts: String(process.hrtime.bigint()) }) + "\\n");
await new Promise((r) => setTimeout(r, 100));
fs.appendFileSync(${JSON.stringify(logFile)}, JSON.stringify({ label: req.label, event: "end", ts: String(process.hrtime.bigint()) }) + "\\n");
process.stdout.write(JSON.stringify({ action: "save", value: "val-" + req.label }) + "\\n");
`
  );

  const client = startTestClient(t, { uiBin, filesDir });
  const [res1, res2] = await Promise.all([
    client.request("tools/call", {
      name: "request_secret",
      arguments: { label: "first", reason: "Queue test 1" },
    }),
    client.request("tools/call", {
      name: "request_secret",
      arguments: { label: "second", reason: "Queue test 2" },
    }),
  ]);

  assert.equal(Boolean(res1.message.result.isError), false);
  assert.equal(Boolean(res2.message.result.isError), false);

  const p1 = JSON.parse(res1.message.result.content[0].text);
  const p2 = JSON.parse(res2.message.result.content[0].text);
  assert.equal(p1.status, "saved");
  assert.equal(p2.status, "saved");
  assert.equal(fs.readFileSync(p1.file, "utf8"), "val-first");
  assert.equal(fs.readFileSync(p2.file, "utf8"), "val-second");

  const events = fs
    .readFileSync(logFile, "utf8")
    .trim()
    .split("\n")
    .map((line) => JSON.parse(line));

  assert.equal(events.length, 4);
  assert.deepEqual(
    events.map((e) => `${e.label}:${e.event}`),
    ["first:start", "first:end", "second:start", "second:end"]
  );
  assert.ok(BigInt(events[2].ts) >= BigInt(events[1].ts));
});

test("launcher_works_under_stripped_path_via_symlink", async (t) => {
  const testDir = path.dirname(fileURLToPath(import.meta.url));
  const launcherTarget = path.join(testDir, "secret-prompt-mcp.sh");
  const tmpDir = makeTempDir(t);
  const symlinkPath = path.join(tmpDir, "secret-prompt-mcp");
  fs.symlinkSync(launcherTarget, symlinkPath);

  const child = spawn(symlinkPath, [], {
    env: { HOME: process.env.HOME, PATH: "/usr/bin:/bin" },
    stdio: ["pipe", "pipe", "pipe"],
  });

  t.after(() => {
    if (!child.killed && child.exitCode === null && child.signalCode === null) {
      child.kill("SIGKILL");
    }
  });

  const stderrChunks = [];
  child.stderr.on("data", (chunk) => stderrChunks.push(chunk));

  const messages = [];
  const rl = readline.createInterface({ input: child.stdout, crlfDelay: Infinity });
  const waiters = [];
  rl.on("line", (line) => {
    if (!line.trim()) return;
    const msg = JSON.parse(line);
    messages.push(msg);
    const idx = waiters.findIndex((w) => w.id === msg.id);
    if (idx !== -1) {
      const [waiter] = waiters.splice(idx, 1);
      waiter.resolve(msg);
    }
  });

  const nextResponse = (id) => {
    const existing = messages.find((m) => m.id === id);
    if (existing) return Promise.resolve(existing);
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => {
        reject(new Error(`Timed out waiting for response id=${id}. stderr=${Buffer.concat(stderrChunks).toString("utf8")}`));
      }, 5000);
      waiters.push({
        id,
        resolve: (msg) => {
          clearTimeout(timer);
          resolve(msg);
        },
      });
    });
  };

  const exitPromise = new Promise((resolve) => {
    child.on("exit", (code, signal) => resolve({ code, signal }));
  });

  child.stdin.write(
    JSON.stringify({
      jsonrpc: "2.0",
      id: 1,
      method: "initialize",
      params: {
        protocolVersion: "2025-03-26",
        capabilities: {},
        clientInfo: { name: "launcher-test", version: "1.0.0" },
      },
    }) + "\n"
  );
  const initRes = await nextResponse(1);
  assert.equal(initRes.result.serverInfo.name, "secret-prompt");
  assert.equal(initRes.result.protocolVersion, "2025-03-26");

  child.stdin.write(JSON.stringify({ jsonrpc: "2.0", id: 2, method: "ping", params: {} }) + "\n");
  const pingRes = await nextResponse(2);
  assert.deepEqual(pingRes.result, {});

  child.stdin.end();
  rl.close();

  const { code, signal } = await exitPromise;
  assert.equal(code, 0, `Expected exit 0, got code=${code} signal=${signal} stderr=${Buffer.concat(stderrChunks).toString("utf8")}`);
  assert.equal(signal, null);
});

test("merge_settings_appends_permissions_allow_idempotently", () => {
  const testDir = path.dirname(fileURLToPath(import.meta.url));
  const repoRoot = path.resolve(testDir, "../..");
  const scriptDir = path.join(repoRoot, "agents", "scripts");

  const pyCode = [
    "import json, sys",
    `sys.path.insert(0, ${JSON.stringify(scriptDir)})`,
    "import merge_settings",
    'settings = {"permissions": {"allow": ["Bash(ls)"]}}',
    'owned = {"permissionsAllow": ["mcp__secret-prompt__request_secret"]}',
    `first = merge_settings.merge_permissions(settings, ${JSON.stringify(repoRoot)}, owned)`,
    `second = merge_settings.merge_permissions(settings, ${JSON.stringify(repoRoot)}, owned)`,
    'print(json.dumps({"settings": settings, "first": first, "second": second}))',
  ].join("\n");

  const res = spawnSync("python3", ["-B", "-c", pyCode], { encoding: "utf8" });
  assert.equal(res.status, 0, `python3 failed: ${res.stderr}`);
  const parsed = JSON.parse(res.stdout);

  assert.ok(parsed.settings.permissions.allow.includes("Bash(ls)"));
  assert.ok(parsed.settings.permissions.allow.includes("mcp__secret-prompt__request_secret"));
  assert.equal(
    parsed.settings.permissions.allow.filter((x) => x === "mcp__secret-prompt__request_secret").length,
    1
  );
  assert.ok(parsed.first.includes("permissions.allow += mcp__secret-prompt__request_secret"));
  assert.deepEqual(parsed.second, []);
});
