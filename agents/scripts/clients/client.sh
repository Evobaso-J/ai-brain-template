#!/usr/bin/env bash
# Agent-client adapter loader: the core asks, the adapter of each client answers.
# Source it to get client_* functions, or run it from another language:
#   bash agents/scripts/clients/client.sh present   clients found on this machine, one per line
#   bash agents/scripts/clients/client.sh targets   every file and folder any adapter links into
#
# One file per client in this folder, <name>.sh, setting and defining:
#   CLIENT_BIN, CLIENT_DIR      its binary; the config dir that marks it installed
#   CLIENT_HEADLESS             1 if it can run scheduled jobs unattended
#   client_instructions         global instructions files it reads, one per line (default: none)
#   client_skills_dir           the skills folder it reads (default: ~/.agents/skills, the shared one)
#   client_headless             run the prompt on stdin unattended, in the brain (cwd); it may read
#                               and edit files in the brain only (default: unsupported, exit 2)
#   client_interactive FILE [NAME]
#                               print the shell line that opens an interactive session seeded with
#                               FILE's text (default: print FILE's path, then open the client)
#   client_setup REPO           one-time wiring beyond links, run by setup.sh (default: none)
#   client_machine_dirs         per-file links from machine/: lines "SRC_SUBDIR<TAB>TARGET_DIR<TAB>GLOB",
#                               SRC_SUBDIR relative to machine/ (default: none)
# Optional <name>.py next to it reads the client's session transcripts (see sessions.py).
# Adding a client = one new <name>.sh (and <name>.py), plus its name in BRAIN_CLIENTS.

CLIENTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# Order = preference when picking the client for scheduled jobs.
BRAIN_CLIENTS="claude codex agy gemini copilot opencode cursor"

# client_prompt_expr FILE: a shell word that expands to FILE's text, for client_interactive.
client_prompt_expr() { printf '"$(cat %q)"' "$1"; }

# client_call CLIENT FUNC [ARGS...]: run one adapter function. Every adapter defines the same
# names, so each call loads its adapter in a subshell.
client_call() {
  local c="$1"; shift
  [ -f "$CLIENTS_DIR/$c.sh" ] || { echo "client: no adapter for '$c'" >&2; return 2; }
  (
    CLIENT_HEADLESS=0
    client_instructions() { :; }
    client_skills_dir() { echo "$HOME/.agents/skills"; }
    client_setup() { :; }
    client_machine_dirs() { :; }
    client_headless() { echo "client: $CLIENT_BIN has no supported headless mode" >&2; return 2; }
    client_interactive() { printf 'echo %q; %q\n' "Prompt to paste: $1" "$CLIENT_BIN"; }
    # shellcheck source=/dev/null
    source "$CLIENTS_DIR/$c.sh"
    "$@"
  )
}

# Checks run inside client_call, against the adapter's variables.
_client_on_path() { command -v "$CLIENT_BIN" >/dev/null 2>&1; }
_client_is_present() { _client_on_path || [ -d "$CLIENT_DIR" ]; }
_client_can_run() { [ "$CLIENT_HEADLESS" = 1 ] && _client_on_path; }

# client_present CLIENT: on PATH or its config dir exists. The brain installs no client.
client_present() { client_call "$1" _client_is_present 2>/dev/null; }
# client_installed CLIENT: its binary is on PATH (a config dir alone is not enough to run it).
client_installed() { client_call "$1" _client_on_path 2>/dev/null; }
# client_runnable CLIENT: can run scheduled jobs here (headless mode and binary on PATH).
client_runnable() { client_call "$1" _client_can_run 2>/dev/null; }

clients_present() { local c; for c in $BRAIN_CLIENTS; do client_present "$c" && echo "$c"; done; return 0; }

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  case "${1:-}" in
    present) clients_present ;;
    targets)
      for c in $BRAIN_CLIENTS; do client_call "$c" client_instructions; client_call "$c" client_skills_dir; done | sort -u ;;
    *) echo "usage: client.sh present | targets" >&2; exit 2 ;;
  esac
fi
