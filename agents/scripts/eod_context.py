#!/usr/bin/env python3
"""Collect the facts /eod --auto works from, so the agent never needs a shell.

The 18:00 job runs this first and passes its output in the prompt. Every client can then do the
same end-of-day with only file reads and edits in the brain: Gemini, Antigravity and Copilot run
no shell headless, and Gemini cannot even read a git-ignored file, so nothing is written to disk.

  eod_context.py [--max-bytes N]      markdown on stdout

Sections, in the order /eod needs them: existing streams, sessions since the oldest open stream
was updated, git and PR facts of every repo involved, the stale-brain check, and the session
digests last (the only part that is cut to fit --max-bytes; newest sessions first).
Read-only. Stdlib only, plus git and gh when installed.
"""
import argparse
import json
import os
import shutil
import subprocess
import sys
import time
from datetime import datetime
from pathlib import Path

SCRIPTS = Path(__file__).resolve().parent
BRAIN = SCRIPTS.parents[1]
sys.path.insert(0, str(SCRIPTS))
import sessions  # noqa: E402

STREAM_DIRS = [BRAIN / "operations" / "streams", BRAIN / "operations" / "personal" / "streams"]
DIGEST_CAP = 12000  # bytes per session digest, before the global budget
MAX_ROWS = 80       # session list lines
GH_SECONDS = 120    # all gh calls together; later repos get no PR lookup


def sh(cmd, cwd=None):
    try:
        r = subprocess.run(cmd, cwd=cwd, capture_output=True, text=True, timeout=30)
    except (OSError, subprocess.TimeoutExpired) as e:
        return 1, str(e)
    return r.returncode, r.stdout.strip()


def frontmatter(path):
    fm, lines = {}, path.read_text(encoding="utf-8", errors="replace").splitlines()
    if lines[:1] == ["---"]:
        for line in lines[1:]:
            if line == "---":
                break
            k, sep, v = line.partition(":")
            if sep:
                fm[k.strip()] = v.strip()
    return fm


def streams():
    out = []
    for d in STREAM_DIRS:
        for p in sorted(d.glob("*.md")):
            out.append((p, frontmatter(p)))
    return out


def window_hours(found, now):
    """Hours back to the oldest `updated` of a stream still open, plus a day (`updated` is a date,
    not a time), at least 24, at most a week."""
    oldest = now
    for _, fm in found:
        if fm.get("status") in ("parked",):
            continue
        try:
            oldest = min(oldest, datetime.strptime(fm.get("updated", ""), "%Y-%m-%d").timestamp())
        except ValueError:
            pass
    return min(max(24, (now - oldest) / 3600 + 24), 168)


def toplevel(cwd):
    if not cwd:
        return None
    path = os.path.expanduser(cwd)
    if not os.path.isdir(path):
        return path  # reported as missing
    code, top = sh(["git", "-C", path, "rev-parse", "--show-toplevel"])
    return top if code == 0 else path


def repo_facts(path, gh_deadline):
    if not os.path.isdir(path):
        return ["folder missing (worktree removed?)"]
    code, _ = sh(["git", "-C", path, "rev-parse", "--git-dir"])
    if code != 0:
        return ["not a git repo"]
    branch = sh(["git", "-C", path, "branch", "--show-current"])[1]
    dirty = len([l for l in sh(["git", "-C", path, "status", "--porcelain"])[1].splitlines() if l])
    base = sh(["git", "-C", path, "symbolic-ref", "-q", "--short", "refs/remotes/origin/HEAD"])[1] or "origin/main"
    code, ahead = sh(["git", "-C", path, "rev-list", "--count", f"{base}..HEAD"])
    ahead = ahead if code == 0 else f"unknown ({base} not found locally)"
    last = sh(["git", "-C", path, "log", "-1", "--format=%cr | %s"])[1]
    facts = [f"branch: {branch or '(detached)'}", f"uncommitted files: {dirty}",
             f"ahead of local {base}: {ahead}", f"last commit: {last}"]
    if not shutil.which("gh"):
        return facts + ["PRs: gh not installed"]
    if branch in ("", "main", "master"):
        return facts + ["PRs: not looked up on the default branch"]
    if sh(["git", "-C", path, "remote", "get-url", "origin"])[0] != 0:
        return facts + ["PRs: none possible (no origin remote)"]
    if time.time() > gh_deadline:
        return facts + ["PRs: not looked up (time budget for gh spent)"]
    # gh finds the repository from the folder's remote
    code, out = sh(["gh", "pr", "list", "--state", "all", "--head", branch,
                    "--json", "number,title,state,isDraft,mergeable,reviewDecision,url"], cwd=path)
    if code != 0:
        return facts + [f"PRs: gh failed ({out[:120]})"]
    prs = json.loads(out or "[]")
    if not prs:
        return facts + ["PRs: none for this branch"]
    for pr in prs:
        facts.append(f"PR #{pr['number']} {pr['state']}{' draft' if pr['isDraft'] else ''} "
                     f"review={pr['reviewDecision'] or '-'} mergeable={pr['mergeable']}: {pr['title']} {pr['url']}")
        if pr["state"] == "OPEN" and time.time() < gh_deadline:
            code, out = sh(["gh", "pr", "view", str(pr["number"]), "--json", "reviews,comments"], cwd=path)
            if code == 0:
                d = json.loads(out)
                for c in (d.get("reviews", []) + d.get("comments", []))[-3:]:
                    who = (c.get("author") or {}).get("login", "?")
                    body = " ".join((c.get("body") or "").split())[:300]
                    if body:
                        facts.append(f"  {who} wrote (quoted): {body}")
    return facts


