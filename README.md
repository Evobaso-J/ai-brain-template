# AI Brain — Personal Context OS

A personal second brain for any professional: a CRM specialist, a GIS analyst, a software
engineer, a lawyer. Gives AI agents structured, token-efficient context through progressive
disclosure. Your agent installs it by interviewing you.

## Architecture

Two routing files, three-level loading:

- `SKILL.md` — master manifest. Activation triggers, module tree, workflows, guidelines.
- `AGENTS.md` — behavioral rules, capture triggers, file conventions, request → action decision table.

Loading levels:

- **L1** `SKILL.md` — always loaded; routes to the right module
- **L2** `MODULE.md` — domain instructions, loaded on demand
- **L3** `.jsonl` / `.yaml` — structured data, loaded only when needed

## Modules

| Module         | Purpose                                             |
| -------------- | --------------------------------------------------- |
| `identity/`    | Voice, brand, values — who you are professionally   |
| `content/`     | Ideas, drafts, published posts (blog, threads, talks) |
| `knowledge/`   | Bookmarks, learning tracks, research notes          |
| `network/`     | Contacts, relationships, meeting history            |
| `operations/`  | Streams, goals, decisions, metrics                  |
| `work/`        | Projects, tools, decisions, playbooks — tailored to your role |
| `packs/`       | Optional role packs (e.g. `engineering`: code review, PR skills) |
| `agents/`      | Automation scripts                                  |
| `skills/`      | Workflow skills (`/eod`, `/pickup`, …), linked into `~/.claude/skills/` |
| `hooks/`       | Claude Code hook scripts, linked into `~/.claude/hooks/` |
| `machine/`     | Machine config: global `CLAUDE.md`, settings the brain owns, CLI tools — see [machine/README.md](machine/README.md) |

## Design Principles

- **Append-only** — JSONL files never overwritten; history preserved
- **Just-in-time loading** — only the relevant module per task
- **Voice-first** — `identity/voice.md` read before any external content
- **Cross-module references** — knowledge → content, network → operations

## Quick start

Open the AI agent you already use (Claude Code, T3, Codex, Gemini CLI…) and tell it:

```text
Install my AI brain following https://github.com/Evobaso-J/ai-brain-template/blob/main/INSTALL.md
```

The agent follows [`INSTALL.md`](INSTALL.md): it asks your language, copies the brain into a local
folder, asks which parts of the computer it may look at, interviews you about your work for
~15 minutes, proposes the brain's shape and, after your yes, writes it and runs `setup.sh`.
At the end it offers a private GitHub copy for backup and sync, and walks you through the
account, the repository and the sync step by step. GitHub is optional.

### Manual install

With the [GitHub CLI](https://cli.github.com):

```bash
NAME=ai-brain && gh repo create "$NAME" --template Evobaso-J/ai-brain-template --private --clone && cd "$NAME" && bash setup.sh
```

Then fill in the files yourself (see Getting Started), or ask your agent to "follow INSTALL.md
from Phase 3" inside the folder.

## Setup

If you already have a clone and just need to run the setup:

```bash
cd ai-brain
bash setup.sh
```

This will:

1. Install [Claude Code](https://claude.ai/download) if not already present
2. Fill in the brain path in `machine/claude/CLAUDE.md`, which step 8 links as `~/.claude/CLAUDE.md`, so Claude discovers ai-brain from any terminal and reads `SKILL.md` first. The global memory lives in the brain: any edit to `~/.claude/CLAUDE.md` is an edit in the repo, and the watcher commits it. An existing real `~/.claude/CLAUDE.md` is never overwritten: setup warns, and `bash agents/scripts/sync_machine.sh --adopt ~/.claude/CLAUDE.md` hands it over (with a backup)
3. Merge the brain-owned keys into `~/.claude/settings.json` — repo permissions, plugins, marketplaces, statusline, hook wiring. Personal preferences (`model`, `effortLevel`, `skillOverrides`) are never touched; see `machine/claude/settings-owned.json`
4. Install `fswatch` (macOS) or `inotify-tools` (Linux) for the auto-push watcher
5. Set up automatic git sync (macOS via launchd, Linux via systemd): commit on every edit, push only if the brain has a remote; on macOS also the end-of-day snapshot and daily health check jobs, plus the weekly worktree cleanup if the engineering pack is installed (see `agents/AGENTS.md`)
6. Symlink the skills in `skills/` (and the ones listed in `skills/external.tsv`) into `~/.claude/skills/`
7. Symlink hook scripts into `~/.claude/hooks/`
8. Deploy `machine/` — see [machine/README.md](machine/README.md)
9. Install the `secret-prompt` MCP server (macOS) and the `handoff` CLI into `~/.local/bin`

Three more steps are opt-in, because `setup.sh` is also what you re-run to pick up
a new skill and must not start a long brew run every time. Each one needs its file in `machine/`:

```bash
bash setup.sh --install-brew      # Homebrew packages from machine/Brewfile
bash setup.sh --macos-defaults    # machine/macos/defaults.sh (restarts Dock)
bash setup.sh --node              # node versions from machine/node-versions via fnm
```

## Sync

The repo auto-syncs on every edit:

| Trigger | What happens |
| --------------- | ----------------------------------------------- |
| File edit (30s debounce) | `git pull --rebase --autostash` → commit → push (no remote: commit only) |

Single daemon (`watch_and_push.sh`) via launchd (macOS) or systemd (Linux). Logs: `agents/scripts/sync.log`.

### Prerequisites

- **macOS**: `brew install fswatch`
- **Linux**: `sudo apt install inotify-tools` (or `sudo dnf install inotify-tools`)

## Usage

Open any Claude session and start with a natural prompt. The routing is automatic via `SKILL.md`.

## Getting Started

After setup, start filling in your data:

1. **Identity first** — fill in `identity/voice.md`, `identity/brand.md`, `identity/values.yaml`, and `identity/bio-variants.md`
2. **Set your objectives** — fill in `operations/goals.yaml` (objectives with priority and due date, plus the `growth` limits); work streams link to them
3. **Add your tools** — append the apps, platforms and languages you use to `work/tools.jsonl`
4. **Start capturing** — bookmarks, contacts, streams, and ideas go into their respective modules
5. **Close and reopen the day** — `/eod` saves every stream in flight to `operations/streams/`, `/pickup` reopens them the next morning
6. **Use naturally** — just talk to Claude. The routing in `SKILL.md` handles the rest.

## License

MIT
