# Gemini CLI. https://geminicli.com/docs/cli/headless
# Since June 2026 Google refuses personal logins here (use agy, its successor); an API key or
# Vertex AI login still works.
CLIENT_BIN=gemini
CLIENT_DIR="$HOME/.gemini"
CLIENT_HEADLESS=1
client_instructions() { echo "$HOME/.gemini/GEMINI.md"; echo "$HOME/.gemini/config/GEMINI.md"; }
client_skills_dir() { echo "$HOME/.agents/skills"; }
# auto_edit: edits files, runs no shell command. -p is appended to stdin, which carries the prompt.
# --skip-trust: a folder never opened interactively is untrusted and headless runs stop on it.
client_headless() {
  gemini --approval-mode auto_edit --output-format text --skip-trust -p "Carry out the task above."
}
client_interactive() { printf 'gemini -i %s\n' "$(client_prompt_expr "$1")"; }
