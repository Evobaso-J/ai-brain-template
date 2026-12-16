#!/bin/bash
# Run once after cloning: bash setup.sh
# Installs Claude Code (if needed), configures global context, and sets up daily sync.
set -e

REPO="$(cd "$(dirname "$0")" && pwd)"

# 1. Install Claude Code if not present
if ! command -v claude &> /dev/null; then
  echo "==> Installing Claude Code..."
  curl -fsSL https://claude.ai/install.sh | bash
  if ! command -v claude &> /dev/null; then
    echo "ERROR: Claude Code installation failed" >&2
    exit 1
  fi
else
  echo "==> Claude Code already installed: $(claude --version)"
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

# 3. Merge permissions into ~/.claude/settings.json
# Reports its own outcome per key — no blind "Configured" line here.
python3 "$REPO/agents/scripts/merge_settings.py" "$REPO"

# 4. Install file watcher for auto-push
case "$(uname)" in
  Darwin)
    if ! command -v fswatch &>/dev/null; then
      if command -v brew &>/dev/null; then
        echo "==> Installing fswatch..."
        brew install fswatch
      else
        echo "==> WARN: brew not found, skipping fswatch install (auto-push on edit won't work)"
      fi
    else
      echo "==> fswatch already installed"
    fi
    ;;
  Linux)
    if ! command -v inotifywait &>/dev/null; then
      if command -v apt &>/dev/null; then
        echo "==> Installing inotify-tools..."
        sudo apt install -y inotify-tools
      elif command -v dnf &>/dev/null; then
        echo "==> Installing inotify-tools..."
        sudo dnf install -y inotify-tools
      else
        echo "==> WARN: could not install inotify-tools (auto-push on edit won't work)"
      fi
    else
      echo "==> inotifywait already installed"
    fi
    ;;
esac

# 5. Set up sync services (auto-pull + auto-push)
case "$(uname)" in
  Darwin)
    bash "$REPO/agents/scripts/setup_launchd.sh"
    echo "==> Sync services configured (launchd)"
    ;;
  Linux)
    bash "$REPO/agents/scripts/setup_systemd.sh"
    echo "==> Sync services configured (systemd)"
    ;;
  *)
    echo "==> WARN: unsupported platform, sync not configured"
    ;;
esac

# 6. Install personal skills into ~/.claude/skills/ (symlinks)
bash "$REPO/agents/scripts/sync_skills.sh" "$REPO"
echo "==> Personal skills linked into ~/.claude/skills/"

# 7. Install personal hook scripts into ~/.claude/hooks/ (symlinks).
#    The wiring into ~/.claude/settings.json is done by step 3 (merge_settings.py),
#    from the declaration in machine/claude/settings-owned.json. It used to be a
#    manual paste; that never actually got pasted — see hooks/README.md.
bash "$REPO/agents/scripts/sync_hooks.sh" "$REPO"
echo "==> Personal hook scripts linked into ~/.claude/hooks/"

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

# 12. Out-of-terminal secret prompt (macOS AppKit card + MCP server).
bash "$REPO/machine/secret-prompt/setup-secret-prompt.sh" "$REPO" \
  || echo "==> WARN: secret-prompt not installed (needs swiftc + node) — re-run setup.sh later"

# 13. handoff CLI: extra Claude accounts + Claude/Gemini conversation switch.
chmod +x "$REPO/machine/handoff/handoff.py"
mkdir -p "$HOME/.local/bin"
ln -sfn "$REPO/machine/handoff/handoff.py" "$HOME/.local/bin/handoff"

echo "==> Done. ai-brain is now available in all Claude sessions."
echo "    Optional: bash setup.sh --install-brew --macos-defaults --node"
