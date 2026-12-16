# AI Brain — Agent Instructions

Routing: see `SKILL.md`. This file defines behavioral rules, conventions, and the request → action decision table.

## Core Rules

1. **Route first.** Read `SKILL.md` before loading any data. Identify the module.
2. **Load lazily.** Never load every module. Read only what the current task needs.
3. **Voice first.** Read `identity/voice.md` before drafting any content for external audiences.
4. **Append only.** JSONL files are append-only — mark as `"status": "archived"` instead of deleting.
5. **Rationale required.** Decisions must include a `rationale` field. Reject incomplete entries.
6. **Explicit objective.** A work stream carries an `objective` from `operations/goals.yaml`
   (or an explicit `none`) and inherits its P0-P3 from it. Streams have no `priority` of their
   own. Ask if not provided. Every objective has `scope: work` or `scope: personal`: work streams
   link only to `work` objectives, personal streams only to `personal` ones, and nothing that
   reports on work (`/eod`, `/pickup`, capacity checks) reads a `personal` objective.
7. **Read before write.** Before appending to a data file, confirm the entry doesn't already exist.
8. **Cross-reference modules.** Knowledge informs content; network informs operations; work informs identity.
9. **Update timestamps.** Set the `updated` field when modifying any tracked entry, and `checked_at`
   when you verify one against reality without changing it. A verified entry and a never-revisited
   entry must not look alike.
10. **Correct, don't stack.** When something you just learned contradicts an entry, fix that entry
    (append a corrected one for JSONL — latest wins) and say in the notes what changed. Appending a
    second truth next to the first leaves the reader to guess which one holds.
11. **Capture unprompted.** The triggers below fire on what happened, not on being asked. Nobody
    will say "log this": if a trigger fired, write it, then mention it in one line.
12. **Never post a comment unapproved, and keep it short.** Any comment to a person — issue
    tracker, GitHub, chat — needs my explicit yes on the draft first, and must stay 3–6 readable
    lines with no code blocks or pasted evidence. Full rule in the global instructions file
    (`machine/claude/CLAUDE.md`).

## Capture Triggers — keyed on what happened

The table further down ("When User Asks To…") only fires on a request. This one fires on a
situation, which is how most things worth keeping actually arrive. Check it at the end of any
substantial piece of work, and whenever one of these lands mid-task.

| It happened | Write it here | The bar |
|-------------|---------------|---------|
| A choice was made and alternatives were rejected | `work/decisions.jsonl` (about the work itself) or `operations/decisions.jsonl` (way of working) | Non-obvious only. A standard choice with no rejected alternative is not a decision to log. |
| Something in the brain turned out to be false | fix **that** entry, set `updated` | Always. A wrong entry costs more than a missing one. |
| An entry was checked and still holds | same entry, set `checked_at` | Always, and it is one field — cheaper than re-deriving it next month. |
| A dead end cost more than ~30 minutes and could recur | `work/playbooks.jsonl` | Second occurrence, or first if expensive. Symptoms must be greppable. |
| A number was measured (hours, cost, error rate, baseline) | the entry that makes the claim | Measured, not estimated. Write the method next to the number. |
| Someone's role, ownership or decision power became clear | `network/contacts.jsonl` (+ `interactions.jsonl` for the exchange) | Anything you had to ask two people to find out. |
| A commitment was made to someone, or received | `operations/streams/<id>.md` with an `objective` and `next_step`, after the capacity gate below (personal: `operations/personal/todos.md`) | Every commitment with a name attached. |
| A workstream moved: one of the signals in "Workstream checkpoints" below | `operations/streams/<id>.md`, in the background | Every signal. Do not wait for `/eod`. |
| The user stated how they want work done, or corrected an approach | the module that owns it, as an instruction line | The rule, plus why. Not the incident. |
| A tool, version or convention changed under you | `work/tools.jsonl` or the module's instructions | Only if it changes what you would recommend or do next time. |
| A piece of work went to sleep or died | its entry's `status` (`paused` / `abandoned`) + `next_action` | "Still active" three months after the last commit is a lie the brain tells itself. |

**Don't capture**: what the repo, git history or the issue tracker already records; what only matters
inside the current conversation; a restatement of something already in the brain (fix the
original instead); anything you would have to invent to fill a required field.

**When in doubt**, drop one line in `~/notes.txt` and route it later. Capture cost has to stay near zero or capture stops happening.

