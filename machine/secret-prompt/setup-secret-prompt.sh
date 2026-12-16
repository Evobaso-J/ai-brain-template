#!/usr/bin/env bash
# Build and register the out-of-terminal secret-prompt MCP server.
# Usage: setup-secret-prompt.sh [REPO_PATH] [--claude-config-dir <dir>]
set -euo pipefail

REPO=""
CLAUDE_CONFIG_DIR_ARG=""

while [ $# -gt 0 ]; do
  case "$1" in
    --claude-config-dir)
      if [ $# -lt 2 ] || [ -z "${2:-}" ]; then
        echo "ERROR: --claude-config-dir requires a directory path" >&2
        exit 1
      fi
      CLAUDE_CONFIG_DIR_ARG="$2"
      shift 2
      ;;
    --claude-config-dir=*)
      CLAUDE_CONFIG_DIR_ARG="${1#*=}"
      if [ -z "$CLAUDE_CONFIG_DIR_ARG" ]; then
        echo "ERROR: --claude-config-dir requires a directory path" >&2
        exit 1
      fi
      shift
      ;;
    -h|--help)
      echo "Usage: $(basename "$0") [REPO_PATH] [--claude-config-dir <dir>]"
      exit 0
      ;;
    -*)
      echo "ERROR: unknown option: $1" >&2
      exit 1
      ;;
    *)
      if [ -n "$REPO" ]; then
        echo "ERROR: unexpected positional argument: $1" >&2
        exit 1
      fi
      REPO="$1"
      shift
      ;;
  esac
done

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
if [ -z "$REPO" ]; then
  REPO="$(cd "$SCRIPT_DIR/../.." && pwd)"
else
  REPO="$(cd "$REPO" && pwd)"
fi

if [ "$(uname)" != "Darwin" ]; then
  echo "==> WARN: secret-prompt UI requires macOS; skipping"
  exit 0
fi

SRC="$REPO/machine/secret-prompt/secret-prompt.swift"
CACHE_DIR="$HOME/.cache/ai-brain/secret-prompt"
BIN="$CACHE_DIR/secret-prompt-ui"

if [ ! -f "$SRC" ]; then
  echo "ERROR: missing source file: $SRC" >&2
  exit 1
fi

if [ ! -x "$BIN" ] || [ "$SRC" -nt "$BIN" ]; then
  if ! command -v swiftc >/dev/null 2>&1; then
    echo "ERROR: swiftc not found (install Xcode Command Line Tools: xcode-select --install)" >&2
    exit 1
  fi
  mkdir -p "$CACHE_DIR"
  TMP_BIN="$(mktemp "$CACHE_DIR/secret-prompt-ui.tmp.XXXXXX")"
  cleanup_tmp() {
    rm -f "$TMP_BIN"
  }
  trap cleanup_tmp EXIT
  echo "==> Compiling secret-prompt-ui..."
  swiftc -O -framework AppKit "$SRC" -o "$TMP_BIN"
  chmod 0755 "$TMP_BIN"
  mv -f "$TMP_BIN" "$BIN"
  trap - EXIT
else
  echo "==> secret-prompt-ui already up to date ($BIN)"
fi

LAUNCHER_SRC="$REPO/machine/secret-prompt/secret-prompt-mcp.sh"
BIN_DIR="$HOME/.local/bin"
LAUNCHER_LINK="$BIN_DIR/secret-prompt-mcp"

if [ ! -x "$LAUNCHER_SRC" ]; then
  chmod +x "$LAUNCHER_SRC" 2>/dev/null || true
fi

mkdir -p "$BIN_DIR"
if [ -e "$LAUNCHER_LINK" ] && [ ! -L "$LAUNCHER_LINK" ]; then
  echo "==> WARN: $LAUNCHER_LINK exists and is not a symlink; skipping" >&2
else
  ln -sfn "$LAUNCHER_SRC" "$LAUNCHER_LINK"
  echo "==> Linked $LAUNCHER_LINK -> $LAUNCHER_SRC"
fi

patch_claude_permissions() {
  local config_dir="$1"
  local settings_path="$config_dir/settings.json"
  mkdir -p "$config_dir"
  python3 - "$settings_path" <<'PY'
import json
import os
import sys
import tempfile
from pathlib import Path

settings_path = Path(sys.argv[1])
perm = "mcp__secret-prompt__request_secret"

if settings_path.exists():
    try:
        data = json.loads(settings_path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as exc:
        print(f"ERROR: {settings_path} is not valid JSON ({exc}). Not touching it.", file=sys.stderr)
        sys.exit(1)
    if not isinstance(data, dict):
        print(f"ERROR: {settings_path} root must be a JSON object. Not touching it.", file=sys.stderr)
        sys.exit(1)
else:
    data = {}

permissions = data.setdefault("permissions", {})
if not isinstance(permissions, dict):
    print(f"ERROR: {settings_path} permissions must be a JSON object. Not touching it.", file=sys.stderr)
    sys.exit(1)

allow = permissions.setdefault("allow", [])
if not isinstance(allow, list):
    print(f"ERROR: {settings_path} permissions.allow must be a JSON list. Not touching it.", file=sys.stderr)
    sys.exit(1)

if perm in allow:
    print(f"==> {settings_path} already allows {perm}")
    sys.exit(0)

allow.append(perm)
fd, tmp_name = tempfile.mkstemp(prefix=".settings.", suffix=".tmp", dir=str(settings_path.parent))
try:
    with os.fdopen(fd, "w", encoding="utf-8") as fh:
        fh.write(json.dumps(data, indent=2) + "\n")
    os.replace(tmp_name, settings_path)
except Exception:
    try:
        os.unlink(tmp_name)
    except OSError:
        pass
    raise

print(f"==> Added {perm} to {settings_path}")
PY
}

if command -v claude >/dev/null 2>&1; then
  if [ -n "$CLAUDE_CONFIG_DIR_ARG" ]; then
    CLAUDE_CONFIG_DIR="$CLAUDE_CONFIG_DIR_ARG" claude mcp remove -s user secret-prompt >/dev/null 2>&1 || true
    CLAUDE_CONFIG_DIR="$CLAUDE_CONFIG_DIR_ARG" claude mcp add -s user secret-prompt -- "$LAUNCHER_LINK"
    patch_claude_permissions "$CLAUDE_CONFIG_DIR_ARG"
    echo "==> Registered secret-prompt MCP in Claude Code (config dir: $CLAUDE_CONFIG_DIR_ARG)"
  else
    claude mcp remove -s user secret-prompt >/dev/null 2>&1 || true
    claude mcp add -s user secret-prompt -- "$LAUNCHER_LINK"
    echo "==> Registered secret-prompt MCP in Claude Code (user scope)"
  fi
else
  echo "==> WARN: claude not found on PATH; skipping Claude Code MCP registration"
fi

if [ -z "$CLAUDE_CONFIG_DIR_ARG" ]; then
  if command -v gemini >/dev/null 2>&1; then
    gemini mcp remove -s user secret-prompt >/dev/null 2>&1 || true
    gemini mcp add -s user --trust secret-prompt "$LAUNCHER_LINK"
    echo "==> Registered secret-prompt MCP in Gemini CLI (user scope, trusted)"
  else
    echo "==> WARN: gemini not found on PATH; skipping Gemini CLI MCP registration"
  fi
fi
