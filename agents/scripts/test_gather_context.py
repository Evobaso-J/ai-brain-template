import json
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import gather_context as gc


class TestGather(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        (self.home / "Documents" / "Clients" / "Acme").mkdir(parents=True)
        (self.home / "Documents" / "Clients" / "Acme" / "parcels.shp").write_text("secret-content")
        (self.home / "Documents" / "map.qgz").write_text("x")
        (self.home / ".claude" / "skills" / "eod").mkdir(parents=True)
        (self.home / ".claude" / "CLAUDE.md").write_text("a\nb\n")
        (self.home / ".claude" / "settings.json").write_text(json.dumps({"enabledPlugins": {"p@m": True, "off@m": False}}))

    def test_only_allowed_categories_are_read(self):
        with mock.patch.object(gc, "apps") as apps, mock.patch.object(gc, "config") as config:
            out = gc.gather({"folders"}, self.home)
        apps.assert_not_called()
        config.assert_not_called()
        self.assertEqual(set(out), {"folders"})

    def test_folders_has_names_and_extensions_never_contents(self):
        out = gc.folders(self.home)
        self.assertEqual(out["tree"]["Documents"], {"Clients": ["Acme"]})  # map.qgz: a file, not listed
        self.assertEqual(out["extensions"], {".shp": 1, ".qgz": 1})
        self.assertNotIn("secret-content", json.dumps(out))

    def test_config_reads_enabled_plugins_and_skills(self):
        out = gc.config(self.home)
        self.assertEqual(out["plugins"], ["p@m"])
        self.assertEqual(out["skills"], ["eod"])
        self.assertEqual(out["claude_md"]["lines"], 2)

    def test_unknown_category_is_rejected(self):
        with self.assertRaises(SystemExit):
            gc.main(["--allow", "apps,email"])


if __name__ == "__main__":
    unittest.main()
