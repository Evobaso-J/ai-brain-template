#!/usr/bin/env bash
# Shared symlink-deployment helpers — sourced by all link scripts.
# Do not execute directly.
#
# Deliberately NOT part of sync_common.sh: that file is the daemon's private
# library (watch_and_push.sh is its only consumer), it sets SYNC_REPO from
# BASH_SOURCE at source time, and it does not run under `set -euo pipefail`.
# Mixing the two would give every link script two competing notions of "repo
# root" that are usually equal — the worst kind of bug — and would put link
# churn on the critical path of the thing that makes the repo durable.
#
# Contract shared by every caller: one-way (brain -> machine), idempotent,
# never overwrites an existing entry that we did not create.
#

# Resolve the brain root: explicit argument, else the repo this script lives in
# (agents/scripts/ is two levels below the root). No client config is needed.
link_resolve_brain() {
  local brain="${1:-}"
  if [ -z "$brain" ]; then
    brain="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
  fi
  printf '%s\n' "$brain"
}

# client_present <client>: the agent client is on PATH or has its config dir.
# The brain installs no client; it only wires the ones already on the machine.
client_present() {
  local dir
  case "$1" in
    claude)   dir="$HOME/.claude" ;;
    codex)    dir="$HOME/.codex" ;;
    gemini)   dir="$HOME/.gemini" ;;
    copilot)  dir="$HOME/.copilot" ;;
    opencode) dir="$HOME/.config/opencode" ;;
    cursor)   dir="$HOME/.cursor" ;;
    *) return 1 ;;
  esac
  # gemini also covers Antigravity CLI (agy), its successor, which reads the same ~/.gemini
  command -v "$1" >/dev/null 2>&1 || [ -d "$dir" ] || { [ "$1" = gemini ] && command -v agy >/dev/null 2>&1; }
}
BRAIN_CLIENTS="claude codex gemini copilot opencode cursor"

# Git Bash on Windows: make `ln -s` create a real NTFS symlink or fail. The MSYS default
# silently copies, which would fork the brain's files. Native symlinks need Developer Mode.
case "$(uname -s)" in MINGW*|MSYS*) export MSYS=winsymlinks:nativestrict; LINK_WINDOWS=1 ;; *) LINK_WINDOWS=0 ;; esac

# link_make <src> <target>: ln -s; on Windows without Developer Mode a folder falls back to a
# junction (no privilege needed), and a file cannot be linked at all.
link_make() {
  ln -s "$1" "$2" 2>/dev/null && return 0
  [ "$LINK_WINDOWS" = 1 ] || { ln -s "$1" "$2"; return; }
  if [ -d "$1" ]; then
    cmd //c mklink //J "$(cygpath -w "$2")" "$(cygpath -w "$1")" >/dev/null && return 0
  fi
  echo "warn   $(basename "$2") (Windows refused the link: turn on Developer Mode in Settings > System > For developers, then re-run setup.sh)"
  LINK_WARNED=$((${LINK_WARNED:-0} + 1))
  return 1
}

# Resolve one level of symlink. Avoids `realpath -m`, absent on stock macOS.
link_resolve_path() {
  if [ -L "$1" ]; then readlink "$1"; else printf '%s\n' "$1"; fi
}

link_init() {
  LINK_LINKED=0
  LINK_OK=0
  LINK_SKIPPED=0
  LINK_WARNED=0
}

# link_one <src> <target> [label]
# The ONLY place in the repo that creates links (through link_make).
link_one() {
  local src="$1" target="$2" label="${3:-}"
  local name; name="$(basename "$target")"
  # Suffix with a separating space only when there is a label, so output stays
  # byte-identical to the pre-refactor scripts.
  local suffix=""
  if [ -n "$label" ]; then suffix=" $label"; fi

  # Guard (a): never link something that is not there. A dangling symlink under
  # skills/ makes watch_and_push.sh abort every push until someone notices.
  if [ ! -e "$src" ]; then
    echo "warn   $name (source missing: $src — skipping)"
    LINK_WARNED=$((LINK_WARNED + 1))
    return 0
  fi

  # Guard (b): never link a path to itself. ~/.claude/skills is a symlink to
  # <brain>/skills, so for a local skill the "target" resolves to the source
  # and `ln -s` would create a self-reference inside the tracked repo — which
  # is how skills/exodia ended up committed as an absolute-path symlink.
  #
  # Scoped to the same-path case on purpose. A target that merely sits inside
  # the brain is legitimate and load-bearing: that is exactly where an
  # external skill's symlink has to go for Claude Code to find it. Those are
  # kept out of git by .gitignore, not by refusing to create them.
  local tdir; tdir="$(link_resolve_path "$(dirname "$target")")"
  if [ "$tdir/$name" = "$(link_resolve_path "$src")" ]; then
    echo "skip   $name (already in place — source and target are the same path)"
    LINK_SKIPPED=$((LINK_SKIPPED + 1))
    return 0
  fi

  # Guard (c): the parent may not exist yet on a fresh machine
  # (~/.claude/commands, ~/.claude/scripts).
  mkdir -p "$(dirname "$target")"

  if { [ -L "$target" ] && [ "$(readlink "$target")" = "$src" ]; } ||
     { [ "$LINK_WINDOWS" = 1 ] && [ -d "$target" ] && [ -d "$src" ] &&
       [ "$(cd "$target" && pwd -P)" = "$(cd "$src" && pwd -P)" ]; }; then  # a junction we made
    echo "ok     $name$suffix"
    LINK_OK=$((LINK_OK + 1))
  elif [ -e "$target" ] || [ -L "$target" ]; then
    echo "warn   $name (exists, not managed — left alone)"
    LINK_WARNED=$((LINK_WARNED + 1))
  else
    if link_make "$src" "$target"; then
      echo "linked $name$suffix"
      LINK_LINKED=$((LINK_LINKED + 1))
    fi
  fi
}

# link_dir_files <srcdir> <targetdir> [--executable-only] [--glob PATTERN]
# Per-file linking, always. Never symlink a whole directory into ~/.claude:
# that is how the brain-self-reference trap gets recreated in a new place.
link_dir_files() {
  local srcdir="$1" targetdir="$2"; shift 2
  local exec_only=0 glob='*'
  while [ $# -gt 0 ]; do
    case "$1" in
      --executable-only) exec_only=1; shift ;;
      --glob) glob="$2"; shift 2 ;;
      *) echo "warn   link_dir_files: unknown option $1" >&2; shift ;;
    esac
  done

  [ -d "$srcdir" ] || { echo "skip   $(basename "$srcdir") (no $srcdir directory)"; LINK_SKIPPED=$((LINK_SKIPPED + 1)); return 0; }

  local had=0 src name
  shopt -s nullglob
  for src in "$srcdir"/$glob; do
    [ -f "$src" ] || continue
    had=1
    name="$(basename "$src")"
    if [ "$exec_only" -eq 1 ] && [ ! -x "$src" ]; then
      echo "skip   $name (not executable — chmod +x in the brain to enable)"
      LINK_SKIPPED=$((LINK_SKIPPED + 1))
      continue
    fi
    link_one "$src" "$targetdir/$name"
  done
  shopt -u nullglob
  [ "$had" -eq 1 ] || echo "skip   $(basename "$srcdir") (no matching files)"
}

link_summary() {
  echo
  echo "Summary: linked=$LINK_LINKED ok=$LINK_OK skipped=$LINK_SKIPPED warned=$LINK_WARNED"
}
