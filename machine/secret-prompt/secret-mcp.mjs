import { spawn } from "node:child_process";
import crypto from "node:crypto";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import readline from "node:readline";
import { fileURLToPath, pathToFileURL } from "node:url";

export const DEFAULT_TTL_MS = 24 * 60 * 60 * 1000;
export const DEFAULT_TIMEOUT_MS = 300_000;
export const MIN_TIMEOUT_MS = 5_000;
export const MAX_TIMEOUT_MS = 600_000;
export const FILE_NAME_PATTERN = /^[0-9a-f]{32}(\.partial)?$/;
export const FIELD_NAME_PATTERN = /^[a-zA-Z0-9_-]+$/;

const SWEEP_INTERVAL_MS = 60 * 60 * 1000;
const MAX_UI_OUTPUT_BYTES = 1024 * 1024;
const MAX_STDERR_CHARS = 240;
const SIGKILL_GRACE_MS = 500;

const USAGE_HINT =
  'Read only inside the command that needs it (e.g. "$(cat <file>)" or sudo -S -p \'\' <cmd> < <file>). Never print, cat to stdout, or copy the value into chat.';
const DECLINED_NOTE =
  "The user declined. Do not ask for this secret in chat or another way; say what is blocked and continue without it.";
const TIMED_OUT_NOTE =
  "No answer in time. Do not ask in chat; call request_secret again only if the secret is still needed.";
const MISSING_BINARY_HINT =
  "bash <brain>/machine/secret-prompt/setup-secret-prompt.sh <brain>  (<brain> = your ai-brain clone)";

const REQUEST_SECRET_TOOL = {
  name: "request_secret",
  description:
    'Ask for secrets in a private native macOS card outside the terminal transcript; never ask the user to paste credentials in chat. Open it directly — do not offer it first. One value per input; use `fields` for multi-value logins (e.g. email with `secret: false` + password with `secret: true`). Always returns `0600` file path(s) valid ~24h; consume strictly inside the command that needs it (e.g. `sudo -S -p \'\' <cmd> < "$file"` or `"$(cat "$file")"`), never print or copy the value into chat. Pass `value` (no card) if the user already pasted a secret and you need a file path for a script/subagent.',
  inputSchema: {
    type: "object",
    properties: {
      label: {
        type: "string",
        description: "Short card title (e.g. \"Staging API token\", \"sudo password\").",
      },
      reason: {
        type: "string",
        description: "Why the agent needs this secret and how the next command will use it.",
      },
      placeholder: {
        type: "string",
        description: "Optional input placeholder for single-field requests.",
      },
      url: {
        type: "string",
        description: "Optional http:// or https:// URL shown as an Open link button on the card.",
      },
      fields: {
        type: "array",
        description: "Multi-field form (cannot be combined with value).",
        items: {
          type: "object",
          properties: {
            name: {
              type: "string",
              description: "Unique field identifier matching [a-zA-Z0-9_-]+.",
            },
            label: {
              type: "string",
              description: "Human-readable field label.",
            },
            placeholder: {
              type: "string",
              description: "Optional placeholder text.",
            },
            secret: {
              type: "boolean",
              description: "Mask input when true (defaults to true).",
            },
          },
          required: ["name", "label"],
          additionalProperties: false,
        },
      },
      value: {
        type: "string",
        description:
          "Quarantine mode: persist an already-pasted value straight to a 0600 file with no UI dialog.",
      },
      timeoutMs: {
        type: "number",
        description: "Wait timeout in milliseconds (default 300000, clamped to [5000, 600000]).",
      },
    },
    required: ["label", "reason"],
    additionalProperties: false,
  },
};

function isPlainObject(value) {
  return value !== null && typeof value === "object" && !Array.isArray(value);
}

function defaultUiBin() {
  return (
    process.env.SECRET_PROMPT_UI_BIN ||
    path.join(os.homedir(), ".cache/ai-brain/secret-prompt/secret-prompt-ui")
  );
}

function defaultFilesDir() {
  return (
    process.env.SECRET_PROMPT_FILES_DIR ||
    path.join(os.homedir(), ".cache/secret-prompt/files")
  );
}

