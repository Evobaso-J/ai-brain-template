#!/usr/bin/env python3
"""Daily health check of the brain's automations. Notifies only when something is broken.

Installed as job `health` by setup_jobs.sh (Mon-Fri 10:00), through the OS adapter in os/.

Judges each job by what it PRODUCED, not by its exit status: a job can exit 0 for days while
doing nothing.

Checks:
  jobs      every installed job is loaded; last exit code is 0; watch-and-push is running
            (read from `os/detect.sh status`, so this file knows no scheduler)
  watcher   no uncommitted change older than 15 min (the watcher commits within 30s)
  push      no local commit left unpushed for more than 2 h
  sync.log  no new CONFLICT / ABORTED / push FAILED line since the previous check
  eod       the previous weekday has a `done:` line in eod.log
  cleanup   worktree_cleanup.log has a `done:` line in the last 8 days
  symlinks  no dangling symlink in any client the brain links into (~/.claude, ~/.agents/skills, global instructions files)

Output: one line per check in health.log, plus one desktop notification listing the failures.
Exit 1 when any check fails, so the scheduler records it too.

Every path is overridable through the environment (BH_*), which is how the self-test in
--self-test injects failures without touching the real files.
"""
import json
import os
import subprocess
import sys
import tempfile
import time
from datetime import date, datetime, timedelta
from pathlib import Path

HOME = Path.home()
BRAIN = Path(__file__).resolve().parents[2]
SCRIPTS = BRAIN / "agents" / "scripts"


def env_path(name, default):
    return Path(os.environ.get(name, str(default)))


def run(cmd, cwd=None, env=None):
    try:
        r = subprocess.run(cmd, cwd=cwd, capture_output=True, text=True, env=env)
    except OSError as e:  # e.g. no bash at all
        return 127, str(e)
    return r.returncode, r.stdout


def bash():
    """Git Bash on Windows: a bare "bash" resolves to WSL's System32\\bash.exe before PATH."""
    if os.name == "nt":
        git_bash = Path(os.environ.get("ProgramFiles", r"C:\Program Files")) / "Git" / "bin" / "bash.exe"
        if git_bash.exists():
            return str(git_bash)
    return "bash"


def jobs_status():
    """{name: (loaded, last_exit, running)} for every installed job, from the OS adapter."""
    code, out = run([bash(), str(SCRIPTS / "os" / "detect.sh"), "status"])
    if code != 0:
        return None
    jobs = {}
    for line in out.splitlines():
        parts = line.split()
        if len(parts) == 4:
            jobs[parts[0]] = (parts[1] == "yes", parts[2], parts[3] == "yes")
    return jobs


def check_jobs(jobs):
    if jobs is None:
        return ["job status unavailable: `bash agents/scripts/os/detect.sh status` failed"]
    problems = []
    for name, (loaded, last_exit, running) in sorted(jobs.items()):
        if not loaded:
            problems.append(f"{name} is not loaded")
            continue
        # skip own exit code: it echoes the previous run's findings, so one failure would latch forever
        if name != "health" and last_exit not in ("0", "-"):
            problems.append(f"{name}: last exit code {last_exit}")
        if name == "watch-and-push" and not running:
            problems.append("watch-and-push is not running: nothing gets committed")
    return problems


def check_watcher(repo, now):
    code, out = run(["git", "status", "--porcelain", "-z"], cwd=repo)
    if code != 0:
        return [f"git status failed in {repo}"]
    stale = []
    for entry in filter(None, out.split("\0")):
        path = repo / entry[3:]
        try:
            if now - path.stat().st_mtime > 15 * 60:
                stale.append(entry[3:])
        except FileNotFoundError:
            pass  # deleted file: its age is unknown, the next run will see it committed or not
    if stale:
        return [f"{len(stale)} files modified more than 15 min ago and not committed (e.g. {stale[0]}): the watcher is stuck"]
    return []


