---
name: pickup
description: Morning restart. First checks in the issue tracker (optional) what changed since yesterday (issues new or reassigned to me, streams whose tracker status no longer matches), then reads the pending streams saved by /eod in operations/streams/ and for each one opens an iTerm tab with a new agent session in the right working directory, which reads the stream file and starts with a recap of the task's state. Use when the user says "/pickup", "where was I", "resume yesterday's work", "what did I leave pending", "pick up where I left off", "good morning, let's work". Trigger - /pickup.
user-invocable: true
allowed-tools: Read, Edit, Glob, Grep, Bash, ToolSearch, AskUserQuestion
---

# /pickup — reopen pending work, one tab per task

Counterpart of `/eod`. It rebuilds nothing from scratch: it reads the stable point saved last
night and reopens the work.

**Paths:** relative paths (`operations/…`) are under the brain root (`$BRAIN_DIR`, e.g.
`~/ai-brain/`).

**Client support:** opening the tabs (Step 3) currently works only with Claude Code in iTerm: it
types `claude` into each tab. With another client, print the `cd` and recap prompt per stream for
the user to start by hand.

**Questions:** "multiple-choice question" below means your client's choice widget if it has one
(e.g. `AskUserQuestion` in Claude Code), otherwise a numbered list in one message.

Arguments: `/pickup` (P0-P2 objectives automatically, the rest on request), `/pickup all`,
`/pickup abc-1527 abc-1529` (only those, case-insensitive, also searched among the personal
ones), `/pickup personal` (choose among the personal streams), `/pickup --dry-run` (shows what it
would open, opens nothing), `/pickup --no-tracker` (skips Step 0).

## Step 0: what changed in the tracker since yesterday (optional)

Only if an issue tracker such as Linear is connected via MCP; skip otherwise.

Streams are a snapshot of last night. What arrived afterwards (new issues, reassignments, reviews
that went through) is in no file. Ask the tracker, before opening tabs on a `next_step` that is
already dead.

Cutoff = the most recent `updated` among the streams (the last time `/eod` ran) **minus one day**:

```bash
last=$(grep -h '^updated:' "$BRAIN_DIR"/operations/streams/*.md \
  | sed 's/updated: *//' | sort -r | head -1)
date -j -v-1d -f %Y-%m-%d "$last" +%Y-%m-%d   # GNU: date -d "$last -1 day" +%F
```

The `-1d` is not paranoia: streams get rewritten during the day too (a window opened by
`/pickup` that updates its file), so `max(updated)` slides to today and without the margin the
search window closes itself. One day of overlap re-shows a few known issues, which costs nothing;
missing one costs a day.

Then two calls. First the tracker's `list_issues` with `assignee: "me"`, `updatedAt: <cutoff>`,
and fields title, status, status type, priority, creator, created/updated dates, url, project.
Check the parameter names on the tool schema before calling it. Second, the tracker's
notifications from the cutoff on: mentions and comments addressed to you, also on other people's
issues, which `list_issues` does not see. For both: if the response has `hasNextPage`, call again
with `cursor` until it is false. Without that, past the first 50 results issues get lost
silently.

Classify each result by matching it against the streams (match on the `linear:` field):

- **new, to triage** — no stream covers it. If the creator is not you, say who assigned it: it
  changes the real priority.
- **stale stream** — the stream exists but the tracker status no longer matches. Rule of thumb:
  status completed or canceled while the stream says `active` or `review` means the `next_step`
  written yesterday is already done or no longer needed.
- **someone is looking for you** — from the notifications: a mention or a comment addressed to
  you. Who, on which issue, what they ask, in one line.
  Review-request notifications count only if the request is to you as a person, not to a team.
  Check with `gh search prs "<title>" --state open -- "user-review-requested:@me"`: no result
  means it is a team request (e.g. a bulk PR across many repos), so it is noise.
- **aligned** — say nothing, it is noise.

For every **new** issue, check whether a `scope: work` objective in `operations/goals.yaml` needs
it (match on the tracker project `linear:` or on the theme). If none does, or if the `active`
streams are already at `growth.max_active_streams`, add a 1-2 line pushback draft to the row:
"I have X and Y in progress (objective, date): either one of them slips or this waits until
<date>". Draft only, do not send it.

