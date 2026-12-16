"""Gemini CLI: ~/.gemini/tmp/<project>/chats/session-*.jsonl (cwd in <project>/.project_root). Session adapter for sessions.py: transcripts() and parse()."""
import json
from sessions import jsonl, session, text_of


def transcripts(home):
    return [p for g in ("session-*.jsonl", "session-*.json") for p in (home / ".gemini" / "tmp").glob("*/chats/" + g)]


# messages = [(timestamp, "user"|"assistant", text)]
def parse(path):
    root = path.parent.parent / ".project_root"
    cwd = root.read_text(encoding="utf-8").strip() if root.is_file() else None
    meta, msgs = {}, {}
    if path.suffix == ".json":  # pre-JSONL Gemini CLI: one JSON object with a messages array
        data = json.loads(path.read_text(encoding="utf-8"))
        records = [data] + data.get("messages", [])
    else:
        records = jsonl(path)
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
            msgs[d["id"]] = (d.get("timestamp"), "user" if d["type"] == "user" else "assistant", text_of(d.get("content")))
    return session("gemini", meta.get("sessionId", path.stem), path, cwd, list(msgs.values()),
                    started=meta.get("startTime"), last=meta.get("lastUpdated"), title=meta.get("summary"))