def check_push(repo, now):
    code, out = run(["git", "log", "origin/main..HEAD", "--format=%ct"], cwd=repo)
    if code != 0 or not out.strip():
        return []
    oldest = min(int(t) for t in out.split())
    if now - oldest > 2 * 3600:
        n = len(out.split())
        return [f"{n} unpushed commits, the oldest {int((now - oldest) / 3600)} h old"]
    return []


def check_sync_log(log, state):
    if not log.exists():
        return [f"{log.name} does not exist"], state.get("sync_offset", 0)
    size = log.stat().st_size
    offset = state.get("sync_offset", size)  # first run: start from the end, do not replay history
    if offset > size:
        offset = 0  # log was rotated or truncated
    with log.open("rb") as f:
        f.seek(offset)
        new = f.read().decode("utf-8", "replace").splitlines()
    bad = [l for l in new if ("CONFLICT" in l or "ABORTED" in l or "push: FAILED" in l)]
    problems = []
    if bad:
        problems.append(f"sync.log: {len(bad)} errors since the previous check, the last: {bad[-1][:100]}")
    return problems, size


def previous_weekday(today):
    d = today - timedelta(days=1)
    while d.weekday() >= 5:
        d -= timedelta(days=1)
    return d


def last_done(log):
    """Date of the last `[YYYY-MM-DD ...] done:` line, or None."""
    if not log.exists():
        return None
    found = None
    for line in log.read_text(errors="replace").splitlines():
        if "] done:" in line and line.startswith("["):
            try:
                found = datetime.strptime(line[1:11], "%Y-%m-%d").date()
            except ValueError:
                pass
    return found


def check_eod(log, today):
    want = previous_weekday(today)
    got = last_done(log)
    if got is None or got < want:
        return [f"eod: no completed run on {want:%Y-%m-%d} (last: {got:%Y-%m-%d})" if got else "eod: no completed run ever"]
    return []


def check_cleanup(log, today):
    got = last_done(log)
    if got is None or (today - got).days > 8:
        return [f"worktree-cleanup: last completed run {got:%Y-%m-%d}" if got else "worktree-cleanup: no completed run ever"]
    return []


def check_symlinks(claude_dir, home):
    dangling = []
    # every file and skills folder a client adapter links into (clients/<name>.sh), plus Claude's own dirs
    _, out = run([bash(), str(SCRIPTS / "clients" / "client.sh"), "targets"], env={**os.environ, "HOME": str(home)})
    targets = [Path(t) for t in out.splitlines() if t]
    candidates = [t for t in targets if t.suffix == ".md"]
    dirs = [t for t in targets if t.suffix != ".md"] + [claude_dir / sub for sub in ("skills", "commands", "scripts", "hooks")]
    for d in dirs:
        if d.is_dir():
            candidates += list(d.iterdir())
    for p in dict.fromkeys(candidates):  # ~/.claude/skills can come from both lists
        if p.is_symlink() and not p.exists():
            dangling.append(str(p).replace(str(HOME), "~"))
    if dangling:
        return [f"{len(dangling)} dangling symlinks, e.g. {dangling[0]}"]
    return []


def notify(problems):
    sub = f"{len(problems)} problems, details in health.log" if len(problems) > 1 else "details in health.log"
    run([bash(), str(SCRIPTS / "os" / "detect.sh"), "notify", "ai-brain health", problems[0], sub])


