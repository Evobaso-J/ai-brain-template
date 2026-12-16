#!/usr/bin/env python3
"""List recent agent sessions across clients, or dump one as plain text. Read-only, stdlib only.

  sessions.py [--since HOURS] [--cwd PATH] [--json]   recent sessions, newest first
  sessions.py show SESSION_ID                          one session's user/assistant messages

Supported clients and where they keep transcripts (formats checked against each client's source):
  claude   ~/.claude/projects/<encoded-cwd>/<session_id>.jsonl
  codex    ~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl
  gemini   ~/.gemini/tmp/<project>/chats/session-*.jsonl (cwd in <project>/.project_root)
  copilot  ~/.copilot/session-state/<session_id>/events.jsonl (+ workspace.yaml)
Not supported: OpenCode (SQLite store whose schema is still changing), Antigravity, Cursor.
"""
import argparse
import json
import os
import re
import sys
import time
from datetime import datetime, timezone
from pathlib import Path

REMINDER = re.compile(r"<system-reminder>.*?</system-reminder>\s*", re.S)


def _jsonl(path):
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


def _text(content):
    """Text of a message content: a string or a list of {type: text, text} blocks; other blocks dropped."""
    if isinstance(content, str):
        return content
    if isinstance(content, list):
        return "\n".join(b.get("text", "") for b in content
                         if isinstance(b, dict) and b.get("type", "text") in ("text", "input_text", "output_text"))
    return ""


def _session(client, sid, path, cwd, msgs, started=None, last=None, title=None):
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


# Each parser returns the normalized session with messages = [(timestamp, "user"|"assistant", text)].

def parse_claude(path):
    msgs, sid, cwd, title = [], path.stem, None, None
    for d in _jsonl(path):
        t = d.get("type")
        if t == "ai-title":
            title = d.get("aiTitle") or title
        if t not in ("user", "assistant") or d.get("isMeta") or d.get("isSidechain"):
            continue
        sid, cwd = d.get("sessionId", sid), cwd or d.get("cwd")
        text = _text((d.get("message") or {}).get("content"))  # tool_result / tool_use / thinking blocks drop out
        if text.strip():
            msgs.append((d.get("timestamp"), t, text))
    return _session("claude", sid, path, cwd, msgs, title=title)


def parse_codex(path):
    msgs, sid, cwd, started = [], None, None, None
    for d in _jsonl(path):
        p = d.get("payload") or {}
        if d.get("type") == "session_meta":
            sid, cwd, started = p.get("id"), p.get("cwd"), p.get("timestamp")
        elif d.get("type") == "event_msg" and p.get("type") in ("user_message", "agent_message"):
            msgs.append((d.get("timestamp"), "user" if p["type"] == "user_message" else "assistant", p.get("message", "")))
    return _session("codex", sid or path.stem, path, cwd, msgs, started=started)


def parse_gemini(path):
    root = path.parent.parent / ".project_root"
    cwd = root.read_text(encoding="utf-8").strip() if root.is_file() else None
    meta, msgs = {}, {}
    if path.suffix == ".json":  # pre-JSONL Gemini CLI: one JSON object with a messages array
        data = json.loads(path.read_text(encoding="utf-8"))
        records = [data] + data.get("messages", [])
    else:
        records = _jsonl(path)
    for d in records:
        if "sessionId" in d and "projectHash" in d:
            meta.update(d)
        elif "$set" in d:
            meta.update(d["$set"])
        elif "$rewindTo" in d:  # rewind drops that message and everything after it
            ids = list(msgs)
            if d["$rewindTo"] in ids:
                for k in ids[ids.index(d["$rewindTo"]):]:
                    del msgs[k]
            else:
                msgs.clear()
        elif d.get("type") in ("user", "gemini") and "id" in d:
            msgs[d["id"]] = (d.get("timestamp"), "user" if d["type"] == "user" else "assistant", _text(d.get("content")))
    return _session("gemini", meta.get("sessionId", path.stem), path, cwd, list(msgs.values()),
                    started=meta.get("startTime"), last=meta.get("lastUpdated"), title=meta.get("summary"))


def parse_copilot(path):
    ws = {}
    yaml = path.parent / "workspace.yaml"
    if yaml.is_file():  # flat "key: value" lines; no YAML parser in the stdlib
        for line in yaml.read_text(encoding="utf-8").splitlines():
            k, sep, v = line.partition(":")
            if sep and not line.startswith(" "):
                ws[k.strip()] = v.strip().strip("'\"")
    msgs, cwd, started, sid = [], ws.get("cwd"), ws.get("created_at"), ws.get("id")
    if path.is_file():
        for d in _jsonl(path):
            data = d.get("data") or {}
            if d.get("type") == "session.start":
                sid = sid or data.get("sessionId")
                started = started or data.get("startTime")
                cwd = cwd or (data.get("context") or {}).get("cwd")
            elif d.get("type") in ("user.message", "assistant.message"):
                msgs.append((d.get("timestamp"), d["type"].split(".")[0], data.get("content") or ""))
    return _session("copilot", sid or path.parent.name, path, cwd, msgs, started=started, last=ws.get("updated_at"))


def sources(home):
    """(parser, transcript paths) per client."""
    h = Path(home)
    copilot = h / ".copilot" / "session-state"
    return [
        (parse_claude, (h / ".claude" / "projects").glob("*/*.jsonl")),
        # shortcut: Codex compresses old rollouts to .jsonl.zst, which the stdlib cannot read; they are skipped
        (parse_codex, (h / ".codex" / "sessions").glob("*/*/*/rollout-*.jsonl")),
        (parse_gemini, [p for g in ("session-*.jsonl", "session-*.json")
                        for p in (h / ".gemini" / "tmp").glob("*/chats/" + g)]),
        # a session dir with workspace.yaml but no events.jsonl yet still lists (path = where events will be)
        (parse_copilot, [d / "events.jsonl" for d in copilot.glob("*")
                         if (d / "workspace.yaml").is_file() or (d / "events.jsonl").is_file()]),
    ]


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
            except (OSError, ValueError) as e:
                print(f"sessions: skipped {p}: {e}", file=sys.stderr)
                continue
            s["last_active"] = s["last_active"] or datetime.fromtimestamp(mtime, timezone.utc).isoformat(timespec="seconds")
            if cwd and not (s["cwd"] and os.path.realpath(s["cwd"]).startswith(os.path.realpath(cwd))):
                continue
            out.append(s)
    out.sort(key=lambda s: s["last_active"], reverse=True)
    return out


def show(home, sid):
    for s in collect(home):
        if s["session_id"] == sid:
            lines = [f"# {s['client']} {s['session_id']}  cwd={s['cwd']}  {s['started']} .. {s['last_active']}"]
            for ts, role, text in s["messages"]:
                text = REMINDER.sub("", text).strip()
                if text:
                    lines.append(f"\n## {role} {ts or ''}\n{text}")
            return "\n".join(lines) + "\n"
    return None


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
