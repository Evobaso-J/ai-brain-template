#!/bin/bash
# Run one unattended agent turn in the brain, with whichever client the owner uses.
# Prompt on stdin, final answer on stdout. Used by scheduled jobs (eod_snapshot.sh).
#
# Client: $BRAIN_AGENT, else the word in ~/.config/ai-brain/agent (written by setup.sh),
# else the first installed client whose adapter has a headless mode (clients/, BRAIN_CLIENTS order).
# How each client runs, and with which permissions, is in its adapter: clients/<name>.sh.
# Exit 127: no client can run headless. Exit 3: the configured client is not installed.
# Exit 2: the configured client has no headless mode.
set -uo pipefail

BRAIN="$(cd "$(dirname "$0")/../.." && pwd)"
source "$BRAIN/agents/scripts/clients/client.sh"

AGENT="${BRAIN_AGENT:-$(cat "$HOME/.config/ai-brain/agent" 2>/dev/null || true)}"
if [ -n "$AGENT" ] && ! client_installed "$AGENT"; then
  echo "run_agent: configured client '$AGENT' is not installed (PATH: $PATH)" >&2
  exit 3
fi
if [ -z "$AGENT" ]; then
  for c in $BRAIN_CLIENTS; do client_runnable "$c" && { AGENT="$c"; break; }; done
fi
if [ -z "$AGENT" ]; then
  echo "run_agent: no installed client can run headless (see agents/scripts/clients/)" >&2
  exit 127
fi

cd "$BRAIN" || exit 1
client_call "$AGENT" client_headless
