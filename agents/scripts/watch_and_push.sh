#!/bin/bash
# Watches for file changes and auto-commits + pushes with 30s debounce.
# Requires: fswatch (macOS) or inotifywait (Linux).
source "$(dirname "$0")/sync_common.sh"

DEBOUNCE_SEC=30

# Refuse to push if any symlink under skills/ is dangling. Caught one
# off-by-one symlink-target bug already; cheap to keep checking.
validate_skills() {
  local broken
  broken="$(find "$SYNC_REPO/skills" -maxdepth 2 -type l ! -exec test -e {} \; -print 2>/dev/null)"
  if [ -n "$broken" ]; then
    sync_log "push: ABORTED — broken skill symlinks:"
    while IFS= read -r link; do
      sync_log "  $link -> $(readlink "$link")"
    done <<< "$broken"
    return 1
  fi
  return 0
}

# Everything the next `git add -A` would stage, as added lines only.
# Whole-file scanning is wrong here: one pre-existing match would wedge the
# daemon forever. We only judge what is actually new.
# Optional args are a git pathspec, so a caller can scope itself. Untracked
# files must be included: `git diff HEAD` alone misses every new file, which is
# precisely how a brand-new file full of credentials would sail through.
staged_additions() {
  cd "$SYNC_REPO" || return 1
  git diff HEAD --unified=0 -- "$@" 2>/dev/null | grep '^+' | grep -v '^+++'
  # Untracked and not ignored: the whole file is new, so all of it counts.
  git ls-files --others --exclude-standard -z -- "$@" 2>/dev/null \
    | while IFS= read -r -d '' f; do
        [ -f "$f" ] && sed 's/^/+/' "$f"
      done
}

# Paths deliberately exempt from the secret scan. Each entry needs a reason and
# a date: an exemption list nobody reviews is how the guard stops being a guard.
#
# Known limit: the exemption is per FILE, not per line. Any *new* credential
# written into an exempted file also sails through unseen. Keep this list to
# files you are willing to stop scanning entirely, and drop an entry the moment
# its reason expires.
SECRET_SCAN_EXCLUDES=()

# Refuse to publish credentials. The daemon commits and pushes with no human
# in the loop, so .gitignore alone is not a control.
validate_secrets() {
  local hits
  hits="$(staged_additions . "${SECRET_SCAN_EXCLUDES[@]}" | grep -nEi \
    -e 'ghp_[A-Za-z0-9]{20,}' \
    -e 'github_pat_[A-Za-z0-9_]{20,}' \
    -e 'sk-ant-[A-Za-z0-9-]{20,}' \
    -e 'xox[bapr]-[A-Za-z0-9-]{10,}' \
    -e 'AKIA[0-9A-Z]{16}' \
    -e '-----BEGIN [A-Z ]*PRIVATE KEY-----' \
    -e '(api[_-]?key|token|secret|password|webhook)"?[[:space:]]*[:=][[:space:]]*"?[A-Za-z0-9/_+=-]{16,}' \
    || true)"
  if [ -n "$hits" ]; then
    sync_log "push: ABORTED — possible secret in the pending changes:"
    echo "$hits" | head -5 | while IFS= read -r line; do
      sync_log "  ${line:0:120}"
    done
    notify_abort "Possible secret in pending changes" "push blocked, see sync.log"
    return 1
  fi
  return 0
}

# No absolute home-directory literals in the deployable surface. Scoped on purpose:
# work/projects.jsonl holds local folder paths deliberately (stale_brain.py
# reads them), and operations/streams/* are historical narrative. A repo-wide
# check would fire constantly and be disabled within a day.
validate_paths() {
  local hits root
  # Matches any home under the parent of $HOME, so it works on macOS and Linux.
  # A home directly under / (e.g. /root) has no shared parent to match: skip.
  root="$(dirname "$HOME")"
  [ "$root" = "/" ] && return 0
  hits="$(staged_additions machine agents/scripts hooks | grep -nE "$root/[a-z]" || true)"
  if [ -n "$hits" ]; then
    sync_log "push: ABORTED — absolute home path in the deployable surface:"
    echo "$hits" | head -5 | while IFS= read -r line; do
      sync_log "  ${line:0:120}"
    done
    notify_abort "Absolute path in machine/ or scripts" "push blocked, use \$HOME"
    return 1
  fi
  return 0
}

# An abort leaves everything uncommitted indefinitely, and the only trace is a
# line in sync.log that nobody reads. Make it loud.
source "$SYNC_REPO/agents/scripts/os/detect.sh"
notify_abort() { os_notify "ai-brain sync" "$1" "$2"; }

do_sync() {
  if sync_acquire_lock; then
    if validate_skills && validate_secrets && validate_paths; then
      sync_push
    fi
    rmdir "$SYNC_LOCK" 2>/dev/null
    trap - EXIT
  fi
}

cd "$SYNC_REPO" || exit 1

if command -v fswatch &>/dev/null; then
  # macOS: fswatch with built-in latency debounce
  fswatch -r -l "$DEBOUNCE_SEC" \
    --exclude '/\.git(/|$)' \
    --exclude 'sync\.log' \
    "$SYNC_REPO" | while read -r _; do
      # Drain buffered events
      while read -r -t 1 _; do :; done
      do_sync
    done

elif command -v inotifywait &>/dev/null; then
  # Linux: inotifywait with manual debounce
  while true; do
    inotifywait -r -q -q \
      --exclude '(/\.git(/|$)|sync\.log)' \
      -e modify -e create -e delete -e move \
      "$SYNC_REPO"
    sleep "$DEBOUNCE_SEC"
    do_sync
  done

else
  # Windows, or a machine without either tool: poll. git status is cheap on a brain-sized repo.
  echo "fswatch and inotifywait not found: polling every ${DEBOUNCE_SEC}s" >&2
  # sync only when the tree changed since the last look: a sync that aborts (blocked push,
  # validation) leaves it dirty, and retrying it every 30s would only repeat the abort
  last=""
  while sleep "$DEBOUNCE_SEC"; do
    now="$(git status --porcelain 2>/dev/null)"
    [ -n "$now" ] && [ "$now" != "$last" ] && do_sync
    last="$(git status --porcelain 2>/dev/null)"
  done
fi
