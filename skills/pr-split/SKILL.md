---
name: pr-split
description: Decompose the current PR into a stack of smaller, atomic PRs with correct base refs. Trigger when reviewer signal indicates churn ("running circles") or when the user judges the PR too large to converge. Closes the original PR, opens N stacked PRs, leaves a navigation comment on the closed PR. Trigger - /pr-split.
user-invocable: true
allowed-tools: Bash, Read, Write, Grep, Glob, Agent
---

# pr-split: split current PR into a stack

Decompose a too-large PR into atomic stacked PRs. Each PR is small and self-contained so reviewers can converge instead of chasing churn across an oversized diff.

## When to invoke

- Reviewer-signal trigger: review-fix loops are surfacing adjacent issues each cycle (the "running circles" pattern). `/pr-review-fix` may suggest invoking this skill at its stop point.
- User judgment: PR is too tangled to land as one unit.

Do NOT invoke for cosmetic size — small PRs that converge cleanly do not need stacking. The cost of splitting is real (rebase work, multiple reviews).

## Hard rules

1. **Destructive operations require user confirmation.** Closing the original PR, force-pushing the new branches, deleting the original branch — each gets an explicit "yes" before running.
2. **Each stacked PR is atomic** — one coherent change, buildable and reviewable on its own.
3. **kebab-case branch names**, prefixed with the original branch slug and a stack index: `<original>/01-<slug>`, `<original>/02-<slug>`, …
4. **No co-author trailers** in commits.
5. **Never `git rebase -i`** (not supported in this harness). Use `git reset --soft` + selective staging, or `git cherry-pick` of atomic commits.

## Step 1: Resolve current PR and branch

```
gh pr view --json number,url,headRefName,baseRefName,body,state
git status --short
git log --oneline <base>..HEAD
git diff --stat <base>...HEAD
```

Abort conditions:
- No open PR for the current branch.
- Working tree has uncommitted changes — ask the user to commit or stash first.
- Current branch IS a base branch (main / master). Refuse.

## Step 2: Plan the stack

Read the current PR's:
- Open review comments — these often reveal natural cut lines
- Commit list and diff stats

Propose a stack of N atomic PRs (target N = 2–5; refuse N > 6 as overkill — ask the user to reconsider). For each chunk produce:

| Field | Notes |
|-------|-------|
| `index` | 01, 02, …; zero-padded for sort order |
| `slug` | kebab-case, 2–4 words, derived from the chunk's intent |
| `branch` | `<original-branch>/<index>-<slug>` |
| `base` | `main` for chunk 01; the previous chunk's branch otherwise |
| `commits` or `hunks` | which commits cherry-pick cleanly, or which files/hunks belong here |
| `summary` | one-liner describing the chunk's change, for the PR body |
| `title` | conventional commit prefix + summary |

Show the user the full plan as a table plus a tree:

```
main
└── feature/01-extract-types         (chunk 01: ...)
    └── feature/02-add-validation    (chunk 02: ...)
        └── feature/03-wire-route    (chunk 03: ...)
```

Ask: `Proceed with this stack? [yes / revise / cancel]`. Honour revisions.

## Step 3: Execute the split

For each chunk in order:

### 3a. Create the branch

```
git checkout -b <chunk.branch> <chunk.base>
```

For chunk 01, `<chunk.base>` is `main`. For chunk i > 1, it's the previous chunk's branch (now pushed).

### 3b. Apply this chunk's content

Pick ONE strategy per chunk, depending on how the original commits map:

- **Cherry-pick path** (preferred when original commits are already atomic):
  ```
  git cherry-pick <sha1> <sha2> ...
  ```
  Resolve any conflicts; do NOT pull in unrelated changes.

- **Hunk-staging path** (when commits are mixed):
  1. From the original branch, copy the working tree state for files in this chunk.
  2. On the new branch: `git checkout <original-branch> -- <file>` for each file, then `git restore --staged --worktree <file>` for files that should NOT change in this chunk.
  3. For partial-file splits: use `git add -p` to stage only the relevant hunks; commit; then `git restore <file>` to drop the rest.

After each chunk, run the project's checks (lint / typecheck / tests). Do not push a chunk that fails its own build — the stack must be green at every level.

### 3c. Commit

One commit per logical change inside the chunk. Conventional Commits. No co-author trailer.

### 3d. Push and open the PR

```
git push -u origin <chunk.branch>
gh pr create --base <chunk.base> --title "<title>" --body-file -
```

Body template (piped via stdin):

```markdown
## Summary
<one-liner>

## Stack
Part **<index>** of stack from #<original-pr-number>:
- 01 — <branch01> (#<pr01-num if created>)
- 02 — <branch02> (#<pr02-num if created>)  ← this PR
- 03 — <branch03>
- ...

## Issue
<reference the original PR's issue (e.g. a Linear or GitHub issue) if present>

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

Capture the new PR number; substitute into subsequent chunks' bodies as they are created. After the last chunk, go back and edit earlier chunks' bodies via `gh pr edit --body-file -` so the Stack section is fully linked.

## Step 4: Close the original PR

Confirm with the user before closing. Then:

1. Post a comment on the original PR with the full stack ladder:
   ```
   This PR has been split into a stack of <N> smaller PRs for easier review:
   - #<n1> <title1>
   - #<n2> <title2>
   - ...
   Closing this PR in favour of the stack.
   ```
2. `gh pr close <original-number>`.
3. Do NOT delete the original branch — leave it as a recoverable backup until the stack lands.

## Step 5: Rebase guidance (printed, not executed)

Print this to the user:

> When the bottom chunk lands, rebase the upper chunks:
> ```
> git checkout <chunk02-branch>
> git fetch origin
> git rebase origin/main
> git push --force-with-lease
> ```
> Repeat up the stack as each lower PR merges. Do not force-push to main.

Do NOT auto-execute force-pushes.

## Step 5.5: Browser check the stack head, once

The stack as a whole is the original diff, so verify it **once at the top of the stack** — not per chunk. A mid-stack
chunk is an intermediate state whose page may legitimately be half-finished; checking each one manufactures findings
nobody should act on.

Run the round from the top chunk's branch, per `<brain>/references/browser-check.md`: frontend surface
only, at most 3 touched routes, `open` → `errors --clear` → `snapshot -i -c` → exercise via `@refs` → `errors` +
`console` → `screenshot` → `close`. The local dev server is the right target here — the
chunks have no preview environment of their own yet.

A ⚠️ means the split dropped or reordered a hunk. Say which chunk is missing it; do not patch it in silently.

## Step 6: Output

Show the user:
- Original PR (now closed) with link
- Stack ladder with each PR URL and stack index
- Browser check on the stack head: `✅ N routes` / `⚠️ <route> — <first error line>` / `⏭ skipped — <reason>`
- The next concrete action: "Start review on the bottom chunk first."

## Recovery

If anything fails partway through (failed test on chunk 02, conflict you can't resolve cleanly), STOP. Do not push partial state. Tell the user:

- which chunks are already opened (and link them)
- which chunk failed and why
- the original branch + PR are still intact

Offer two options: (a) finish the failing chunk by hand and resume the skill, (b) close any partial chunks and abandon the split.
