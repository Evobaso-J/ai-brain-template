---
name: eod
description: End-of-day close. Reads the agent sessions of every stream, git, PRs and (optionally) the issue tracker, and rewrites for each stream in operations/streams/ one consolidated state file (where we are, decisions, open threads, next step, blocker), the only source /pickup restarts from. Use when the user says "/eod", "end of day", "wrap up", "I'm done for today", "save my work", "what is still pending", or when a restore point is needed before shutting down. Trigger - /eod.
user-invocable: true
allowed-tools: Read, Write, Edit, Glob, Grep, Bash, ToolSearch, AskUserQuestion
---

# /eod — save the day at a stable point

The terminal dies on reboot, the brain does not. This skill writes into the brain what tomorrow
morning needs to restart without remembering anything: where we were, what was decided, what the
next step is. Sessions are not resumed: what matters ends up in the file.
`/pickup` reads exactly what this skill writes.

**Client support:** session transcripts (Step 1 and 1b) are read through
`agents/scripts/sessions.py`, which has a reader for Claude Code, Codex, Gemini CLI and Copilot CLI
sessions (`agents/scripts/clients/<name>.py`). Sessions of other clients (OpenCode, Antigravity,
Cursor) are invisible: their streams are updated only from git, PRs and the tracker. Which client
*runs* `/eod` does not matter: `--auto` gets the same prepared facts with every one of them.

Modes: interactive (default) and `--auto` (the 18:00 background job, `agents/scripts/eod_snapshot.sh`;
no questions).

