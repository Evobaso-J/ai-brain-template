#!/usr/bin/env python3
"""Report which brain entries are due for a re-check.

The brain used to rely on the model noticing that something deserved an update. That is a
judgement call made under load, and it loses: entries sat at `updated: 2026-04-02` for months
while the work moved on. This script replaces the judgement with a check.

It never writes. It prints a list of findings, each one an entry that claims something the
world may no longer agree with:

  TTL          `checked_at` (or `updated`, or `created`) older than the store's window
  DEAD PATH    an absolute path in the entry that does not exist on this machine
  PR STATE     a GitHub PR referenced by the entry is merged or closed
  IDLE REPO    a project marked active whose git folder (`location`) has no commits inside the window
  STARVED      a store so empty that its capture path is evidently not being used

Issue-tracker keys (e.g. Linear) are printed as WHO KNOWS — a script has no tracker credentials,
so the `/eod` skill resolves those (it has the MCP tools). Set STALE_BRAIN_ISSUE_PREFIXES to your
team keys (comma separated, e.g. "ENG,OPS") to enable that check; it is off when unset.

PRs are referenced as `<owner>/<repo>#<n>`.

Usage:
  stale_brain.py                # human report
  stale_brain.py --json         # one JSON object per finding
  stale_brain.py --no-net       # skip the `gh` lookups (offline / fast)
"""

from __future__ import annotations

import json
import os
import re
import subprocess
import sys
from datetime import date, datetime

BRAIN = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
TODAY = date.today()

# Per-store re-check window, in days. None = the store is a permanent log and never goes
# stale on its own (bookmarks, published posts, ADRs, interactions).
POLICY = {
    "work/projects.jsonl": 30,
    "work/ideas.jsonl": 90,
    "work/tools.jsonl": 180,
    "work/playbooks.jsonl": 180,
    "work/decisions.jsonl": None,
    "work/reviews.jsonl": None,  # engineering pack
    "knowledge/bookmarks.jsonl": None,
    "network/contacts.jsonl": 90,
    "network/interactions.jsonl": None,
    "content/ideas.jsonl": 60,
    "content/posts.jsonl": None,
    "operations/decisions.jsonl": None,
    "operations/meetings.jsonl": None,
}

# A store this thin is not "quiet", it is unused: the trigger that should fill it never fires.
STARVED = {
    "network/contacts.jsonl": 5,
    "network/interactions.jsonl": 5,
    "operations/decisions.jsonl": 1,
    "work/playbooks.jsonl": 5,
}

STREAMS_TTL = 3      # operations/streams/*.md — matches the warning /pickup already prints
PENDING_OUTCOME_TTL = 60  # decisions logged with outcome: pending and never revisited

# Team keys whose issue refs (KEY-123) the script reports for the caller to resolve.
ISSUE_PREFIXES = [k.strip() for k in os.environ.get("STALE_BRAIN_ISSUE_PREFIXES", "").split(",") if k.strip()]
ISSUE_RE = re.compile(r"\b(?:" + "|".join(map(re.escape, ISSUE_PREFIXES)) + r")-\d{1,5}\b") if ISSUE_PREFIXES else None

# Absolute paths under the parent of $HOME (the macOS or Linux home root).
HOME_ROOT = os.path.dirname(os.path.expanduser("~"))
PATH_RE = re.compile(re.escape(HOME_ROOT) + r"/[A-Za-z0-9._/-]+")

findings: list[dict] = []


def add(kind: str, where: str, entry: str, detail: str) -> None:
    findings.append({"kind": kind, "where": where, "entry": entry, "detail": detail})


def age(value: str | None) -> int | None:
    if not value:
        return None
    for fmt in ("%Y-%m-%d", "%Y-%m-%dT%H:%M:%S"):
        try:
            return (TODAY - datetime.strptime(value[:len(fmt) + 2].strip(), fmt).date()).days
        except ValueError:
            continue
    return None


_pr_cache: dict[str, str] = {}


def pr_state(repo: str, number: str, use_net: bool) -> str | None:
    if not use_net:
        return None
    key = f"{repo}#{number}"
    if key not in _pr_cache:
        try:
            out = subprocess.run(
                ["gh", "pr", "view", number, "--repo", repo, "--json", "state,closedAt",
                 "-q", '.state + " " + (.closedAt // "")'],
                capture_output=True, text=True, timeout=20,
            )
            _pr_cache[key] = out.stdout.strip() or "UNKNOWN"
        except Exception:
            _pr_cache[key] = "UNKNOWN"
    return _pr_cache[key]