Separate table, above the streams table. **These do not open tabs.** They are things to triage,
not streams: they open with `/pickup <id>` after the user decides. A stream marked stale still
opens, but the recap prompt must say the status changed.

Every row cites the issue as a **markdown link**: `[ABC-1234 Title](url)`, using the `url` from
the response. Id and title together, never the bare id, and never the raw URL in its own column:
the terminal makes the link clickable on the text.

If the tracker does not answer, say so in one line and go on with the streams. Step 0 is an extra,
not a gate.

## Step 1: read the streams

`operations/streams/*.md` (not `archive/`). Personal streams in `operations/personal/streams/*.md`
never open automatically: they are read only with explicit ids or with `/pickup personal`, which
skips Step 0 and the work-objective rules and asks with a multiple-choice question which
ones to open, listing first the streams tied to a `scope: personal` objective. Outside
`/pickup personal` only `scope: work` objectives are read. The frontmatter is flat, one line per
key:

```bash
for f in "$BRAIN_DIR"/operations/streams/*.md; do
  sed -n '2,/^---$/p' "$f" | sed 's/^/  /'; echo "  file: $f"; echo
done
```

Drop `status: parked`. Also drop streams whose `resume_on` (`YYYY-MM-DD`) is after today: they go
to "Not opened" with "resumes on <resume_on>". Also drop streams whose `cwd` no longer exists
(`[ -d "<cwd>" ]`, worktree removed): they go to "Not opened" with "worktree missing: update the
entry or archive it". This keeps them out of the Step 2 questions and the active-fronts limit.

A stream's priority is its objective's (`objective:` → `priority` in `operations/goals.yaml`,
P0-P3); `none` or missing has no priority and goes last. Sort by objective priority, then `rank`
ascending (empty = 5), then `updated` descending. A stream's **position** is `P<n>.<k>`: `k` is
its place (1, 2, …) inside the objective in this order. Without an objective: `--`.

**Streams without an objective** (`none` or missing field): before deciding whether to open it,
ask for the objective with a multiple-choice question, one per stream. Options: the objectives in
priority order, "(Recommended)" on the one whose `linear:` is the issue's project, plus "none".
Write the answer into the file's `objective:` field with Edit (the only write `/pickup` makes).

If the folder is empty or the latest `updated` is older than 3 days, say so and propose `/eod`
first: opening tabs on stale recaps is worse than not opening them.

## Step 2: show and choose

Table: `id · position · objective (due_date) · status · next_step · blocker · last updated`, plus
a `note` column for the stale flag from Step 0 and for an expired or missing `stop_if`.

The `id` column is a **markdown link**, as in Step 0. For a stream with `linear:` in the
frontmatter, use the issue URL from Step 0 if it returned one, otherwise your tracker's issue URL
pattern. A stream without `linear:` but with a PR in `prs:` (`owner/repo#number`): link the PR,
`https://github.com/<owner>/<repo>/pull/<number>`. With neither, `id` stays plain text. This
applies to the Step 4 report blocks too: every id you name is clickable.

Which ones open (`status` `active`, `review` or `blocked`; `blocked` too, the recap puts the
blocker in 🚧 Blocker):

1. **Automatically**: streams of P0, P1 and P2 objectives, except the stalled ones (below).
2. **On request**: streams of P3 objectives, without an objective, and the stalled ones: `active`
   with `updated` older than 7 days, with "stalled for N days: park it?" in `note` and in the
   option description. One multiple-choice question "Which ones do I open today, besides
   the automatic ones?", options in the order above with `next_step` in the description. More
   than 4: the first 3, the rest via "Other". No question if there are none.
3. **Active-fronts limit** (`growth.max_active_streams`): if the `active` streams chosen in points
   1-2 exceed it, one multiple-choice question "N are active, the limit is M: which ones
   stay out today?", with "(Recommended)" on the last ones in the order. `review` and `blocked`
   do not count: the ball is in someone else's court.

With `all` or with explicit ids: no questions, open what was asked. The ones not opened go to
"Not opened" with the reason. Step 0 issues open nothing.

## Step 3: open one tab per stream

