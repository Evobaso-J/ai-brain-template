#!/bin/bash
# Shared sync functions — sourced by watch_and_push.sh (its only consumer).
# Do not execute directly.

SYNC_REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SYNC_LOG="$SYNC_REPO/agents/scripts/sync.log"
SYNC_LOCK="/tmp/ai-brain-sync.lock"

sync_log() {
  echo "$(date '+%Y-%m-%d %H:%M:%S') — $1" >> "$SYNC_LOG"
}

sync_acquire_lock() {
  if ! mkdir "$SYNC_LOCK" 2>/dev/null; then
    sync_log "SKIP: another sync is running"
    return 1
  fi
  trap 'rmdir "$SYNC_LOCK" 2>/dev/null' EXIT
  return 0
}

sync_pull() {
  cd "$SYNC_REPO" || return 1
  local out
  if out="$(git pull --rebase --autostash origin main 2>&1)"; then
    echo "$out" >> "$SYNC_LOG"
    sync_log "pull: ok"
  else
    echo "$out" >> "$SYNC_LOG"
    git rebase --abort 2>/dev/null
    # Until 2026-11-13 every failure was logged as CONFLICT: 279 of 355 were
    # the network being down, which hid the real conflicts among them.
    if grep -qE 'Could not resolve host|Failed to connect|Connection timed out|Operation timed out|Could not read from remote|unable to access' <<< "$out"; then
      sync_log "pull: NETWORK — remote unreachable, will retry on the next sync"
    else
      sync_log "pull: CONFLICT — rebase aborted, local commits preserved"
    fi
    return 1
  fi
}

sync_push() {
  local msg="${1:-sync: auto $(date '+%Y-%m-%d %H:%M')}"
  cd "$SYNC_REPO" || return 1

  # A local-only brain (no GitHub) still gets its history: commit, never push.
  if ! git remote get-url origin >/dev/null 2>&1; then
    git add -A
    git diff --cached --quiet 2>/dev/null && return 0
    git commit -m "$msg" >> "$SYNC_LOG" 2>&1 && sync_log "commit: ok (no remote, local only)"
    return 0
  fi

  # Pull first. On failure still commit locally (nothing is lost while
  # offline), but do not push on top of a pull that did not land.
  local pulled=1
  sync_pull || pulled=0

  # Stage everything
  git add -A

  # Skip if nothing to commit
  if git diff --cached --quiet 2>/dev/null; then
    sync_log "push: nothing to commit"
    return 0
  fi

  git commit -m "$msg" >> "$SYNC_LOG" 2>&1
  if [ "$pulled" = 0 ]; then
    sync_log "push: skipped — pull failed, committed locally"
    return 1
  fi
  if git push origin main >> "$SYNC_LOG" 2>&1; then
    sync_log "push: ok"
  else
    sync_log "push: FAILED"
    return 1
  fi
}