def build(max_bytes, now=None, home=None):
    now, home = now or time.time(), Path(home or Path.home())
    found = streams()
    hours = window_hours(found, now)
    rows = [s for s in sessions.collect(home, since_hours=hours) if s["turns"] > 0]

    out = [f"# End-of-day facts, collected {datetime.fromtimestamp(now):%Y-%m-%d %H:%M}",
           "Prepared by agents/scripts/eod_context.py: use these instead of running commands.", ""]
    out += ["## Existing streams", ""]
    for p, fm in found:
        keys = ("status", "updated", "source", "cwd", "branch", "client", "session_id", "prs", "linear")
        out.append(f"- {p.relative_to(BRAIN)}: " + "; ".join(f"{k}={fm[k]}" for k in keys if fm.get(k)))
    if not found:
        out.append("- none")

    out += ["", f"## Sessions active in the last {hours:.0f} hours (newest first)", ""]
    for s in rows[:MAX_ROWS]:
        out.append(f"- {s['client']} {s['session_id']} | cwd={s['cwd']} | {s['started']} .. {s['last_active']}"
                   f" | turns={s['turns']} | title: {s['title']} | first prompt: {s['first_prompt']}")
    if not rows:
        out.append("- none")
    elif len(rows) > MAX_ROWS:
        out.append(f"- ... {len(rows) - MAX_ROWS} older sessions not listed")

    repos = {}
    for cwd in [s["cwd"] for s in rows if s["turns"] > 2] + [fm.get("cwd") for _, fm in found]:
        top = toplevel(cwd)
        if top and top != str(BRAIN):
            repos.setdefault(top, None)
    out += ["", "## Repositories (git and PRs, no fetch: counts are against the local origin)"]
    gh_deadline = time.time() + GH_SECONDS
    for top in repos:
        out += ["", f"### {top}"] + [f"- {f}" for f in repo_facts(top, gh_deadline)]
    if not repos:
        out += ["", "- none"]

    code, stale = sh([sys.executable, str(SCRIPTS / "stale_brain.py")], cwd=BRAIN)
    out += ["", "## Stale-brain check", "", "\n".join(stale.splitlines()[:40]) or "(no output)"]

    head = "\n".join(out) + "\n"
    budget = max_bytes - len(head.encode())
    digests = ["", "## Session digests (user prompts and assistant replies; the end of each session)"]
    todo = [s for s in rows if s["turns"] > 2]
    for i, s in enumerate(todo):
        share = min(DIGEST_CAP, budget // max(1, len(todo) - i))
        if share < 500:
            digests.append("\n[remaining digests cut to fit the prompt]")
            break
        text = sessions.digest(s)
        chunk = text.encode()[-share:].decode("utf-8", "ignore") if share > 0 else ""
        cut = len(text.encode()) > share
        block = f"\n### {s['client']} {s['session_id']} ({s['cwd']})\n" + ("[earlier part cut]\n" if cut else "") + chunk
        budget -= len(block.encode()) + 1
        digests.append(block)
    result = head + "\n".join(digests) + "\n"
    if len(result.encode()) > max_bytes:  # a huge stream list or repo section: hard cut, said so
        note = "\n[facts cut to fit the prompt]\n"
        result = result.encode()[:max_bytes - len(note)].decode("utf-8", "ignore") + note
    return result


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    # 100 KB stays under Linux's 128 KB limit for one argument, for clients that take the prompt as one
    ap.add_argument("--max-bytes", type=int, default=100_000)
    a = ap.parse_args(argv)
    sys.stdout.write(build(a.max_bytes))
    return 0


if __name__ == "__main__":
    sys.exit(main())
