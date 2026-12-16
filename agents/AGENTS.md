# Agents Module

Automation scripts for recurring tasks.

## Scripts

| Script | Purpose | When to run |
|--------|---------|-------------|
| `scripts/weekly_review.py` | Generate weekly review from data across modules | Every Sunday |
| `scripts/content_ideas.py` | Surface content ideas from bookmarks and notes | When stuck for ideas |
| `scripts/stale_contacts.py` | Find inner/active contacts overdue for outreach | Weekly |
| `scripts/stale_brain.py` | List entries due for a re-check: past their TTL, dead paths, PRs that meanwhile merged, projects marked active whose repo is idle, stores starved of entries. Read-only. `STALE_BRAIN_ISSUE_PREFIXES=ENG,OPS` enables the issue-ref check. | Weekly review, and at the tail of `/eod` |
| `scripts/brain_health.py` | Daily health check: launchd jobs loaded and exiting 0, watcher alive, nothing unpushed, no new CONFLICT/ABORTED in `sync.log`, yesterday's eod and the weekly cleanup (engineering pack) actually completed, no dangling symlinks in `~/.claude`. macOS notification only on failure; `health.log` always. `--self-test` injects one failure per check. | launchd `com.ai-brain.health`, Mon-Fri 10:00 |
| `scripts/eod_snapshot.sh` | Headless `/eod --auto` — writes `operations/streams/`. Add your issue-tracker MCP tools to its `ALLOWED` list if you use one. | launchd `com.ai-brain.eod`, Mon-Fri 18:00 |
| `scripts/worktree_cleanup.sh` (engineering pack) | Remove git worktrees under `$WORKTREE_CLEANUP_ROOTS` (default `~/projects`) whose PR is merged (or closed with nothing unpushed), or whose HEAD is already in the default branch. Never touches dirty or locked worktrees. `--dry-run` to preview. | launchd `com.ai-brain.worktree-cleanup`, Fri 09:00 |
| `scripts/link_common.sh` | Shared symlink helpers sourced by the three `sync_*` scripts. Not executable on its own. | never directly |
| `scripts/sync_skills.sh` | Symlink `skills/*` and the rows of `skills/external.tsv` into `~/.claude/skills/`. | `setup.sh` step 6 |
| `scripts/sync_hooks.sh` | Symlink executable scripts in `hooks/` into `~/.claude/hooks/`. | `setup.sh` step 7 |
| `scripts/sync_machine.sh` | Deploy `machine/`: symlink `~/.claude/CLAUDE.md` (and the Gemini/Codex/Copilot equivalents), dotfiles and Claude commands/scripts if present, copy VS Code config. `--adopt <path>` hands an existing file over to the brain (backs it up first). | `setup.sh` step 8, or by hand after editing `machine/` |
| `scripts/merge_settings.py` | Merge the keys declared in `machine/claude/settings-owned.json` into `~/.claude/settings.json`, append-if-absent. `--with-sounds` adds the sound hooks. | `setup.sh` step 3 |

## Usage

```bash
python agents/scripts/weekly_review.py
python agents/scripts/content_ideas.py
python agents/scripts/stale_contacts.py
```

## Instructions

<instructions>
- Scripts are read-only by default — they surface insights, they do not write data.
- After running a script, the human decides what actions to take and logs them in the relevant module.
- Scripts should be run from the repo root.
</instructions>
