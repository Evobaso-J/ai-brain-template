#!/usr/bin/env bash
# Symlink personal skills into every installed agent client: ~/.claude/skills/ for Claude Code,
# ~/.agents/skills/ for the clients that read the shared folder (Codex, Gemini CLI, Copilot CLI,
# Cursor, OpenCode).
# Two phases:
#   1. Local skills    — symlink from <brain>/skills/<name>/
#   2. External skills — entries in <brain>/skills/external.tsv. Two row forms:
#        a. <name>\t<repo-url>\t<ref>[\t<subpath>] — clone into ~/.cache/ai-brain/skills/<name>/;
#           optional <subpath> = dir inside the repo that holds SKILL.md
#        b. <name>\tlocal:<path>\t-       — symlink to a path already on the machine
# One-way (brain -> machine). Idempotent. Never overwrites existing entries.
# Usage: bash sync_skills.sh [BRAIN_PATH]
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/link_common.sh"

BRAIN="$(link_resolve_brain "${1:-}")"
export LINK_BRAIN="$BRAIN"

if [ ! -d "$BRAIN/skills" ]; then
  echo "ERROR: $BRAIN/skills does not exist — aborting" >&2
  exit 1
fi

CACHE_DIR="$HOME/.cache/ai-brain/skills"
EXTERNAL_FILE="$BRAIN/skills/external.tsv"

# one entry per distinct skills folder of the installed clients (several share ~/.agents/skills)
SKILL_DIRS=()
while IFS= read -r d; do SKILL_DIRS+=("$d"); done < <(
  for c in $(clients_present); do client_call "$c" client_skills_dir; done | awk '!seen[$0]++')
if [ "${#SKILL_DIRS[@]}" -eq 0 ]; then
  echo "skip   skills (no agent client found)"
  exit 0
fi
link_init

# link_skill <src> <name> [label]: one link per client skills dir.
link_skill() {
  local d
  for d in "${SKILL_DIRS[@]}"; do
    mkdir -p "$d"
    link_one "$1" "$d/$2" "${3:-}"
  done
}

# --- Phase 1: local skills -------------------------------------------------
# On a machine where ~/.claude/skills is itself a symlink to <brain>/skills,
# source and target are the same path: there is nothing to link, and linking
# anyway is what produced the committed skills/exodia symlink. Detect it once
# and say so, instead of emitting one bogus "exists, not managed" per skill
# (18 of them on the machine where this was written).
for skills_dir in "${SKILL_DIRS[@]}"; do
  if [ "$(link_resolve_path "$skills_dir")" = "$BRAIN/skills" ]; then
    echo "skip   local skills ($skills_dir is the brain itself — already in place)"
    LINK_SKIPPED=$((LINK_SKIPPED + 1))
    continue
  fi
  for dir in "$BRAIN"/skills/*/; do
    name="$(basename "$dir")"
    [ "$name" = ai-brain ] && continue  # the brain's own link, made below
    src="${dir%/}"
    if [ -z "$(ls -A "$dir" 2>/dev/null)" ]; then
      echo "skip   $name (empty — likely uninitialized submodule)"
      LINK_SKIPPED=$((LINK_SKIPPED + 1))
      continue
    fi
    mkdir -p "$skills_dir"
    link_one "$src" "$skills_dir/$name"
  done
done

# --- Phase 1b: the brain itself, as the ai-brain skill ----------------------
# SKILL.md at the brain root is the single source of the brain's rules: every
# client finds it as a skill, Cursor included (it has no global instructions file).
# When a skills dir is <brain>/skills, this link lands inside the repo: /skills/ai-brain
# is gitignored for that reason.
link_skill "$BRAIN" ai-brain

# --- Phase 2: external skills ----------------------------------------------
# NOTE: every name listed in external.tsv must also be listed in .gitignore.
# These symlinks land inside the tracked repo whenever ~/.claude/skills is the
# brain, and the daemon would commit them as absolute-path symlinks.
if [ -f "$EXTERNAL_FILE" ]; then
  mkdir -p "$CACHE_DIR"
  while IFS=$'\t' read -r name repo ref subpath || [ -n "${name:-}" ]; do
    # Skip blank lines and comments.
    [ -z "${name:-}" ] && continue
    case "$name" in \#*) continue ;; esac

    if [ -z "${repo:-}" ] || [ -z "${ref:-}" ]; then
      echo "warn   $name (malformed entry in external.tsv — skipping)"
      LINK_WARNED=$((LINK_WARNED + 1))
      continue
    fi

    case "$repo" in
      local:*)
        local_path="${repo#local:}"
        # Expand a leading ~ to $HOME (no full tilde-expansion: only the prefix form).
        case "$local_path" in
          "~"|"~/"*) local_path="$HOME${local_path#\~}" ;;
        esac
        if [ ! -d "$local_path" ] || [ -z "$(ls -A "$local_path" 2>/dev/null)" ]; then
          echo "warn   $name (local path missing or empty: $local_path — skipping)"
          LINK_WARNED=$((LINK_WARNED + 1))
          continue
        fi
        link_skill "$local_path" "$name" "(local)"
        ;;
      *)
        cache_path="$CACHE_DIR/$name"
        if [ ! -d "$cache_path/.git" ]; then
          # Cache miss — clone fresh. Wipe any half-state first.
          rm -rf "$cache_path"
          echo "clone  $name ($repo @ $ref)"
          if ! git clone --quiet --branch "$ref" "$repo" "$cache_path" 2>/dev/null; then
            echo "ERROR: clone failed for $name — skipping" >&2
            LINK_WARNED=$((LINK_WARNED + 1))
            continue
          fi
        else
          # Cache hit — sync to latest of <ref>. Branch: reset to origin/<ref>.
          # Tag/sha: checkout. Failures non-fatal: keep stale cache and warn.
          if ! git -C "$cache_path" fetch --quiet --tags --force origin 2>/dev/null; then
            echo "warn   $name (fetch failed — using stale cache)"
            LINK_WARNED=$((LINK_WARNED + 1))
          elif git -C "$cache_path" show-ref --verify --quiet "refs/remotes/origin/$ref"; then
            if git -C "$cache_path" reset --quiet --hard "origin/$ref" 2>/dev/null; then
              echo "update $name ($repo @ $ref)"
            else
              echo "warn   $name (reset to origin/$ref failed — using stale cache)"
              LINK_WARNED=$((LINK_WARNED + 1))
            fi
          elif git -C "$cache_path" checkout --quiet --detach "$ref" 2>/dev/null; then
            echo "update $name ($repo @ $ref)"
          else
            echo "warn   $name (ref $ref not found after fetch — using stale cache)"
            LINK_WARNED=$((LINK_WARNED + 1))
          fi
        fi
        link_skill "$cache_path${subpath:+/$subpath}" "$name" "(cached)"
        ;;
    esac
  done < "$EXTERNAL_FILE"
fi

link_summary
