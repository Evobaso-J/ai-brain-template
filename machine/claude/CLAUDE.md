# My AI Brain

<!-- This file is ~/.claude/CLAUDE.md (a symlink made by setup.sh), loaded in every session.
     setup.sh fills in the brain path on the first run. Edit freely: the rules below are examples. -->

My personal context OS lives at: `{{REPO}}/`

## How to load context

1. Read `{{REPO}}/SKILL.md` — routes to the right module based on the task
2. Read the relevant module file (L2) for domain-specific instructions
3. Load `.jsonl` data files (L3) only when the task requires specific entries

**Do not load all files at once.** Max 2 hops to any piece of information.

## Quick reference

| Need | Read |
|------|------|
| Route a task | `SKILL.md` |
| Behavioral rules | `AGENTS.md` |
| Voice / brand / values / bio | `identity/IDENTITY.md` |
| Content ideas / posts / drafts | `content/CONTENT.md` |
| Bookmarks / research / learning | `knowledge/KNOWLEDGE.md` |
| Contacts / meetings / network | `network/NETWORK.md` |
| Tasks / priorities / decisions / goals | `operations/OPERATIONS.md` |
| Work: projects / tools / decisions / playbooks | `work/WORK.md` |
| Automation scripts | `agents/AGENTS.md` |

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

## ai-brain auto-commits

The ai-brain repo (`{{REPO}}`) commits itself within seconds of every edit
(`sync: auto <date>` commits). Never commit there, and never list "commit" as a pending step or a risk.

## Secrets

Never ask the user to paste credentials, API tokens, PINs, or `sudo` passwords in chat.
Call `mcp__secret-prompt__request_secret` directly without offering first (installed by setup.sh
on macOS, see `machine/secret-prompt/`). Consume the returned `0600` file strictly inside the
command that needs it (e.g. `"$(cat "$file")"` or `sudo -S -p '' <cmd> < "$file"`), and never
print or copy its contents into chat.
