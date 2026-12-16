# skills/

Personal sub-skills. Each skill lives in its own subdirectory with a `SKILL.md` file using the Agent Skills frontmatter format (`name`, `description`, optional `version`). `setup.sh` links them into `~/.claude/skills/` if Claude Code is installed, and into `~/.agents/skills/` if Codex, Gemini CLI, Copilot CLI, Cursor or OpenCode is (they all read that folder), so your agent finds them from any directory.

Examples of what belongs here: personal CLI helpers, domain translators, workflow macros, slash-command shortcuts.

## Bundled skills

Generic workflow skills that ship with the template. Edit or delete them freely.

| Skill | What it does |
|-------|--------------|
| `eod` | End of day: writes one restore point per work stream into `operations/streams/` (where things stand, decisions, open threads, next step, blocker) |
| `pickup` | Morning: reads the streams saved by `/eod` and reopens each one in its working directory with a recap |
| `debate` | Weighs competing opinions: one advocate per opinion, rebuttals, an independent judge, a verdict artifact |
| `unslop` | Cuts AI tells from any writing |

Role-specific skills ship in packs, not here: `/pr-split` and `/pr-review-fix` come with the
engineering pack ([`packs/README.md`](../packs/README.md)).

## How sync works

`agents/scripts/sync_skills.sh` (run by `setup.sh`) links two kinds of skills into `~/.claude/skills/` when Claude Code is installed, and into `~/.agents/skills/` when another supported client is:

1. **Local skills** — every non-empty `skills/<name>/` directory is symlinked as `<skills dir>/<name>`. If a skills dir is itself a symlink to this directory, there is nothing to link and that dir is skipped.
2. **External skills** — each row in [`external.tsv`](external.tsv) is either a git repo (cloned into `~/.cache/ai-brain/skills/<name>/`, refreshed on every run) or a `local:<path>` already on the machine. The file header documents both row formats.

The sync is one-way (brain -> machine), idempotent, and never overwrites an entry it did not create.

**Rule:** every name listed in `external.tsv` must also be listed in `.gitignore` as `/skills/<name>`. When a skills dir points at this directory, the external symlinks land inside the repo, and the auto-push daemon would otherwise commit them as absolute-path symlinks. For the same reason `/skills/synced/` (skills synced from claude.ai by Claude Code) is gitignored.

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
