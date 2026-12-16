# packs/

Role packs: optional add-ons for one kind of work. The core brain is role-neutral; `INSTALL.md`
tailors `work/WORK.md` to the owner from the interview, then installs the packs that fit.

## Contract

A pack mirrors the brain's layout. Installing it means:

1. Copy every file under `packs/<pack>/` except `WORK.fragment.md` to the same relative path in
   the brain root (`packs/engineering/skills/pr-split/` → `skills/pr-split/`). Never overwrite a
   file that already exists: report it instead.
2. Append `WORK.fragment.md` to the end of `work/WORK.md`.
3. Run `bash setup.sh`, which links the new skills and schedules any new job. During a first
   install, Phase 8 of `INSTALL.md` runs it: no extra run needed.

Uninstalling is the reverse, by hand. Packs stay in `packs/` after installation, so the brain
can install one later ("install the engineering pack").

## Available packs

| Pack | For | Adds |
|------|-----|------|
| `engineering` | People who ship code through pull requests | `work/reviews.jsonl` (code review checks), ADRs, skills `/pr-split` and `/pr-review-fix`, `references/browser-check.md`, weekly git worktree cleanup job (macOS) |

## Writing a new pack

Write one only when a second person with the same role would reuse it. A single owner's needs go
straight into their `work/WORK.md`. Keep it small: a fragment, the data files it introduces, and
skills that only make sense for that role.
