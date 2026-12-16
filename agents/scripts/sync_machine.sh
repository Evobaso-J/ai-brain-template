#!/usr/bin/env bash
# Deploy machine/ onto this Mac: dotfiles, Claude commands and scripts, VS Code config.
# One-way (brain -> machine). Idempotent. Never overwrites existing entries.
#
#   bash sync_machine.sh [BRAIN_PATH]
#   bash sync_machine.sh --adopt ~/.zshrc      # take over an existing file (see below)
#
# Deploy mechanism, per file type:
#   dotfiles          symlink — the repo becomes a live drift detector: edit
#                     ~/.zshrc at 2am and `git status` shows it tomorrow
#   claude CLAUDE.md  symlink (the global memory lives in the brain)
#   claude commands   symlink, per file (never the whole directory)
#   claude scripts    symlink, per file
#   vscode            COPY — VS Code rewrites its own settings.json whenever you
#                     toggle anything in the UI. A symlink there either commits
#                     on your behalf or gets replaced by a regular file.
#
# This script never exits non-zero for a missing piece: setup.sh runs under
# `set -e`, so a warn must not abort the steps after it.
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/link_common.sh"

ADOPT=""
ARGS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --adopt) ADOPT="${2:-}"; shift 2 ;;
    *) ARGS+=("$1"); shift ;;
  esac
done

BRAIN="$(link_resolve_brain "${ARGS[0]:-}")"
export LINK_BRAIN="$BRAIN"
MACHINE="$BRAIN/machine"

if [ ! -d "$MACHINE" ]; then
  echo "skip   no $MACHINE directory — nothing to sync"
  exit 0
fi

# Map a path in $HOME back to its source in the brain. Explicit rather than
# derived: ~/.zshrc -> machine/dotfiles/zshrc drops the dot, and the Claude
# files keep their names but move directory.
managed_source() {
  case "$1" in
    "$HOME/.zshrc")     echo "$MACHINE/dotfiles/zshrc" ;;
    "$HOME/.zprofile")  echo "$MACHINE/dotfiles/zprofile" ;;
    "$HOME/.bashrc")    echo "$MACHINE/dotfiles/bashrc" ;;
    "$HOME/.gitconfig") echo "$MACHINE/dotfiles/gitconfig" ;;
    "$HOME/.claude/CLAUDE.md") echo "$MACHINE/claude/CLAUDE.md" ;;
    "$HOME/.gemini/GEMINI.md") echo "$MACHINE/claude/CLAUDE.md" ;;
    "$HOME/.gemini/config/GEMINI.md") echo "$MACHINE/claude/CLAUDE.md" ;;
    "$HOME/.codex/AGENTS.md") echo "$MACHINE/claude/CLAUDE.md" ;;
    "$HOME/.copilot/copilot-instructions.md") echo "$MACHINE/claude/CLAUDE.md" ;;
    "$HOME/.config/opencode/AGENTS.md") echo "$MACHINE/claude/CLAUDE.md" ;;
    "$HOME/.claude/commands/"*.md)
      echo "$MACHINE/claude/commands/$(basename "$1")" ;;
    "$HOME/.claude/scripts/"*.sh)
      echo "$MACHINE/claude/scripts/$(basename "$1")" ;;
    *) echo "" ;;
  esac
}

# Kept as a thin alias: the dotfile loop below reads better with this name.
dotfile_source() { managed_source "$1"; }

# --- adoption: the one irreversible operation here ---------------------------
# Replaces a real file in $HOME with a symlink into the brain. Not reachable
# from setup.sh on purpose: it must be a deliberate, one-file-at-a-time act.
# Always backs up first, and refuses if the brain copy does not already exist
# (adopting onto a missing source would just delete your file).
if [ -n "$ADOPT" ]; then
  target="${ADOPT/#\~/$HOME}"
  src="$(managed_source "$target")"
  if [ -z "$src" ]; then
    echo "ERROR: $target is not a managed file (see managed_source in this script)" >&2
    exit 1
  fi
  if [ ! -f "$src" ]; then
    echo "ERROR: no brain copy at $src — create it first, then adopt" >&2
    exit 1
  fi
  if [ -L "$target" ]; then
    echo "ok     $(basename "$target") (already a symlink — nothing to adopt)"
    exit 0
  fi
  if [ -e "$target" ]; then
    backup_dir="$HOME/.ai-brain-adopt-backup/$(date '+%Y%m%d-%H%M%S')"
    mkdir -p "$backup_dir"
    cp -p "$target" "$backup_dir/$(basename "$target")"
    echo "backup $target -> $backup_dir/$(basename "$target")"
    # Show what is being given up, so the diff is seen before it is replaced.
    if ! diff -q "$target" "$src" >/dev/null 2>&1; then
      echo "       NOTE: the brain copy differs from the file on disk:"
      diff "$target" "$src" | head -20 | sed 's/^/       /'
    fi
    rm "$target"
  fi
  if ! link_make "$src" "$target"; then
    # the link failed (Windows without Developer Mode): put the owner's file back
    [ -n "${backup_dir:-}" ] && cp -p "$backup_dir/$(basename "$target")" "$target"
    exit 1
  fi
  echo "linked $(basename "$target") (adopted)"
  exit 0
