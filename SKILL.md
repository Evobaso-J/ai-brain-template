---
name: ai-brain
description: >-
  This skill should be used when the user asks to "add a task", "log a decision", "save
  bookmark", "prep for meeting", "weekly review", "write a post", "check my voice", "add a
  project", "playbook for", "note this", "remember this", "we decided", "from now on", "what do
  I have pending", "update the brain", "what is stale" — and ALSO without being asked, whenever
  a capture trigger in this skill fires: a decision with rejected alternatives, a brain entry
  proved wrong, a dead end worth a playbook, a measured number, a person's role discovered, a
  commitment made, or a piece of work that went idle.
version: 2.0.0
---

# AI Brain

A personal context OS: identity, content, knowledge, network, operations and work, kept as plain
files for any AI agent. This file is the single source of the brain's rules. Every relative path
below is under the brain root, the folder that holds this file, whatever the session's cwd.

## How to load

| Level | When | Content |
|-------|------|---------|
| L1 | Always | This file |
| L2 | On demand | One module's instructions, `<module>/<MODULE>.md` |
| L3 | As needed | `.jsonl`, `.yaml`, `.md` entries |

Never load every module. Max 2 hops from request to data.

## Routing

| Need | Read |
|------|------|
| Voice / brand / values / bio | `identity/IDENTITY.md` |
| Content ideas / posts / drafts | `content/CONTENT.md` |
| Bookmarks / research / learning | `knowledge/KNOWLEDGE.md` |
| Contacts / meetings / network | `network/NETWORK.md` |
| Tasks / streams / priorities / decisions / goals | `operations/OPERATIONS.md` |
| Work: projects / tools / decisions / playbooks | `work/WORK.md` |
| Work streams: checkpoints, capacity gate | `references/workstreams.md` |
| File conventions, freshness fields, P0-P3, schemas | `references/file-formats.md` |
| Automation scripts | `agents/AGENTS.md` |
| Role packs | `packs/README.md` |

## Core Rules

1. **Route first.** Find the module in the routing table above before loading any data.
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
    (`machine/instructions.md`).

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
| A commitment was made to someone, or received | `operations/streams/<id>.md` with an `objective` and `next_step`, after the capacity gate in `references/workstreams.md` (personal: `operations/personal/todos.md`) | Every commitment with a name attached. |
| A workstream moved: one of the checkpoint signals in `references/workstreams.md` | `operations/streams/<id>.md`, in the background | Every signal. Do not wait for `/eod`. |
| The user stated how they want work done, or corrected an approach | the module that owns it, as an instruction line | The rule, plus why. Not the incident. |
| A tool, version or convention changed under you | `work/tools.jsonl` or the module's instructions | Only if it changes what you would recommend or do next time. |
| A piece of work went to sleep or died | its entry's `status` (`paused` / `abandoned`) + `next_action` | "Still active" three months after the last commit is a lie the brain tells itself. |

**Don't capture**: what the repo, git history or the issue tracker already records; what only matters
inside the current conversation; a restatement of something already in the brain (fix the
original instead); anything you would have to invent to fill a required field.

**When in doubt**, drop one line in `~/notes.txt` and route it later. Capture cost has to stay near zero or capture stops happening.

## Work streams

A new work stream, a stream that moves, or leaving one: load `references/workstreams.md`. It holds
the checkpoint signals (save the stream as it moves, in the background) and the capacity gate
(objective + `stop_if` before new work starts, pushback when there is no capacity).

## Staleness — the check, not the hunch

`python3 agents/scripts/stale_brain.py` lists what is due for a re-check: entries past their
window, dead local paths, referenced PRs that meanwhile merged or closed, projects marked active
whose repo has not moved, and stores so empty their capture path is evidently unused. It never
writes. Issue-tracker refs are printed for the caller to resolve, since a script has no MCP.

It runs inside the weekly review and at the tail of `/eod`. Findings are work, not noise: either
fix the entry or set `checked_at`.

## Fast capture

Append one line to `~/notes.txt` and stop there: no routing, no questions. Ask your agent to empty
that file into the brain later. Between a perfect entry and no entry, take the line in `notes.txt`.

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

## References

- [Install Runbook](./INSTALL.md)
- [Agent Skills for Context Engineering](https://github.com/muratcankoylan/Agent-Skills-for-Context-Engineering) — structural reference
- [Anthropic Context Engineering Guide](https://www.anthropic.com/engineering/effective-context-engineering-for-ai-agents)
