#!/usr/bin/env python3
"""handoff: extra Claude Code accounts as shadow config dirs, plus conversation handoff."""
import base64
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from datetime import datetime
from pathlib import Path

PRIMARY = "main"
NAME_RE = re.compile(r"^[a-z0-9][a-z0-9-]*$")
SHARED_ENTRIES = ("projects", "settings.json", "CLAUDE.md", "skills", "plugins",
                  "agents", "commands", "hooks", "history.jsonl")


def account_dir(name, home):
    if not NAME_RE.match(name):
        raise ValueError(f"invalid account name: {name!r}")
    return home / ".claude" if name == PRIMARY else home / f".claude-{name}"


def list_accounts(home):
    extra = sorted(
        p.name[len(".claude-"):] for p in home.glob(".claude-*")
        if p.is_dir() and (p / ".claude.json").is_file() and NAME_RE.match(p.name[len(".claude-"):])
        and p.name != f".claude-{PRIMARY}"
    )
    return [PRIMARY, *extra]


def ensure_account_layout(name, home):
    if name == PRIMARY:
        raise ValueError("primary account has no shadow layout")
    d = account_dir(name, home)
    if (d.is_dir() and any(d.iterdir()) and not (d / ".claude.json").exists()
            and not any((d / e).is_symlink() for e in SHARED_ENTRIES)):
        raise ValueError(f"{d} exists and is not a handoff account dir; refusing to touch it")
    d.mkdir(mode=0o700, exist_ok=True)
    d.chmod(0o700)
    warnings = []
    for entry in SHARED_ENTRIES:
        src, dst = home / ".claude" / entry, d / entry
        if not src.exists():
            continue
        if dst.is_symlink():
            if dst.resolve() == src.resolve():
                continue
            dst.unlink()  # stale link only, never a real file
        elif os.path.lexists(dst):
            warnings.append(f"{dst} is a real file/dir, left in place (not linked to {src})")
            continue
        dst.symlink_to(src)
    return warnings


def sync_claude_json(primary, account):
    src = json.loads(primary.read_text()) if primary.exists() else {}
    if account.exists():
        try:
            dst = json.loads(account.read_text())
        except json.JSONDecodeError as e:
            raise ValueError(f"{account} is not valid JSON: {e}") from e
    else:
        dst = {"hasCompletedOnboarding": True}
    dst["mcpServers"] = src.get("mcpServers", {})
    projects = dst.setdefault("projects", {})
    for path, cfg in src.get("projects", {}).items():
        entry = projects.setdefault(path, {})
        for key in ("mcpServers", "hasTrustDialogAccepted"):
            if key in cfg:
                entry[key] = cfg[key]
    account.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=account.parent, prefix=".claude.json.")
    try:
        with os.fdopen(fd, "w") as f:
            json.dump(dst, f, indent=2)
        os.chmod(tmp, 0o600)
        os.replace(tmp, account)
    except BaseException:
        os.unlink(tmp)
        raise


def child_env(base_env):
    return {k: v for k, v in base_env.items() if not k.startswith(("CLAUDECODE", "CLAUDE_CODE_"))}


def claude_env(name, home, base_env):
    env = child_env(base_env)
    if name == PRIMARY:
        env.pop("CLAUDE_CONFIG_DIR", None)
    else:
        env["CLAUDE_CONFIG_DIR"] = str(account_dir(name, home))
    return env


# ---- transcripts -> handoff block ----

def _jsonl(path):
    for line in Path(path).read_text().splitlines():
        if line.strip():
            try:
                yield json.loads(line)
            except json.JSONDecodeError:
                continue


def _text(content):
    if isinstance(content, str):
        return content
    if isinstance(content, list):
        return "\n".join(c.get("text", "") if isinstance(c, dict) else str(c) for c in content)
    return "" if content is None else json.dumps(content, ensure_ascii=False)


def _command(name, args, output=None, error=False):
    text = f"{name} {json.dumps(args, ensure_ascii=False, separators=(',', ':'))}"
    if output:
        text += f"\n=> {output}"
    return {"kind": "error" if error else "command", "text": text}


def parse_claude(path):
    items, pending = [], {}
    for n, d in enumerate(_jsonl(path)):
        if d.get("isSidechain") or d.get("type") not in ("user", "assistant"):
            continue
        content = d.get("message", {}).get("content")
        base = d.get("uuid") or str(n)
        if d["type"] == "user":
            if isinstance(content, str):
                if content.startswith("/clear") or "<command-name>/clear</command-name>" in content:
                    items = []
                    pending = {}
                else:
                    items.append({"kind": "user", "text": content, "id": base})
            elif isinstance(content, list):
                if not any(isinstance(b, dict) and b.get("type") == "tool_result" for b in content):
                    text = "\n".join(b.get("text", "") for b in content
                                     if isinstance(b, dict) and b.get("type") == "text")
                    if text.strip():
                        items.append({"kind": "user", "text": text, "id": base})
                for b in content:
                    if isinstance(b, dict) and b.get("type") == "tool_result":
                        it = pending.get(b.get("tool_use_id"))
                        if it:
                            it["text"] += f"\n=> {_text(b.get('content'))}"
                            if b.get("is_error"):
                                it["kind"] = "error"
            continue
        for i, b in enumerate(content if isinstance(content, list) else []):
            if b.get("type") == "text" and b.get("text", "").strip():
                items.append({"kind": "assistant", "text": b["text"], "id": f"{base}:{i}"})
            elif b.get("type") == "tool_use":
                it = {**_command(b.get("name", "?"), b.get("input", {})), "id": f"{base}:{i}"}
                items.append(it)
                pending[b.get("id")] = it
    return items