## Workstream checkpoints — save the stream as it moves

A stream file has three writers across the day:

| When | Who writes | Signals |
|------|-----------|---------|
| Start of day | `/pickup` reads the streams and reopens each one in its own tab | "/pickup", "let's resume", "where was I", "what did I leave open". If it is the first session of the day and no task is given, suggest it in one line, don't run it: it opens terminal tabs |
| During the day | the background checkpoint below | the table below |
| End of day | `/eod` writes a restore point for every stream | "/eod", "wrapping up", "end of day", "save my work", "what is still open", a shutdown or reboot announced. Suggest it in one line if the user leaves for the day without running it |

`/eod` reconstructs the day from transcripts, and a reconstruction is weaker than a note written
on the spot. So save the stream file whenever one of these happens. Don't wait to be asked.

| Signal | Example |
|--------|---------|
| A new stream starts | a new task, client request, campaign or branch is started with no stream file. Run the capacity gate below **before** the checkpoint |
| The deliverable changed state | sent for review, approved, published, merged, delivered, closed |
| The ticket or request changed state | moved to In Progress / In Review / Done; estimate or scope changed |
| `next_step` changed | a milestone was reached (data cleaned, draft approved, tests green) or a plan was dropped |
| The ball left my court | waiting for a review, an answer, a client, another team: set `blocked` + `blocker` or `review` |
| A decision changed the scope | something was cut, deferred or added |
| I am leaving the stream | "break", "meeting", "back to this later", "tomorrow", "signing off", or I switch project/topic in the same session |
| A risky step is next | bulk update, mass send, data import or deletion, force push: write the restore point first |

**How to save — in the background, never blocking the work:**

1. Start one background sub-agent that inherits the context, if your client supports it (in
   Claude Code: `Agent` with `subagent_type: "fork"`), so the prompt can be one line:
   `checkpoint stream <id>: <the signal>`.
2. The fork writes only `operations/streams/<id>.md` (personal: `operations/personal/streams/<id>.md`).
   It uses the frontmatter and sections of `skills/eod/SKILL.md` step 2, with `source: checkpoint`
   and `session_id` = the current session if your client exposes it, otherwise empty. It asks no questions: on a new stream, `objective`
   and `stop_if` come from the capacity gate; if the gate did not run, it applies the `--auto`
   rule of `/eod` step 2 (objective from the issue's tracker project, else `none`; `stop_if` empty).
3. If the file exists, the fork updates the fields and adds new facts. It never overwrites a
   recap written by hand.
4. Keep working. Do not wait for the result. Mention it in one line only if the fork fails.

No background sub-agents (other client, headless, or you are already a sub-agent)? Do the same
write inline, in one edit.
Skip it for a read-only question or for 2-turn sessions with no stream: those are not workstreams.

### Capacity gate — before a new work stream starts

Two things at the moment new work arrives: set the limit before starting, and push back when
there is no capacity instead of absorbing the input. `/pickup` does it in the morning; this gate
does it during the day. It runs in the main loop, before
the work starts and before the checkpoint fork. It applies to any new work stream: an issue
started, a request from anyone, a commitment received. It does not apply to
personal streams or to a task that belongs to an existing stream.

1. Read the `scope: work` `objectives` and `growth` from `operations/goals.yaml`, and count `status: active` in
   `operations/streams/*.md`.
2. One message with two questions, with your client's choice widget if it has one (e.g.
   `AskUserQuestion` in Claude Code), otherwise as numbered lists:
   - **Objective**: the objectives in priority order, "(Recommended)" on the one whose `linear:`
     is the issue's project, plus "none (off roadmap)".
   - **Stop if**: "by the objective's due_date", "within 1 week", "within 2 weeks"
     (written as a date plus the result expected by then); free text via "Other".
3. If the active streams are already `growth.max_active_streams`, or the objective is `none`:
   do not start. Show the active streams in order, then ask once: park one of these (which),
   reply with a pushback, or start anyway. Pushback = a 2-3 line draft following
   `growth.new_input_without_capacity` (what is in progress, objective and date, what slips or
   until when this waits), never sent without my yes (rule 12).
4. Then start the work and the checkpoint, with the answers in `objective` and `stop_if`.

Starting anyway is allowed: it is my call. Skipping the question is not.

## Staleness — the check, not the hunch

