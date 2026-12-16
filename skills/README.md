# skills/

Personal sub-skills. Each skill lives in its own subdirectory with a `SKILL.md` file using Anthropic's Agent Skills frontmatter format (`name`, `description`, optional `version`). `setup.sh` links them into `~/.claude/skills/`, so Claude Code finds them from any directory.

Examples of what belongs here: personal CLI helpers, domain translators, workflow macros, slash-command shortcuts.

## Bundled skills

Generic workflow skills that ship with the template. Edit or delete them freely.

| Skill | What it does |
|-------|--------------|
| `eod` | End of day: writes one restore point per work stream into `operations/streams/` (where things stand, decisions, open threads, next step, blocker) |
| `pickup` | Morning: reads the streams saved by `/eod` and reopens each one in its working directory with a recap |
| `debate` | Weighs competing opinions: one advocate per opinion, rebuttals, an independent judge, a verdict artifact |
| `unslop` | Cuts AI tells from any writing |
| `pr-split` | Splits an oversized PR into a stack of small atomic PRs with correct base refs |
| `pr-review-fix` | Bounded review-fix loop on an open PR: blocking comments only, one re-review, then stop |

`pr-split` and `pr-review-fix` run the browser round described in [`references/browser-check.md`](../references/browser-check.md).

## How sync works

`agents/scripts/sync_skills.sh` (run by `setup.sh`) links two kinds of skills into `~/.claude/skills/`:

1. **Local skills** — every non-empty `skills/<name>/` directory is symlinked as `~/.claude/skills/<name>`. If `~/.claude/skills` is itself a symlink to this directory, there is nothing to link and the phase is skipped.
2. **External skills** — each row in [`external.tsv`](external.tsv) is either a git repo (cloned into `~/.cache/ai-brain/skills/<name>/`, refreshed on every run) or a `local:<path>` already on the machine. The file header documents both row formats.

The sync is one-way (brain -> machine), idempotent, and never overwrites an entry it did not create.

**Rule:** every name listed in `external.tsv` must also be listed in `.gitignore` as `/skills/<name>`. When `~/.claude/skills` points at this directory, the external symlinks land inside the repo, and the auto-push daemon would otherwise commit them as absolute-path symlinks. For the same reason `/skills/synced/` (skills synced from claude.ai by Claude Code) is gitignored.

## Layout

```
skills/
  <skill-name>/
    SKILL.md          # frontmatter + prompt body
    ...               # optional scripts, data, sub-files
```

## Minimal SKILL.md

```markdown
---
name: my-skill
description: One-line hook describing when this skill should activate.
---

# my-skill

Prompt body. Invoked when the description matches the user's request or the user types the slash command.
```
