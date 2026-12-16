# handoff

Stdlib-Python CLI. Adds extra Claude Code accounts as shadow config dirs and switches a conversation between Claude accounts and Gemini.

Installed by `setup.sh` step 14 as `~/.local/bin/handoff` (symlink).

## Commands

```bash
handoff account add <name>      # create ~/.claude-<name>, then log in (browser)
handoff account list            # accounts and login state
handoff start <account>         # fresh Claude session in that account
handoff <target> [--from <path>] [--yes] [--print]
```

`<target>` is `gemini` or an account name. Without `--from`, the latest session of the current directory is used. `--print` shows the command without running it; `--yes` skips the confirmation.

## Accounts

- Primary account `main` = `~/.claude`.
- Extra account = `~/.claude-<name>`, with a private `.claude.json` and its own Keychain login.
- Symlinked to `~/.claude`: `projects`, `settings.json`, `CLAUDE.md`, `skills`, `plugins`, `agents`, `commands`, `hooks`, `history.jsonl`.
- On every launch into an extra account, `mcpServers` and per-project `mcpServers` / `hasTrustDialogAccepted` are copied one way from `~/.claude.json`.
- OAuth MCP servers need `/mcp` login once per account.
- The active account shows in the iTerm badge.

## Switching

- Claude to Claude: `claude --resume` of the same session. Full context.
- Claude to Gemini and Gemini to Claude: a deterministic handoff block plus the transcript path. Block size is capped by `HANDOFF_TOKEN_CAP` (default 16000 tokens).
- Gemini tool calls in the handoff are best effort.

## Troubleshooting

- Account not listed: its `~/.claude-<name>/.claude.json` is missing. Run `handoff account add <name>` and log in.
- Resume fails or session not found: pass the transcript with `--from <path>`. A Claude session from another cwd can't be resumed (`claude --resume` looks up by cwd).

## Tests

```bash
python3 -B -m unittest discover -s <brain>/machine/handoff -v
```
