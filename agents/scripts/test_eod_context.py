import json
import tempfile
import time
import unittest
from pathlib import Path

import eod_context


def claude_session(home, sid, cwd, turns, size):
    d = Path(home) / ".claude" / "projects" / "-x"
    d.mkdir(parents=True, exist_ok=True)
    ts = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
    with open(d / f"{sid}.jsonl", "w") as f:
        for i in range(turns):
            for role in ("user", "assistant"):
                f.write(json.dumps({"type": role, "sessionId": sid, "cwd": cwd, "timestamp": ts,
                                    "message": {"role": role, "content": f"{role} {i} " + "x" * size}}) + "\n")


class EodContext(unittest.TestCase):
    def test_sections_and_budget(self):
        with tempfile.TemporaryDirectory() as home:
            for n in range(6):
                claude_session(home, f"s{n}", home, turns=4, size=8000)
            out = eod_context.build(30_000, home=home)
        for title in ("## Existing streams", "## Sessions active", "## Repositories", "## Stale-brain check",
                      "## Session digests"):
            self.assertIn(title, out)
        self.assertLessEqual(len(out.encode()), 30_000)
        self.assertIn("[earlier part cut]", out)
        self.assertIn("not a git repo", out)  # the session cwd is a plain folder

    def test_hard_cap(self):
        with tempfile.TemporaryDirectory() as home:
            for n in range(3):
                claude_session(home, f"s{n}", home, turns=4, size=100)
            self.assertLessEqual(len(eod_context.build(1_000, home=home).encode()), 1_000)

    def test_window_covers_oldest_open_stream(self):
        now = time.time()
        old = time.strftime("%Y-%m-%d", time.localtime(now - 3 * 86400))
        found = [(None, {"updated": old, "status": "active"}), (None, {"updated": "2020-01-01", "status": "parked"})]
        self.assertGreaterEqual(eod_context.window_hours(found, now), 72)
        self.assertLessEqual(eod_context.window_hours(found, now), 168)


if __name__ == "__main__":
    unittest.main()
