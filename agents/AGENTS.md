# Agents Module

Automation scripts for recurring tasks.

## Scripts

| Script | Purpose | When to run |
|--------|---------|-------------|
| `scripts/weekly_review.py` | Generate weekly review from data across modules | Every Sunday |
| `scripts/content_ideas.py` | Surface content ideas from bookmarks and notes | When stuck for ideas |
| `scripts/stale_contacts.py` | Find inner/active contacts overdue for outreach | Weekly |
| `scripts/stale_brain.py` | List entries due for a re-check: past their TTL, dead paths, PRs that meanwhile merged, projects marked active whose repo is idle, stores starved of entries. Read-only. `STALE_BRAIN_ISSUE_PREFIXES=ENG,OPS` enables the issue-ref check. | Weekly review, and at the tail of `/eod` |
| `scripts/brain_health.py` | Daily health check: background jobs loaded and exiting 0 (read through `os/detect.sh status`), watcher alive, nothing unpushed, no new CONFLICT/ABORTED in `sync.log`, yesterday's eod and the weekly cleanup (engineering pack) actually completed, no dangling symlinks in the client config dirs (e.g. `~/.claude`, `~/.agents`). Desktop notification only on failure; `health.log` always. `--self-test` injects one failure per check. | job `health`, Mon-Fri 10:00 |
| `scripts/eod_snapshot.sh` | Headless `/eod --auto`: collects the facts with `eod_context.py`, hands them to the chosen client through `run_agent.sh`, then moves streams marked `status: archived` into `archive/`. Writes `operations/streams/`. Installed only when a client in `~/.config/ai-brain/agent` can run it. | job `eod`, Mon-Fri 18:00 |
| `scripts/eod_context.py` | Collect what `/eod --auto` needs (streams, sessions, git and PRs per repo, stale check, session digests) as one markdown block on stdout, capped at 100 KB. The agent then runs no shell command, so the snapshot is the same with every client. Read-only. Tests: `python3 -m unittest test_eod_context`. | by `eod_snapshot.sh` |
| `scripts/run_agent.sh` | Run a prompt (stdin) headless with the chosen client: one word in `~/.config/ai-brain/agent`, env `BRAIN_AGENT` overrides it, else the first installed client with a headless mode. How each client runs and with which permissions is in its adapter (`clients/<name>.sh`). | by `eod_snapshot.sh` |
| `scripts/clients/` | Agent-client adapters. `client.sh` is the loader and documents the interface; each `<name>.sh` (claude, codex, agy, gemini, copilot, opencode, cursor) says where the client reads instructions and skills, how it runs headless and how it opens a session seeded with a prompt; `<name>.py` reads its session transcripts. The core (`setup.sh`, `sync_*`, `run_agent.sh`, `open_session.sh`, `sessions.py`, `brain_health.py`) never names a client. New client = one new file. Limits: gemini, agy and copilot run no shell headless (not needed: `eod_context.py` gives them the facts); Copilot's write permission is not limited to the brain; Gemini CLI refuses personal Google logins since June 2026 (use agy). | sourced by the core; `bash clients/client.sh present\|targets` |
| `scripts/worktree_cleanup.sh` (engineering pack) | Remove git worktrees under `$WORKTREE_CLEANUP_ROOTS` (default `~/projects`) whose PR is merged (or closed with nothing unpushed), or whose HEAD is already in the default branch. Never touches dirty or locked worktrees. `--dry-run` to preview. | job `worktree-cleanup`, Fri 09:00 |
| `scripts/sessions.py` | List recent agent sessions of every client in one form (client, id, cwd, started, last active, title, turns, transcript path) and dump one as plain text (`show ID`). One reader per client, in `clients/<name>.py` (today: Claude Code, Codex, Gemini CLI, Copilot CLI; not OpenCode, Antigravity or Cursor). Read-only, stdlib only. Tests: `python3 -m unittest test_sessions` in `scripts/`. | by `/eod` |
| `scripts/open_session.sh` | `CLIENT CWD PROMPT_FILE [NAME]`: open a new interactive session in a new terminal tab or window (`os_open_terminal`), seeded with the prompt as the client's adapter says (`client_interactive`); a client without a way to seed it opens plain and prints the prompt path. | by `/pickup` |
| `scripts/link_common.sh` | Shared symlink helpers sourced by the three `sync_*` scripts. Not executable on its own. | never directly |
| `scripts/sync_skills.sh` | Symlink `skills/*` and the rows of `skills/external.tsv` into `~/.claude/skills/` if Claude Code is installed, and into `~/.agents/skills/` if Codex, Gemini CLI, Copilot CLI, Cursor or OpenCode is. | `setup.sh` step 6 |
| `scripts/sync_hooks.sh` | Symlink executable scripts in `hooks/` into `~/.claude/hooks/` (Claude Code only). | `setup.sh` step 7 |
| `scripts/sync_machine.sh` | Deploy `machine/`: symlink the global instructions file into each installed client (see `machine/README.md`), dotfiles and Claude Code commands/scripts if present, copy VS Code config. `--adopt <path>` hands an existing file over to the brain (backs it up first). | `setup.sh` step 8, or by hand after editing `machine/` |
| `scripts/setup_jobs.sh` | Declare the background jobs once (watch-and-push, eod, health, worktree-cleanup) and install them through the OS adapter. | `setup.sh` step 5 |
| `scripts/os/` | OS adapters: `detect.sh` loads `darwin.sh` (launchd, osascript, fswatch, iTerm or Terminal) `linux.sh` (systemd, notify-send, inotify-tools, x-terminal-emulator/gnome-terminal/konsole) or `windows.sh` (Task Scheduler through PowerShell, balloon notifications, polling watcher, Windows Terminal or a console window; runs under Git Bash). All implement the same `os_*` functions listed in `detect.sh`; job and notification code never branches on the OS. New OS = one new file. | sourced by `setup.sh`, `setup_jobs.sh`, `sync_machine.sh` and the notifying scripts; run by `brain_health.py` (`detect.sh status`, `detect.sh notify`); `os_open_terminal` by `open_session.sh` |
| `scripts/merge_settings.py` | Merge the keys declared in `machine/claude/settings-owned.json` into `~/.claude/settings.json`, append-if-absent, only if Claude Code is installed. `--with-sounds` adds the sound hooks. | `setup.sh` step 3 |

## Usage

```bash
python agents/scripts/weekly_review.py
python agents/scripts/content_ideas.py
python agents/scripts/stale_contacts.py
```

## Instructions

<instructions>
- Scripts are read-only by default — they surface insights, they do not write data.
- After running a script, the human decides what actions to take and logs them in the relevant module.
- Scripts should be run from the repo root.
</instructions>
