# OpenAI Codex CLI. https://learn.chatgpt.com/docs/non-interactive-mode
CLIENT_BIN=codex
CLIENT_DIR="$HOME/.codex"
CLIENT_HEADLESS=1
client_instructions() { echo "$HOME/.codex/AGENTS.md"; }
# workspace-write: writes only inside the cwd (the brain); `-` reads the prompt from stdin
client_headless() { codex exec --sandbox workspace-write -; }
client_interactive() { printf 'codex %s\n' "$(client_prompt_expr "$1")"; }