**`--auto` works from prepared facts, never from commands.** The job runs
`agents/scripts/eod_context.py` first and puts its output in the prompt: the existing streams, the
session list, git and PR facts per repo (with the open PRs' latest reviews and comments), the
stale-brain check and the session digests (the end of each session, at most 12 KB each, the
newest sessions first: where a step below says 40 KB, `--auto` has what fits). Use those sections wherever a step below says to run
`sessions.py`, `git`, `gh` or `stale_brain.py`, and run no shell command: some clients cannot,
and the result must be the same with every client. What the facts do not cover (the tracker, if
your client has it as a tool) you may still look up. The only other differences in `--auto` are in
Steps 3 and 4.

**Paths:** every relative path in this skill (`operations/…`, `agents/…`, `work/…`,
`SKILL.md`, `references/…`) is under the brain root (`$BRAIN_DIR`, e.g. `~/ai-brain/`), whatever cwd
the session started in. Inside another repo, `SKILL.md` is a different file.

**Issue tracker (optional):** if an issue tracker such as Linear is connected via MCP, use its
`get_issue` / `list_issues` / notifications tools where this skill says "tracker". Skip otherwise:
every tracker step degrades to sessions + git + `gh`.

## What it does NOT do

- It does not post to chat tools or to the issue tracker.
- It does not create tracker issues or GitHub issues.
- It does not touch branches: no commit, no push, no stash.

## Step 1: collect the facts

1. Today's sessions, of every client, newest first (`--since` is in hours: use the hours since
   midnight, or more to cover a session that crossed it):
   ```bash
   python3 "$BRAIN_DIR/agents/scripts/sessions.py" --since 24 --json   # `python` on Windows
   ```
   One object per session: `client`, `session_id`, `cwd` (where it started), `started`,
   `last_active`, `title` (the client's title if it keeps one, else the first prompt),
   `first_prompt`, `turns` (user prompts) and `path` (the transcript). Discard sessions with ≤ 2 turns and no working
   `cwd`: they are passing questions, not work in flight. Also exclude:
   - **the current session**, if today it only ran `/eod`. If other work came first, that work
     counts like in any other session;
   - **sessions reopened by `/pickup` and then not worked on**: today's only exchange is the recap
     (prompt starting with "Read <...>/streams/<id>.md"). They update neither the stream,
     `updated`, nor "Where we are".

   Group into streams, first rule that applies wins:
   1. **Tracker key** (point 4): the stream is the key.
   2. **Opened by `/pickup`**: the session's `first_prompt` is `Read <...>/streams/<id>.md` →
      stream `<id>`. `/pickup` always opens new sessions, so their id is not in the file.
   3. **Existing stream**: the `session_id` appears in a file of `operations/streams/` or
      `operations/personal/streams/`, or the session was reopened by `/pickup` → update that
      file. This is how untracked work stays the same stream from one day to the next.
   4. **Work repo** (a worktree or a repo other than your hub directories and the brain):
      group by `git -C <cwd> rev-parse --show-toplevel`, so subfolders merge. Slug from the repo
      or branch name.
   5. **Hub** (a multi-repo parent directory, the brain itself, or any folder that is not a git
      repo, e.g. a client folder in Documents): one session = one stream, slug
      from the session title. Two sessions with the same title (e.g. after `/rename`) are the
      same stream.

   The stream's `cwd` is the repo toplevel, not the subfolder.
2. For each stream, first `[ -d "<cwd>" ]`. If the folder is gone (worktree removed): no git,
   "worktree missing" in Watch out, and the stream gets marked `→ archive` (Step 3). If `<cwd>`
   is not a git repo (`git -C "<cwd>" rev-parse` fails), skip this step and step 3: the facts
   come from the sessions and the tracker only. Otherwise:
   ```bash
   git -C "<cwd>" branch --show-current
   git -C "<cwd>" status --porcelain | wc -l
   base=$(git -C "<cwd>" symbolic-ref -q --short refs/remotes/origin/HEAD)
   git -C "<cwd>" rev-parse -q --verify "$base" >/dev/null || base=origin/main
   git -C "<cwd>" rev-list --count "$base"..HEAD
   git -C "<cwd>" log -1 --format='%cr | %s'
   ```
   No `git fetch` (slow, needs network): the count is against the local origin, write it that
   way in the stream ("+N vs local origin"). `origin/HEAD` is the repo's default branch; where it
   is broken (dangling symref) fall back to `origin/main`.
3. PRs of the branch (repo from the remote, `--state all` because the default hides merged ones):
   ```bash
   gh -R "$(git -C "<cwd>" remote get-url origin)" pr list --state all --head "<branch>" \
     --json number,title,state,isDraft,mergeable,reviewDecision,url
   ```
   Skip it on `main`/`master`: `--head main` returns old merged PRs and would archive the
   stream. If nothing comes back, say so: "no PR" is a fact, not a gap.
4. Tracker (optional): the key (`[A-Za-z]+-[0-9]+`, any team) is read from the branch, then the
   PR title, then the session title; store it uppercase. It only counts if the tracker's
   `get_issue` finds it; otherwise use a slug (Step 2). Take status, estimate, priority and
   project (needed for `objective` and `rank`, Step 2).
   If the tracker does not answer, write in the stream that the tracker status is not verified:
   do not let it disappear silently.
   **The tracker's suggested branch name is not the real branch**: do not use it to infer the
   path, the path comes from the sessions.
5. Existing streams: read `operations/streams/*.md`. A file with `updated` = today and `source`
   other than `auto` (a manual `/eod`, a checkpoint — see `references/workstreams.md` —
   or a hand edit) wins over the automatic reconstruction: do not overwrite that recap, only add
   the new facts. This holds for the 18:00 job after a manual `/eod` too.
6. Goals: read `operations/goals.yaml` (`objectives` and `growth`), only objectives with
   `scope: work`. Step 2 needs them to tie each stream to an objective and Step 6 for the capacity
   checks. An objective with `scope: personal` never appears in `/eod`.

## Step 1b: read each stream's sessions

The stream file is the only thing `/pickup` reopens: sessions are no longer resumed. What matters
in a session has to end up in the file, or tomorrow it is lost.

For each stream, read every session with work from the file's `updated` onward (new stream: from
today), not only today's: this covers the days `/eod` did not run. Find them with the same
`sessions.py` call as Step 1, `--since` widened to the hours since `updated` (add `--cwd <cwd>` to
narrow to one stream), grouped with the Step 1 rules. Older ones are already digested in the file:
do not reread them.

Read a transcript as a digest: `sessions.py show <session_id> | tail -c 40000`. It prints only
user prompts and the assistant's text replies (no tool calls, tool output, thinking or
`<system-reminder>` blocks); the `tail` keeps the last ~40 KB. A session it no longer finds: say
so in Watch out.

With more than 3 streams and a client that supports sub-agents, one sub-agent per stream: pass it the stream file path and the session
ids, it returns the facts for the Step 2 sections (what changed, decisions with who/when, open
threads with how far they got, traps). This keeps the digests out of your context.

From each digest keep: decisions made (and by whom), verified facts (PRs, merges, measured
numbers), threads in progress and how far they got, open questions, messages sent or to send.
Drop the path taken (attempts, commands, output): what counts is where it got, not how.

## Step 2: prepare one entry per stream

Write nothing here: prepare the content, files are written in Step 4.

