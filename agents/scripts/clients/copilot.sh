# GitHub Copilot CLI. https://docs.github.com/en/copilot/reference/copilot-cli-reference/cli-programmatic-reference
CLIENT_BIN=copilot
CLIENT_DIR="$HOME/.copilot"
CLIENT_HEADLESS=1
client_instructions() { echo "$HOME/.copilot/copilot-instructions.md"; }
client_skills_dir() { echo "$HOME/.agents/skills"; }
# write has no path scope in Copilot: it can write outside the brain
client_headless() { copilot -p "$(cat)" -s --no-ask-user --allow-tool write </dev/null; }
client_interactive() { printf 'copilot -i %s\n' "$(client_prompt_expr "$1")"; }
