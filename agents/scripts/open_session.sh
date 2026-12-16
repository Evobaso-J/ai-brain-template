#!/usr/bin/env bash
# Open a new interactive agent session in a new terminal tab or window, seeded with a prompt.
#   open_session.sh CLIENT CWD PROMPT_FILE [NAME]
# How CLIENT starts with PROMPT_FILE's text is in its adapter (clients/<name>.sh,
#   client_interactive); a client without a way to seed the prompt opens plain and the tab prints
#   PROMPT_FILE's path. NAME: session name, for clients that take one.
# Used by /pickup. The terminal part lives in the OS adapters (os_open_terminal).
# Exit 2: bad arguments. Exit 3: CLIENT not on PATH. Exit 1: no terminal could be opened.
set -euo pipefail

[ $# -ge 3 ] || { echo "usage: open_session.sh CLIENT CWD PROMPT_FILE [NAME]" >&2; exit 2; }
client="$1" cwd="$2" prompt="$3" name="${4:-}"
cwd="${cwd/#\~/$HOME}"  # stream files write ~/...
[ -d "$cwd" ] || { echo "open_session: no such directory: $cwd" >&2; exit 2; }
[ -f "$prompt" ] || { echo "open_session: no such prompt file: $prompt" >&2; exit 2; }
source "$(dirname "$0")/clients/client.sh"
client_installed "$client" || { echo "open_session: '$client' is not on PATH" >&2; exit 3; }
prompt="$(cd "$(dirname "$prompt")" && pwd)/$(basename "$prompt")"

run="$(client_call "$client" client_interactive "$prompt" "$name")" || exit 2

# The client line goes in a script so the terminal only sees `bash SCRIPT`: no quoting of the
# prompt through AppleScript, cmd.exe or Windows Terminal.
script="$(mktemp "${TMPDIR:-/tmp}/brain-session.XXXXXX")"
printf 'rm -f "$0"\n%s\n' "$run" >"$script"

source "$(dirname "$0")/os/detect.sh"
os_open_terminal "cd $(printf %q "$cwd") && bash $(printf %q "$script")"