def parse_gemini(path):
    items = []
    for n, d in enumerate(_jsonl(path)):
        kind = {"user": "user", "gemini": "assistant"}.get(d.get("type"))
        if not kind:
            continue  # metadata, $set lines, other types
        base = d.get("id") or str(n)
        text = _text(d.get("content"))
        if text.strip():
            items.append({"kind": kind, "text": text, "id": base})
        # shortcut: toolCalls shape inferred (no real sample on disk); upgrade when one is seen
        for i, tc in enumerate(d.get("toolCalls") or []):
            out = _text([
                (r.get("functionResponse", {}).get("response", {}) or {}).get("output", "")
                if isinstance(r, dict) else r
                for r in (tc.get("result") or [])
            ]) if isinstance(tc.get("result"), list) else _text(tc.get("result"))
            items.append({**_command(tc.get("name", "?"), tc.get("args", {}), out,
                                     tc.get("status") == "error"), "id": f"{base}:tc{i}"})
    return items


def render_item(item):
    return f"[{item['kind']}] {item['text']}"


def _size(item):
    return len(render_item(item).encode())


def select_items(items, byte_cap):
    prio = []
    for kinds, seq in ((("user",), reversed(range(len(items)))),
                       (("assistant",), reversed(range(len(items)))),
                       (("user",), range(len(items)))):
        for i in seq:
            if items[i]["kind"] in kinds:
                if i not in prio:
                    prio.append(i)
                break
    order = prio + [i for i in reversed(range(len(items))) if i not in prio]
    used, chosen = 0, set()
    for i in order:
        if used + _size(items[i]) <= byte_cap:
            used += _size(items[i])
            chosen.add(i)
    selected = [items[i] for i in sorted(chosen)]
    omitted = [items[i] for i in range(len(items)) if i not in chosen]
    return selected, omitted


def render_handoff(selected, omitted, *, source, session_id, cwd, transcript):
    head = [
        f"Handoff from previous {source} session {session_id} in {cwd}.",
        f"Transcript: {Path(transcript).resolve()}",
        f"Selected {len(selected)} intact items; omitted {len(omitted)}.",
        "",
    ]
    body = [render_item(i) for i in selected]
    return "\n".join(head + body + ["", "Continue where the previous session left off."]) + "\n"


def byte_cap_from_env(env):
    return min(64000, int(env.get("HANDOFF_TOKEN_CAP", 16000)) * 4)


# ---- sessions, launch, CLI ----

MAX_PROMPT_BYTES = 100_000


def claude_project_slug(cwd):
    return re.sub(r"[^A-Za-z0-9]", "-", cwd)


def _gemini_chats_dir(cwd, home):
    try:
        projects = json.loads((home / ".gemini" / "projects.json").read_text()).get("projects", {})
    except (OSError, json.JSONDecodeError):
        return None
    name = projects.get(cwd)
    return home / ".gemini" / "tmp" / name / "chats" if name else None


def find_latest_session(cwd, home):
    found = [("claude", p) for p in (home / ".claude" / "projects" / claude_project_slug(cwd)).glob("*.jsonl")]
    chats = _gemini_chats_dir(cwd, home)
    if chats:
        found += [("gemini", p) for p in chats.glob("session-*.jsonl")]
    return max(found, key=lambda t: t[1].stat().st_mtime, default=None)


def badge(text):
    return "\033]1337;SetBadgeFormat=" + base64.b64encode(text.encode()).decode() + "\a"


