#!/bin/bash
# Run one unattended agent turn in the brain, with whichever client the owner uses.
# Prompt on stdin, final answer on stdout. Used by scheduled jobs (eod_snapshot.sh).
#
# Client: $BRAIN_AGENT, else the word in ~/.config/ai-brain/agent (written by setup.sh),
# else the first supported one installed. Exit 127: no supported client at all.
# Exit 3: the configured client is not installed.
#
# Permissions per client, aiming at "edit the brain, run git and gh":
#   claude   file edits scoped to the brain (Edit rules cover Write), git/gh and a few read-only commands.
#   codex    sandbox: writes only inside the brain, network on so gh works.
#   copilot  write + git/gh. Its write tool has no path scope: it can write outside the brain.
#   gemini   auto_edit: edits files, runs no shell command, so no git or gh facts. Google refuses
#            personal (Code Assist for individuals) logins since Antigravity CLI replaced it in
#            June 2026: only an API key or Vertex AI login still works. Prefer agy.
#   agy      Antigravity CLI (Gemini CLI's successor), accept-edits: headless soft-denies shell
#            commands, same limit as gemini.
# OpenCode and Cursor have no supported headless mode here: scheduled jobs need one of the above.
set -uo pipefail

BRAIN="$(cd "$(dirname "$0")/../.." && pwd)"
source "$BRAIN/agents/scripts/link_common.sh"

AGENT="${BRAIN_AGENT:-$(cat "$HOME/.config/ai-brain/agent" 2>/dev/null || true)}"
if [ -n "$AGENT" ] && ! command -v "$AGENT" >/dev/null 2>&1; then
  echo "run_agent: configured client '$AGENT' is not on PATH ($PATH)" >&2
  exit 3
fi
if [ -z "$AGENT" ]; then
  for c in claude codex agy gemini copilot; do
    if command -v "$c" >/dev/null 2>&1; then AGENT="$c"; break; fi
  done
fi
if [ -z "$AGENT" ]; then
  echo "run_agent: no supported client on PATH (claude, codex, agy, gemini or copilot)" >&2
  exit 127
fi

PROMPT="$(cat)"
cd "$BRAIN" || exit 1

case "$AGENT" in
  claude)
    exec claude -p --output-format text --permission-mode acceptEdits \
      --allowedTools Read Grep Glob "Edit(/$BRAIN/**)" TodoWrite Skill ToolSearch \
        "Bash(git:*)" "Bash(gh:*)" "Bash(sed:*)" "Bash(cat:*)" "Bash(ls:*)" "Bash(mkdir:*)" "Bash(wc:*)" \
        "Bash(python3 $BRAIN/agents/scripts/stale_brain.py:*)" \
      <<<"$PROMPT"
    ;;
  codex)
    exec codex exec --sandbox workspace-write -c sandbox_workspace_write.network_access=true - <<<"$PROMPT"
    ;;
  agy)
    # Antigravity CLI, Google's successor to Gemini CLI (June 2026); still reads ~/.gemini/GEMINI.md
    exec agy -p "$PROMPT" --mode accept-edits </dev/null
    ;;
  gemini)
    # --skip-trust: headless gemini exits 55 on a folder never trusted interactively
    exec gemini --skip-trust --approval-mode auto_edit --output-format text -p "$PROMPT" </dev/null
    ;;
  copilot)
    exec copilot -p "$PROMPT" -s --no-ask-user \
      --allow-tool write --allow-tool 'shell(git:*)' --allow-tool 'shell(gh:*)' </dev/null
    ;;
  *)
    echo "run_agent: unsupported client '$AGENT' (claude|codex|agy|gemini|copilot)" >&2
    exit 2
    ;;
esac