function validateUrl(rawUrl) {
  if (typeof rawUrl !== "string") {
    return { ok: false, error: "Invalid url: must be an http(s) URL string." };
  }
  const trimmed = rawUrl.trim();
  if (!trimmed || /[\r\n]/.test(trimmed)) {
    return { ok: false, error: "Invalid url: must be a valid http(s) URL." };
  }
  let parsed;
  try {
    parsed = new URL(trimmed);
  } catch {
    return { ok: false, error: "Invalid url: must be a valid http(s) URL." };
  }
  if ((parsed.protocol !== "http:" && parsed.protocol !== "https:") || !parsed.host) {
    return { ok: false, error: "Invalid url: only http and https URLs with a host are allowed." };
  }
  return { ok: true, value: trimmed };
}

function validateFields(rawFields) {
  if (!Array.isArray(rawFields) || rawFields.length === 0) {
    return { ok: false, error: "Invalid fields: must be a non-empty array." };
  }
  const seenNames = new Set();
  const normalized = [];

  for (const field of rawFields) {
    if (!isPlainObject(field)) {
      return { ok: false, error: "Invalid field entry: expected an object." };
    }
    if (typeof field.name !== "string" || !FIELD_NAME_PATTERN.test(field.name)) {
      return {
        ok: false,
        error: "Invalid field name: must be non-empty and match [a-zA-Z0-9_-]+.",
      };
    }
    if (seenNames.has(field.name)) {
      return { ok: false, error: `Duplicate field name: ${field.name}` };
    }
    seenNames.add(field.name);

    if (typeof field.label !== "string" || field.label.trim().length === 0) {
      return { ok: false, error: `Invalid label for field "${field.name}".` };
    }
    if (field.placeholder !== undefined && typeof field.placeholder !== "string") {
      return { ok: false, error: `Invalid placeholder for field "${field.name}".` };
    }
    if (field.secret !== undefined && typeof field.secret !== "boolean") {
      return { ok: false, error: `Invalid secret flag for field "${field.name}".` };
    }

    const entry = {
      name: field.name,
      label: field.label.trim(),
      secret: field.secret ?? true,
    };
    if (field.placeholder !== undefined && field.placeholder.trim().length > 0) {
      entry.placeholder = field.placeholder.trim();
    }
    normalized.push(entry);
  }

  return { ok: true, value: normalized };
}

/**
 * Validates and normalizes `request_secret` arguments without echoing any secret values.
 */
export function validateRequestArgs(args, options = {}) {
  if (!isPlainObject(args)) {
    return { ok: false, error: "Invalid arguments: expected an object." };
  }
  if (typeof args.label !== "string" || args.label.trim().length === 0) {
    return { ok: false, error: "Invalid label: must be a non-empty string." };
  }
  if (typeof args.reason !== "string" || args.reason.trim().length === 0) {
    return { ok: false, error: "Invalid reason: must be a non-empty string." };
  }
  if (args.placeholder !== undefined && typeof args.placeholder !== "string") {
    return { ok: false, error: "Invalid placeholder: must be a string." };
  }
  if (args.fields !== undefined && args.value !== undefined) {
    return { ok: false, error: "Cannot combine 'fields' and 'value' in the same request." };
  }

  const request = {
    label: args.label.trim(),
    reason: args.reason.trim(),
  };

  if (args.placeholder !== undefined && args.placeholder.trim().length > 0) {
    request.placeholder = args.placeholder.trim();
  }

  if (args.url !== undefined) {
    const urlResult = validateUrl(args.url);
    if (!urlResult.ok) return urlResult;
    request.url = urlResult.value;
  }

  if (args.fields !== undefined) {
    const fieldsResult = validateFields(args.fields);
    if (!fieldsResult.ok) return fieldsResult;
    request.fields = fieldsResult.value;
  }

  if (args.value !== undefined) {
    if (typeof args.value !== "string" || args.value.trim().length === 0) {
      return { ok: false, error: "Invalid value: must be a non-empty string." };
    }
    request.value = args.value.trim();
  }

  const effectiveMin =
    typeof options.minTimeoutMs === "number" &&
    Number.isFinite(options.minTimeoutMs) &&
    options.minTimeoutMs > 0
      ? Math.trunc(options.minTimeoutMs)
      : MIN_TIMEOUT_MS;

  if (args.timeoutMs !== undefined) {
    if (typeof args.timeoutMs !== "number" || !Number.isFinite(args.timeoutMs) || args.timeoutMs <= 0) {
      return { ok: false, error: "Invalid timeoutMs: must be a positive finite number." };
    }
    request.timeoutMs = Math.min(MAX_TIMEOUT_MS, Math.max(effectiveMin, Math.trunc(args.timeoutMs)));
  } else {
    request.timeoutMs = Math.min(MAX_TIMEOUT_MS, Math.max(effectiveMin, DEFAULT_TIMEOUT_MS));
  }

  return { ok: true, request };
}

