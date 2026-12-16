#!/usr/bin/env python3
"""Merge the brain-owned keys into ~/.claude/settings.json without clobbering anything else.

That file has three writers: this repo, Claude Code itself (it generates
`autoMode.environment`, and `claude doctor` rewrites the file — there are
several .doctor-backup files to prove it), and the user by hand. So the rule is
key-level ownership: we write only what machine/claude/settings-owned.json
declares, append-if-absent, and never remove or reorder anything we did not
write.

Usage: merge_settings.py <repo-path> [--with-sounds]
"""

import json
import os
import shutil
import sys
from pathlib import Path


def load_owned(repo: Path) -> dict:
    p = repo / "machine" / "claude" / "settings-owned.json"
    if not p.exists():
        return {}
    return json.loads(p.read_text())


def merge_permissions(settings: dict, repo: str, owned: dict | None = None) -> list[str]:
    """Read/edit/write on the brain, declared permissionsAllow entries, plus the extra dir."""
    changed = []
    permissions = settings.setdefault("permissions", {})
    allow = permissions.setdefault("allow", [])
    additional_dirs = permissions.setdefault("additionalDirectories", [])

    perms = [f"Read({repo}/**)", f"Edit({repo}/**)", f"Write({repo}/**)"]
    for extra in (owned or {}).get("permissionsAllow", []):
        if extra not in perms:
            perms.append(extra)

    for perm in perms:
        if perm not in allow:
            allow.append(perm)
            changed.append(f"permissions.allow += {perm}")

    if repo not in additional_dirs:
        additional_dirs.append(repo)
        changed.append("permissions.additionalDirectories += brain")
    return changed


def merge_marketplaces(settings: dict, owned: dict) -> list[str]:
    """Only github-sourced marketplaces. A directory source embeds an absolute
    path into somebody's home, so it cannot be shared across machines."""
    changed = []
    declared = owned.get("extraKnownMarketplaces", {})
    if not declared:
        return changed
    current = settings.setdefault("extraKnownMarketplaces", {})
    for name, spec in declared.items():
        if spec.get("source", {}).get("source") != "github":
            continue
        if name not in current:
            current[name] = spec
            changed.append(f"extraKnownMarketplaces += {name}")
    return changed


def merge_plugins(settings: dict, owned: dict) -> list[str]:
    """Enable a declared plugin only if the key is absent: a plugin the user
    switched off stays off."""
    changed = []
    declared = owned.get("enabledPlugins", [])
    if not declared:
        return changed
    current = settings.setdefault("enabledPlugins", {})
    for plugin in declared:
        if plugin not in current:
            current[plugin] = True
            changed.append(f"enabledPlugins += {plugin}")
    return changed


def merge_hooks(settings: dict, owned: dict, home: Path) -> list[str]:
    """Key on the command's basename.

    This is the narrow answer to the objection recorded in hooks/README.md.
    Brain-owned hook commands are always ~/.claude/hooks/<name>, a path the
    brain itself generates, so "is my entry already there?" is answerable
    without touching anyone else's entry. We never modify, reorder or delete an
    entry the brain did not write, and never touch an event array the brain has
    no entry for.
    """
    changed = []
    declared = owned.get("hooks", {})
    if not declared:
        return changed

    for event, entries in declared.items():
        for entry in entries:
            script = entry["script"]
            src = home / ".claude" / "hooks" / script
            if not src.exists():
                print(f"  WARN: {script} not linked into ~/.claude/hooks — skipping hook wiring")
                continue

            hooks_root = settings.setdefault("hooks", {})
            arr = hooks_root.setdefault(event, [])

            already = any(
                os.path.basename(h.get("command", "")) == script
                for group in arr
                for h in group.get("hooks", [])
            )
            if already:
                continue

            arr.append({
                "matcher": entry["matcher"],
                "hooks": [{"type": "command", "command": str(src)}],
            })
            changed.append(f"hooks.{event} += {script}")
    return changed


def merge_statusline(settings: dict, owned: dict) -> list[str]:
    """Brain declares the provider; the absolute path is resolved here.

    Omit the key entirely when the binary is missing: a statusLine pointing at
    a dead path spams every session, which is worse than having none.
    """
    changed = []
    provider = owned.get("statusLineProvider", {})
    cmd = provider.get("command")
    if not cmd:
        return changed

    resolved = shutil.which(cmd)
    current = settings.get("statusLine", {}).get("command")

    if resolved is None:
        if current and not Path(current.split()[0]).exists():
            settings.pop("statusLine", None)
            changed.append(f"statusLine removed (dead path, and `{cmd}` not on PATH: "
                           f"{provider.get('install', 'reinstall it')})")
        return changed

    if current is None:
        settings["statusLine"] = {"type": "command", "command": resolved}
        changed.append(f"statusLine = {resolved}")
    elif os.path.basename(current.split()[0]) == cmd and current != resolved:
        # Same provider, stale path (a Python version bump moves the prefix).
        settings["statusLine"]["command"] = resolved
        changed.append(f"statusLine repaired -> {resolved}")
    return changed


def merge_sounds(settings: dict, owned: dict) -> list[str]:
    changed = []
    sounds = {k: v for k, v in owned.get("sounds", {}).items() if not k.startswith("_")}
    hooks_root = settings.setdefault("hooks", {})
    for event, entries in sounds.items():
        if event not in hooks_root:
            hooks_root[event] = entries
            changed.append(f"hooks.{event} += sound")
    return changed


def main() -> None:
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    flags = {a for a in sys.argv[1:] if a.startswith("--")}
    if len(args) != 1:
        print("Usage: merge_settings.py <repo-path> [--with-sounds]", file=sys.stderr)
        sys.exit(1)

    repo = args[0]
    home = Path.home()
    settings_path = home / ".claude" / "settings.json"

    if settings_path.exists():
        try:
            settings = json.loads(settings_path.read_text())
        except json.JSONDecodeError as exc:
            # Refuse rather than repair: this file holds config we do not own.
            print(f"ERROR: {settings_path} is not valid JSON ({exc}). Not touching it.",
                  file=sys.stderr)
            sys.exit(1)
    else:
        settings = {}

    owned = load_owned(Path(repo))

    changed: list[str] = []
    changed += merge_permissions(settings, repo, owned)
    changed += merge_marketplaces(settings, owned)
    changed += merge_plugins(settings, owned)
    changed += merge_hooks(settings, owned, home)
    changed += merge_statusline(settings, owned)
    if "--with-sounds" in flags:
        changed += merge_sounds(settings, owned)

    if not changed:
        print("==> ~/.claude/settings.json already up to date")
        return

    settings_path.parent.mkdir(parents=True, exist_ok=True)  # fresh machine: no ~/.claude yet
    tmp_path = settings_path.with_suffix(".tmp")
    tmp_path.write_text(json.dumps(settings, indent=2) + "\n")
    os.replace(tmp_path, settings_path)

    print(f"==> Merged {len(changed)} change(s) into {settings_path}")
    for line in changed:
        print(f"    {line}")


if __name__ == "__main__":
    main()
