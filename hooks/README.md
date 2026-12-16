# Hooks

Portable hook scripts for Claude Code. Brain owns the scripts; per-machine wiring lives in `~/.claude/settings.json`.

Claude Code only: the hook format and wiring are Claude Code's, and `setup.sh` skips this step when Claude Code is not installed. Other clients run the brain without these hooks.

## How sync works

`setup.sh` calls `agents/scripts/sync_hooks.sh`, which symlinks every executable file in this directory into `~/.claude/hooks/<name>` on the local machine. It never overwrites a pre-existing non-symlink entry.

Wiring is automatic: `merge_settings.py` writes the `hooks` entries declared in `machine/claude/settings-owned.json`. Restart Claude Code for new entries to take effect.

## Available hooks

None. The brain ships no hook scripts right now.

## Adding a new hook

1. Drop the script into `<brain>/hooks/<name>.sh`. Make it executable (`chmod +x`).
2. The script must:
   - Read the tool-call JSON from stdin (`{ tool_name, tool_input: {...} }`).
   - Exit `2` to block (with a stderr message), `0` to allow. Other non-zero codes surface as errors but do not block.
   - Be idempotent and side-effect-free except for the block decision.
3. Document it in this README: matcher, triggers, side effects.
4. Declare it under `hooks` in `machine/claude/settings-owned.json` (`{"matcher": "...", "script": "<name>.sh"}`). The merge wires it on every machine.
5. Run `bash agents/scripts/sync_hooks.sh` to symlink it on the current machine, or wait for the next `setup.sh` run on new ones.

The command the merge writes is always the absolute path to the symlink in `~/.claude/hooks/`, which resolves back into this brain. If you move the brain, re-run `sync_hooks.sh` — the symlink target updates, no settings change needed.

## What the brain merges, and what it refuses to

Entries are **keyed on the command's basename**. A brain-owned hook command is always
`~/.claude/hooks/<name>`, a path the brain itself generates, so "is my entry already there?" is
answerable without reading anyone else's. The merge never modifies, reorders or deletes an entry
the brain did not write, and never touches an event array the brain has no entry for.

Why automatic and not a manual paste: `merge_settings.py` already rewrites the whole settings
document on every `setup.sh` run, so a keyed append adds no new class of corruption. And a manual
"paste this line on every new machine" step tends never to be paid: a hook that is symlinked but
never wired documents a protection that does not exist.

The ownership tiers live in `machine/claude/settings-owned.json`, which also lists what stays
machine-local and why — `model`, `effortLevel`, `skillOverrides` (skills *you* switched off; a
brain that owned that key would switch them back on every run), `autoMode` (written by Claude Code
itself), and plugins from a directory marketplace, which is pinned to an absolute path.
