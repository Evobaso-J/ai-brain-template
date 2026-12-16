#!/usr/bin/env bash
# Symlink personal hook scripts into ~/.claude/hooks/.
# One-way (brain -> machine). Idempotent. Never overwrites existing entries.
#
# Each hook script lives at <brain>/hooks/<name>.sh and is mirrored as a symlink at
# ~/.claude/hooks/<name>.sh. Since 2026-08-23 the wiring into ~/.claude/settings.json
# is managed by merge_settings.py — see hooks/README.md for what the brain owns and
# what it refuses to touch.
#
# Usage: bash sync_hooks.sh [BRAIN_PATH]

set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/link_common.sh"

BRAIN="$(link_resolve_brain "${1:-}")"
export LINK_BRAIN="$BRAIN"

if [ ! -d "$BRAIN/hooks" ]; then
  echo "skip   no $BRAIN/hooks directory — nothing to sync"
  exit 0
fi

link_init

# Non-executable files are skipped: they may be helper data (README.md), and
# only scripts get linked.
link_dir_files "$BRAIN/hooks" "$HOME/.claude/hooks" --executable-only

link_summary
