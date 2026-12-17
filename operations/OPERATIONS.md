# Operations Module

Personal productivity: tasks, goals, decisions, meetings, and metrics.

## Files

| File                 | Purpose                                          |
| -------------------- | ------------------------------------------------ |
| `streams/`           | Work in flight: one file per stream, with the resume pointer |
| `personal/`          | Private todos and streams (side projects, not work): `personal/todos.md`, `personal/streams/`; never read by `/eod`, `/pickup` |
| `archive/`           | Inert copies of lists that were rebuilt, kept for reference |
| `goals.yaml`         | Quarter objectives (priority, due date, outcome) + `growth` work rules; read by `/eod`, `/pickup` |
| `decisions.jsonl`    | Decisions log with rationale                      |
| `meetings.jsonl`     | Meeting logs with action items                    |
| `metrics.jsonl`      | Weekly performance metrics                        |
| `reviews/`           | Periodic review documents, incl. 1:1 briefs       |

## Schema

**decisions.jsonl**

```json
{
  "id": "dec_YYYYMMDD_HHMMSS",
  "title": "...",
  "decision": "...",
  "rationale": "...",
  "date": "YYYY-MM-DD",
  "outcome": "pending|good|bad|mixed|n/a",
  "tags": ["..."]
}
```

**meetings.jsonl**

```json
{
  "id": "mtg_YYYYMMDD_HHMMSS",
  "date": "YYYY-MM-DD",
  "attendees": ["..."],
  "topic": "...",
  "decisions": ["..."],
  "action_items": ["..."],
  "notes": "..."
}
```

**metrics.jsonl**

```json
{
  "id": "met_YYYYMMDD_HHMMSS",
  "week": "YYYY-Www",
  "work": { "delivered": 0, "reviews_done": 0, "incidents": 0 },
  "content": { "posts_published": 0, "ideas_captured": 0 },
  "network": { "meaningful_convos": 0, "intros_made": 0 },
  "learning": { "hours": 0, "skills_practiced": [] },
  "notes": "..."
}
```

**streams/`<id>`.md**

One file per piece of work actually in flight. Streams are the only work task list: a stream
carries a working directory and a session to resume. Flat frontmatter, one line per key, so
it parses with `sed` without a yaml module:

```markdown
---
id: eng-1234                  # issue key lowercased, or a short slug
title: ...
status: active                # active | blocked | review | parked
objective: errors-down        # id from goals.yaml objectives, or none (= off roadmap)
rank: 2                       # order inside the objective, lower first; default from the issue priority
stop_if: ...                  # limit set upfront, with a date: "if by X I don't have Y, I cut it"
linear: ENG-1234              # one issue id (Linear or another tracker) or empty; projects and other issues go in the body
prs: acme/web#5173            # <owner>/<repo>#<n>, comma separated, no notes; or empty
cwd: ~/projects/my-repo-worktrees/feature-x
branch: feature/...
session_id: 4e92ffa4-...      # agent sessions digested, comma separated, newest first; the reboot-proof part
next_step: ...                # concrete action, not a theme
blocker:                      # required when status is blocked
resume_on:                    # optional YYYY-MM-DD: /pickup does not open the stream before this date
updated: YYYY-MM-DD
source: eod                   # eod (/eod by hand) | auto (18:00 job) | checkpoint | manual
---

## Where we are
## Decisions
## Open threads
## Watch out
```

Written by the `eod` skill, read by the `pickup` skill. Finished streams move to
`streams/archive/` with `git mv` — never deleted.

## Priority System

Priority lives on objectives in `goals.yaml`, never on streams. A stream inherits its
objective's level; `rank` orders streams inside the same objective.

| Level | Meaning             | Timeline    |
| ----- | ------------------- | ----------- |
| P0    | Critical / blocking | Today       |
| P1    | Important           | This week   |
| P2    | Planned             | This month  |
| P3    | Backlog             | No deadline |

## Workflows

**Add a task:**

1. New work: run the capacity gate in `references/workstreams.md` (objective + `stop_if`, pushback if over
   `growth.max_active_streams`). A task inside an existing stream skips it.
2. Note any blocked dependencies
3. Create or update `streams/<id>.md` with that objective (personal: `personal/todos.md`)

**Review priorities:**

1. Read `objective`, `rank`, `status`, `next_step` from `streams/*.md`
2. Show by objective priority P0 → P3, then `rank`
3. Surface anything overdue

**Log a decision:**

1. Title: what was decided (short)
2. Decision: the actual choice
3. Rationale: required — why this choice over alternatives
4. Date: today
5. Outcome: `pending` initially
6. Append to `decisions.jsonl`

**Log a meeting:**

1. Date, attendees, topic
2. Capture decisions made and action items
3. Append to `meetings.jsonl`
4. Turn action items into streams with owner and objective

**Close the day / reopen it:**

The terminal does not survive a reboot, the brain does. So the day gets saved as a set of
stream files, and the morning reopens them.

1. `/eod` at the end of the day — rebuilds the streams from the agent session transcripts
   (Claude Code, Codex, Gemini CLI and Copilot CLI, read by `agents/scripts/sessions.py`), git, open PRs and the issue tracker if connected, and writes
   `streams/<id>.md` with recap, `next_step` and `session_id`.
2. `/pickup` the morning after — opens one terminal window per stream in its `cwd` and starts
   the agent recorded in the stream (`client:`) on a recap of that task, through
   `agents/scripts/open_session.sh` (iTerm or Terminal on macOS, the first terminal found on Linux,
   Windows Terminal or a console window on Windows).
3. The `eod` background job (Mon-Fri 18:00, macOS and Linux) runs `/eod --auto` when the day was not
   closed by hand. It skips itself if it was.
4. `/eod` never publishes and never touches a branch.

**Weekly review:**

1. Run `agents/scripts/weekly_review.py`
2. Run `python3 agents/scripts/stale_brain.py` — fix each finding or set `checked_at` on it.
   Resolve the `WHO KNOWS` lines with the issue-tracker MCP; the script has no credentials.
3. Append metrics to `metrics.jsonl`
4. Save review doc to `reviews/YYYY-Www.md`

## Instructions

<instructions>
- Never add a stream without an objective (`none` is a valid, explicit answer). Ask if not provided.
- Never log a decision without a rationale. Reject incomplete entries.
- Decisions are append-only — never delete or modify. Add a follow-up entry if outcome changes.
- Action items from meetings should cross-reference the meeting ID in their context.
- Weekly review is mandatory — treat it as P0 every Sunday.

- **Save when**: there is a commitment with a name attached; a decision with rejected alternatives
  and its reason; a number that was measured (not estimated), with the method next to it.
- **Personal ≠ work**: personal todos (side projects, private errands) go in `personal/todos.md`
  and `personal/streams/`, never in `streams/`, which feeds work updates.
- **Don't save**: work in flight that has a working directory — that lives in `streams/`, written
  by `/eod`; a task that only says "continue X".
</instructions>