def main():
    repo = env_path("BH_REPO", BRAIN)
    claude_dir = env_path("BH_CLAUDE_DIR", HOME / ".claude")
    client_home = env_path("BH_HOME", HOME)
    sync_log = env_path("BH_SYNC_LOG", SCRIPTS / "sync.log")
    eod_log = env_path("BH_EOD_LOG", SCRIPTS / "eod.log")
    wt_log = env_path("BH_WT_LOG", SCRIPTS / "worktree_cleanup.log")
    health_log = env_path("BH_HEALTH_LOG", SCRIPTS / "health.log")
    state_file = env_path("BH_STATE", HOME / ".cache" / "ai-brain" / "health.json")
    today = date.fromisoformat(os.environ["BH_TODAY"]) if "BH_TODAY" in os.environ else date.today()
    now = time.time()

    try:
        state = json.loads(state_file.read_text())
    except (FileNotFoundError, ValueError):
        state = {}

    sync_problems, offset = check_sync_log(sync_log, state)
    jobs = jobs_status()
    installed = jobs or {}
    results = {
        "jobs": check_jobs(jobs),
        "watcher": check_watcher(repo, now),
        "push": check_push(repo, now),
        "sync.log": sync_problems,
        # no supported headless client: no eod job, no log, nothing to check
        "eod": check_eod(eod_log, today) if eod_log.exists() or "eod" in installed else [],
        # engineering pack only: no job and no log means nothing to check
        "cleanup": check_cleanup(wt_log, today) if wt_log.exists() or "worktree-cleanup" in installed else [],
        "symlinks": check_symlinks(claude_dir, client_home),
    }

    problems = [p for ps in results.values() for p in ps]
    stamp = datetime.now().strftime("%Y-%m-%d %H:%M:%S")
    with health_log.open("a") as f:
        for name, ps in results.items():
            f.write(f"[{stamp}] {name}: {'OK' if not ps else ' | '.join(ps)}\n")

    state_file.parent.mkdir(parents=True, exist_ok=True)
    state_file.write_text(json.dumps({"sync_offset": offset, "last_run": stamp, "problems": problems}))

    if problems and not os.environ.get("BH_NO_NOTIFY"):
        notify(problems)
    for p in problems:
        print(p)
    return 1 if problems else 0


def self_test():
    """Inject one failure per file-based check into a scratch dir and assert each one fires."""
    with tempfile.TemporaryDirectory() as tmp:
        t = Path(tmp)
        (t / "claude" / "commands").mkdir(parents=True)
        (t / "claude" / "commands" / "gone.md").symlink_to(t / "missing.md")
        (t / ".agents" / "skills").mkdir(parents=True)
        (t / ".agents" / "skills" / "gone").symlink_to(t / "missing-skill")
        (t / "sync.log").write_text("old line\n")
        (t / "eod.log").write_text("[2026-11-11 18:02:45] done: 17 stream\n")
        (t / "wt.log").write_text("[2026-11-01 09:00:00] done: 3 removed\n")
        (t / "agents").mkdir()
        # a job file the scheduler never loaded: the adapter reads BH_SELFTEST_JOBS_DIR
        ghost = {"darwin": "com.ai-brain.selftest-ghost.plist", "linux": "ai-brain-selftest-ghost.service"}.get(
            sys.platform, "selftest-ghost.sh")  # Windows: Python reports win32, msys or cygwin
        (t / "agents" / ghost).write_text("")
        base = {"BH_SELFTEST_JOBS_DIR": str(t / "agents"), "BH_CLAUDE_DIR": str(t / "claude"), "BH_HOME": str(t),
                "BH_SYNC_LOG": str(t / "sync.log"), "BH_EOD_LOG": str(t / "eod.log"),
                "BH_WT_LOG": str(t / "wt.log"), "BH_HEALTH_LOG": str(t / "health.log"),
                "BH_STATE": str(t / "state.json"), "BH_TODAY": "2026-11-13", "BH_NO_NOTIFY": "1"}
        os.environ.update(base)
        main()  # first run records the sync.log offset
        with (t / "sync.log").open("a") as f:
            f.write("2026-11-13 10:00:00 — pull: CONFLICT — rebase aborted\n")
        assert main() == 1
        log = (t / "health.log").read_text().splitlines()[-7:]
        joined = "\n".join(log)
        assert "sync.log: 1 errors" in joined, joined
        assert "eod: no completed run on 2026-11-12" in joined, joined
        assert "worktree-cleanup: last completed run 2026-11-01" in joined, joined
        assert "2 dangling symlinks" in joined, joined
        assert "selftest-ghost is not loaded" in joined, joined
        # and a third run with nothing new in sync.log must not report it again
        main()
        assert "sync.log: OK" in "\n".join((t / "health.log").read_text().splitlines()[-7:])
    print("self-test ok")


if __name__ == "__main__":
    if sys.argv[1:] == ["--self-test"]:
        self_test()
        sys.exit(0)
    sys.exit(main())
