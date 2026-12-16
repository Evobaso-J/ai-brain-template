# Claude Code. https://code.claude.com/docs/en/headless
CLIENT_BIN=claude
CLIENT_DIR="$HOME/.claude"
CLIENT_HEADLESS=1
client_instructions() { echo "$HOME/.claude/CLAUDE.md"; }
client_skills_dir() { echo "$HOME/.claude/skills"; }
# Edit rules cover Write too; //<abs path> is an absolute path in permission rules.
# Add your issue tracker's MCP tools to the list (e.g. mcp__linear__get_issue) if you use one.
client_headless() {
  claude -p --output-format text --permission-mode acceptEdits \
    --allowedTools Read Grep Glob "Edit(/$PWD/**)" TodoWrite Skill ToolSearch
}
# settings.json permissions and hooks, declared in machine/claude/settings-owned.json
client_setup() {
  local py
  if py="$(brain_python)"; then "$py" "$1/agents/scripts/merge_settings.py" "$1"
  else echo "==> WARN: no Python 3.8+ found: ~/.claude/settings.json not updated (install Python, re-run setup.sh)"; fi
  bash "$1/agents/scripts/sync_hooks.sh" "$1" && echo "==> Personal hook scripts linked into ~/.claude/hooks/"
}
client_machine_dirs() {
  printf '%s\t%s\t%s\n' claude/commands "$HOME/.claude/commands" '*.md' \
    claude/scripts "$HOME/.claude/scripts" '*.sh'
}
client_interactive() { printf 'claude%s %s\n' "${2:+ --name $(printf %q "$2")}" "$(client_prompt_expr "$1")"; }
