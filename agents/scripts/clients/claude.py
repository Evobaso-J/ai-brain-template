"""Claude Code: ~/.claude/projects/<encoded-cwd>/<session_id>.jsonl. Session adapter for sessions.py: transcripts() and parse()."""
from sessions import jsonl, session, text_of


def transcripts(home):
    return (home / ".claude" / "projects").glob("*/*.jsonl")


# messages = [(timestamp, "user"|"assistant", text)]
def parse(path):
    msgs, sid, cwd, title = [], path.stem, None, None
    for d in jsonl(path):
        t = d.get("type")
        if t == "ai-title":
            title = d.get("aiTitle") or title
        if t not in ("user", "assistant") or d.get("isMeta") or d.get("isSidechain"):
            continue
        sid, cwd = d.get("sessionId", sid), cwd or d.get("cwd")
        text = text_of((d.get("message") or {}).get("content"))  # tool_result / tool_use / thinking blocks drop out
        if text.strip():
            msgs.append((d.get("timestamp"), t, text))
    return session("claude", sid, path, cwd, msgs, title=title)