/**
 * Atomically writes a trimmed secret string (no trailing newline) to a `0600` file
 * inside a `0700` directory via an exclusive `.partial` file and rename.
 */
export function writeSecretFile(filesDir, rawValue) {
  if (typeof filesDir !== "string" || filesDir.trim().length === 0) {
    throw new Error("Secret files directory must be a non-empty path.");
  }
  if (typeof rawValue !== "string") {
    throw new Error("Secret value must be a string.");
  }
  const trimmed = rawValue.trim();
  if (trimmed.length === 0) {
    throw new Error("Secret value cannot be empty or whitespace.");
  }

  const resolvedDir = path.resolve(filesDir);
  fs.mkdirSync(resolvedDir, { recursive: true, mode: 0o700 });
  const dirStat = fs.lstatSync(resolvedDir);
  if (!dirStat.isDirectory()) {
    throw new Error("Secret files directory path is not a directory.");
  }
  // Explicitly enforce 0700 regardless of process umask.
  fs.chmodSync(resolvedDir, 0o700);

  const fileName = crypto.randomBytes(16).toString("hex");
  const partialPath = path.join(resolvedDir, `${fileName}.partial`);
  const finalPath = path.join(resolvedDir, fileName);

  const flags = fs.constants.O_CREAT | fs.constants.O_EXCL | fs.constants.O_WRONLY;
  let fd = fs.openSync(partialPath, flags, 0o600);
  try {
    fs.fchmodSync(fd, 0o600);
    const buf = Buffer.from(trimmed, "utf8");
    let offset = 0;
    while (offset < buf.length) {
      offset += fs.writeSync(fd, buf, offset, buf.length - offset);
    }
    fs.closeSync(fd);
    fd = null;
    fs.renameSync(partialPath, finalPath);
    return finalPath;
  } catch (err) {
    if (fd !== null) {
      try {
        fs.closeSync(fd);
      } catch {
        // ignore close cleanup failure
      }
    }
    try {
      fs.unlinkSync(partialPath);
    } catch {
      // ignore partial cleanup failure
    }
    throw err;
  }
}

/**
 * Removes expired secret files matching `FILE_NAME_PATTERN` while ignoring symlinks,
 * directories, and unrelated filenames. Returns the count of deleted files.
 */
export function sweepExpiredFiles(filesDir, nowMs = Date.now(), ttlMs = DEFAULT_TTL_MS) {
  let dirStat;
  try {
    dirStat = fs.lstatSync(filesDir);
  } catch (err) {
    if (err.code === "ENOENT") return 0;
    throw err;
  }
  if (!dirStat.isDirectory()) return 0;

  let removed = 0;
  for (const name of fs.readdirSync(filesDir)) {
    if (!FILE_NAME_PATTERN.test(name)) continue;
    const fullPath = path.join(filesDir, name);
    let entryStat;
    try {
      entryStat = fs.lstatSync(fullPath);
    } catch {
      continue;
    }
    // lstat + isFile ensures symlinks and subdirectories are never unlinked.
    if (!entryStat.isFile()) continue;
    if (nowMs - entryStat.mtimeMs > ttlMs) {
      try {
        fs.unlinkSync(fullPath);
        removed += 1;
      } catch {
        // ignore concurrent removal
      }
    }
  }
  return removed;
}

function toolSuccess(payload) {
  return {
    content: [{ type: "text", text: JSON.stringify(payload) }],
  };
}

function toolError(message) {
  return {
    content: [{ type: "text", text: message }],
    isError: true,
  };
}

