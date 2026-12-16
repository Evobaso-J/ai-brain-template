"""Codex CLI: ~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl. Session adapter for sessions.py: transcripts() and parse()."""
from sessions import jsonl, session, text_of


def transcripts(home):
    # shortcut: Codex compresses old rollouts to .jsonl.zst, which the stdlib cannot read; they are skipped
    return (home / ".codex" / "sessions").glob("*/*/*/rollout-*.jsonl")


# messages = [(timestamp, "user"|"assistant", text)]
def parse(path):
    msgs, sid, cwd, started = [], None, None, None
    for d in jsonl(path):
        p = d.get("payload") or {}
        if d.get("type") == "session_meta":
            sid, cwd, started = p.get("id"), p.get("cwd"), p.get("timestamp")
        elif d.get("type") == "event_msg" and p.get("type") in ("user_message", "agent_message"):
            msgs.append((d.get("timestamp"), "user" if p["type"] == "user_message" else "assistant", p.get("message", "")))
    return session("codex", sid or path.stem, path, cwd, msgs, started=started)

