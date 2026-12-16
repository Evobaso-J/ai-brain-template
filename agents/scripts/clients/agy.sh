# Antigravity CLI, Gemini CLI's successor (June 2026). https://antigravity.google/docs/cli/headless
# Reads the same ~/.gemini/GEMINI.md. No documented flag seeds an interactive session.
CLIENT_BIN=agy
CLIENT_DIR="$HOME/.gemini/antigravity-cli"
CLIENT_HEADLESS=1
client_instructions() { echo "$HOME/.gemini/GEMINI.md"; }
client_skills_dir() { echo "$HOME/.agents/skills"; }
# accept-edits: edits files; actions it cannot get approval for are denied (no shell)
client_headless() { agy -p "$(cat)" --mode accept-edits </dev/null; }
