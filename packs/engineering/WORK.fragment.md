## Engineering pack

Installed from `packs/engineering/`. Adds code review checks, ADRs and the PR skills.

| File | Purpose |
|------|---------|
| `reviews.jsonl` | Code review checks and anti-patterns — append-only |

Decisions about architecture are ADRs: same schema as `decisions.jsonl`, `id` prefix `adr_`.
Tool `type` gains `framework|infra`.

**reviews.jsonl**
```json
{"id": "rv_YYYYMMDD_HHMMSS", "check": "...", "category": "correctness|security|performance|maintainability|operational-readiness|anti-pattern", "type": "checklist|anti-pattern", "severity": "critical|high|medium|low", "tags": ["..."], "created": "YYYY-MM-DD"}
```

### Dev loop

1. **Review** → `/pr-review-fix` on an open PR: one bounded review-fix pass, then a single
   re-review. `/pr-split` when the PR is too large to converge. Human merges.

**Prep for code review:**
1. Read `reviews.jsonl`
2. Filter by `category` or `tags` relevant to the PR's domain
3. Present checks grouped by category, highest severity first

- **Don't save**: what git history, the PR or the repo's own docs already tell.
