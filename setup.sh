#!/bin/bash
# Run once after cloning: bash setup.sh
# Wires the brain into the agent clients already on this machine and sets up sync.
# It installs no AI client: the brain is always installed from an agent the user has.
set -e

REPO="$(cd "$(dirname "$0")" && pwd)"
source "$REPO/agents/scripts/link_common.sh"
source "$REPO/agents/scripts/os/detect.sh"
# Python reads the brain's files as UTF-8 even where the locale default is not (Windows)
export PYTHONUTF8=1

# 1. Find the agent clients on this machine
FOUND=""
for c in $BRAIN_CLIENTS; do
  if client_present "$c"; then FOUND="$FOUND $c"; fi
done
if [ -z "$FOUND" ]; then
  echo "ERROR: no agent client found (looked for: $BRAIN_CLIENTS)." >&2
  echo "       Install the brain from inside the agent you use: see INSTALL.md." >&2
  exit 1
fi
echo "==> Agent clients found:$FOUND"
# Scheduled jobs run through agents/scripts/run_agent.sh with this client. Edit the file to switch.
if [ ! -s "$HOME/.config/ai-brain/agent" ]; then
  mkdir -p "$HOME/.config/ai-brain"
  for c in claude codex agy gemini copilot; do
    if command -v "$c" >/dev/null 2>&1; then echo "$c" > "$HOME/.config/ai-brain/agent"; break; fi
  done
fi
if [ ! -s "$HOME/.config/ai-brain/agent" ]; then
  echo "==> WARN: no client here can run scheduled jobs (needs claude, codex, gemini, agy or copilot):"
  echo "         the end-of-day snapshot is not scheduled"
fi

# 2. ~/.claude/CLAUDE.md is a symlink to machine/claude/CLAUDE.md, made by
#    sync_machine.sh in step 8. A real file already there gets a warn: hand it
#    over once with `bash agents/scripts/sync_machine.sh --adopt ~/.claude/CLAUDE.md`.
#    On the first run, fill the {{REPO}} placeholder with this clone's path.
GLOBAL_MD="$REPO/machine/claude/CLAUDE.md"
if grep -q '{{REPO}}' "$GLOBAL_MD"; then
  sed "s|{{REPO}}|$REPO|g" "$GLOBAL_MD" > "$GLOBAL_MD.tmp" && mv "$GLOBAL_MD.tmp" "$GLOBAL_MD"
  echo "==> Filled in the brain path in machine/claude/CLAUDE.md"
fi

# 3. Merge permissions into ~/.claude/settings.json (Claude Code only)
# Reports its own outcome per key — no blind "Configured" line here.
if client_present claude; then
  if PY="$(brain_python)"; then
    "$PY" "$REPO/agents/scripts/merge_settings.py" "$REPO"
  else
    echo "==> WARN: no Python 3.8+ found: ~/.claude/settings.json not updated (install Python, re-run setup.sh)"
  fi
fi

# 4. File watcher for auto-push, installed by the OS adapter (agents/scripts/os/)
os_install_deps

# 5. Background jobs (sync, eod, health...), declared in setup_jobs.sh, scheduled by the adapter
bash "$REPO/agents/scripts/setup_jobs.sh"
if [ "$BRAIN_OS" = unsupported ]; then
  echo "==> WARN: $(uname -s) has no OS adapter yet: no background jobs, commit the brain by hand"
else
  echo "==> Background jobs configured ($BRAIN_OS)"
fi

# 6. Link skills into each client: ~/.claude/skills/ and/or ~/.agents/skills/
bash "$REPO/agents/scripts/sync_skills.sh" "$REPO"
echo "==> Skills linked into the agent clients found"

# 7. Install personal hook scripts into ~/.claude/hooks/ (symlinks).
#    The wiring into ~/.claude/settings.json is done by step 3 (merge_settings.py),
#    from the declaration in machine/claude/settings-owned.json. It used to be a
#    manual paste; that never actually got pasted — see hooks/README.md.
if client_present claude; then
  bash "$REPO/agents/scripts/sync_hooks.sh" "$REPO"
  echo "==> Personal hook scripts linked into ~/.claude/hooks/"
fi

# 8. Deploy machine/ — global CLAUDE.md, and any dotfiles, Claude commands/scripts
#    or VS Code config you add there (see machine/README.md).
#    Never overwrites an existing real file: it warns and tells you to adopt it
#    explicitly. Adoption is the one irreversible step here and is deliberately
#    NOT reachable from this script.
bash "$REPO/agents/scripts/sync_machine.sh" "$REPO"
echo "==> Machine config deployed from $REPO/machine/"

# --- Steps 9-11 are OPT-IN ------------------------------------------------
# agents/AGENTS.md: "Scripts are read-only by default — they surface insights,
# they do not write data." Beyond the principle: setup.sh is what you re-run to
# pick up a new skill or dotfile, so it must not kick off a 20-minute brew run
# or reset your Dock every time.

# 9. Homebrew packages from machine/Brewfile, if you keep one. REPORT ONLY unless
#    --install-brew. Wrapped in `|| true` on purpose: with many casks, sooner or
#    later one hits a 404 or wants a password, and under `set -e` a non-zero exit
#    would kill steps 10 and 11. Same degrade-with-a-warning style as step 4.
if [ ! -f "$REPO/machine/Brewfile" ]; then
  echo "==> Homebrew packages: no machine/Brewfile, skipping"
elif command -v brew &> /dev/null; then
  if [[ " $* " == *" --install-brew "* ]]; then
    echo "==> Installing Homebrew packages (this takes a while)..."
    brew bundle install --file="$REPO/machine/Brewfile" \
      || echo "==> WARN: brew bundle incomplete — re-run: brew bundle install --file=$REPO/machine/Brewfile"
  else
    echo "==> Homebrew packages: checking only (pass --install-brew to install)"
    brew bundle check --verbose --file="$REPO/machine/Brewfile" || true
  fi
else
  echo "==> WARN: brew not found, skipping Brewfile"
fi

# 10. macOS defaults from machine/macos/defaults.sh, if you keep one. Mutates OS
#     UI state and needs a disruptive killall Dock.
if [[ " $* " == *" --macos-defaults "* ]]; then
  if [ ! -f "$REPO/machine/macos/defaults.sh" ]; then
    echo "==> WARN: --macos-defaults ignored (no machine/macos/defaults.sh)"
  elif [ "$(uname)" = "Darwin" ]; then
    bash "$REPO/machine/macos/defaults.sh"
  else
    echo "==> WARN: --macos-defaults ignored (not macOS)"
  fi
else
  echo "==> macOS defaults: skipped (pass --macos-defaults to apply)"
fi

# 11. Node versions via fnm, from machine/node-versions if you keep one
#     (one version per line, "default" after the one to make default).
if [[ " $* " == *" --node "* ]]; then
  if [ ! -f "$REPO/machine/node-versions" ]; then
    echo "==> WARN: --node ignored (no machine/node-versions)"
  elif command -v fnm &> /dev/null; then
    while read -r version rest; do
      case "${version:-}" in ""|\#*) continue ;; esac
      echo "==> fnm install $version"
      fnm install "$version" || echo "==> WARN: fnm install $version failed"
      case "$rest" in *default*) fnm default "$version" ;; esac
    done < "$REPO/machine/node-versions"
  else
    echo "==> WARN: fnm not found, skipping node versions"
  fi
else
  echo "==> Node versions: skipped (pass --node to install)"
fi

echo "==> Done. The brain is available in every session of:$FOUND"
echo "    Optional: bash setup.sh --install-brew --macos-defaults --node"
