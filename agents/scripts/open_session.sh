#!/usr/bin/env bash
# Open a new interactive agent session in a new terminal tab or window, seeded with a prompt.
#   open_session.sh CLIENT CWD PROMPT_FILE [NAME]
# CLIENT: claude | codex | gemini | copilot start with PROMPT_FILE's text as the first message.
#   Any other client on PATH (opencode, agy...) opens without it: the tab prints PROMPT_FILE's
#   path to paste from. NAME: session name, used by claude only (--name).
# Used by /pickup. The terminal part lives in the OS adapters (os_open_terminal).
# Exit 2: bad arguments. Exit 3: CLIENT not on PATH. Exit 1: no terminal could be opened.
set -euo pipefail

[ $# -ge 3 ] || { echo "usage: open_session.sh CLIENT CWD PROMPT_FILE [NAME]" >&2; exit 2; }
client="$1" cwd="$2" prompt="$3" name="${4:-}"
cwd="${cwd/#\~/$HOME}"  # stream files write ~/...
[ -d "$cwd" ] || { echo "open_session: no such directory: $cwd" >&2; exit 2; }
[ -f "$prompt" ] || { echo "open_session: no such prompt file: $prompt" >&2; exit 2; }
command -v "$client" >/dev/null 2>&1 || { echo "open_session: '$client' is not on PATH" >&2; exit 3; }
prompt="$(cd "$(dirname "$prompt")" && pwd)/$(basename "$prompt")"

p="\"\$(cat $(printf %q "$prompt"))\""
case "$client" in
  claude)  run="claude${name:+ --name $(printf %q "$name")} $p" ;;
  codex)   run="codex $p" ;;
  gemini)  run="gemini -i $p" ;;
  copilot) run="copilot -i $p" ;;
  # no documented flag that seeds an interactive session with a prompt
  *)       run="echo $(printf %q "Prompt to paste: $prompt"); $(printf %q "$client")" ;;
esac

# The client line goes in a script so the terminal only sees `bash SCRIPT`: no quoting of the
# prompt through AppleScript, cmd.exe or Windows Terminal.
script="$(mktemp "${TMPDIR:-/tmp}/brain-session.XXXXXX")"
printf 'rm -f "$0"\n%s\n' "$run" >"$script"

source "$(dirname "$0")/os/detect.sh"
os_open_terminal "$cwd" "bash $(printf %q "$script")"
