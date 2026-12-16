import json
import os
import stat
import io
import shutil
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path
from unittest import mock

import handoff


class Base(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.home = Path(self.tmp.name)
        src = self.home / ".claude"
        (src / "projects").mkdir(parents=True)
        (src / "skills").mkdir()
        (src / "settings.json").write_text("{}")
        (self.home / ".claude.json").write_text("{}")


class TestAccounts(Base):
    def test_account_dir_and_name_validation(self):
        self.assertEqual(handoff.account_dir("main", self.home).name, ".claude")
        self.assertEqual(handoff.account_dir("personal", self.home).name, ".claude-personal")
        with self.assertRaises(ValueError):
            handoff.account_dir("../x", self.home)

    def test_layout_creates_symlinks_and_modes(self):
        handoff.ensure_account_layout("personal", self.home)
        d = self.home / ".claude-personal"
        for n in ("projects", "settings.json"):
            self.assertTrue((d / n).is_symlink())
            self.assertEqual((d / n).resolve(), (self.home / ".claude" / n).resolve())
        self.assertFalse((d / "agents").is_symlink())
        self.assertFalse(os.path.lexists(d / "agents"))
        self.assertEqual(stat.S_IMODE(d.stat().st_mode), 0o700)

    def test_layout_rejects_primary(self):
        src = self.home / ".claude"
        src.chmod(0o755)
        with self.assertRaises(ValueError):
            handoff.ensure_account_layout("main", self.home)
        self.assertEqual(stat.S_IMODE(src.stat().st_mode), 0o755)

    def test_layout_keeps_real_files(self):
        d = self.home / ".claude-personal"
        d.mkdir()
        (d / ".claude.json").write_text("{}")
        (d / "settings.json").write_text("mine")
        warnings = handoff.ensure_account_layout("personal", self.home)
        self.assertFalse((d / "settings.json").is_symlink())
        self.assertEqual((d / "settings.json").read_text(), "mine")
        self.assertTrue(any("settings.json" in w for w in warnings))

    def test_list_accounts_requires_own_claude_json(self):
        (self.home / ".claude-bisio").mkdir()
        (self.home / ".claude-personal").mkdir()
        (self.home / ".claude-personal" / ".claude.json").write_text("{}")
        (self.home / ".claude-main").mkdir()
        (self.home / ".claude-main" / ".claude.json").write_text("{}")
        self.assertEqual(handoff.list_accounts(self.home), ["main", "personal"])

    def test_claude_env(self):
        base = {"CLAUDE_CONFIG_DIR": "x", "A": "1"}
        self.assertNotIn("CLAUDE_CONFIG_DIR", handoff.claude_env("main", self.home, base))
        self.assertEqual(
            handoff.claude_env("personal", self.home, base)["CLAUDE_CONFIG_DIR"],
            str(self.home / ".claude-personal"),
        )
        self.assertEqual(base["CLAUDE_CONFIG_DIR"], "x")

    def test_claude_env_strips_session_vars(self):
        base = {"CLAUDECODE": "1", "CLAUDE_CODE_ENTRYPOINT": "cli", "CLAUDE_CODE_X": "y", "A": "1"}
        self.assertEqual(handoff.claude_env("personal", self.home, base)["A"], "1")
        env = handoff.claude_env("personal", self.home, base)
        self.assertFalse([k for k in env if k.startswith(("CLAUDECODE", "CLAUDE_CODE_"))])

    def test_layout_refuses_foreign_nonempty_dir(self):
        d = self.home / ".claude-bisio"
        d.mkdir()
        (d / "README.md").write_text("plugin repo")
        with self.assertRaises(ValueError):
            handoff.ensure_account_layout("bisio", self.home)
        self.assertEqual(sorted(p.name for p in d.iterdir()), ["README.md"])


class TestSync(Base):
    def test_sync_copies_only_allowed_keys(self):
        primary = self.home / ".claude.json"
        primary.write_text(json.dumps({
            "mcpServers": {"s": {"command": "x"}},
            "oauthAccount": {"id": "primary"},
            "projects": {"/a": {"mcpServers": {"m": {}}, "hasTrustDialogAccepted": True,
                                "allowedTools": ["x"]}},
        }))
        acc = self.home / ".claude-personal" / ".claude.json"
        acc.parent.mkdir()
        acc.write_text(json.dumps({"oauthAccount": {"id": "mine"},
                                   "projects": {"/a": {"own": 1}}}))
        handoff.sync_claude_json(primary, acc)
        out = json.loads(acc.read_text())
        self.assertEqual(out["mcpServers"], {"s": {"command": "x"}})
        self.assertEqual(out["oauthAccount"], {"id": "mine"})
        self.assertEqual(out["projects"]["/a"],
                         {"own": 1, "mcpServers": {"m": {}}, "hasTrustDialogAccepted": True})
        self.assertEqual(stat.S_IMODE(acc.stat().st_mode), 0o600)

    def test_sync_missing_keys_and_corrupt_account(self):
        primary = self.home / ".claude.json"
        acc = self.home / ".claude-personal" / ".claude.json"
        handoff.sync_claude_json(primary, acc)  # creates missing account file
        out = json.loads(acc.read_text())
        self.assertEqual(out["mcpServers"], {})
        self.assertTrue(out["hasCompletedOnboarding"])
        acc.write_bytes(b"{not json")
        with self.assertRaises(ValueError):
            handoff.sync_claude_json(primary, acc)
        self.assertEqual(acc.read_bytes(), b"{not json")


FIX = Path(__file__).parent / "fixtures"


def mk(n, size=100):
    return [{"kind": "user" if i % 2 == 0 else "assistant", "id": str(i), "text": "x" * size}
            for i in range(n)]


class TestTranscripts(unittest.TestCase):
    def test_parse_claude_fixture(self):
        items = handoff.parse_claude(FIX / "claude-session.jsonl")
        blob = json.dumps(items)
        for bad in ("old topic", "old answer", "SIDECHAIN", "SECRET-THOUGHT"):
            self.assertNotIn(bad, blob)
        self.assertEqual([i["kind"] for i in items],
                         ["user", "assistant", "command", "assistant", "error", "assistant", "user"])
        self.assertEqual(items[0]["text"], "List the files here")
        self.assertEqual(items[6]["text"], "Pasted block one\nPasted block two")
        self.assertIn("ls", items[2]["text"])
        self.assertIn("a.txt", items[2]["text"])
        self.assertIn("File not found", items[4]["text"])

    def test_parse_gemini_fixture(self):
        items = handoff.parse_gemini(FIX / "gemini-session.jsonl")
        self.assertEqual([i["kind"] for i in items],
                         ["user", "assistant", "assistant", "command", "user"])
        self.assertEqual(items[0]["text"], "Hello there")
        self.assertEqual(items[1]["text"], "Hi, how can I help?")
        self.assertIn("pwd", items[3]["text"])
        self.assertIn("/work", items[3]["text"])

    def test_select_order_and_budget(self):
        items = mk(10)
        size = len(handoff.render_item(items[0]).encode())
        sel, om = handoff.select_items(items, size * 4 + size // 2)
        self.assertEqual([i["id"] for i in sel], ["0", "7", "8", "9"])
        self.assertEqual(len(sel) + len(om), 10)

    def test_select_never_truncates(self):
        items = mk(4)
        items[1]["text"] = "y" * 10000
        sel, om = handoff.select_items(items, 1000)
        self.assertIn(items[1], om)
        self.assertNotIn(items[1], sel)
        self.assertTrue(sel)
        self.assertTrue(all(len(i["text"]) == 100 for i in sel))

    def test_render_header(self):
        items = [{"kind": "user", "id": "1", "text": "hi"},
                 {"kind": "assistant", "id": "2", "text": "yo"},
                 {"kind": "command", "id": "3", "text": "Bash {}"}]
        out = handoff.render_handoff(items, items[:1], source="claude:main", session_id="sid",
                                     cwd="/proj", transcript=Path("/tmp/t.jsonl"))
        self.assertIn("Selected 3 intact items; omitted 1.", out)
        self.assertIn("/tmp/t.jsonl", out)
        for p in ("[user]", "[assistant]", "[command]"):
            self.assertIn(p, out)
        self.assertTrue(out.rstrip().endswith("Continue where the previous session left off."))

    def test_byte_cap_from_env(self):
        self.assertEqual(handoff.byte_cap_from_env({}), 64000)
        self.assertEqual(handoff.byte_cap_from_env({"HANDOFF_TOKEN_CAP": "1000"}), 4000)
        self.assertEqual(handoff.byte_cap_from_env({"HANDOFF_TOKEN_CAP": "100000"}), 64000)

FIX = Path(__file__).parent / "fixtures"
CWD = "/work/proj"


class TestCli(Base):
    def put(self, provider, name, mtime, src=None):
        if provider == "claude":
            d = self.home / ".claude" / "projects" / handoff.claude_project_slug(CWD)
        else:
            d = self.home / ".gemini" / "tmp" / "proj" / "chats"
            (self.home / ".gemini").mkdir(exist_ok=True)
            (self.home / ".gemini" / "projects.json").write_text(json.dumps({"projects": {CWD: "proj"}}))
        d.mkdir(parents=True, exist_ok=True)
        f = d / name
        shutil.copy(src or FIX / f"{provider}-session.jsonl", f)
        os.utime(f, (mtime, mtime))
        return f

    def cli(self, *argv, answer="y"):
        out, err = io.StringIO(), io.StringIO()
        with redirect_stdout(out), redirect_stderr(err), mock.patch("builtins.input", return_value=answer), \
                mock.patch.object(handoff.subprocess, "run") as run:
            run.return_value.returncode = 0
            rc = handoff.main(list(argv), home=self.home, env={"PATH": "/bin"}, cwd=CWD)
        return rc, out.getvalue(), err.getvalue(), run

    def test_project_slug(self):
        self.assertEqual(handoff.claude_project_slug("/home/x/projects"), "-home-x-projects")
        self.assertEqual(handoff.claude_project_slug("/a/b.c_d"), "-a-b-c-d")

    def test_find_latest_session_picks_newest_and_skips_subagents(self):
        self.put("claude", "a.jsonl", 100)
        b = self.put("claude", "b.jsonl", 200)
        sub = b.parent / "b" / "subagents"
        sub.mkdir(parents=True)
        shutil.copy(FIX / "claude-session.jsonl", sub / "z.jsonl")
        os.utime(sub / "z.jsonl", (900, 900))
        g = self.put("gemini", "session-1.jsonl", 300)
        self.assertEqual(handoff.find_latest_session(CWD, self.home), ("gemini", g))
        os.utime(g, (50, 50))
        self.assertEqual(handoff.find_latest_session(CWD, self.home), ("claude", b))

    def test_build_command_claude_to_claude_resumes(self):
        f = self.put("claude", "abc.jsonl", 1)
        argv, env = handoff.build_command("personal", "claude", f, CWD, self.home, {})
        self.assertEqual(argv, ["claude", "--resume", "abc"])
        self.assertEqual(env["CLAUDE_CONFIG_DIR"], str(self.home / ".claude-personal"))

    def test_build_command_cross_provider(self):
        c = self.put("claude", "abc.jsonl", 1)
        argv, _ = handoff.build_command("gemini", "claude", c, CWD, self.home, {})
        self.assertEqual(argv[:2], ["gemini", "-i"])
        self.assertIn("Handoff from previous", argv[2])
        g = self.put("gemini", "session-1.jsonl", 1)
        argv, env = handoff.build_command("main", "gemini", g, CWD, self.home, {"CLAUDE_CONFIG_DIR": "x"})
        self.assertEqual(argv[0], "claude")
        self.assertEqual(len(argv), 2)
        self.assertNotIn("CLAUDE_CONFIG_DIR", env)

    def test_large_prompt_goes_to_file(self):
        c = self.put("claude", "big.jsonl", 1)
        # byte cap tops out at 64000 < 100000, so shrink the limit to exercise the file path
        with mock.patch.object(handoff, "MAX_PROMPT_BYTES", 100):
            argv, _ = handoff.build_command("gemini", "claude", c, CWD, self.home, {})
        self.assertTrue(argv[2].startswith("Read "))
        f = self.home / ".cache" / "handoff" / "big.md"
        self.assertEqual(stat.S_IMODE(f.stat().st_mode), 0o600)
        self.assertEqual(stat.S_IMODE(f.parent.stat().st_mode), 0o700)

    def test_cli_errors(self):
        rc, _, err, run = self.cli("gemini", "--yes")
        self.assertEqual(rc, 1)
        self.assertIn("no session found in", err)
        rc, _, err, _ = self.cli("nope")
        self.assertEqual(rc, 2)
        self.assertIn("unknown target", err)
        self.put("claude", "abc.jsonl", 1)  # gemini projects.json absent: no crash
        rc, out, _, run = self.cli("main", "--print")
        self.assertEqual(rc, 0)
        self.assertIn("claude --resume abc", out)
        run.assert_not_called()

    def test_cli_decline(self):
        self.put("claude", "abc.jsonl", 1)
        rc, _, _, run = self.cli("gemini", answer="n")
        self.assertEqual(rc, 0)
        run.assert_not_called()

    def test_cli_launch_syncs_extra_account(self):
        self.put("claude", "abc.jsonl", 1)
        handoff.ensure_account_layout("personal", self.home)
        (self.home / ".claude-personal" / ".claude.json").write_text("{}")
        (self.home / ".claude.json").write_text(json.dumps({"mcpServers": {"m": {}}}))
        rc, _, _, run = self.cli("personal", "--yes")
        self.assertEqual(rc, 0)
        run.assert_called_once()
        self.assertEqual(run.call_args.args[0][1:], ["--resume", "abc"])
        synced = json.loads((self.home / ".claude-personal" / ".claude.json").read_text())
        self.assertEqual(synced["mcpServers"], {"m": {}})

    def test_refuses_inside_claude_but_print_allowed(self):
        self.put("claude", "abc.jsonl", 1)
        out, err = io.StringIO(), io.StringIO()
        with redirect_stdout(out), redirect_stderr(err), mock.patch.object(handoff.subprocess, "run") as run:
            rc = handoff.main(["gemini", "--yes"], home=self.home, env={"CLAUDECODE": "1"}, cwd=CWD)
            self.assertEqual(rc, 2)
            self.assertIn("exit the current Claude session first", err.getvalue())
            rc = handoff.main(["main", "--print"], home=self.home, env={"CLAUDECODE": "1"}, cwd=CWD)
            self.assertEqual(rc, 0)
        run.assert_not_called()

    def test_gemini_env_strips_session_vars(self):
        c = self.put("claude", "abc.jsonl", 1)
        _, env = handoff.build_command("gemini", "claude", c, CWD, self.home,
                                       {"CLAUDECODE": "1", "CLAUDE_CODE_X": "y", "A": "1"})
        self.assertEqual(env, {"A": "1"})

    def test_launch_relinks_new_shared_entries(self):
        self.put("claude", "abc.jsonl", 1)
        handoff.ensure_account_layout("personal", self.home)
        (self.home / ".claude-personal" / ".claude.json").write_text("{}")
        (self.home / ".claude" / "agents").mkdir()
        rc, _, _, _ = self.cli("personal", "--yes")
        self.assertEqual(rc, 0)
        self.assertTrue((self.home / ".claude-personal" / "agents").is_symlink())

    def test_badge(self):
        self.assertEqual(handoff.badge("claude:personal"),
                         "\033]1337;SetBadgeFormat=Y2xhdWRlOnBlcnNvbmFs\a")


if __name__ == "__main__":
    unittest.main()
