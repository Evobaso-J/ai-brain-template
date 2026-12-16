---
name: pr-review-fix
description: Bounded review-fix loop for an open PR. If no review is present yet, runs an unbiased review agent first. Applies ONLY blocking/correctness comments within the PR's diff surface, defers nits and adjacent issues by replying on the PR thread (no follow-up issues created), then runs exactly one re-review pass before stopping. Prevents the "running circles with these reviews" pattern. Trigger - /pr-review-fix.
user-invocable: true
allowed-tools: Bash, Read, Edit, Write, Grep, Glob, Agent
---

# pr-review-fix: bounded review-fix loop

Apply reviewer feedback to the current PR with hard done-criteria so the loop converges. The rule: fix only blocking/correctness comments inside the PR's diff surface; everything else gets a reply on the thread and is left untracked (no follow-up issues). If the PR has no review yet, generate an unbiased one first, then converge on it.

## Hard rules (do not relax)

1. **Maximum two passes.** Pass 1: apply existing comments. Pass 2: ONE re-review after fixes. Any new findings in pass 2 → a reply on the thread, not fixes (no follow-up issues). Then stop.
2. **Diff surface is law.** In-scope = the files and lines this PR actually changes (`git diff <base>...HEAD`). Any comment that targets code the PR did not touch is deferred with a polite reply on the thread (no follow-up issue).
   - **Docs are never scope creep.** A `docs/**` edit that describes this PR's own behaviour change is part of the change, not an unrelated file. Never revert, un-stage, or `git checkout <base> --` it to shrink the PR, and never promise a "separate docs pass" — follow-up docs passes rarely happen. If the docs are missing, that is a finding to apply, not to defer.
3. **Blocking-only.** Comments classified as nit, style, naming preference, "while you're in there", or refactor-suggestion are deferred unless the user explicitly opts them in.
4. **No co-author trailers** in commit messages (triggers classifier blocks per project history).
5. **Leave the preview env alone.** If the project has a preview/QA environment that auto-updates on every push, the fixes you push are reflected automatically — no manual redeploy needed.
6. **Re-verify a frontend fix in a browser.** Applied fixes are edits to rendering code; a green `typecheck` does
   not prove the page still loads. Step 6.5 runs the browser check after the push. It may report `⏭ skipped` — it
   may not be omitted.

## Step 1: Resolve the PR

```
gh pr view --json number,url,headRefName,baseRefName,body,state
```

Abort if no PR exists or if state is not OPEN.

## Step 2: Determine the diff surface

Compute the in-scope surface — the files and lines this PR changes:

```
gh pr view --json baseRefName
git diff --name-only <base>...HEAD   # in-scope files
git diff <base>...HEAD               # in-scope lines
```

Any reviewer comment targeting a file NOT in this list is out-of-scope and is deferred with a reply on the thread (not tracked). No PR-body scope block is read or required.

## Step 3: Fetch reviewer comments — or generate a review if none exist

Collect every open thread. Use both endpoints — they cover different surfaces:

```
gh api repos/{owner}/{repo}/pulls/{number}/comments --paginate
gh pr view {number} --json reviews,comments
```

Build a list of `{id, file, line, author, body, thread_state}`. Filter out resolved threads and threads you have already replied to in a prior run (look for a marker comment from this skill).

**If no review and no open comments exist** (nobody has reviewed the PR yet), generate one before proceeding:

1. Spawn an independent reviewer with NO biases — give it only the PR diff and a neutral brief. Prefer a fresh reviewer sub-agent if your client supports sub-agents (in Claude Code, the `code-reviewer` subagent via the Agent tool, or `/code-review high`); otherwise do the review yourself from the diff and the brief alone. Brief:

   > Review PR #N purely on its merits. Here is the diff (`git diff <base>...HEAD`). Surface correctness bugs, security issues, and broken contracts in the changed code. Do not assume any prior intent or scope beyond what the diff shows. Report findings as `{file, line, severity, description}`.

2. Treat the agent's findings as the comment list for Steps 4–7. Mentally tag them like any reviewer comment (apply / defer-*).

This guarantees the loop always has a review to converge on, even on a fresh PR.

## Step 4: Classify each comment

For each comment assign one tag. Be strict — when in doubt, default to **defer**.

| Tag | Examples |
|-----|----------|
| **apply** | logic bug, null/undefined handling, security issue, broken type, missing test for changed code path, wrong API contract |
| **defer-out-of-scope** | comment targets a file the PR did not change (outside the diff surface) |
| **defer-nit** | naming, formatting, JSDoc wording, "consider extracting", "you could use X helper" |
| **defer-adjacent** | improves code the PR did not touch, or unrelated refactor of touched code |
| **clarify** | reviewer asked a question; needs a reply, not a code change |

