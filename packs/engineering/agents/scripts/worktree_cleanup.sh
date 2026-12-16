#!/bin/bash
# Weekly cleanup of git worktrees whose work is done.
# Installed as job `worktree-cleanup` by setup_jobs.sh (Friday 09:00).
# By hand: bash agents/scripts/worktree_cleanup.sh --dry-run
#
# A worktree is removed only when ALL of these hold:
#   - not the main checkout, not locked, no modified or untracked files
#   - and one of:
#       * its branch has a MERGED PR
#       * its branch has a CLOSED PR whose head is exactly the local HEAD (nothing unpushed)
#       * HEAD is already contained in origin's default branch (detached investigations,
#         branches with no own commits) and the worktree was not checked out in the last 3 days
# The local branch is deleted with it. Gitignored files (.env, node_modules) go with the folder.

set -uo pipefail

DRY=0; [[ "${1:-}" == "--dry-run" ]] && DRY=1
# Space-separated list of directories scanned (max depth 3) for git repos.
read -r -a ROOTS <<< "${WORKTREE_CLEANUP_ROOTS:-$HOME/projects}"
SCRIPTS="$(cd "$(dirname "$0")" && pwd)"
LOG="$SCRIPTS/worktree_cleanup.log"
REMOVED=(); KEPT_DIRTY=0

log() { local l; l="$(printf "[%s] %s" "$(date "+%Y-%m-%d %H:%M:%S")" "$*")"; echo "$l"; [[ -t 1 ]] && echo "$l" >>"$LOG"; }  # under launchd stdout already is the log

# Prints MERGED / CLOSED:<headOid> / OPEN / nothing.
pr_state() {
  local repo="$1" br="$2"
  (cd "$repo" && gh pr list --head "$br" --state all --limit 1 \
    --json state,headRefOid --jq '.[0] | if .state == "CLOSED" then "CLOSED:" + .headRefOid else .state end' 2>/dev/null)
}

process_repo() {
  local repo="$1"
  git -C "$repo" remote get-url origin >/dev/null 2>&1 || return
  # most repos have no extra worktree: skip them before the slow network fetch
  [[ "$(git -C "$repo" worktree list | wc -l)" -gt 1 ]] || return
  if ! git -C "$repo" fetch --prune --quiet origin 2>/dev/null; then
    log "SKIP $repo: fetch failed"; return
  fi
  git -C "$repo" worktree prune
  local base
  base="$(git -C "$repo" symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null || echo origin/main)"

  local first=1 wt="" head="" br="" locked=0
  while IFS= read -r line || [[ -n "$wt" ]]; do
    case "$line" in
      "worktree "*) wt="${line#worktree }" ;;
      "HEAD "*)     head="${line#HEAD }" ;;
      "branch "*)   br="${line#branch refs/heads/}" ;;
      locked*)      locked=1 ;;
      "")
        [[ -n "$wt" ]] || continue
        if [[ $first -eq 0 && $locked -eq 0 && -d "$wt" ]]; then
          check_worktree "$repo" "$wt" "$head" "$br" "$base"
        fi
        first=0; wt=""; head=""; br=""; locked=0 ;;
    esac
  done < <(git -C "$repo" worktree list --porcelain; echo)
}

check_worktree() {
  local repo="$1" wt="$2" head="$3" br="$4" base="$5" reason=""

  if [[ -n "$(git -C "$wt" status --porcelain 2>/dev/null)" ]]; then
    KEPT_DIRTY=$((KEPT_DIRTY + 1)); return
  fi

  if [[ -n "$br" ]]; then
    local pr; pr="$(pr_state "$repo" "$br")"
    case "$pr" in
      MERGED) reason="PR merged" ;;
      CLOSED:"$head") reason="PR closed, nothing unpushed" ;;
      OPEN) return ;;
    esac
  fi

  if [[ -z "$reason" ]] && git -C "$repo" merge-base --is-ancestor "$head" "$base" 2>/dev/null; then
    local admin; admin="$(git -C "$wt" rev-parse --absolute-git-dir)"
    [[ -n "$(find "$admin/HEAD" -mtime +3 2>/dev/null)" ]] && reason="already in $base"
  fi

  [[ -n "$reason" ]] || return

  if [[ $DRY -eq 1 ]]; then
    log "WOULD REMOVE $wt [${br:-detached}] ($reason)"
  elif git -C "$repo" worktree remove "$wt"; then
    [[ -n "$br" ]] && git -C "$repo" branch -D "$br" >/dev/null 2>&1
    log "REMOVED $wt [${br:-detached}] ($reason)"
  else
    log "FAILED $wt"; return
  fi
  REMOVED+=("$(basename "$wt")")
}

log "=== worktree cleanup starting$([[ $DRY -eq 1 ]] && echo ' (dry run)') ==="

for root in "${ROOTS[@]}"; do
  [[ -d "$root" ]] || continue
  while IFS= read -r gitdir; do
    process_repo "$(dirname "$gitdir")"
  done < <(find "$root" -maxdepth 3 -name .git -type d -not -path '*/node_modules/*' 2>/dev/null)
done

log "done: ${#REMOVED[@]} $([[ $DRY -eq 1 ]] && echo "would be ")removed, $KEPT_DIRTY kept because of uncommitted changes"

if [[ $DRY -eq 0 ]]; then
  msg="${#REMOVED[@]} worktrees removed"
  [[ $KEPT_DIRTY -gt 0 ]] && msg="$msg, $KEPT_DIRTY kept (uncommitted changes)"
  # run from packs/ before install, the adapter is not next to it: skip the notification
  if source "$(dirname "$0")/os/detect.sh" 2>/dev/null; then
    os_notify "Worktree cleanup" "$msg" "see worktree_cleanup.log"
  fi
fi
