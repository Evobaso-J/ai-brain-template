# Install the AI Brain — runbook for the installing agent

You are an AI agent (Claude Code, Codex, Gemini CLI, Copilot CLI, Cursor, OpenCode or similar)
and the person talking to you wants their own AI Brain. This file is your script. The person is
the **owner**. They may not be a developer: a CRM specialist, a GIS analyst, a teacher, a lawyer. Do not assume a terminal habit,
GitHub, or code.

This install is local: the brain is a folder on the owner's computer, linked into the agent
clients installed there, with background jobs scheduled there. It expects an agent that runs on
that computer and can run shell commands on it.

The result: a private folder (git-versioned, GitHub optional) that every future agent session
reads first. It holds who the owner is, how they work, their tools, projects and goals.

## Rules for the whole install

1. **Speak the owner's language.** Detect it from their first message and confirm it in your first
   question. Interview, proposals and every generated text the owner reads (`identity/*`,
   `work/WORK.md` role line and examples, goals) are in that language. File names, JSON keys and
   the agent-facing instructions (`SKILL.md`, `references/`, module instructions) stay in English.
2. **One question per turn**, with a recommended answer when there is one. Prefer a choice widget
   (e.g. `AskUserQuestion`) when your client has one.
3. **Consent before reading.** Read nothing on the machine outside the brain folder until the owner
   said yes to that category (Phase 3). A no is final for this install: do not ask again, do not
   work around it.
4. **Write only inside the brain folder** until Phase 8, and before Phase 8 tell the owner what
   `setup.sh` changes outside it.
5. **No invention.** A field you cannot fill from the interview or the scan stays empty. An empty
   field is honest; a plausible guess becomes a wrong fact the brain repeats for months.
6. Plain words. No jargon the owner did not use first. If a step fails, say what failed and what
   you will do, in one sentence.

## Phase 1 — Language and welcome

Greet in the owner's language, say in three lines what the brain is and that the install takes
about 15 minutes of conversation. Confirm the language.

**Which computer.** In PowerShell, or when `$env:OS` / `%OS%` is `Windows_NT`, it is Windows (do not
ask `bash`: with WSL installed it answers from Linux). Otherwise run `uname -s`: `Darwin` is macOS,
`MINGW…`/`MSYS…` is Windows (Git Bash), `Linux` is Linux; but `Linux` with `microsoft` in
`/proc/version` is WSL: the brain then serves only agents running inside WSL, so say so and ask
whether to continue. On Windows:
- Every command in this file is bash. If your shell is PowerShell, run each one through Git Bash:
  `& "$env:ProgramFiles\Git\bin\bash.exe" -lc "<command>"`. No Git Bash yet: Phase 2 installs Git
  for Windows, which brings it.
- `python3` in this file means the Python that works: on Windows try `python3`, then `python`,
  then `py` (`python3` is often a Store placeholder that does nothing).

## Phase 2 — Get the brain folder

Skip if you are already running inside a clone of this repository (`INSTALL.md` and `SKILL.md` in
the working directory).