Show the classification table to the user before applying anything. Ask:

> Apply this plan? Comments to fix: N. Comments to defer: M. Comments to clarify: K. [yes / revise / cancel]

Honour any "revise" requests (e.g. user moves a comment from defer-nit → apply).

## Step 5: Apply fixes (pass 1)

For every **apply** comment:

1. Read the file at the referenced line.
2. Make the minimal change. Do not refactor surrounding code. Do not rename unrelated identifiers.
3. After all fixes, run the project's checks. Probe in order — use whatever is present:
   - `pnpm lint && pnpm typecheck && pnpm test` (or `npm` / `yarn` equivalents)
   - or `mise run check`, `make check`, etc.
   - If you cannot find any check command, ask the user which to run.
4. Fix any failures you introduced. Do not chase pre-existing failures unless they block the build.

## Step 6: Commit and push

Compose a single commit message summarising the fix batch. Conventional Commits format. **No co-author trailer.**

```
fix(pr-review): address blocking review comments

- <one-line per fix, referencing comment author or file>
```

Then `git push`.

## Step 6.5: Browser check the applied fixes

Development on this pass is finished — verify it in a real browser before replying on threads and closing out.
Full procedure: `<brain>/references/browser-check.md`.

- **Applies?** Only if the files you edited in Step 5 include a frontend surface (`*.vue`, `pages/`,
  `components/`, `layouts/`, CSS, i18n). A pure type/test/config fix → `⏭ skipped — <reason>`.
- **Target:** prefer the local dev server here. A preview env auto-updates on push (rule 5) but the
  redeploy lags, so a check straight after the push can be reading the pre-fix build. Use the preview env only
  once the deploy has landed, via `agent-browser --auto-connect …` if it sits behind SSO.
- **Round:** the routes the *fixed* lines render into, max 3 — `open` → `errors --clear` → `snapshot -i -c` →
  exercise via `@refs` → `errors` + `console` → `screenshot` → `close`.
- **On ⚠️:** if the fix broke the page, that is a regression *you* introduced — fix it in the same pass and
  amend/append a commit. This does **not** consume the pass-2 budget; it is part of pass 1. Any other finding is
  deferred with a reply like the rest.

## Step 7: Reply to deferred and clarify comments

For each **defer-*** comment, post ONE reply on the thread. Do not create any GitHub issue or tracker ticket (no follow-up trackers by design):

```
gh api repos/{owner}/{repo}/pulls/{pr}/comments/{comment_id}/replies -f body="Deferred (not tracked): <reason: out-of-scope per PR contract / nit / adjacent refactor>. Keeping this PR focused."
```

For each **clarify** comment, draft a one-paragraph reply and post it via the same replies endpoint. Do not promise future changes.

## Step 8: Pass 2 — one re-review only

Invoke an independent reviewer. Prefer a fresh reviewer sub-agent if your client supports sub-agents (in Claude Code, the `code-reviewer` subagent via the Agent tool, or `/code-review high`); otherwise do the review yourself from the diff and the brief alone. Brief it explicitly:

> Review PR #N. Focus on correctness regressions introduced by the latest commit. Do NOT surface nits, style, or adjacent refactors. In-scope is the PR's diff surface only (`git diff <base>...HEAD`) — anything touching code the PR did not change is intentionally deferred.

Collect findings:

- If a finding is a **correctness regression caused by pass 1**, fix it in a small follow-up commit and push. This does NOT start a third pass.
- All other findings (including new comments from the agent) → deferred with a reply on the thread (not tracked) and STOP. Do not apply them.

## Step 9: Stop

Print the summary:

- PR URL
- Comments applied: N (with one-line description each)
- Comments deferred: M (replied on thread, not tracked)
- Comments clarified: K
- Browser check: `✅ N routes (<target>) — no new errors` / `⚠️ <route> — <first error line>` / `⏭ skipped — <reason>`
- Pass 2 result: clean / N regressions fixed / N new findings deferred (replied on thread, not tracked)
- **Done. No further passes.**

If the user disagrees with the stop, tell them to either opt the deferred comments into this branch explicitly, or run `/pr-split` to break this PR into smaller pieces where the deferred work can land cleanly.

## Loop-detection guard

Before starting, check whether this PR has been touched by `/pr-review-fix` before in the current session or recent history:

```
gh pr view {number} --json comments -q '.comments[].body' | grep -c "Deferred (not tracked):"
```

If the count is already > 0 AND the user is invoking the skill again, ask:

> This PR has been through `/pr-review-fix` already. Running it again risks the "running circles" pattern. Options: (a) stop and merge, (b) `/pr-split` into stacked PRs, (c) run anyway (you confirm scope is still bounded).

Do not auto-proceed.