function buildUiPayload(request) {
  const payload = {
    label: request.label,
    reason: request.reason,
  };
  if (request.placeholder !== undefined) payload.placeholder = request.placeholder;
  if (request.url !== undefined) payload.url = request.url;
  if (request.fields !== undefined) payload.fields = request.fields;
  return payload;
}

function handleUiParsedResponse(parsed, request, filesDir) {
  if (!isPlainObject(parsed)) {
    return toolError("Secret prompt UI returned an invalid response object.");
  }
  if (parsed.action === "decline") {
    return toolSuccess({ status: "declined", note: DECLINED_NOTE });
  }
  if (parsed.action !== "save") {
    return toolError("Secret prompt UI returned an unrecognized response action.");
  }

  if (!request.fields) {
    if (typeof parsed.value !== "string" || parsed.value.trim().length === 0) {
      return toolError("Secret prompt UI returned an empty value.");
    }
    try {
      const file = writeSecretFile(filesDir, parsed.value);
      return toolSuccess({
        status: "saved",
        file,
        expiresInHours: 24,
        usageHint: USAGE_HINT,
      });
    } catch {
      return toolError("Failed to persist secret file securely.");
    }
  }

  if (!isPlainObject(parsed.values)) {
    return toolError("Secret prompt UI returned invalid multi-field values.");
  }

  for (const field of request.fields) {
    const val = parsed.values[field.name];
    if (typeof val !== "string" || val.trim().length === 0) {
      return toolError(`Secret prompt UI returned an empty value for field "${field.name}".`);
    }
  }

  const files = {};
  const writtenPaths = [];
  try {
    for (const field of request.fields) {
      const filePath = writeSecretFile(filesDir, parsed.values[field.name]);
      files[field.name] = filePath;
      writtenPaths.push(filePath);
    }
  } catch {
    for (const created of writtenPaths) {
      try {
        fs.unlinkSync(created);
      } catch {
        // ignore rollback failure
      }
    }
    return toolError("Failed to persist secret files securely.");
  }

  return toolSuccess({
    status: "saved",
    files,
    expiresInHours: 24,
    usageHint: USAGE_HINT,
  });
}

function terminateChild(child, state) {
  if (!child || child.exitCode !== null || child.signalCode !== null) return;
  try {
    child.kill("SIGTERM");
  } catch {
    return;
  }
  if (!state.sigkillTimer) {
    state.sigkillTimer = setTimeout(() => {
      try {
        if (child.exitCode === null && child.signalCode === null) {
          child.kill("SIGKILL");
        }
      } catch {
        // ignore ESRCH
      }
    }, SIGKILL_GRACE_MS);
    state.sigkillTimer.unref();
  }
}

/**
 * Creates a stdio MCP JSON-RPC 2.0 server exposing `request_secret`.
 */