One file per stream, `operations/streams/<id>.md`, where `<id>` is the tracker key lowercased
(`abc-1234`) or a short slug when there is no issue (`mcp-setup`).

**Personal projects, not work** (a repo you mark as personal, e.g. side projects outside your
work organisation): the file goes to `operations/personal/streams/<id>.md`, never to
`operations/streams/`. Read that folder too at point 5 to avoid duplicates. These streams do not
end up in the work summary. Flat frontmatter — one line per key, no nesting, so it reads with
`sed` without pyyaml:

```markdown
---
id: abc-1234
title: Card variant gallery route
status: active
objective: errors-down
rank: 2
stop_if: if the PR is not in review by 2026-11-28, I park it
resume_on:
linear: ABC-1234
prs: my-org/my-repo#5173
cwd: ~/projects/my-repo-worktrees/feature-x
branch: feature/abc-1234-card-variant-gallery-route
session_id: 4e92ffa4-8bee-45ef-ac02-30ccf4cd72ce
client: claude
next_step: rebase on origin/main and get the typecheck green again
blocker:
updated: 2026-11-18
source: eod
---

## Where we are
First line: the outcome, i.e. what changes for whom against the objective's `outcome`. Then 2-4
lines of verifiable facts: commits, PR status, tracker status. Never "almost done": write what is
verified and what is not.

## Decisions
Those still valid, one per line, with who and when ("Alex 02/12: …"). A superseded decision goes
out: it stays in the brain's git history.

## Open threads
One bullet per thread in progress (a PR, a deck, a measurement, a conversation with someone):
how far it got and what is missing.

## Watch out
What would bite you tomorrow morning if it were not written down: a pending rebase, a review to
answer, a typecheck red for a known reason.
```

**The body is rewritten, not appended to.** Base = current file + Step 1b facts; the result is
the state as of now, not a chronicle. No dated sections ("Update 02/12", "Added by /eod --auto"):
if an existing file has them, consolidate them into the four sections above. Remove what is
closed or superseded (PRs merged days ago, finished threads, resolved warnings); the history is
in the brain's git, which auto-commits. Goal: a file that reads in one minute.

Field rules:

- `status`: `active` (being worked on), `blocked` (depends on others, `blocker` required),
  `review` (PR open, ball in the reviewer's court), `parked` (suspended by choice — `/pickup`
  ignores it). `archived` only in `--auto`, for a finished stream (Step 3).
- No `priority` on the stream: priority lives only on the objective in `goals.yaml` (P0-P3) and
  the stream inherits it.
- `objective`: the `id` of an objective in `goals.yaml`, or `none` (off roadmap, flagged in
  Step 6). New stream, interactive: ask with your client's choice widget if it has one (e.g.
  `AskUserQuestion` in Claude Code), otherwise a numbered list; options = the objectives in
  priority order, "(Recommended)" on the one whose `linear:` is the issue's project, plus "none".
  In `--auto`: the objective whose `linear:` is the issue's project, otherwise `none`. On an
  existing stream do not change it.
- `rank`: order inside the objective, lower number first. If empty, derive it from the tracker
  priority of the issue (Urgent 1, High 2, Medium 3, Low 4, none or no issue 5). An existing
  `rank` is not touched: it may be a manual override.
- `resume_on`: a `YYYY-MM-DD` date before which `/pickup` does not open the stream (work already
  scheduled). Only the user sets it: an existing value is not touched; a date already past is
  cleared.
- `stop_if`: the limit set upfront, with a date ("if by X I don't have Y, I cut/park"). If
  missing, ask in interactive mode; in `--auto` leave it empty and flag it in Step 6.
- `session_id`: the sessions digested in Step 1b, comma separated, newest first, at most 5 (older
  ones drop out). It is not for resuming them (`/pickup` always opens a new session): it is for
  recognising them in Step 1 and knowing where the recap comes from. A session belongs to one
  stream only: if it worked on two keys, it goes to the stream it worked on last, and the other
  stream keeps its previous `session_id`s.
- `client`: the agent client of the newest session in `session_id` (`claude`, `codex`, `gemini`,
  `copilot`: the `client` field of `sessions.py`). `/pickup` reopens the stream in it. A stream
  without sessions keeps its value; a file without the field counts as `claude`.
- `linear`: one issue id (`ABC-1234`) or empty. Projects, other issues and notes go in the body.
- `prs`: `<owner>/<repo>#<n>`, comma separated, no notes in parentheses. PR status goes in
  "Where we are".
