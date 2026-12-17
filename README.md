<p align="center">
  <img src=".github/assets/banner.svg" alt="AI Brain — a personal context OS for AI agents" width="100%">
</p>

<p align="center">
  <b>A second brain for any professional</b>: a CRM specialist, a GIS analyst, a software engineer, a lawyer.<br>
  It gives your AI agents structured context and loads only the part a task needs.
</p>

<p align="center">
  <a href="#-quick-start">Quick start</a> ·
  <a href="#-how-it-works">How it works</a> ·
  <a href="#-modules">Modules</a> ·
  <a href="#-a-day-with-the-brain">A day with the brain</a> ·
  <a href="#%EF%B8%8F-setup-in-detail">Setup</a>
</p>

<p align="center">
  <img alt="License: MIT" src="https://img.shields.io/badge/license-MIT-6366f1">
  <img alt="Works with" src="https://img.shields.io/badge/works%20with-Claude%20Code%20·%20Codex%20·%20Gemini%20CLI%20·%20Copilot%20CLI%20·%20Cursor%20·%20OpenCode-22d3ee">
  <img alt="OS" src="https://img.shields.io/badge/os-macOS%20·%20Linux%20·%20Windows-94a3b8">
</p>

---

## 🚀 Quick start

Open an agent **that runs on your computer** and tell it:

```text
Install my AI brain following https://github.com/Evobaso-J/ai-brain-template/blob/main/INSTALL.md
```

That's it. The agent interviews you for about 15 minutes and builds the brain around your answers.

> [!IMPORTANT]
> The brain is a folder on your disk. Agents on the same computer read and update it, and
> background jobs commit your changes and save your day. Install it from an agent that can run
> commands on your computer: **Claude Code** (terminal, editor, or the Code tab of the Claude
> desktop app), **Codex**, **Gemini CLI**, **Copilot CLI**, **Cursor** or **OpenCode**.
> A chat that cannot run commands, such as the Chat tab of the Claude desktop app or claude.ai,
> cannot install it and does not read it.

### What the install looks like

The agent follows [`INSTALL.md`](INSTALL.md):

```mermaid
flowchart LR
    A["🌍 Asks your<br>language"] --> B["📁 Copies the brain<br>into a local folder"]
    B --> C["🔐 Asks which parts of<br>the computer it may read"]
    C --> D["🎙️ Interviews you<br>~15 min"]
    D --> E["📐 Proposes the<br>brain's shape"]
    E -->|your yes| F["✍️ Writes the brain<br>runs setup.sh"]
    F -.->|optional| G["☁️ Private GitHub copy<br>for backup and sync"]
```

The GitHub step is optional. If you take it, the agent walks you through the account, the
repository and the sync, one step at a time.

<details>
<summary><b>Manual install</b> (with the GitHub CLI)</summary>

<br>