export function createMcpServer({
  input = process.stdin,
  output = process.stdout,
  uiBin,
  filesDir,
  ttlMs = DEFAULT_TTL_MS,
  minTimeoutMs = MIN_TIMEOUT_MS,
} = {}) {
  const resolvedUiBin = uiBin ?? defaultUiBin();
  const resolvedFilesDir = filesDir ?? defaultFilesDir();

  let started = false;
  let closed = false;
  let rl = null;
  let sweepTimer = null;
  let queue = Promise.resolve();
  let activeCall = null;
  const queuedIds = new Set();
  const cancelledIds = new Set();

  function safeSweep() {
    try {
      sweepExpiredFiles(resolvedFilesDir, Date.now(), ttlMs);
    } catch {
      // keep server alive on transient fs errors
    }
  }

  function sendJson(payload) {
    if (closed || output.destroyed || output.writableEnded) return;
    output.write(`${JSON.stringify(payload)}\n`);
  }

  function sendResult(id, result) {
    sendJson({ jsonrpc: "2.0", id, result });
  }

  function sendError(id, code, message) {
    sendJson({ jsonrpc: "2.0", id, error: { code, message } });
  }

  function enqueue(fn) {
    const run = queue.then(fn, fn);
    queue = run.catch(() => {});
    return run;
  }

  function runUiPrompt(requestId, request) {
    if (closed || cancelledIds.has(requestId)) {
      cancelledIds.delete(requestId);
      queuedIds.delete(requestId);
      return Promise.resolve({ send: false });
    }

    safeSweep();

    return new Promise((resolve) => {
      const state = {
        settled: false,
        cancelled: false,
        timedOut: false,
        overflow: false,
        timeoutTimer: null,
        sigkillTimer: null,
      };

      const child = spawn(resolvedUiBin, [], {
        stdio: ["pipe", "pipe", "pipe"],
      });

      activeCall = {
        requestId,
        cancel() {
          state.cancelled = true;
          terminateChild(child, state);
        },
      };

      const cleanup = () => {
        if (state.timeoutTimer) {
          clearTimeout(state.timeoutTimer);
          state.timeoutTimer = null;
        }
        if (state.sigkillTimer) {
          clearTimeout(state.sigkillTimer);
          state.sigkillTimer = null;
        }
        if (activeCall?.requestId === requestId) {
          activeCall = null;
        }
        queuedIds.delete(requestId);
        cancelledIds.delete(requestId);
      };

      state.timeoutTimer = setTimeout(() => {
        state.timedOut = true;
        terminateChild(child, state);
      }, request.timeoutMs);

      let stdoutBytes = 0;
      const stdoutChunks = [];
      let stderrText = "";

      child.stdout.setEncoding("utf8");
      child.stdout.on("data", (chunk) => {
        stdoutBytes += Buffer.byteLength(chunk, "utf8");
        if (stdoutBytes > MAX_UI_OUTPUT_BYTES) {
          state.overflow = true;
          terminateChild(child, state);
          return;
        }
        stdoutChunks.push(chunk);
      });

      child.stderr.setEncoding("utf8");
      child.stderr.on("data", (chunk) => {
        if (stderrText.length < MAX_STDERR_CHARS) {
          stderrText += chunk.slice(0, MAX_STDERR_CHARS - stderrText.length);
        }
      });

      child.stdin.on("error", () => {
        // Ignore EPIPE if UI exits before consuming stdin.
      });
      child.stdin.end(JSON.stringify(buildUiPayload(request)));

      child.on("error", (err) => {
        if (state.settled) return;
        state.settled = true;
        cleanup();

        if (state.cancelled || closed) {
          resolve({ send: false });
          return;
        }
        if (err.code === "ENOENT") {
          resolve({
            send: true,
            result: toolError(
              `Secret prompt UI binary not found at ${resolvedUiBin}. Run: ${MISSING_BINARY_HINT}`
            ),
          });
          return;
        }
        resolve({
          send: true,
          result: toolError(
            `Failed to launch secret prompt UI (${err.code || "SPAWN_ERROR"}). Run: ${MISSING_BINARY_HINT}`
          ),
        });
      });

      child.on("close", (code, signal) => {
        if (state.settled) return;
        state.settled = true;
        const wasCancelled = state.cancelled || closed || cancelledIds.has(requestId);
        cleanup();

        if (wasCancelled) {
          resolve({ send: false });
          return;
        }
        if (state.timedOut) {
          resolve({
            send: true,
            result: toolSuccess({ status: "timed_out", note: TIMED_OUT_NOTE }),
          });
          return;
        }
        if (state.overflow) {
          resolve({
            send: true,
            result: toolError("Secret prompt UI output exceeded maximum allowed size."),
          });
          return;
        }
        if (code !== 0) {
          const cleanStderr = stderrText.replace(/[\r\n\t]+/g, " ").trim();
          const detail = cleanStderr ? `: ${cleanStderr}` : "";
          const exitInfo = signal ? `signal ${signal}` : `exit code ${code}`;
          resolve({
            send: true,
            result: toolError(`Secret prompt UI exited unexpectedly (${exitInfo})${detail}`),
          });
          return;
        }

        let parsed;
        try {
          parsed = JSON.parse(stdoutChunks.join("").trim());
        } catch {
          // Never embed raw stdout or V8 SyntaxError snippet in the error message.
          resolve({
            send: true,
            result: toolError("Secret prompt UI returned invalid JSON output."),
          });
          return;
        }

        resolve({
          send: true,
          result: handleUiParsedResponse(parsed, request, resolvedFilesDir),
        });
      });
    });
  }

  function handleToolsCall(id, params) {
    if (!isPlainObject(params) || typeof params.name !== "string") {
      sendError(id, -32602, "Invalid params: expected tool name.");
      return;
    }
    if (params.name !== "request_secret") {
      sendError(id, -32602, `Unknown tool: ${params.name}`);
      return;
    }

    const validation = validateRequestArgs(params.arguments ?? {}, { minTimeoutMs });
    if (!validation.ok) {
      sendResult(id, toolError(validation.error));
      return;
    }

    const { request } = validation;
    if (request.value !== undefined) {
      safeSweep();
      try {
        const file = writeSecretFile(resolvedFilesDir, request.value);
        sendResult(
          id,
          toolSuccess({
            status: "saved",
            file,
            expiresInHours: 24,
            usageHint: USAGE_HINT,
          })
        );
      } catch {
        sendResult(id, toolError("Failed to persist secret file securely."));
      }
      return;
    }

    queuedIds.add(id);
    enqueue(async () => {
      const outcome = await runUiPrompt(id, request);
      if (outcome.send) {
        sendResult(id, outcome.result);
      }
    });
  }

  function handleNotification(method, params) {
    if (method === "notifications/cancelled") {
      const requestId = isPlainObject(params) ? params.requestId : undefined;
      if (requestId === undefined || requestId === null) return;
      if (activeCall?.requestId === requestId) {
        activeCall.cancel();
      } else if (queuedIds.has(requestId)) {
        cancelledIds.add(requestId);
      }
    }
  }

  function handleLine(line) {
    if (closed || !line.trim()) return;

    let msg;
    try {
      msg = JSON.parse(line);
    } catch {
      sendError(null, -32700, "Parse error");
      return;
    }

    if (!isPlainObject(msg) || msg.jsonrpc !== "2.0" || typeof msg.method !== "string") {
      const id = isPlainObject(msg) && msg.id !== undefined ? msg.id : null;
      if (id !== null || (isPlainObject(msg) && "id" in msg)) {
        sendError(id, -32600, "Invalid Request");
      }
      return;
    }

    const hasId = Object.prototype.hasOwnProperty.call(msg, "id") && msg.id !== undefined && msg.id !== null;
    if (!hasId) {
      handleNotification(msg.method, msg.params);
      return;
    }

    const { id, method, params } = msg;
    switch (method) {
      case "initialize": {
        const clientVersion =
          isPlainObject(params) && typeof params.protocolVersion === "string" && params.protocolVersion
            ? params.protocolVersion
            : "2025-03-26";
        sendResult(id, {
          protocolVersion: clientVersion,
          capabilities: { tools: {} },
          serverInfo: { name: "secret-prompt", version: "1.0.0" },
        });
        break;
      }
      case "ping":
        sendResult(id, {});
        break;
      case "tools/list":
        sendResult(id, { tools: [REQUEST_SECRET_TOOL] });
        break;
      case "tools/call":
        handleToolsCall(id, params);
        break;
      default:
        sendError(id, -32601, `Method not found: ${method}`);
        break;
    }
  }

  function close() {
    if (closed) return;
    closed = true;
    if (sweepTimer) {
      clearInterval(sweepTimer);
      sweepTimer = null;
    }
    if (activeCall) {
      activeCall.cancel();
    }
    if (rl) {
      rl.close();
    }
  }

  function start() {
    if (started || closed) return;
    started = true;
    safeSweep();

    sweepTimer = setInterval(safeSweep, SWEEP_INTERVAL_MS);
    sweepTimer.unref();

    rl = readline.createInterface({ input, crlfDelay: Infinity });
    rl.on("line", handleLine);
    rl.on("close", close);
    input.on("close", close);
  }

  return { start, close };
}

function isMainModule() {
  if (!process.argv[1]) return false;
  try {
    const selfPath = fs.realpathSync(fileURLToPath(import.meta.url));
    const entryPath = fs.realpathSync(process.argv[1]);
    return selfPath === entryPath;
  } catch {
    return import.meta.url === pathToFileURL(path.resolve(process.argv[1])).href;
  }
}

if (isMainModule()) {
  const server = createMcpServer({ input: process.stdin, output: process.stdout });
  server.start();
  const shutdown = () => {
    server.close();
    process.exit(0);
  };
  process.on("SIGTERM", shutdown);
  process.on("SIGINT", shutdown);
}