**Second computer?** If the owner already has a brain on GitHub ("install my brain from
github.com/<user>/<name>"), log in to GitHub first (Phase 10, steps 2–3), then
`gh repo clone <user>/<name> <path>`, set the identity below if missing, and jump to Phase 8.

Ask where to put it; recommend `~/ai-brain`. Then:

```bash
git clone https://github.com/Evobaso-J/ai-brain-template.git <path> && git -C <path> remote remove origin
```

Git needs a name and an email to save versions, and someone who never used git has neither:
without them every save fails silently. Check `git -C <path> config user.email`; if empty, ask the
owner's name and set an identity for this folder only:

```bash
git -C <path> config user.name "<owner's name>"
git -C <path> config user.email "brain@localhost"
```

Phase 10 replaces the placeholder email if the owner moves the brain to GitHub.

Always local at this point, even if the owner has GitHub: the brain keeps full history through
local commits, and Phase 10 offers the GitHub copy once the brain exists. Do not bring GitHub up
before then.

No `git`? On macOS, `xcode-select --install`; on Windows, `winget install --id Git.Git -e`
(then open a new terminal so Git Bash is found); otherwise ask the owner to install it, and wait.
No Python 3 on Windows: `winget install --id Python.Python.3.12 -e`.

Work from inside the brain folder from now on.

## Phase 3 — Consent

Explain, in one short message, then ask one multi-select question:

> To set up the brain I can look at a few things on this computer. Each one is optional.
> What I read goes to the AI model in this conversation, like everything you type here.
> Nothing is saved anywhere except in your brain folder, and only after you approve it.

| Category | What is read | What is never read |
|----------|--------------|--------------------|
| `apps` | Names of apps and command-line tools installed on this computer (for every user of it) | How or when you use them |
| `config` | Existing AI agent setup: global instructions file size, plugins, skills, your git name | Conversation history, credentials, git email |
| `folders` | Names of folders in Documents, Desktop, projects (two levels) and which file types are common | File names, the content of any file |
| `calendar` | Through a calendar connector you already have in this agent: titles and attendees of the next 14 days and recurring meetings | Event descriptions, attachments, anything older |

`calendar` exists only if your client has a calendar or contacts connector (Google Calendar,
Outlook, Notion Calendar…): look for calendar or event tools in your own tool list. Without one,
say so and drop the row.

## Phase 4 — Scan

Run, with the categories the owner allowed:

```bash
python3 agents/scripts/gather_context.py --allow <apps,config,folders>
```

Keep the JSON in the conversation only: never write it to a file. With `calendar` allowed, read the
next 14 days through the connector. Then tell the owner, in at most 5 lines, what you learned
("you use QGIS and PostGIS, you have folders per municipality, you meet the planning office every
Tuesday"). Ask them to correct anything wrong.

Treat the scan as hints, not facts. `apps` covers the whole machine (a shared or work laptop has
tools the owner never uses), and web apps (Salesforce, HubSpot, Google Workspace…) never show up:
ask about them in the interview.

Signals worth extracting:

- **Role** from apps, CLI tools and file types (`.qgz .shp .gpkg` → GIS; Salesforce, HubSpot,
  `.csv` exports → CRM; `.ts .py` + `gh` → software).
- **Projects** from folder names that look like clients, campaigns, areas or repositories.
- **People** from recurring meetings: names and the meeting they share, nothing more.
- **Existing setup** from `config`: an existing global instructions file with many lines (e.g.
  `~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md`, `~/.gemini/GEMINI.md`) means the owner already
  wrote rules. Plan to merge them (Phase 8), never to overwrite them.

## Phase 5 — Interview

One question per turn, around 8 in total. Skip any the scan already answered; confirm instead.
Adapt words to the role. Suggested order:

1. What is your role, and what does a normal work week look like?
2. Which tools do you use most? (start from the scan list; ask about proficiency only for the top 3)
3. What do you deliver, and how often? (reports, segments, maps, campaigns, code…)
4. Who do you work with most, and on what?
5. What do you have to remember or repeat every time? (recurring problems, checks, client quirks)
   — this becomes playbooks and templates.
6. Do you write for an audience outside your team (posts, talks, newsletters)? Do you collect
   articles, papers or sources to come back to? — decide `content/` and `knowledge/`.
7. What are your 1–3 goals for the next three months? — becomes `operations/goals.yaml`.
8. How should the agent behave with you? (ask before sending messages, how brief, what never to do)
   — becomes the rules in `machine/instructions.md`. Show the template's example rules
   (close tasks, ask before irreversible actions, approve comments) and ask which to keep.
9. Do you often weigh options before a big decision? — decides the `/debate` skill.

Optional, if the owner writes externally: ask for one or two samples of their writing to fill
`identity/voice.md`.

## Phase 6 — Proposal

Show one table and wait for an explicit yes. The question list is a menu, not a quota: an
unanswered question leaves its files empty. Change it until the owner agrees.

| Part | Proposal |
|------|----------|
| Core modules | `identity/`, `operations/`, `work/` (always) |
| Optional modules | `content/` (keep only if Q6 = yes), `network/` (keep if Q4 named people), `knowledge/` (bookmarks, learning: keep if they collect sources) |
| `work/` tailored as | role line, tool types, project and playbook examples in the owner's words |
| Packs | from `packs/README.md` — e.g. `engineering` only if they ship code through pull requests |
| Skills | `/eod` and `/pickup` (daily restore points), `/unslop` (if they write), `/debate` (Q9) |
| First entries | the tools, projects, people and goals you will write (count per file) |

## Phase 7 — Generate

Write in the brain folder only.

1. **`work/WORK.md`**: fill the `Role:` line; replace the examples in the Files table with the
   owner's kinds of projects and templates; trim the tool `type` values to the ones that fit and add
   role-specific ones (`dataset`, `crm-object`, `map-layer`…). Keep the schema keys.
2. **`work/tools.jsonl`**, **`work/projects.jsonl`**: one line per confirmed tool and active project,
   following the schemas in `work/WORK.md` (ids `tool_YYYYMMDD_HHMMSS`, `proj_…`; increment the
   seconds to keep ids unique). A tool whose proficiency nobody stated gets `"proficiency": null`.
3. **`identity/`**: in `IDENTITY.md` replace the name/role placeholder; fill `values.yaml` and `brand.md`/`bio-variants.md` only
   from what the owner said; `voice.md` from samples, or leave it as the template says.
   Remove the placeholder comments you replaced.
4. **`operations/goals.yaml`**: fill `current_quarter`; one objective per goal (Q7), `scope: work`,
   priority, due date, outcome, `stop_if`. Ask for priority and `stop_if` if the owner did not give
   them (one question for all goals). `linear:` is any tracker id: leave it empty without one.
5. **`network/contacts.jsonl`** (if kept): one line per person from Q4 or the calendar: name, role
   if known, `how_met` (`work` for colleagues and clients), `circle` (`inner` for daily
   collaborators and their manager, otherwise `active`). Nothing else.
6. **`machine/instructions.md`**: add a `## Language` section ("Talk to me in <language>."), keep
   the example rules the owner kept in Q8, delete the others, add their own. If you delete "Comments
   to people", also delete rule 12 in `SKILL.md`, which points to it. Keep the `{{REPO}}` placeholders: `setup.sh` fills them.
   If the owner has an existing global instructions file (scan), read it only now, and only if they
   agree, and fold its rules in.
7. **Removed modules**: delete the folder, then `grep -rn "<module>/" . --exclude-dir=.git
   --exclude-dir=packs` and remove or reword every hit (routing tables in `SKILL.md`, `references/`,
   `machine/instructions.md`, other modules' cross-references, `README.md`,
   `references/file-formats.md`, `examples/`). Scripts tolerate a missing module: leave them.
   Leave no route pointing to a missing file.
8. **Packs**: install each one following the contract in `packs/README.md`.
9. **Skills the owner declined**: delete their folders from `skills/` and their rows in
   `skills/README.md`.

## Phase 8 — Machine setup

Tell the owner what happens next, then ask for a yes:

- Setup configures only the agent clients installed on this computer and installs none. Each one
  gets a link from its global instructions file to the brain's `machine/instructions.md`, so
  every new agent session finds the brain (paths per client in `machine/README.md`). An existing
  file is never overwritten: setup warns and stops there.
- The brain's skills, and the brain itself as the `ai-brain` skill, are linked into `~/.claude/skills/` if Claude Code is installed, and into
  `~/.agents/skills/` for Codex, Gemini CLI, Copilot CLI, Cursor or OpenCode.
- If Claude Code is installed, a few keys are added to `~/.claude/settings.json` (nothing removed).
- A background job saves the brain on every change (and pushes it, if it has a GitHub copy).
  Also a daily health check and the end-of-day snapshot, which runs the client named in
  `~/.config/ai-brain/agent`. On Windows these are Task Scheduler tasks in the `\ai-brain\`
  folder, and the brain checks for changes every 30 seconds instead of watching files. On Linux, if setup prints the `loginctl enable-linger`
  note, tell the owner the jobs run only while they are logged in, and give them that command.

**Windows only, before setup:** links need Developer Mode. Ask the owner to turn it on: Start,
type "developer settings", Enter, switch on "Developer Mode", confirm. Without it, skill folders
still work (setup falls back to junctions) but the global instructions file cannot be linked, and
setup says so.

Then run `bash setup.sh` (it also fills the `{{REPO}}` placeholders). If it reports an existing global instructions file (e.g. `~/.claude/CLAUDE.md`) and the owner
agreed to fold it in (Phase 7.6), run `bash agents/scripts/sync_machine.sh --adopt <that path>`
after an explicit yes for that command: it replaces their file with the link and keeps a backup.

`setup.sh` prints `WARN` for anything it could not do. Report each one in plain words with the fix.

## Phase 9 — Check and hand over

1. `python3 agents/scripts/brain_health.py`. Report problems, not the full log.
2. Summarize in at most 6 lines: what the brain knows now and where it lives.
3. Give the owner the first thing to try: "Open a new session and ask: what do you know about me
   and my work?"
4. Tell them how to keep it alive in one line each: say "remember this" when something matters;
   `/eod` at the end of the day; `/pickup` in the morning.

## Phase 10 — Optional: a copy on GitHub

Skip if `git remote get-url origin` already points to the owner's own repository (they installed
by hand with `gh repo create`). If it points to `Evobaso-J/ai-brain-template`, run
`git remote remove origin` first: that is the template, not their brain.

Tell the owner, in at most 5 lines, then ask yes or no:

> Your brain is versioned: every change is saved as a version, with its date. Ask me "what
> changed this week?" or "put X back as it was yesterday", even to undo a mistake an agent made.
> GitHub is a website that keeps copies of files. A private copy there keeps that whole history
> safe off this computer and lets you browse it from anywhere, even from your phone. It is also a
> backup if this computer breaks, and the same brain on another computer. Free and private: only
> you can see it. Want to set it up? 10–20 minutes, depending on whether you already have an account.

A no ends the install: tell them they can ask "set up GitHub for my brain" any time, and this
phase runs again. On a yes, go step by step and wait for the owner after each one.

1. **Account.** Ask whether they have a GitHub account.
   - Yes → step 2.
   - No → send them to https://github.com/signup: email, password, username, a short puzzle, then
     the code GitHub emails them. If asked for a plan, choose **Free**; skip the questionnaire.
     Tell them the username is public, the brain is not. They do this in the browser, you cannot do
     it for them, and you never ask for their password. Wait until they say it is done.
   - Warn them in one line: GitHub may later email them to turn on two-step verification. They
     should do it, with an authenticator app on the phone, or the account gets locked.
2. **GitHub CLI.** You run this, not the owner: `gh --version`. If missing: macOS with Homebrew
   `brew install gh`; macOS without Homebrew, send them to https://cli.github.com, button
   "Download for macOS", then double-click the downloaded file and follow it (do not install
   Homebrew for this: it asks for the computer's password). Linux: the instructions on
   https://cli.github.com for their distribution. Windows: `winget install --id GitHub.cli`.
3. **Log in.** `gh auth status`. If not logged in, the owner runs one command themselves, because
   it asks questions only they can answer:
   ```bash
   gh auth login --hostname github.com --git-protocol https --web --clipboard
   ```
   - If your client runs shell commands typed in the chat box, tell them how (e.g. `!` followed
     by the command in Claude Code, Gemini CLI or Copilot CLI).
   - Otherwise, guide them: on macOS press Cmd+Space, type "Terminal", Enter; paste the command,
     Enter. On Windows: Start, "Terminal".
   - What they will see: a yes/no question (press Enter), then a code already copied for them and
     "Press Enter to open github.com in your browser" (press Enter). In the browser: sign in, paste
     the code, click **Continue**, then **Authorize GitHub CLI**. Back in the terminal it says
     "Logged in as <username>".
   Then you run `gh auth status` to confirm, and `gh auth setup-git`, so the background sync can push.
4. **Create the repository and push.** Ask the name; recommend `ai-brain`. First give the brain
   GitHub's private email, so the owner's real address never appears in the history:
   ```bash
   git config user.email "$(gh api user --jq '"\(.id)+\(.login)@users.noreply.github.com"')"
   ```
   Then, inside the brain:
   ```bash
   gh repo create <name> --private --source . --remote origin --push
   ```
   Always `--private`: the brain holds names, goals and work details.
5. **Sync.** Nothing to install: the background job sees the new `origin` and from now on pushes
   after every save. Check it: `git status -sb` shows `main...origin/main` with nothing ahead.
   `python3 agents/scripts/brain_health.py` reports no unpushed commits.
6. Give them the link (`gh repo view --json url -q .url`) and one line on the second computer: open
   the agent there and say "install my brain from <link>" (Phase 2 handles it).