For each chosen stream, exactly one tab, with a **new session**. Old sessions are not resumed:
`/eod` already digested their context into the stream file, and the frontmatter `session_id` is
not used here.

macOS + iTerm: open a tab in the current window (fallback: a new window), wait until the shell is
at its prompt, then type `cd <cwd> && claude --name '<position> - <title>' '<recap prompt>'`.
Minimal version (single-quote `<cwd>`, name and prompt for the shell, then escape `\` and `"` for
the AppleScript string):

```bash
osascript <<EOF
tell application "iTerm"
  activate
  try
    tell current window to set newTab to (create tab with default profile)
    set s to current session of newTab
  on error
    create window with default profile
    set s to current session of current window
  end try
  repeat 100 times
    try
      if is at shell prompt of s then exit repeat
    on error
      delay 1.0
      exit repeat
    end try
    delay 0.05
  end repeat
  tell s to write text ((character id 21) & "$escaped_cmd")
end tell
EOF
```

Without the wait the command gets eaten by the line editor; Ctrl-U (`character id 21`) clears
anything already in the line buffer. On another terminal, adapt the opening command (or keep a
helper script for it) — the rest of the skill does not change.

The session name (`claude --name` in Claude Code) is the Step 1 position plus the stream `title`, e.g.
`P1.2 - Card variant gallery route`. The `/resume` picker and the tab title then show at once
what matters most.

The recap prompt, always this one, with `<file>` = absolute path of the stream file:

```
Read <file>: it is the only source of past context (decisions, open threads, watch-outs). Then verify the real state: if the folder is a git repo, git status, commits vs origin/main, PR (gh pr view); tracker issue if any (status, description, project).
Answer ONLY with these sections, in this order, nothing before or after. At most 15 lines in total: fragments, no filler sentences, no repetition across sections.

## 📌 Task
[<issue id> <task name>](<url>) · <tracker project with link | omit>
<what has to be achieved, 1 line, from the issue description>

## ⏱️ On time?
<🟢 on time | 🟡 at risk | 🔴 late> — <why, 1 line>
Deadline: <stop_if (date + expected result) | due <due_date> of objective <id>> · <N> working days · remaining: <what is missing> ~<N> days
Deadline = the closer of stop_if and due_date. 🔴 expired or remaining > days left. 🟡 margin ≤ 1 day or an open external blocker. 🟢 otherwise. stop_if missing: say so here.

## 📊 Status
Tracker <status> · PR <#n status, CI, review | none> · branch <clean | N files>, <+N/-M> vs origin/main
<only if any: what changed since <file's updated>, what diverges from the file>

## 🚧 Blocker
<external only, one per line: who/what · what we are waiting for · since when | none>

## 🤔 Decision for me
<yes/no or A/B question | none>. With 🟡 or 🔴: close / cut / re-plan?

## ▶️ Next step
<one concrete action, doable now> (~<N> min)

Rules: write only facts verified now. If a check fails, write "not verified" without inferring.
Choices that depend on me go in 🤔, not in 🚧.
If the file's next_step is superseded, propose the new one.
Do not modify files until I confirm.
```

If Step 0 marked the stream stale, put one single line right before `Rules:` (not at the end,
where it would read like a format rule):
`Note: <ID> is <tracker status> in the tracker, say so in 📊 Status.`

The Task's "what has to be achieved" line comes from the issue description, not from the stream
file: the file says how far you got, not what has to be done.

Operational notes:

- The `cwd` comes from the stream file. Do not infer it from the tracker's suggested branch name:
  it does not match the real worktree.
- One call at a time, in sequence: AppleScript's `create tab` acts on the current window, and in
  parallel the tabs steal each other's focus.
- `--dry-run`: print the commands, open nothing.

## Step 4: report

Three blocks, in this order:

1. **New since yesterday** (from Step 0): issues to triage, stale streams, who is looking for
   you, with who assigned them. If there is nothing, one line: no news from the tracker.
2. **Opened**: id → cwd.
3. **Not opened and why**: parked, worktree missing, over the tab limit or
   `max_active_streams`, or Step 0 issues waiting for a decision (with the pushback draft, if
   any).

Close with the line of blockers to unblock today, if any.
