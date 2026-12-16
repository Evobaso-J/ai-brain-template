# AI Brain, a personal context OS

A personal second brain for any professional, such as a CRM specialist, a GIS analyst, a
software engineer or a lawyer. It gives AI agents structured context and loads only the part a
task needs. Your agent installs it by interviewing you.

## Quick start

The brain is installed on your computer and lives there. It is a folder on your disk, which agents
on the same computer read and update. Background jobs on that computer commit changes to it and
save your day. So install it from an agent that runs on your computer and can run commands there:
Claude Code (in a terminal, an editor or the Code tab of the Claude desktop app), Codex, Gemini
CLI, Copilot CLI, Cursor or OpenCode. A chat that cannot run commands on your computer, such as
the Chat tab of the Claude desktop app or claude.ai, cannot install it and does not read it.

Open that agent and tell it:

```text
Install my AI brain following https://github.com/Evobaso-J/ai-brain-template/blob/main/INSTALL.md
```

The agent follows [`INSTALL.md`](INSTALL.md). It asks your language and copies the brain into a
local folder. It asks which parts of the computer it may look at, then interviews you about your
work for about 15 minutes. It proposes the brain's shape, and after your yes it writes the brain
and runs `setup.sh`. At the end it offers a private copy on GitHub for backup and sync, and walks
you through the account, the repository and the sync one step at a time. GitHub is optional.

### Manual install

