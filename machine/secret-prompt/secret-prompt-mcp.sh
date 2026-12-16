#!/bin/sh
set -eu

SOURCE="$0"
case "$SOURCE" in
  */*) ;;
  *) SOURCE=$(command -v -- "$SOURCE" 2>/dev/null || printf '%s' "$SOURCE") ;;
esac

while [ -L "$SOURCE" ]; do
  DIR=$(CDPATH= cd -- "$(dirname -- "$SOURCE")" && pwd)
  TARGET=$(readlink "$SOURCE")
  case "$TARGET" in
    /*) SOURCE="$TARGET" ;;
    *) SOURCE="$DIR/$TARGET" ;;
  esac
done
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$SOURCE")" && pwd)

for dir in \
  "/usr/local/bin" \
  "/opt/homebrew/bin" \
  "$HOME/.local/share/fnm/aliases/default/bin"
do
  if [ -d "$dir" ]; then
    case ":${PATH:-}:" in
      *":$dir:"*) ;;
      *) PATH="$dir${PATH:+:$PATH}" ;;
    esac
  fi
done
export PATH

if ! command -v node >/dev/null 2>&1; then
  echo "ERROR: node not found on PATH ($PATH). Install Node 24+ via fnm or Homebrew." >&2
  exit 1
fi

exec node "$SCRIPT_DIR/secret-mcp.mjs" "$@"
