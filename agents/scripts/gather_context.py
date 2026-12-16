#!/usr/bin/env python3
"""Read-only machine scan for INSTALL.md: what the installing agent may learn about the owner.

Only the categories passed in --allow are read; any other category is never touched, not even
listed. Output is one JSON object on stdout and nothing is written to disk. File contents are
never read: only names, counts and file extensions.

  apps     installed applications and command-line tools (which apps, not how they are used)
  config   existing agent setup: ~/.claude/CLAUDE.md size, enabled plugins, skills, git user.name
  folders  names of work folders (depth 2) and a histogram of file extensions under them

Usage: gather_context.py --allow apps,config,folders
"""

from __future__ import annotations

import argparse
import json
import os
import platform
import shutil
import subprocess
import sys
from collections import Counter
from pathlib import Path

CATEGORIES = ("apps", "config", "folders")

# Command-line tools that say something about the job, not just about the machine.
CLI_TOOLS = (
    "git", "gh", "python3", "node", "R", "Rscript", "julia", "java", "go", "cargo", "docker",
    "psql", "mysql", "sqlite3", "duckdb", "bq", "gcloud", "aws", "az", "dbt",
    "qgis", "gdalinfo", "ogr2ogr", "sf", "jupyter", "quarto", "pandoc", "ffmpeg",
)
WORK_DIRS = ("Documents", "Desktop", "projects", "Projects", "work", "Work", "Dropbox", "OneDrive")
MAX_NAMES = 40        # per folder level, so one huge folder cannot flood the agent's context
MAX_FILES = 20000     # files walked for the extension histogram
SKIP_DIRS = {".git", "node_modules", ".venv", "venv", "__pycache__", "Library", ".cache", "vendor"}


def run(cmd: list[str]) -> str:
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=20).stdout.strip()
    except (OSError, subprocess.SubprocessError):
        return ""


def apps(home: Path) -> dict:
    out: dict = {"os": platform.system(), "cli": sorted(t for t in CLI_TOOLS if shutil.which(t))}
    if platform.system() == "Darwin":
        names = set()
        for d in (Path("/Applications"), home / "Applications"):
            if d.is_dir():
                names |= {p.stem for p in d.glob("*.app")}
        out["applications"] = sorted(names)
        if shutil.which("brew"):
            # brew writes caches under $HOME even for a read: point them at a throwaway dir
            out["brew"] = run(["env", "HOMEBREW_CACHE=/tmp/gather-brew-cache", "HOMEBREW_NO_AUTO_UPDATE=1",
                               "brew", "leaves"]).split()
    else:
        desktop = Path("/usr/share/applications")
        out["applications"] = sorted(p.stem for p in desktop.glob("*.desktop")) if desktop.is_dir() else []
    return out


def config(home: Path) -> dict:
    claude = home / ".claude"
    md = claude / "CLAUDE.md"
    out: dict = {
        "claude_md": {"exists": md.exists(), "symlink": md.is_symlink(),
                      "lines": len(md.read_text(errors="ignore").splitlines()) if md.is_file() else 0},
        "skills": sorted(p.name for p in (claude / "skills").iterdir()) if (claude / "skills").is_dir() else [],
        "plugins": [],
        "git_user_name": run(["git", "config", "--global", "user.name"]) or None,
    }
    try:
        settings = json.loads((claude / "settings.json").read_text())
        out["plugins"] = sorted(k for k, v in settings.get("enabledPlugins", {}).items() if v)
    except (OSError, ValueError, AttributeError):
        pass
    return out


def folders(home: Path) -> dict:
    tree: dict = {}
    exts: Counter = Counter()
    walked = 0
    seen = set()  # macOS is case-insensitive: ~/projects and ~/Projects can be the same folder
    for name in WORK_DIRS:
        root = home / name
        if not root.is_dir() or root.is_symlink():
            continue
        st = root.stat()
        if (st.st_dev, st.st_ino) in seen:
            continue
        seen.add((st.st_dev, st.st_ino))
        try:
            level1 = sorted(p for p in root.iterdir() if not p.name.startswith("."))
        except OSError:
            continue
        # folder names only, at both levels: file names are not what the owner consented to
        tree[name] = {
            p.name: sorted(c.name for c in p.iterdir() if c.is_dir() and not c.name.startswith("."))[:MAX_NAMES]
            for p in level1 if p.is_dir() and os.access(p, os.R_OK)
        }
        for dirpath, dirnames, filenames in os.walk(root):
            dirnames[:] = [d for d in dirnames if d not in SKIP_DIRS and not d.startswith(".")]
            for f in filenames:
                ext = Path(f).suffix.lower()
                if ext:
                    exts[ext] += 1
            walked += len(filenames)
            if walked >= MAX_FILES:
                break
    return {"tree": tree, "extensions": dict(exts.most_common(30)), "files_walked": walked}


def gather(allow: set[str], home: Path) -> dict:
    readers = {"apps": apps, "config": config, "folders": folders}
    return {c: readers[c](home) for c in CATEGORIES if c in allow}


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--allow", required=True, help="comma-separated subset of: " + ",".join(CATEGORIES))
    args = ap.parse_args(argv)
    allow = {c.strip() for c in args.allow.split(",") if c.strip()}
    unknown = allow - set(CATEGORIES)
    if unknown:
        ap.error("unknown categories: " + ",".join(sorted(unknown)))
    json.dump(gather(allow, Path.home()), sys.stdout, indent=1)
    print()
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