With the [GitHub CLI](https://cli.github.com):

```bash
NAME=ai-brain && gh repo create "$NAME" --template Evobaso-J/ai-brain-template --private --clone && cd "$NAME" && bash setup.sh
```

Then fill in the files yourself, as described in "Getting started", or open your agent inside the
folder and ask it to "follow INSTALL.md from Phase 3".

## Architecture

Two files route every request, and the brain loads in three levels.

- `SKILL.md` is the master manifest. It holds activation triggers, the module tree, workflows and guidelines.
- `AGENTS.md` holds behavioral rules, capture triggers, file conventions and a table that maps each request to its actions.

Loading levels:

- **L1** `SKILL.md` is always loaded and routes to the right module.
- **L2** `MODULE.md` holds a module's instructions and loads on demand.
- **L3** `.jsonl` and `.yaml` files hold structured data and load only when needed.

## Modules

| Module         | Purpose                                             |
| -------------- | --------------------------------------------------- |
| `identity/`    | Voice, brand and values: who you are professionally |
| `content/`     | Ideas, drafts and published posts, threads and talks |
| `knowledge/`   | Bookmarks, learning tracks, research notes          |
| `network/`     | Contacts, relationships, meeting history            |
| `operations/`  | Streams, goals, decisions, metrics                  |
| `work/`        | Projects, tools, decisions and playbooks, tailored to your role |
| `packs/`       | Optional role packs, for example `engineering` with code review and PR skills |
| `agents/`      | Automation scripts                                  |
| `skills/`      | Workflow skills such as `/eod` and `/pickup`, linked into each installed client's skills folder |
| `hooks/`       | Claude Code hook scripts, linked into `~/.claude/hooks/` |
| `machine/`     | Machine config: the global instructions file, the settings the brain owns, CLI tools. See [machine/README.md](machine/README.md) |

## Design principles

- **Append-only.** Nothing overwrites a JSONL file, so its history stays.
- **Just-in-time loading.** Each task loads only the module it needs.
- **Voice first.** The agent reads `identity/voice.md` before it writes anything for an outside audience.
- **Cross-module references.** Knowledge feeds content, and network feeds operations.

## Setup

If you already have a clone, run the setup from inside it:

```bash
cd ai-brain
bash setup.sh
```

`setup.sh` does the following:

1. Looks for the agent clients it supports (`claude`, `codex`, `gemini` or its successor `agy`, `copilot`, `opencode`, `cursor`) and configures only the ones it finds. It installs no AI client: if it finds none, it stops with an error. The first one it finds among `claude`, `codex`, `gemini`, `agy` and `copilot` goes into `~/.config/ai-brain/agent`, the client the scheduled jobs run with; edit that file to switch.
2. Fills in the brain path in the global instructions file, `machine/claude/CLAUDE.md`. Step 8 links that file into each client it found (for example `~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md`, `~/.gemini/GEMINI.md`; full list in [machine/README.md](machine/README.md)), so your agent finds the brain from any terminal and reads `SKILL.md` first. Any edit to a linked file is an edit in the repo, and the watcher commits it. Setup never overwrites an existing real file there. It warns instead, and `bash agents/scripts/sync_machine.sh --adopt <path>` hands that file over and keeps a backup.
3. If Claude Code is installed, merges the keys the brain owns into `~/.claude/settings.json`: repo permissions, plugins, marketplaces, the status line and hook wiring. It never touches personal preferences such as `model`, `effortLevel` or `skillOverrides`. The list is in `machine/claude/settings-owned.json`.
4. Installs `fswatch` on macOS or `inotify-tools` on Linux for the sync watcher.
5. Sets up automatic git sync. It commits on every edit and pushes only if the brain has a remote. It also schedules the end-of-day snapshot and the daily health check, plus the weekly worktree cleanup if the engineering pack is installed. The jobs are declared once in `agents/scripts/setup_jobs.sh`, and an OS adapter in `agents/scripts/os/` installs them with the machine's scheduler: launchd on macOS, systemd user timers on Linux, Task Scheduler on Windows (through Git Bash, with Developer Mode on for links). See `agents/AGENTS.md`.
6. Symlinks the skills in `skills/`, and the ones listed in `skills/external.tsv`, into `~/.claude/skills/` if Claude Code is installed, and into `~/.agents/skills/` if a client that reads it is installed (Codex, Gemini CLI, Copilot CLI, Cursor, OpenCode).
7. If Claude Code is installed, symlinks the hook scripts into `~/.claude/hooks/`.
8. Deploys `machine/`. See [machine/README.md](machine/README.md).

Three more steps are opt-in. You re-run `setup.sh` to pick up a new skill, and that run must not
start a long Homebrew install every time. Each step needs its file in `machine/`:

```bash
bash setup.sh --install-brew      # Homebrew packages from machine/Brewfile
bash setup.sh --macos-defaults    # machine/macos/defaults.sh (restarts Dock)
bash setup.sh --node              # node versions from machine/node-versions via fnm
```

## Sync

The repo syncs on every edit:

| Trigger | What happens |
| --------------- | ----------------------------------------------- |
| File edit, after 30 seconds without further edits | `git pull --rebase --autostash`, then commit, then push. Without a remote, commit only. |

One daemon, `watch_and_push.sh`, runs as the `watch-and-push` job: launchd on macOS, systemd on Linux, Task Scheduler on Windows. It logs to `agents/scripts/sync.log`.

### Prerequisites

- **macOS:** `brew install fswatch`
- **Linux:** `sudo apt install inotify-tools` or `sudo dnf install inotify-tools`

## Usage

Open any agent session and ask in plain words. `SKILL.md` routes the request to the right module.

## Getting started

If you installed by hand, fill in your data after setup:

1. **Identity first.** Fill in `identity/voice.md`, `identity/brand.md`, `identity/values.yaml` and `identity/bio-variants.md`.
2. **Set your objectives.** Fill in `operations/goals.yaml` with objectives, their priority and due date, and the `growth` limits. Work streams link to these objectives.
3. **Add your tools.** Append the apps, platforms and languages you use to `work/tools.jsonl`.
4. **Start capturing.** Bookmarks, contacts, streams and ideas go into their modules.
5. **Close and reopen the day.** `/eod` saves every open stream to `operations/streams/`, and `/pickup` reopens them the next morning.

## License

MIT
