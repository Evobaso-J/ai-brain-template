"""Copilot CLI: ~/.copilot/session-state/<session_id>/events.jsonl (+ workspace.yaml). Session adapter for sessions.py: transcripts() and parse()."""
from sessions import jsonl, session, text_of


def transcripts(home):
    # a session dir with workspace.yaml but no events.jsonl yet still lists (path = where events will be)
    return [d / "events.jsonl" for d in (home / ".copilot" / "session-state").glob("*")
            if (d / "workspace.yaml").is_file() or (d / "events.jsonl").is_file()]


# messages = [(timestamp, "user"|"assistant", text)]
def parse(path):
    ws = {}
    yaml = path.parent / "workspace.yaml"
    if yaml.is_file():  # flat "key: value" lines; no YAML parser in the stdlib
        for line in yaml.read_text(encoding="utf-8").splitlines():
            k, sep, v = line.partition(":")
            if sep and not line.startswith(" "):
                ws[k.strip()] = v.strip().strip("'\"")
    msgs, cwd, started, sid = [], ws.get("cwd"), ws.get("created_at"), ws.get("id")
    if path.is_file():
        for d in jsonl(path):
            data = d.get("data") or {}
            if d.get("type") == "session.start":
                sid = sid or data.get("sessionId")
                started = started or data.get("startTime")
                cwd = cwd or (data.get("context") or {}).get("cwd")
            elif d.get("type") in ("user.message", "assistant.message"):
                msgs.append((d.get("timestamp"), d["type"].split(".")[0], data.get("content") or ""))
    return session("copilot", sid or path.parent.name, path, cwd, msgs, started=started, last=ws.get("updated_at"))
