#!/bin/bash
# Run one unattended agent turn in the brain, with whichever client the owner uses.
# Prompt on stdin, final answer on stdout. Used by scheduled jobs (eod_snapshot.sh).
#
# Client: $BRAIN_AGENT, else the word in ~/.config/ai-brain/agent (written by setup.sh),
# else the first one installed. Exit 127 when no client is available.
#
# Permissions per client: edit files in the brain, run git and gh, nothing else. Claude Code and
# Copilot CLI take a tool allowlist; Codex only a sandbox level (writes limited to the brain);
# Gemini CLI only an approval mode, so in headless mode it edits files but runs no shell command.
set -uo pipefail

BRAIN="$(cd "$(dirname "$0")/../.." && pwd)"
source "$BRAIN/agents/scripts/link_common.sh"

AGENT="${BRAIN_AGENT:-$(cat "$HOME/.config/ai-brain/agent" 2>/dev/null || true)}"
if [ -z "$AGENT" ]; then
  for c in claude codex gemini copilot; do
    if command -v "$c" >/dev/null 2>&1; then AGENT="$c"; break; fi
  done
fi
if [ -z "$AGENT" ] || ! command -v "$AGENT" >/dev/null 2>&1; then
  echo "run_agent: no agent client on PATH (wanted: ${AGENT:-any})" >&2
  exit 127
fi

PROMPT="$(cat)"
cd "$BRAIN" || exit 1

case "$AGENT" in
  claude)
    exec claude -p --output-format text --permission-mode acceptEdits \
      --allowedTools Read Grep Glob Edit Write TodoWrite Skill ToolSearch \
        "Bash(git:*)" "Bash(gh:*)" "Bash(sed:*)" "Bash(cat:*)" "Bash(ls:*)" "Bash(mkdir:*)" "Bash(wc:*)" \
        "Bash(python3 $BRAIN/agents/scripts/stale_brain.py:*)" \
      <<<"$PROMPT"
    ;;
  codex)
    exec codex exec --sandbox workspace-write - <<<"$PROMPT"
    ;;
  gemini)
    exec gemini --approval-mode auto_edit --output-format text -p "$PROMPT" </dev/null
    ;;
  copilot)
    exec copilot -p "$PROMPT" -s --no-ask-user \
      --allow-tool write --allow-tool 'shell(git:*)' --allow-tool 'shell(gh:*)' </dev/null
    ;;
  *)
    echo "run_agent: unsupported client '$AGENT' (claude|codex|gemini|copilot)" >&2
    exit 2
    ;;
esac
