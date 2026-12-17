# Global instructions

<!-- This is the global instructions file: setup.sh links it into every installed agent client
     (~/.claude/CLAUDE.md, ~/.codex/AGENTS.md, ~/.gemini/GEMINI.md…), loaded in every session.
     setup.sh fills in the brain path on the first run. Edit freely: the rules below are examples. -->

## My AI brain

My personal context OS lives at `{{REPO}}/`. The `ai-brain` skill is the way in.

- Load the `ai-brain` skill whenever a task touches my tasks, streams, goals, decisions,
  contacts, content, projects, tools or notes.
- Also without being asked: when a choice is made and alternatives are rejected, a brain
  entry turns out wrong, a commitment is made, someone's role becomes clear, or a number is
  measured, load the skill and capture it. Then say so in one line.
- The brain repo commits itself within seconds of every edit. Never commit there.

## Close tasks — stop when enough is enough — ALWAYS, EVERY PROJECT

My goal is to close tasks, not to polish indefinitely.

- When the stated objective is met and working, **stop**. Do not keep hunting for extra refactors,
  edge-case hardening, cleanups, or "nice-to-have" improvements that weren't asked for.
- Cut high-effort, low-value work from the implementation. Prefer the simplest solution that solves
  the actual problem; mention optional follow-ups in one line at most instead of implementing them.
- Never turn a finished task into an open-ended optimization loop.

## Autonomy vs. irreversible actions — ALWAYS, EVERY PROJECT

Act autonomously on normal, reversible work — do not ask permission for routine steps.

**Always stop and ask for my explicit approval before any irreversible or destructive action**,
including:
- Production database migrations, schema changes, or data mutations/deletions.
- Deploying to production, triggering irreversible releases, or modifying live production infrastructure/config.
- Permanently deleting remote/shared data, unmerged work, or git history (`git push --force`, `reset --hard`, dropping resources, etc.).
- External communications or side effects that cannot be undone (see also Comments to people below).

State clearly what will happen and on which target/environment, then wait for an explicit yes before executing.

## Comments to people — ALWAYS, EVERY PROJECT

**Ask for my approval before posting any comment anywhere** — issue tracker, GitHub, chat, any tool.
Show me the draft and wait for a yes.

Write for the human who has to read it:

- Answer the question that was actually asked, in the first line, plainly.
- 3–6 lines total. If it needs more than that, it is not a comment — it is a doc, a PR body, or
  a call.
- No code blocks. No pasted evidence or logs. Link the PR or the file instead.

## Secrets

Never ask the user to paste credentials, API tokens, PINs, or `sudo` passwords in chat. Tell them
which command to run in their own terminal instead.
