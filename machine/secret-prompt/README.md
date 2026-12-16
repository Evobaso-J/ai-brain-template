# secret-prompt

Out-of-terminal native macOS credential prompt exposed as an MCP tool (`request_secret`) for Claude Code and Gemini CLI. Secrets are typed into a masked AppKit floating card and written to `0600` files in `~/.cache/secret-prompt/files/` (TTL ~24h) — never echoed into MCP responses or chat transcripts.

## Architecture

- `secret-mcp.mjs` — Zero-dependency Node 24 stdio MCP server (`request_secret`), request queue, input validation, `0600` atomic file writer, and 24h file reaper.
- `secret-prompt.swift` — Standalone AppKit `NSPanel` UI compiled to `~/.cache/ai-brain/secret-prompt/secret-prompt-ui` (supports single-field, multi-field `fields`, `secret: false`, and an optional `url` button).
- `secret-prompt-mcp.sh` — POSIX launcher symlinked at `~/.local/bin/secret-prompt-mcp`; resolves symlinks and adds `fnm`, Homebrew, and `/usr/local/bin` to `PATH` so GUI/non-login shells find `node`.
- `setup-secret-prompt.sh` — Idempotent installer: compiles the UI binary when missing or stale, symlinks the launcher, and registers the MCP server in Claude Code and Gemini CLI.

## Manual Smoke Test

Run the unit tests:

```bash
node --test <brain>/machine/secret-prompt/secret-mcp.test.mjs
```

Trigger a live card from the compiled binary:

```bash
printf '{"label":"Smoke test","reason":"Verify native card UI"}\n' | ~/.cache/ai-brain/secret-prompt/secret-prompt-ui
```

Or test the launcher over stdio:

```bash
printf '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26","capabilities":{},"clientInfo":{"name":"smoke","version":"1.0"}}}\n{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}\n' | ~/.local/bin/secret-prompt-mcp
```

## Multi-Account Claude Profiles (`--claude-config-dir`)

Pass `--claude-config-dir <dir>` to register `secret-prompt` and append `mcp__secret-prompt__request_secret` to `<dir>/settings.json` (`permissions.allow`) for an alternate `CLAUDE_CONFIG_DIR` profile (skips Gemini registration when set):

```bash
bash <brain>/machine/secret-prompt/setup-secret-prompt.sh <brain> --claude-config-dir ~/.claude-work
```

## Troubleshooting

- **`secret-prompt-ui` missing or outdated**: Re-run `bash <brain>/machine/secret-prompt/setup-secret-prompt.sh <brain>` (requires Xcode Command Line Tools `swiftc`).
- **`node not found on PATH`**: Ensure Node 24+ is installed via `fnm` default alias (`~/.local/share/fnm/aliases/default/bin`) or Homebrew (`/opt/homebrew/bin`).
- **MCP not listed**: Check `claude mcp list` and `gemini mcp list`; re-run `setup-secret-prompt.sh` to refresh registrations.
- **Expired secret files**: Files in `~/.cache/secret-prompt/files/` expire after ~24h; call `request_secret` again if a command fails with a missing file.
