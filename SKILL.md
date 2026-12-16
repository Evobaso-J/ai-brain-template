---
name: ai-brain
description: This skill should be used when the user asks to "add a task", "log a decision", "save bookmark", "prep for meeting", "weekly review", "write a post", "check my voice", "add a project", "log a decision", "playbook for", "note this", "remember this", "we decided", "from now on", "what do I have pending", "update the brain", "what is stale" — and ALSO without being asked, whenever a capture trigger in AGENTS.md fires: a decision with rejected alternatives, a brain entry proved wrong, a dead end worth a playbook, a measured number, a person's role discovered, a commitment made, or a piece of work that went idle.
version: 1.0.0
---

# AI Brain

A personal context OS for any professional. Manages identity, content, knowledge, network, operations, and work context with AI assistance through progressive disclosure.

**Important**: This skill uses progressive disclosure. Module-specific instructions are in each subdirectory's `.md` file. Only load what's needed for the current task.

## When to Activate

Activate this skill when the user:

- Requests content creation (posts, threads, talks, newsletters) — load `identity/voice.md` first
- Asks about personal brand, positioning, or bio
- Wants to look up or manage contacts and relationships
- Needs meeting preparation or follow-up
- Asks for weekly reviews or goal tracking
- Needs to save bookmarks or research notes
- Logs tasks, priorities, or decisions
- Captures project ideas, decisions, tools, or playbooks for recurring problems
- Asks "what am I working on" / "which tools do I use"

And — this is the half that used to be missing — **without being asked**, when a situation in the
`AGENTS.md` "Capture Triggers" table fires. Those triggers are keyed on what happened, not on a
request: nobody says "log this". Check them at the end of any substantial piece of work.

**Trigger phrases**: "add a task", "my priorities", "log a decision", "save this link", "prep for meeting with X", "who is Y", "weekly review", "write a post", "my voice", "add a project", "what am I working on", "playbook for", "today's priorities", "note this", "remember this", "we decided", "from now on", "what do I have pending", "wrapping up the day", "let's resume", "update the brain", "what is stale".

**Fast capture**: append one line to `~/notes.txt` and stop there — no routing, no questions.
Ask your agent to empty that file into the brain later. When the choice is between a
perfect entry and no entry, take the line in `notes.txt`.

## Core Concepts

### Progressive Disclosure Architecture

| Level | When Loaded | Content |
|-------|-------------|---------|
| **L1: Metadata** | Always | This `SKILL.md` — routing + activation |
| **L2: Module Instructions** | On-demand | `[module]/[MODULE].md` per domain |
| **L3: Data Files** | As-needed | `.jsonl`, `.yaml`, `.md` entries |

Max 2 hops from request to data.

### File Format Strategy

- **JSONL** (`.jsonl`): append-only logs — ideas, posts, contacts, interactions, decisions, projects, tools, playbooks
- **YAML** (`.yaml`): structured configs — goals, values, circles, learning
- **Markdown** (`.md`): narrative content — voice, brand, calendar, streams, notes
- **XML** (`.xml`): complex prompts — content generation templates

### Append-Only Data Integrity

JSONL files are **append-only**. Never delete entries:
- Mark as `"status": "archived"` instead of removing
- Preserves history for retrospectives and pattern analysis

## Detailed Topics

### Module Overview

```
ai-brain/
├── identity/      → Voice, brand, values (READ FIRST for content)
├── content/       → Ideas, drafts, posts, calendar
├── knowledge/     → Bookmarks, research, learning
├── network/       → Contacts, interactions, intros
├── operations/    → Streams, goals, decisions, meetings, metrics
├── work/          → Projects, ideas, tools, decisions, playbooks, plans
└── agents/        → Automation scripts
```

### Identity Module (Critical for Content)

**Always read `identity/voice.md` before generating any content.**

Contains:
- `voice.md` — tone, style, vocabulary, patterns
- `brand.md` — positioning, audience, content pillars
- `values.yaml` — core principles
- `bio-variants.md` — platform-specific bios
- `prompts/` — reusable generation templates

### Content Module

Pipeline: `ideas.jsonl` → `drafts/` → `posts.jsonl`

- Capture ideas immediately to `ideas.jsonl`
- Develop in `drafts/` using `templates/`
- Log published content to `posts.jsonl` with metrics
- Plan in `calendar.md`