`python3 agents/scripts/stale_brain.py` lists what is due for a re-check: entries past their
window, dead local paths, referenced PRs that meanwhile merged or closed, projects marked active
whose repo has not moved, and stores so empty their capture path is evidently unused. It never
writes. Issue-tracker refs are printed for the caller to resolve, since a script has no MCP.

It runs inside the weekly review and at the tail of `/eod`. Findings are work, not noise: either
fix the entry or set `checked_at`.

## Quick Reference

- **Content** → read `identity/voice.md`, match patterns in `content/posts.jsonl`, draft, log
- **Contact lookup** → `network/contacts.jsonl` + `network/interactions.jsonl`
- **Content idea** → append to `content/ideas.jsonl`
- **Task / todo** → new or existing stream in `operations/streams/<id>.md` (personal: `operations/personal/todos.md`)
- **Weekly review** → `python agents/scripts/weekly_review.py`
- **What am I working on** → `work/projects.jsonl` filter `status: active`

## File Conventions

- **`.jsonl`** — one JSON object per line, append-only, schema comment on line 1
- **`.yaml`** — structured configuration, human-readable hierarchy
- **`.md`** — narrative content, freely editable, headers mark sections
- **`templates/`** — reusable formats, do not modify directly

### ID Format

All new JSONL entries use `{type}_{YYYYMMDD}_{HHMMSS}` as `id`. Example: `contact_20260423_174200`.

### Freshness Fields

- `created` — when the entry was first written. Never changes.
- `updated` — when its content last changed.
- `checked_at` — when it was last verified against reality, whether or not anything changed.

`stale_brain.py` reads `checked_at` first, then falls back to `updated`, then `created`. So an
entry you verified today stops being reported today, without pretending it was rewritten.

### Priority Levels

Set on objectives in `operations/goals.yaml`; streams inherit them.

| Level | Meaning | Timeline |
|-------|---------|----------|
| P0 | Critical / blocking | Today |
| P1 | Important | This week |
| P2 | Planned | This month |
| P3 | Backlog | No deadline |

## When User Asks To…

| User says | Action sequence |
|-----------|----------------|
| "Add contact / save person" | Confirm name, role, how met → append to `network/contacts.jsonl` |
| "Prep for meeting with Y" | Read `network/contacts.jsonl` (filter by name) → read `network/interactions.jsonl` → check `operations/streams/` for pending items involving them → summarize |
| "Save bookmark / save this link" | Extract URL + title → assign tags → append to `knowledge/bookmarks.jsonl` |
| "Add a task / todo / remind me" | Task inside an existing stream → update that stream. New work → capacity gate (objective + `stop_if`) → create the stream in `operations/streams/<id>.md`. Personal items → `operations/personal/todos.md` |
| "Log a decision" | Confirm rationale is present → append to `operations/decisions.jsonl` |
| "What are my priorities?" | Read `operations/goals.yaml` objectives → read `objective`/`rank`/`status`/`next_step` from `operations/streams/*.md` → group by objective (P0 first, with `due_date`), then `rank` → flag active streams over `growth.max_active_streams` and streams with `objective: none` |
| "What am I working on?" | Read `work/projects.jsonl` → filter `status: active` → sort by `next_action` presence → show blockers |
| "Which tools do I use?" | Read `work/tools.jsonl` → group by type |
| "I have an idea / project idea" | Check `work/ideas.jsonl` for duplicates → append with `status: raw` |
| "Add project" | Confirm name/status/tools → append to `work/projects.jsonl` |
| "Who am I / my background / my skills" | Read `identity/IDENTITY.md` → load `identity/voice.md` and `identity/brand.md` |
| "Log a work decision" | Confirm context + decision + consequences → append to `work/decisions.jsonl` |
| "Playbook for X" | Read `work/playbooks.jsonl` → filter by symptoms/tags → if none found, offer to create one |
| "What patterns do I use for X?" | Read `work/tools.jsonl` + `work/playbooks.jsonl` → summarize |
| "Write a post about X" | Read `identity/voice.md` → check `identity/brand.md` for pillar alignment → draft → log to `content/ideas.jsonl` or `content/posts.jsonl` |
| "Weekly review" | Run `agents/scripts/weekly_review.py` → review `operations/metrics.jsonl` → check stale contacts → update `operations/goals.yaml` → plan `content/calendar.md` |
