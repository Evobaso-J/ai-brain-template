# Work streams — checkpoints and capacity gate

Loaded from `SKILL.md` when a work stream starts, moves, or is left. Paths are under the brain root.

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

## Capacity gate — before a new work stream starts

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