### Network Module

Personal CRM with relationship tiers (defined in `circles.yaml`):
- `inner` — weekly touchpoints
- `active` — bi-weekly
- `network` — monthly
- `dormant` — quarterly reactivation

### Operations Module

Work runs as streams (`operations/streams/`), each tied to an objective in `goals.yaml`, which
holds the priority, due date, expected outcome, and the `growth` rules (max active streams).
New work goes through the capacity gate in `AGENTS.md`. Objective priority levels:
- **P0** — critical / blocking / today
- **P1** — important / this week
- **P2** — planned / this month
- **P3** — backlog / no deadline

### Work Module

The owner's work, tailored to their role at install (`work/WORK.md` names it):
- `projects.jsonl` — active and past projects with status
- `ideas.jsonl` — ideas not started yet (check for duplicates before append)
- `tools.jsonl` — apps, platforms, languages, datasets the owner uses
- `decisions.jsonl` — non-obvious choices (context + decision + rationale + consequences required)
- `playbooks.jsonl` — recurring problems keyed by symptoms/tags

Role packs (`packs/`) add role-specific files here, e.g. `reviews.jsonl` from the engineering pack.

## Practical Guidance

### Content Creation Workflow

```
1. Read identity/voice.md (REQUIRED)
2. Check identity/brand.md for pillar alignment
3. Reference content/posts.jsonl for successful patterns
4. Use content/templates/ as starting structure
5. Draft matching voice attributes
6. Log to posts.jsonl after publishing
```

### Pre-Meeting Preparation

```
1. Look up contact: network/contacts.jsonl
2. Get history: network/interactions.jsonl
3. Check pending: operations/streams/
4. Generate brief with context
```

### Weekly Review Process

```
1. Run: python agents/scripts/weekly_review.py
2. Review metrics in operations/metrics.jsonl
3. Check stale contacts: agents/scripts/stale_contacts.py
4. Review operations/goals.yaml: due dates, stop_if, objectives done or slipped
5. Plan next week in content/calendar.md
```

### Log a Work Decision

```
1. Confirm context + decision + consequences are all present
2. Assign rationale
3. Append to work/decisions.jsonl
```

## Examples

### Example: Add a Task

**Input**: "Remind me to ship the caveman plugin this week"

**Process**:
1. Run the capacity gate (`AGENTS.md`): objective + `stop_if`; push back if over capacity
2. Create or update a stream in `operations/streams/<id>.md` with that objective
3. Confirm saved

### Example: Contact Lookup

**Input**: "Prepare me for my call with Sarah Chen"

**Process**:
1. Search `network/contacts.jsonl` for "Sarah Chen"
2. Pull recent entries from `network/interactions.jsonl`
3. Check `operations/streams/` for pending items involving Sarah
4. Compile brief: role, context, last discussed, follow-ups

## Guidelines

1. **Voice First** — read `identity/voice.md` before any content generation
2. **Append Only** — never delete JSONL entries; archive instead
3. **Rationale Required** — decisions must include `rationale`
4. **Explicit Objective** — work streams carry an objective from `goals.yaml` (or `none`) and inherit its priority; ask if missing
5. **ID Format** — `{type}_{YYYYMMDD}_{HHMMSS}` for all new entries
6. **Read Before Write** — check for duplicates before appending
7. **Cross-Reference** — knowledge informs content, network informs operations, work informs identity
8. **Update Timestamps** — set `updated` when modifying tracked data

## References

Internal:
- [Identity Module](./identity/IDENTITY.md)
- [Content Module](./content/CONTENT.md)
- [Knowledge Module](./knowledge/KNOWLEDGE.md)
- [Network Module](./network/NETWORK.md)
- [Operations Module](./operations/OPERATIONS.md)
- [Work Module](./work/WORK.md)
- [Role Packs](./packs/README.md)
- [Install Runbook](./INSTALL.md)
- [Agent Scripts](./agents/AGENTS.md)
- [Behavioral Rules](./AGENTS.md)
- [File Schemas](./references/file-formats.md)

External:
- [Agent Skills for Context Engineering](https://github.com/muratcankoylan/Agent-Skills-for-Context-Engineering) — structural reference
- [Anthropic Context Engineering Guide](https://www.anthropic.com/engineering/effective-context-engineering-for-ai-agents)
