#!/bin/bash
# Declares the brain's background jobs once; the OS adapter (os/<os>.sh) installs them
# with the scheduler of this machine. Run by setup.sh; safe to re-run.

REPO="$(cd "$(dirname "$0")/../.." && pwd)"
SCRIPTS="$REPO/agents/scripts"
source "$SCRIPTS/os/detect.sh"

chmod +x "$SCRIPTS/watch_and_push.sh" "$SCRIPTS/eod_snapshot.sh"

# Pull + push on every edit of the brain (30s debounce).
os_schedule watch-and-push "$SCRIPTS/sync.log" always /bin/bash "$SCRIPTS/watch_and_push.sh" &&
  echo "Job:   watch-and-push (pull + push on every edit, 30s debounce). Log: $SCRIPTS/sync.log"

# Weekday 18:00 end-of-day snapshot: the safety net for the days /eod was not run by hand.
# Later than this and the laptop is often already shut. Only when a client can run it headless
# (setup.sh writes ~/.config/ai-brain/agent).
if [ -s "$HOME/.config/ai-brain/agent" ]; then
  os_schedule eod "$SCRIPTS/eod.log" "weekdays 18:00" /bin/bash "$SCRIPTS/eod_snapshot.sh" &&
    echo "Job:   eod (/eod --auto with $(cat "$HOME/.config/ai-brain/agent"), Mon-Fri 18:00). Log: $SCRIPTS/eod.log"
else
  os_unschedule eod
fi

# Friday 09:00 cleanup of worktrees whose PR is merged/closed. Engineering pack only.
if [ -f "$SCRIPTS/worktree_cleanup.sh" ]; then
  chmod +x "$SCRIPTS/worktree_cleanup.sh"
  os_schedule worktree-cleanup "$SCRIPTS/worktree_cleanup.log" "fri 09:00" /bin/bash "$SCRIPTS/worktree_cleanup.sh" &&
    echo "Job:   worktree-cleanup (Fri 09:00; dry run: bash agents/scripts/worktree_cleanup.sh --dry-run)"
fi

# Weekday 10:00 health check: covers last evening's eod and the night's sync.
if PY="$(brain_python)"; then
  os_schedule health "$SCRIPTS/health.log" "weekdays 10:00" "$PY" "$SCRIPTS/brain_health.py" &&
    echo "Job:   health (notifies on failure, Mon-Fri 10:00). Log: $SCRIPTS/health.log"
else
  echo "==> WARN: no Python 3.8+ found: the daily health check is not scheduled"
fi

# a job this OS cannot schedule yet is skipped, not a setup failure
exit 0