With the [GitHub CLI](https://cli.github.com):

```bash
NAME=ai-brain && gh repo create "$NAME" --template Evobaso-J/ai-brain-template --private --clone && cd "$NAME" && bash setup.sh
```

Then fill in the files yourself, as described in [Getting started](#-getting-started), or open
your agent inside the folder and ask it to "follow INSTALL.md from Phase 3".

</details>

---

## 🧠 How it works

Two files route every request, and the brain loads in **three levels**. Your agent never reads
the whole brain: it reads the router, picks a module, and opens data only if the task needs it.

```mermaid
flowchart TD
    Q(["💬 'Draft a post about last week's talk'"]) --> L1

    L1["<b>L1 · SKILL.md</b><br>always loaded<br>routes the request"]
    L1 --> L2a["<b>L2 · identity/IDENTITY.md</b><br>voice and brand"]
    L1 --> L2b["<b>L2 · content/CONTENT.md</b><br>ideas and drafts"]
    L1 -.->|not needed| L2c["L2 · network/ …"]

    L2a --> L3a[("<b>L3</b> voice.md")]
    L2b --> L3b[("<b>L3</b> drafts .jsonl")]

    classDef l1 fill:#6366f1,stroke:#4338ca,color:#fff
    classDef l2 fill:#a78bfa,stroke:#7c3aed,color:#1e1b4b
    classDef l3 fill:#67e8f9,stroke:#0891b2,color:#0f172a
    classDef off fill:#e2e8f0,stroke:#94a3b8,color:#64748b,stroke-dasharray:4
    class L1 l1
    class L2a,L2b l2
    class L3a,L3b l3
    class L2c off
```

| Level | File | When it loads |
| :---: | --- | --- |
| **L1** | `SKILL.md`, the `ai-brain` skill: routing, rules, capture triggers, request → action table | Always |
| **L2** | `MODULE.md`, one module's instructions | On demand |
| **L3** | `.jsonl` and `.yaml`, structured data | Only when needed |

`SKILL.md` is the only place the brain's rules live. Longer procedures sit in `references/`
(work streams, file formats), loaded when a task needs them. `AGENTS.md` only points to it.

### Design principles

| | |
| --- | --- |
| 📜 **Append-only** | Nothing overwrites a JSONL file, so its history stays. |
| ⏱️ **Just-in-time loading** | Each task loads only the module it needs. |
| 🗣️ **Voice first** | The agent reads `identity/voice.md` before it writes anything for an outside audience. |
| 🔗 **Cross-module references** | Knowledge feeds content, and network feeds operations. |

---

## 🧩 Modules

**Your context**

| Module | What lives there |
| --- | --- |
| 🪪 `identity/` | Voice, brand and values: who you are professionally |
| ✍️ `content/` | Ideas, drafts and published posts, threads and talks |
| 📚 `knowledge/` | Bookmarks, learning tracks, research notes |
| 🤝 `network/` | Contacts, relationships, meeting history |
| 🎯 `operations/` | Streams, goals, decisions, metrics |
| 💼 `work/` | Projects, tools, decisions and playbooks, tailored to your role |

**The machinery**

| Module | What lives there |
| --- | --- |
| 📦 `packs/` | Optional role packs, for example `engineering` with code review and PR skills |
| 🤖 `agents/` | Automation scripts |
| ⚡ `skills/` | Workflow skills such as `/eod` and `/pickup`, linked into each installed client's skills folder |
| 🪝 `hooks/` | Claude Code hook scripts, linked into `~/.claude/hooks/` |
| 🖥️ `machine/` | Machine config: the global instructions file, the settings the brain owns, CLI tools. See [machine/README.md](machine/README.md) |

---

## 🌅 A day with the brain

Open any agent session and ask in plain words. `SKILL.md` routes the request to the right module,
and everything you capture is committed for you.

```mermaid
flowchart LR
    P["☀️ <b>/pickup</b><br>reopens yesterday's<br>streams"] --> W["🛠️ Work<br>ask in plain words"]
    W --> S["💾 Auto-sync<br>commit on every edit"]
    S --> W
    W --> E["🌙 <b>/eod</b><br>saves every open stream<br>to operations/streams/"]
    E -.->|next morning| P
```

### Sync

| Trigger | What happens |
| --- | --- |
| A file edit, then 30 seconds without further edits | `git pull --rebase --autostash`, then commit, then push. Without a remote, commit only. |

One daemon, `watch_and_push.sh`, runs as the `watch-and-push` job: launchd on macOS, systemd on
Linux, Task Scheduler on Windows. It logs to `agents/scripts/sync.log`.

**Prerequisites:** `brew install fswatch` on macOS; `sudo apt install inotify-tools` or
`sudo dnf install inotify-tools` on Linux.

---

## ⚙️ Setup in detail

If you already have a clone, run the setup from inside it:

```bash
cd ai-brain
bash setup.sh
```

<details>
<summary><b>What <code>setup.sh</code> does</b>, step by step</summary>

<br>

1. **Finds your agents.** Looks for the clients it supports (`claude`, `codex`, `gemini` or its successor `agy`, `copilot`, `opencode`, `cursor`) and configures only the ones it finds. It installs no AI client: if it finds none, it stops with an error. The first one it finds among `claude`, `codex`, `gemini`, `agy` and `copilot` goes into `~/.config/ai-brain/agent`, the client the scheduled jobs run with; edit that file to switch.
2. **Points your agents at the brain.** Fills in the brain path in the global instructions file, `machine/instructions.md`. Step 8 links that file into each client it found (for example `~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md`, `~/.gemini/GEMINI.md`; full list in [machine/README.md](machine/README.md)), so your agent finds the brain from any terminal. That file stays short: it says the brain exists and when to load the `ai-brain` skill, which setup links into every client's skills folder. Any edit to a linked file is an edit in the repo, and the watcher commits it. Setup never overwrites an existing real file there. It warns instead, and `bash agents/scripts/sync_machine.sh --adopt <path>` hands that file over and keeps a backup.
3. **Merges Claude Code settings.** If Claude Code is installed, merges the keys the brain owns into `~/.claude/settings.json`: repo permissions, plugins, marketplaces, the status line and hook wiring. It never touches personal preferences such as `model`, `effortLevel` or `skillOverrides`. The list is in `machine/claude/settings-owned.json`.
4. **Installs the file watcher.** `fswatch` on macOS or `inotify-tools` on Linux, for the sync watcher.
5. **Schedules the jobs.** Sets up automatic git sync: it commits on every edit and pushes only if the brain has a remote. It also schedules the end-of-day snapshot and the daily health check, plus the weekly worktree cleanup if the engineering pack is installed. The jobs are declared once in `agents/scripts/setup_jobs.sh`, and an OS adapter in `agents/scripts/os/` installs them with the machine's scheduler: launchd on macOS, systemd user timers on Linux, Task Scheduler on Windows (through Git Bash, with Developer Mode on for links). See `agents/AGENTS.md`.
6. **Links the skills.** Symlinks the skills in `skills/`, and the ones listed in `skills/external.tsv`, into `~/.claude/skills/` if Claude Code is installed, and into `~/.agents/skills/` if a client that reads it is installed (Codex, Gemini CLI, Copilot CLI, Cursor, OpenCode).
7. **Links the hooks.** If Claude Code is installed, symlinks the hook scripts into `~/.claude/hooks/`.
8. **Deploys `machine/`.** See [machine/README.md](machine/README.md).

</details>

### Opt-in steps

You re-run `setup.sh` to pick up a new skill, and that run must not start a long Homebrew install
every time. So three steps are opt-in, and each needs its file in `machine/`:

| Flag | What it runs |
| --- | --- |
| `--install-brew` | Homebrew packages from `machine/Brewfile` |
| `--macos-defaults` | `machine/macos/defaults.sh` (restarts Dock) |
| `--node` | Node versions from `machine/node-versions` via fnm |

```bash
bash setup.sh --install-brew --macos-defaults --node
```

---

## 🌱 Getting started

If you installed by hand, fill in your data after setup:

- [ ] **Identity first.** Fill in `identity/voice.md`, `identity/brand.md`, `identity/values.yaml` and `identity/bio-variants.md`.
- [ ] **Set your objectives.** Fill in `operations/goals.yaml` with objectives, their priority and due date, and the `growth` limits. Work streams link to these objectives.
- [ ] **Add your tools.** Append the apps, platforms and languages you use to `work/tools.jsonl`.
- [ ] **Start capturing.** Bookmarks, contacts, streams and ideas go into their modules.
- [ ] **Close and reopen the day.** `/eod` saves every open stream to `operations/streams/`, and `/pickup` reopens them the next morning.

---

<p align="center"><sub>MIT License</sub></p>