fi

link_init

# --- dotfiles ---------------------------------------------------------------
for target in "$HOME/.zshrc" "$HOME/.zprofile" "$HOME/.bashrc" "$HOME/.gitconfig"; do
  src="$(dotfile_source "$target")"
  [ -f "$src" ] || continue
  link_one "$src" "$target"
done

# --- Global agent memory (single source of truth) ---------------------------
# Symlink: every edit to ~/.claude/CLAUDE.md (by hand, /memory, or Claude, whose
# Edit tool refuses to write through a symlink and writes the target instead)
# lands in the brain and the watcher commits it.
# Linked into every agent client installed on the machine, so global rules apply
# everywhere. A client that is not installed gets nothing (no stray config dirs).
GLOBAL_MD="$MACHINE/claude/CLAUDE.md"
if client_present claude;   then link_one "$GLOBAL_MD" "$HOME/.claude/CLAUDE.md"; fi
if client_present gemini;   then
  link_one "$GLOBAL_MD" "$HOME/.gemini/GEMINI.md" "(gemini)"
  link_one "$GLOBAL_MD" "$HOME/.gemini/config/GEMINI.md" "(gemini-config)"
fi
if client_present codex;    then link_one "$GLOBAL_MD" "$HOME/.codex/AGENTS.md" "(codex)"; fi
if client_present copilot;  then link_one "$GLOBAL_MD" "$HOME/.copilot/copilot-instructions.md" "(copilot)"; fi
if client_present opencode; then link_one "$GLOBAL_MD" "$HOME/.config/opencode/AGENTS.md" "(opencode)"; fi
# Cursor keeps user rules in its settings UI, not in a file: nothing to link.

# --- Claude Code commands and scripts ---------------------------------------
if client_present claude; then
  link_dir_files "$MACHINE/claude/commands" "$HOME/.claude/commands" --glob '*.md'
  link_dir_files "$MACHINE/claude/scripts"  "$HOME/.claude/scripts"  --glob '*.sh'
fi

# --- VS Code: copy, do not link ---------------------------------------------
source "$(dirname "${BASH_SOURCE[0]}")/os/detect.sh"
VSCODE_USER="$(os_vscode_dir)"
if [ -d "$MACHINE/vscode" ] && [ -d "$VSCODE_USER" ]; then
  for f in settings.json keybindings.json; do
    src="$MACHINE/vscode/$f"
    [ -f "$src" ] || continue
    if cmp -s "$src" "$VSCODE_USER/$f" 2>/dev/null; then
      echo "ok     $f (vscode)"
      LINK_OK=$((LINK_OK + 1))
    else
      if [ -f "$VSCODE_USER/$f" ] && [ ! -f "$VSCODE_USER/$f.pre-ai-brain" ]; then
        cp -p "$VSCODE_USER/$f" "$VSCODE_USER/$f.pre-ai-brain"
      fi
      cp "$src" "$VSCODE_USER/$f"
      echo "copied $f (vscode)"
      LINK_LINKED=$((LINK_LINKED + 1))
    fi
  done
elif [ -d "$MACHINE/vscode" ]; then
  echo "skip   vscode (VS Code user directory not found — is VS Code installed?)"
  LINK_SKIPPED=$((LINK_SKIPPED + 1))
fi

link_summary

if [ "$LINK_WARNED" -gt 0 ]; then
  echo
  echo "Note: a 'warn' on a dotfile means a real file is in the way. To hand it"
  echo "      over to the brain (with a backup):"
  echo "        bash agents/scripts/sync_machine.sh --adopt ~/.zshrc"
fi

exit 0
