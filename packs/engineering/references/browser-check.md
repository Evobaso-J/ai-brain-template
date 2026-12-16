# Browser check (agent-browser)

The verification round that runs **after development is finished** — code written, `lint`/`typecheck`/`test`
green — and **before a human is asked to look at it**. Static checks prove the code compiles; this proves the
page still renders and the changed thing actually does something.

Driven by the `agent-browser` CLI (Vercel Labs). Install it so it is on `PATH` for every shell and every
sub-agent (e.g. via Homebrew), and allow-list it in your client's permission settings to avoid permission
prompts (in Claude Code: `Bash(agent-browser:*)` in `~/.claude/settings.json`).

Consumers: `/pr-review-fix`, `/pr-split`.

---

## 1. Does it apply?

Run the round only when the diff has a surface a human could look at. Decide from
`git diff --name-only <base>...HEAD`.

**Applies** — UI components and pages (`*.vue`, `*.tsx`, `pages/`, `components/`, `layouts/`), route middleware,
client plugins, hooks/composables a page renders through, CSS/Tailwind config, i18n message files, anything
changing a route or a rendered string.

**Skip** — backend-only (API handlers, resolvers, migrations), test-only, CI/config/docs, type declarations,
lockfiles, tooling.

The test: *could a reviewer see this change by opening a page?* No → skip, and say so in one line. A skipped
round that is reported is fine; a silently skipped round is not.

## 2. Pick a target

Try in order. Stop at the first that answers.

1. **Local dev server** — cheapest, no auth, the only option for unattended runs. Start it with the project's
   own dev script (e.g. `pnpm dev`). In a git worktree, check that the worktree has what the dev script
   needs (env files, symlinked helper dirs); keep worktrees outside the main checkout, since a nested
   worktree can make file watchers crash with `EMFILE`.
2. **Preview / QA env** — if it sits behind SSO, a fresh headless browser cannot log in. Reuse the human's
   session instead: `agent-browser --auto-connect <cmd>` (attach to the running Chrome) or `--profile Default`.
   If the first `open` does not reach the app, stop trying.
3. **Neither** → report `⏭ skipped — no reachable target` and move on. Never infer a result you did not observe.

## 3. The round

Pick the routes the diff actually touches — **max 3**. Use `--session` so parallel agents don't share one
browser, and always `close`.

```bash
BASE=http://localhost:3000              # or the preview URL
S=check-$$                              # session name, unique per agent

agent-browser --session "$S" open "$BASE/<route>"
agent-browser --session "$S" errors --clear      # drop pre-existing noise BEFORE interacting
agent-browser --session "$S" snapshot -i -c      # refs + structure: is the changed element there?
# exercise the change using the @refs from the snapshot:
agent-browser --session "$S" click @e7
agent-browser --session "$S" fill @e3 "test@test.com"
agent-browser --session "$S" errors              # page errors caused by the interaction
agent-browser --session "$S" console | grep -Ei 'error|warn'
agent-browser --session "$S" screenshot "<scratchpad>/<route>.png"
agent-browser --session "$S" close
```

Clearing errors before interacting is what keeps the round from blaming the diff for a pre-existing prod error.
Only what appears after the clear counts.

`errors` and `console` print nothing when the page is clean, so the `grep` exits 1 — that is the pass case, not a
failure. Do not run this snippet under `set -e` without guarding it (`|| true`).

Add, only when the diff earns it:

| Command | Use when |
|---|---|
| `a11y --json` | the diff changed markup or interaction (axe violations on the touched page) |
| `vitals --json` | the diff changed a render path and LCP/CLS could regress |
| `diff screenshot --baseline` | a baseline image exists for this route |
| `react renders stop` | investigating a re-render regression (needs `open --enable react-devtools`) |

`agent-browser skills get core` prints the CLI's own version-matched usage guide if you need more than the above.

## 4. Verdict

Three outcomes, nothing else.

| Verdict | Meaning | What to do |
|---|---|---|
| ✅ pass | route renders, changed element present, no new page/console errors | proceed |
| ⚠️ findings | renders but a new error, a missing element, or an a11y violation on touched markup | report inline; fix **only** if it falls inside the diff surface, otherwise defer with the reason |
| ⏭ skipped | no frontend surface, or no reachable target | one line saying which |

A ⚠️ is not automatically a blocker. A blank page or a thrown error on the route the diff changed is. A warning
that predates the branch never is.

## 5. Report

One line in the host skill's report, plus screenshot paths:

```
Browser: ✅ 2 routes (localhost) — no new errors
Browser: ⚠️ /items/[slug] — 1 page error: TypeError: Cannot read properties of null (reading 'slug')
Browser: ⏭ skipped — backend-only diff
```

## 6. Sub-agents

A sub-agent may not be able to invoke skills (in Claude Code the Skill tool only runs in the main conversation),
so **do not count on a spawned agent invoking `/agent-browser`**. Agents run the raw CLI shown above. Everything in this file works from a plain Bash call, which is the point.