def build_command(target, source_provider, session_path, cwd, home, env):
    session_id = session_path.stem
    if target != "gemini" and source_provider == "claude":
        return ["claude", "--resume", session_id], claude_env(target, home, env)
    items = (parse_claude if source_provider == "claude" else parse_gemini)(session_path)
    selected, omitted = select_items(items, byte_cap_from_env(env))
    prompt = render_handoff(selected, omitted, source=source_provider, session_id=session_id,
                            cwd=cwd, transcript=session_path)
    if len(prompt.encode()) > MAX_PROMPT_BYTES:
        d = home / ".cache" / "handoff"
        d.mkdir(mode=0o700, parents=True, exist_ok=True)
        f = d / f"{session_id}.md"
        fd = os.open(f, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(fd, "w") as fh:
            fh.write(prompt)
        f.chmod(0o600)
        prompt = (f"Read {f} first: it is the context handoff from the previous session. "
                  "Then continue where it left off.")
    if target == "gemini":
        return ["gemini", "-i", prompt], child_env(env)
    return ["claude", prompt], claude_env(target, home, env)


def _sync(target, home):
    if target != PRIMARY:
        for w in ensure_account_layout(target, home):
            print(f"warning: {w}", file=sys.stderr)
        sync_claude_json(home / ".claude.json", account_dir(target, home) / ".claude.json")


def _run(argv, env, cwd, label):
    argv = [shutil.which(argv[0]) or argv[0], *argv[1:]]  # real binary, bypasses the zsh alias
    sys.stdout.write(badge(label))
    sys.stdout.flush()
    try:
        return subprocess.run(argv, env=env, cwd=cwd).returncode
    finally:
        sys.stdout.write(badge(""))
        sys.stdout.flush()


def _label(target):
    return "gemini" if target == "gemini" else f"claude:{target}"


def _account(args, home, env):
    if len(args) == 2 and args[0] == "add":
        name = args[1]
        try:
            _sync(name, home)
        except ValueError as e:
            print(f"error: {e}", file=sys.stderr)
            return 1
        return subprocess.run([shutil.which("claude") or "claude", "auth", "login"],
                              env=claude_env(name, home, env)).returncode
    if args == ["list"]:
        for name in list_accounts(home):
            r = subprocess.run([shutil.which("claude") or "claude", "auth", "status"],
                               env=claude_env(name, home, env), capture_output=True, text=True)
            try:
                ok = json.loads(r.stdout).get("loggedIn")
            except (json.JSONDecodeError, AttributeError):
                ok = False
            print(f"{name}\t{account_dir(name, home)}\t{'logged in' if ok else 'logged out'}")
        return 0
    print("usage: handoff account add <name> | list", file=sys.stderr)
    return 2


def _first_user(items):
    return next((i["text"] for i in items if i["kind"] == "user"), "")


def main(argv=None, home=None, env=None, cwd=None):
    argv = sys.argv[1:] if argv is None else argv
    home = home or Path.home()
    env = dict(os.environ if env is None else env)
    cwd = cwd or os.getcwd()
    if env.get("CLAUDECODE") and "--print" not in argv:
        print("error: exit the current Claude session first, then run handoff", file=sys.stderr)
        return 2
    if not argv:
        print("usage: handoff account add|list | start <account> | <gemini|account> "
              "[--from <path>] [--yes] [--print]", file=sys.stderr)
        return 2
    if argv[0] == "account":
        return _account(argv[1:], home, env)
    accounts = list_accounts(home)
    if argv[0] == "start":
        if len(argv) != 2 or argv[1] not in accounts:
            print(f"unknown account {argv[1:]}; accounts: {', '.join(accounts)}", file=sys.stderr)
            return 2
        try:
            _sync(argv[1], home)
        except ValueError as e:
            print(f"error: {e}", file=sys.stderr)
            return 1
        return _run(["claude"], claude_env(argv[1], home, env), cwd, _label(argv[1]))
    target, rest = argv[0], argv[1:]
    if target != "gemini" and target not in accounts:
        print(f"unknown target {target}; accounts: {', '.join(accounts)}", file=sys.stderr)
        return 2
    src = None
    if "--from" in rest:
        i = rest.index("--from")
        if i + 1 >= len(rest):
            print("--from needs a path", file=sys.stderr)
            return 2
        path = Path(rest[i + 1]).expanduser()
        if not path.is_file():
            print(f"--from: {path} not found", file=sys.stderr)
            return 1
        src = ("gemini" if ".gemini" in path.parts else "claude", path)
    else:
        src = find_latest_session(cwd, home)
        if not src:
            print(f"no session found in {cwd}", file=sys.stderr)
            return 1
    provider, path = src
    items = (parse_claude if provider == "claude" else parse_gemini)(path)
    when = datetime.fromtimestamp(path.stat().st_mtime).strftime("%Y-%m-%d %H:%M")
    print(f"{when} · {provider} · {' '.join(_first_user(items).split())[:80]}")
    argv_out, child_env = build_command(target, provider, path, cwd, home, env)
    if "--print" in rest:
        shown = [f"<{len(a.encode())} bytes>" if i == len(argv_out) - 1 and len(argv_out) > 1
                 and argv_out[1] != "--resume" else a for i, a in enumerate(argv_out)]
        print(" ".join(shown))
        return 0
    if "--yes" not in rest and input(f"Switch to {target}? [y/N] ").strip().lower() != "y":
        return 0
    try:
        _sync(target, home)
    except ValueError as e:
        print(f"error: {e}", file=sys.stderr)
        return 1
    return _run(argv_out, child_env, cwd, _label(target))


if __name__ == "__main__":
    sys.exit(main())
