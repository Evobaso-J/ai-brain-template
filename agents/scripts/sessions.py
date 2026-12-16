#!/usr/bin/env python3
"""List recent agent sessions across clients, or dump one as plain text. Read-only, stdlib only.

  sessions.py [--since HOURS] [--cwd PATH] [--json]   recent sessions, newest first
  sessions.py show SESSION_ID                          one session's user/assistant messages

Each client that keeps readable transcripts has an adapter, agents/scripts/clients/<name>.py:
  transcripts(home) -> the transcript paths     parse(path) -> one normalized session
built with this module's helpers (jsonl, text, session). Today: claude, codex, gemini, copilot.
Not supported: OpenCode (SQLite store whose schema is still changing), Antigravity, Cursor.
"""
import argparse
import importlib.util
import json
import os
import re
import sys
import time
from datetime import datetime, timezone
from pathlib import Path

CLIENTS = Path(__file__).resolve().parent / "clients"
# the adapters import their shared helpers from this module, also when it runs as a script
sys.modules.setdefault("sessions", sys.modules[__name__])

REMINDER = re.compile(r"<system-reminder>.*?</system-reminder>\s*", re.S)


def jsonl(path):
    with open(path, encoding="utf-8", errors="replace") as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            try:
                d = json.loads(line)
            except ValueError:
                continue
            if isinstance(d, dict):
                yield d


def text_of(content):
    """Text of a message content: a string or a list of {type: text, text} blocks; other blocks dropped."""
    if isinstance(content, str):
        return content
    if isinstance(content, list):
        return "\n".join(b.get("text", "") for b in content
                         if isinstance(b, dict) and b.get("type", "text") in ("text", "input_text", "output_text"))
    return ""


def session(client, sid, path, cwd, msgs, started=None, last=None, title=None):
    stamps = [t for t in (_iso(x) for x in [m[0] for m in msgs] + [started, last]) if t]
    first = REMINDER.sub("", next((x for _, r, x in msgs if r == "user" and REMINDER.sub("", x).strip()), "")).strip()
    label = (title or "").strip() or first
    return {
        "client": client,
        "session_id": sid,
        "cwd": cwd,
        "started": _iso(started) or (min(stamps) if stamps else None),
        "last_active": max(stamps) if stamps else None,
        "title": label.splitlines()[0][:120] if label else "",
        "first_prompt": first.splitlines()[0][:200] if first else "",
        "turns": sum(1 for _, r, x in msgs if r == "user" and x.strip()),
        "path": str(path),
        "messages": msgs,
    }


def sources(home):
    """(parser, transcript paths) per client, from the adapters in clients/<name>.py."""
    out = []
    for f in sorted(CLIENTS.glob("*.py")):
        spec = importlib.util.spec_from_file_location(f"brain_client_{f.stem}", f)
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        out.append((mod.parse, mod.transcripts(Path(home))))
    return out


def _mtime(p):
    for q in (p, p.parent / "workspace.yaml"):
        if q.exists():
            return q.stat().st_mtime
    return 0


def _iso(ts):
    if not ts:
        return None
    try:
        return datetime.fromisoformat(str(ts).replace("Z", "+00:00")).astimezone(timezone.utc).isoformat(timespec="seconds")
    except ValueError:
        return None


def _within(path, root):
    path, root = os.path.realpath(path), os.path.realpath(root)
    return path == root or path.startswith(root.rstrip(os.sep) + os.sep)


def collect(home, since_hours=None, cwd=None):
    cutoff = time.time() - since_hours * 3600 if since_hours else 0
    out = []
    for parse, paths in sources(home):
        for p in paths:
            mtime = _mtime(p)
            if mtime < cutoff:  # a file untouched since the cutoff has no later activity
                continue
            try:
                s = parse(p)
            except Exception as e:  # one malformed transcript must not hide the others
                print(f"sessions: skipped {p}: {type(e).__name__}: {e}", file=sys.stderr)
                continue
            s["last_active"] = s["last_active"] or datetime.fromtimestamp(mtime, timezone.utc).isoformat(timespec="seconds")
            if cwd and not (s["cwd"] and _within(s["cwd"], cwd)):
                continue
            out.append(s)
    out.sort(key=lambda s: s["last_active"], reverse=True)
    return out


def digest(s):
    """A collected session as plain text: its user prompts and assistant replies."""
    lines = [f"# {s['client']} {s['session_id']}  cwd={s['cwd']}  {s['started']} .. {s['last_active']}"]
    for ts, role, text in s["messages"]:
        text = REMINDER.sub("", text).strip()
        if text:
            lines.append(f"\n## {role} {ts or ''}\n{text}")
    return "\n".join(lines) + "\n"


def show(home, sid):
    return next((digest(s) for s in collect(home) if s["session_id"] == sid), None)


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("cmd", nargs="?", choices=["list", "show"], default="list")
    ap.add_argument("session_id", nargs="?")
    ap.add_argument("--since", type=float, metavar="HOURS", help="only sessions active in the last HOURS")
    ap.add_argument("--cwd", metavar="PATH", help="only sessions whose cwd is PATH or below it")
    ap.add_argument("--json", action="store_true", help="JSON array instead of a table")
    ap.add_argument("--home", default=str(Path.home()), help=argparse.SUPPRESS)
    a = ap.parse_args(argv)
    if a.cmd == "show":
        if not a.session_id:
            ap.error("show needs SESSION_ID")
        text = show(a.home, a.session_id)
        if text is None:
            print(f"sessions: no session {a.session_id}", file=sys.stderr)
            return 1
        sys.stdout.write(text)
        return 0
    rows = [{k: v for k, v in s.items() if k != "messages"} for s in collect(a.home, a.since, a.cwd)]
    if a.json:
        print(json.dumps(rows, indent=1))
    else:
        for r in rows:
            print(f"{r['last_active']}  {r['client']:<8} {r['session_id']}  turns={r['turns']:<3} {r['cwd']}  {r['title']}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