- `branch`: only the branch name, no comments.
- `next_step`: a concrete action, not a theme. "rebase on origin/main" yes, "continue" no.
- `updated`: today's date. `source`: `eod` interactive, `auto` from the job; the other values are
  `checkpoint` (written during the day) and `manual` (written by hand).

## Step 3: mark what is finished

A stream with a merged PR or a tracker issue whose status is completed or canceled is marked
`→ archive`. The move to `operations/streams/archive/` happens in Step 4, with `git mv` (never
`rm`): the recap stays searchable. In `--auto`, write `status: archived` in the file instead: the
job moves it after you finish. Say so in the final report, not silently.

## Step 4: confirm and write

Interactive: first show a table `stream · status · next_step · session`, with the streams to
archive marked `→ archive`, and ask for an ok. Only after the ok write the Step 2 files and run
the Step 3 `git mv`s: the brain auto-commits, so whatever you write before is already published.
If a reconstructed recap does not add up, say so instead of inventing: "3-turn session on this
worktree, I can't say where we are" is a legitimate entry: `status: active`, `next_step:
rebuild the state from <session>`, the reason in Watch out. Not `blocked`: that is only for
work that depends on others.

`--auto`: writes and archives without asking, `source: auto`, and the report lists what it
inferred with low confidence so it can be corrected the next morning.

The brain auto-commits and pushes shortly after every change (`agents/scripts/watch_and_push.sh`):
what you write lands on `origin/main` without review. No secrets in recaps.

## Step 5: run the capture triggers and the stale check

Two checks that close the loop, because nobody will say "save this":

1. **Capture triggers** — walk the "Capture Triggers" table of `SKILL.md` over the day just
   read. A decision with rejected alternatives, a brain fact proved wrong, a costly dead end, a
   measured number, a role discovered, a commitment made: if something fired, write it where the
   table says. Interactive: propose; `--auto`: write only what a verifiable fact supports.
2. **Stale check** — `python3 "$BRAIN_DIR/agents/scripts/stale_brain.py"` (the path the 18:00
   job allows). Put the first lines in the report. `WHO KNOWS` lines need the tracker, which the
   script does not have: resolve them yourself. For every entry you verified and that holds, set
   `checked_at` to today, so it stays on record when you looked at it. On stores with no TTL
   (`decisions.jsonl`) one `checked_at` is enough forever.

## Step 6: who is waiting on me

The principle: nobody should have to come and ask how far you got. Sources, to actually read:

- **Reviews**: `gh pr view <n> --json reviews,comments` on every open PR of the streams.
- **Tracker** (optional): notifications since this morning (paginate with `cursor` while
  `hasNextPage`): mentions and comments addressed to you.
- **Chat**: only what surfaces from today's sessions. Chat is not read directly: the report must
  not claim it was checked.

On these sources, look for these four cases:

1. **Direct request still unanswered.** A chat question, a review comment, a tracker ping
   addressed to you.
2. **Blocker stuck for more than 24 hours without escalation.** A `blocked` stream older than a
   day that nobody but you knows is blocked.
3. **Estimate slipped without saying so.** An estimate or a promised date passed, and no message
   saying so.
4. **Someone does not know something they should.** A scope changed, a decision made, a PR ready
   for review that nobody has seen.

Each case found becomes one line in the report and a short draft message: first the status, then
what is verified and what is not, then the next step. **Never sent from here:** the draft stays in
the report and the user sends it. In `--auto` list only the cases, without drafts. If you find
none, one line: nobody is waiting on anything.

Then the capacity checks, from `goals.yaml` `growth`:

1. **Too many fronts.** `active` streams over `max_active_streams`: list them by the objective's
   priority, then `rank`, and propose parking the last ones.
2. **Off roadmap.** `active` stream with `objective: none`: tie it to an objective, park it, or
   turn it into a pushback draft (`new_input_without_capacity`).
3. **Limit passed.** `stop_if` expired, or the objective's `due_date` within 5 working days with
   no PR in review: one line with the choice *close / cut / re-plan*. Re-planning means a draft
   message with the new date.
4. **No limit.** `active` stream without `stop_if`.

## Step 7: report

Short lines: how many streams saved, how many archived, what was left without `next_step` (a gap
to close now, not tomorrow), the Step 6 cases with their drafts, the capacity checks, one outcome
line per objective touched today (what changed for whom, not the task list: it is the material
for standups and deep dives), and the final line:
`/pickup` tomorrow morning to reopen.