def scan_jsonl(rel: str, ttl: int | None, use_net: bool) -> None:
    path = os.path.join(BRAIN, rel)
    if not os.path.exists(path):
        return
    entries = []
    for line in open(path, errors="ignore"):
        line = line.strip()
        if not line:
            continue
        try:
            d = json.loads(line)
        except ValueError:
            continue
        if "_schema" in d:
            continue
        entries.append(d)

    # Append-only with latest-wins: only the last entry per id is the current truth.
    current: dict[str, dict] = {}
    for d in entries:
        current[d.get("id", json.dumps(d)[:40])] = d

    limit = STARVED.get(rel)
    if limit is not None and len(current) <= limit:
        add("STARVED", rel, f"{len(current)} entries",
            "capture path evidently unused — check the trigger, not the entries")

    for eid, d in current.items():
        if d.get("status") in ("archived", "abandoned", "done", "shelved"):
            continue
        label = d.get("name") or d.get("title") or eid
        stamp = d.get("checked_at") or d.get("updated") or d.get("created") or d.get("date")
        days = age(stamp)

        if ttl is not None and days is not None and days > ttl:
            add("TTL", rel, label, f"last checked {stamp} ({days}d ago), window {ttl}d")

        blob = json.dumps(d, ensure_ascii=False)
        # Prose fields legitimately quote paths that no longer exist ("was ~/x, now ~/y"),
        # so a dead-path check over the whole blob reports the very correction that fixed it.
        addressable = json.dumps(
            {k: v for k, v in d.items() if k not in ("notes", "description")}, ensure_ascii=False
        )

        for m in PATH_RE.finditer(addressable):
            cand = m.group(0).rstrip("./")
            if not os.path.exists(cand):
                add("DEAD PATH", rel, label, cand)

        for m in set(re.findall(r"\b([A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+)#(\d{1,5})\b", blob)):
            state, _, closed = (pr_state(m[0], m[1], use_net) or "").partition(" ")
            # A PR already closed when the entry was last checked is provenance, not news.
            if state in ("MERGED", "CLOSED") and not (stamp and closed and closed[:10] <= str(stamp)[:10]):
                add("PR STATE", rel, label, f"{m[0]}#{m[1]} is {state} — does the entry still hold?")

        # Only worth asking about while the entry is unverified: an entry checked inside its
        # window has had its refs looked at, and nagging about them is how a report becomes noise.
        # No-ttl stores (ADRs) never expire, so one checked_at settles them for good.
        if ttl is None:
            unverified = not d.get("checked_at")
        else:
            unverified = days is None or days > ttl
        keys = sorted(set(ISSUE_RE.findall(blob))) if ISSUE_RE else []
        if keys and unverified:
            add("WHO KNOWS", rel, label,
                "issue refs to resolve with the tracker MCP: " + ", ".join(keys[:6]))

        if rel.endswith("decisions.jsonl") and d.get("outcome") == "pending":
            if days is not None and days > PENDING_OUTCOME_TTL:
                add("TTL", rel, label, f"outcome still pending after {days}d")

        repo = d.get("location") or d.get("repo") or ""
        if d.get("status") == "active" and repo.startswith("/") and os.path.isdir(repo):
            try:
                out = subprocess.run(
                    ["git", "-C", repo, "log", "-1", "--format=%cd", "--date=short"],
                    capture_output=True, text=True, timeout=10,
                ).stdout.strip()
            except Exception:
                out = ""
            gdays = age(out)
            if gdays is not None and ttl is not None and gdays > ttl:
                add("IDLE REPO", rel, label, f"active, but last commit {out} ({gdays}d ago)")


def scan_markdown() -> None:
    streams = os.path.join(BRAIN, "operations/streams")
    if os.path.isdir(streams):
        live = [f for f in sorted(os.listdir(streams)) if f.endswith(".md")]
        if not live:
            add("STARVED", "operations/streams", "0 streams", "run /eod, or /pickup has nothing to open")
        for f in live:
            text = open(os.path.join(streams, f), errors="ignore").read()
            fm = dict(re.findall(r"^([a-z_]+):[ ]*(.*)$", text.split("---")[1], re.M)) \
                if text.startswith("---") and text.count("---") >= 2 else {}
            days = age(fm.get("updated"))
            if days is not None and days > STREAMS_TTL:
                add("TTL", "operations/streams", f, f"updated {days}d ago, window {STREAMS_TTL}d")
            cwd = os.path.expanduser(fm.get("cwd") or "")
            if cwd and not os.path.isdir(cwd):
                add("DEAD PATH", "operations/streams", f, cwd)
            if fm.get("status") == "blocked" and not fm.get("blocker"):
                add("WHO KNOWS", "operations/streams", f, "status blocked with an empty blocker")


def main() -> int:
    args = sys.argv[1:]
    use_net = "--no-net" not in args
    as_json = "--json" in args

    for rel, ttl in POLICY.items():
        scan_jsonl(rel, ttl, use_net)
    scan_markdown()

    if as_json:
        for f in findings:
            print(json.dumps(f, ensure_ascii=False))
        return 0

    if not findings:
        print("Nothing to re-check. The brain is up to date.")
        return 0

    order = ["DEAD PATH", "PR STATE", "IDLE REPO", "STARVED", "TTL", "WHO KNOWS"]
    print(f"{len(findings)} items to re-check ({TODAY}):\n")
    for kind in order:
        rows = [f for f in findings if f["kind"] == kind]
        if not rows:
            continue
        print(f"## {kind} ({len(rows)})")
        for f in rows:
            print(f"  {f['where']:<32} {f['entry'][:38]:<38} {f['detail']}")
        print()
    return 0


if __name__ == "__main__":
    sys.exit(main())
