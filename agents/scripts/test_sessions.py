import io
import json
import os
import tempfile
import time
import unittest
from contextlib import redirect_stdout
from pathlib import Path

import sessions


def jsonl(path, *records):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("".join(json.dumps(r) + "\n" for r in records))
    return path


class TestSessions(unittest.TestCase):
    """One synthetic transcript per client, shaped like the real on-disk format."""

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = h = Path(tmp.name)
        jsonl(h / ".claude/projects/-work-app/c1.jsonl",
              {"type": "user", "sessionId": "c1", "cwd": "/work/app", "timestamp": "2026-12-16T09:00:00Z",
               "message": {"role": "user", "content": "<system-reminder>noise</system-reminder>fix the login"}},
              {"type": "assistant", "sessionId": "c1", "cwd": "/work/app", "timestamp": "2026-12-16T09:01:00Z",
               "message": {"role": "assistant", "content": [{"type": "thinking", "thinking": "hidden"},
                                                            {"type": "text", "text": "done"},
                                                            {"type": "tool_use", "name": "Bash", "input": {}}]}},
              {"type": "user", "sessionId": "c1", "cwd": "/work/app", "timestamp": "2026-12-16T09:02:00Z",
               "message": {"role": "user", "content": [{"type": "tool_result", "content": "tool output"}]}},
              {"type": "ai-title", "sessionId": "c1", "aiTitle": "Login fix"})
        jsonl(h / ".codex/sessions/2026/12/16/rollout-2026-12-16T10-00-00-x1.jsonl",
              {"timestamp": "2026-12-16T10:00:00Z", "type": "session_meta",
               "payload": {"id": "x1", "timestamp": "2026-12-16T10:00:00Z", "cwd": "/work/api", "originator": "codex_cli_rs", "cli_version": "1"}},
              {"timestamp": "2026-12-16T10:00:01Z", "type": "response_item",
               "payload": {"type": "message", "role": "user", "content": [{"type": "input_text", "text": "AGENTS.md instructions"}]}},
              {"timestamp": "2026-12-16T10:00:02Z", "type": "event_msg", "payload": {"type": "user_message", "message": "add a test"}},
              {"timestamp": "2026-12-16T10:05:00Z", "type": "event_msg", "payload": {"type": "agent_message", "message": "test added"}})
        (h / ".gemini/tmp/web").mkdir(parents=True)
        (h / ".gemini/tmp/web/.project_root").write_text("/work/web\n")
        jsonl(h / ".gemini/tmp/web/chats/session-2026-12-16T11-00-g1aaaaaa.jsonl",
              {"sessionId": "g1", "projectHash": "abc", "startTime": "2026-12-16T11:00:00Z",
               "lastUpdated": "2026-12-16T11:00:00Z", "kind": "main"},
              {"id": "m1", "timestamp": "2026-12-16T11:00:01Z", "type": "user", "content": [{"text": "rename the button"}]},
              {"id": "m2", "timestamp": "2026-12-16T11:00:02Z", "type": "gemini", "content": "wrong answer"},
              {"$rewindTo": "m2"},
              {"id": "m3", "timestamp": "2026-12-16T11:00:03Z", "type": "gemini", "content": "renamed"},
              {"$set": {"lastUpdated": "2026-12-16T11:30:00Z"}})
        (h / ".gemini/tmp/old/chats").mkdir(parents=True)
        (h / ".gemini/tmp/old/chats/session-2026-12-16T08-00-g0aaaaaa.json").write_text(json.dumps(
            {"sessionId": "g0", "projectHash": "def", "startTime": "2026-12-16T08:00:00Z", "lastUpdated": "2026-12-16T08:10:00Z",
             "messages": [{"id": "a", "timestamp": "2026-12-16T08:00:00Z", "type": "user", "content": "legacy json"}]}))
        cp = h / ".copilot/session-state/p1"
        cp.mkdir(parents=True)
        (cp / "workspace.yaml").write_text("id: p1\ncwd: /work/cli\ncreated_at: 2026-12-16T12:00:00.000Z\n"
                                           "updated_at: 2026-12-16T12:20:00.000Z\n")
        jsonl(cp / "events.jsonl",
              {"id": "e0", "timestamp": "2026-12-16T12:00:00Z", "type": "session.start",
               "data": {"sessionId": "p1", "startTime": "2026-12-16T12:00:00Z", "context": {"cwd": "/work/cli"}}},
              {"id": "e1", "timestamp": "2026-12-16T12:00:05Z", "type": "user.message", "data": {"content": "bump the version"}},
              {"id": "e2", "timestamp": "2026-12-16T12:00:09Z", "type": "assistant.message", "data": {"content": "bumped", "messageId": "x"}})

    def by_id(self, **kw):
        return {s["session_id"]: s for s in sessions.collect(self.home, **kw)}

    def test_every_client_is_listed_normalized(self):
        s = self.by_id()
        self.assertEqual({k: v["client"] for k, v in s.items()},
                         {"c1": "claude", "x1": "codex", "g1": "gemini", "g0": "gemini", "p1": "copilot"})
        self.assertEqual((s["c1"]["cwd"], s["c1"]["title"], s["c1"]["turns"]), ("/work/app", "Login fix", 1))
        self.assertEqual(s["c1"]["first_prompt"], "fix the login")  # reminder stripped
        self.assertEqual((s["x1"]["cwd"], s["x1"]["title"], s["x1"]["last_active"]),
                         ("/work/api", "add a test", "2026-12-16T10:05:00+00:00"))
        self.assertEqual((s["g1"]["cwd"], s["g1"]["last_active"]), ("/work/web", "2026-12-16T11:30:00+00:00"))
        self.assertEqual(s["g0"]["title"], "legacy json")
        self.assertEqual((s["p1"]["cwd"], s["p1"]["started"], s["p1"]["last_active"]),
                         ("/work/cli", "2026-12-16T12:00:00+00:00", "2026-12-16T12:20:00+00:00"))
        self.assertEqual(list(s), ["p1", "g1", "x1", "c1", "g0"])  # newest first

    def test_messages_keep_only_user_and_assistant_text(self):
        s = self.by_id()
        self.assertEqual([(r, t) for _, r, t in s["c1"]["messages"]],
                         [("user", "<system-reminder>noise</system-reminder>fix the login"), ("assistant", "done")])
        self.assertEqual([t for _, _, t in s["x1"]["messages"]], ["add a test", "test added"])  # injected context dropped
        self.assertEqual([t for _, _, t in s["g1"]["messages"]], ["rename the button", "renamed"])  # rewind applied
        self.assertEqual([t for _, _, t in s["p1"]["messages"]], ["bump the version", "bumped"])

    def test_cwd_and_since_filters(self):
        self.assertEqual(list(self.by_id(cwd="/work/api")), ["x1"])
        old = time.time() - 5 * 3600
        for p in self.home.rglob("*"):
            if p.is_file() and "codex" not in str(p):
                os.utime(p, (old, old))
        self.assertEqual(list(self.by_id(since_hours=1)), ["x1"])

    def test_show_dumps_text_without_reminders(self):
        out = sessions.show(self.home, "c1")
        self.assertIn("## user", out)
        self.assertIn("fix the login", out)
        self.assertNotIn("noise", out)
        self.assertNotIn("hidden", out)
        self.assertNotIn("tool output", out)
        self.assertIsNone(sessions.show(self.home, "missing"))

    def test_cli_json(self):
        buf = io.StringIO()
        with redirect_stdout(buf):
            self.assertEqual(sessions.main(["--json", "--home", str(self.home)]), 0)
        rows = json.loads(buf.getvalue())
        self.assertEqual(len(rows), 5)
        self.assertNotIn("messages", rows[0])
        self.assertEqual(set(rows[0]), {"client", "session_id", "cwd", "started", "last_active", "title",
                                        "first_prompt", "turns", "path"})


if __name__ == "__main__":
    unittest.main()
