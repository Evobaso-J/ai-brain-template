# Work Module

<!-- INSTALL.md tailors this file to the owner's role during installation: the role line, the
     tool `type` values, the project and playbook examples. Edit freely afterwards. -->

**Role:** <!-- e.g. "CRM specialist: Salesforce admin, campaign data, segmentation" or
"GIS analyst: QGIS + PostGIS, land-use maps for municipalities" -->

Active projects, the tools you work with, decisions, playbooks for recurring problems, and plans.

## Files

| File | Purpose |
|------|---------|
| `projects.jsonl` | Active and past projects (a client, a campaign, a map series, a codebase…) |
| `ideas.jsonl` | Ideas not started yet — raw, exploring, or shelved |
| `tools.jsonl` | Tools you use: apps, platforms, languages, datasets, services |
| `decisions.jsonl` | Non-obvious choices with the alternatives rejected — append-only |
| `playbooks.jsonl` | Recurring problems: symptoms, cause, fix |
| `plans/` | Plans, one Markdown file per piece of work |
| `templates/` | Reusable formats (report skeletons, query templates, briefs) |

## Schema

**projects.jsonl**
```json
{"id": "proj_YYYYMMDD_HHMMSS", "name": "...", "status": "active|paused|done|abandoned", "tools": ["..."], "location": "url, folder or null", "description": "...", "next_action": "...", "blockers": "... or null", "links": ["url1", "url2"], "goals_ref": "objective ID from goals.yaml or null", "notes": "...", "created": "YYYY-MM-DD", "updated": "YYYY-MM-DD"}
```

**ideas.jsonl**
```json
{"id": "idea_YYYYMMDD_HHMMSS", "title": "...", "status": "raw|exploring|ready|promoted|shelved", "tools": ["..."], "notes": "...", "created": "YYYY-MM-DD", "updated": "YYYY-MM-DD"}
```

**tools.jsonl**
```json
{"id": "tool_YYYYMMDD_HHMMSS", "name": "...", "type": "app|platform|language|dataset|service|library|hardware", "proficiency": "expert|proficient|learning", "notes": "...", "added": "YYYY-MM-DD"}
```

**decisions.jsonl**
```json
{"id": "dec_YYYYMMDD_HHMMSS", "title": "...", "status": "proposed|accepted|superseded|deprecated", "context": "...", "decision": "...", "rationale": "why this over alternatives", "consequences_positive": ["..."], "consequences_negative": ["..."], "risks": ["..."], "supersedes": "dec_... or null", "date": "YYYY-MM-DD"}
```

**playbooks.jsonl**
```json
{"id": "pb_YYYYMMDD_HHMMSS", "title": "...", "symptoms": ["..."], "root_cause": "...", "fix": "...", "tags": ["..."], "created": "YYYY-MM-DD"}
```

## Proficiency Levels

| Level | Meaning |
|-------|---------|
| `expert` | 5+ years, deep knowledge — assume full familiarity |
| `proficient` | 2–5 years, solid — may need occasional reminders |
| `learning` | < 2 years — explain from first principles |

## Workflows

**Summarize active work:**
1. Read `projects.jsonl`
2. Filter `status: active`
3. Present as a short list with tools and next action

**Add a project:**
1. Confirm: name, status, tools, location, description
2. Check for an existing entry by name before appending
3. Append to `projects.jsonl`

**Update a project:**
1. Find the entry by name
2. Append a new entry with updated fields — latest entry wins

**Recommend a tool or approach:**
1. Read `tools.jsonl` first
2. Prefer what is already there
3. Suggest something new only if nothing existing fits — note it as `learning` if unfamiliar

**Capture an idea:**
1. Check `ideas.jsonl` for a similar idea
2. Append with `status: raw`
3. When it starts, promote it to `projects.jsonl` and set the idea's status to `promoted`

**Log a decision:**
1. Read `decisions.jsonl` to check for duplicates
2. Confirm: context, decision, rationale, consequences (positive + negative)
3. Append with `status: proposed` — the owner promotes it to `accepted`

**Record a playbook:**
1. Read `playbooks.jsonl` for one with similar symptoms
2. If found, append an updated entry (latest wins). If new, append a fresh entry
3. Must include: symptoms, root cause, fix, tags

## Instructions

<instructions>
- Always check tools.jsonl before recommending a tool — prefer what is already used.
- Never create duplicate project entries. Check by name before adding.
- Calibrate explanations to the proficiency in tools.jsonl.
- Status values: active | paused | done | abandoned
- Cross-reference with operations/goals.yaml — projects map to objectives via `goals_ref`.
- Decisions are for non-obvious choices that rejected alternatives. Don't log standard ones.
- Playbooks are for problems hit more than once, or expensive enough to document the first time.

- **Save when**: a dead end cost more than ~30 minutes and can recur (playbook, with greppable
  symptoms); a choice rejected alternatives (decision); a project changes status or stops; a
  tool or convention changes what you would recommend next time.
- **Don't save**: what the tool of record (CRM, repo, ticket system, shared drive) already tells.
</instructions>
