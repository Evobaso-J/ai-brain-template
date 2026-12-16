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
client_interactive() { printf 'claude%s %s\n' "${2:+ --name $(printf %q "$2")}" "$(client_prompt_expr "$1")"; }
