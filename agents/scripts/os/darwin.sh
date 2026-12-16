#!/usr/bin/env bash
# macOS adapter: launchd user agents, osascript notifications, fswatch from Homebrew.
# Sourced by detect.sh; see the interface there.

_DARWIN_AGENTS="${BH_SELFTEST_JOBS_DIR:-$HOME/Library/LaunchAgents}"

os_install_deps() {
  if command -v fswatch >/dev/null 2>&1; then
    echo "==> fswatch already installed"
  elif command -v brew >/dev/null 2>&1; then
    echo "==> Installing fswatch..."
    brew install fswatch
  else
    echo "==> WARN: brew not found, skipping fswatch install (auto-push on edit won't work)"
  fi
}

# _darwin_calendar "weekdays 18:00" -> <key>StartCalendarInterval</key> block
_darwin_calendar() {
  local days="${1%% *}" hm="${1#* }" h m d out=""
  h=$((10#${hm%%:*})); m=$((10#${hm##*:}))
  case "$days" in
    weekdays) days="1 2 3 4 5" ;;
    fri)      days="5" ;;
    *) echo "os_schedule: unknown WHEN '$1'" >&2; return 1 ;;
  esac
  for d in $days; do
    out="$out    <dict><key>Weekday</key><integer>$d</integer><key>Hour</key><integer>$h</integer><key>Minute</key><integer>$m</integer></dict>
"
  done
  printf '  <key>StartCalendarInterval</key>\n  <array>\n%s  </array>\n  <key>RunAtLoad</key>\n  <false/>\n' "$out"
}

os_schedule() {
  local name="$1" log="$2" when="$3"; shift 3
  local label="com.ai-brain.$name" plist="$_DARWIN_AGENTS/com.ai-brain.$name.plist" args="" a timing
  for a in "$@"; do args="$args    <string>$a</string>
"; done
  if [ "$when" = always ]; then
    timing='  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <true/>
  <key>ThrottleInterval</key>
  <integer>10</integer>
'
  else
    timing="$(_darwin_calendar "$when")" || return 1
    timing="$timing
"
  fi
  mkdir -p "$_DARWIN_AGENTS"
  launchctl unload "$plist" 2>/dev/null
  cat >"$plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>$label</string>
  <key>EnvironmentVariables</key>
  <dict>
    <key>PATH</key>
    <string>$PATH</string>
  </dict>
  <key>ProgramArguments</key>
  <array>
$args  </array>
$timing  <key>StandardOutPath</key>
  <string>$log</string>
  <key>StandardErrorPath</key>
  <string>$log</string>
</dict>
</plist>
PLIST
  launchctl load "$plist" || return 1
  echo "Loaded: $label"
}

os_unschedule() {
  local plist="$_DARWIN_AGENTS/com.ai-brain.$1.plist"
  [ -f "$plist" ] || return 0
  launchctl unload "$plist" 2>/dev/null
  rm -f "$plist"
  echo "Removed: com.ai-brain.$1"
}

os_jobs_status() {
  local plist label out code exit running
  for plist in "$_DARWIN_AGENTS"/com.ai-brain.*.plist; do
    [ -e "$plist" ] || continue
    label="$(basename "$plist" .plist)"
    out="$(launchctl print "gui/$(id -u)/$label" 2>/dev/null)"; code=$?
    if [ $code -ne 0 ]; then echo "${label#com.ai-brain.} no - no"; continue; fi
    exit="$(printf '%s\n' "$out" | sed -n 's/^[[:space:]]*last exit code = \([0-9-]*\).*/\1/p' | head -1)"
    running=no; printf '%s\n' "$out" | grep -q 'state = running' && running=yes
    echo "${label#com.ai-brain.} yes ${exit:--} $running"
  done
}

os_notify() {
  local t="${1//\"/}" m="${2//\"/}" s="${3//\"/}"
  osascript -e "display notification \"$m\" with title \"$t\" subtitle \"$s\"" >/dev/null 2>&1 || true
}

os_vscode_dir() { echo "$HOME/Library/Application Support/Code/User"; }

_darwin_has_iterm() { [ -d /Applications/iTerm.app ] || [ -d "$HOME/Applications/iTerm.app" ]; }

# iTerm: a new tab in the current window (fallback: a new window), command typed once the shell
# is at its prompt (typed earlier, the line editor eats it). Terminal.app otherwise.
os_apply_defaults() { bash "$1"; }

os_open_terminal() {
  local q
  # typed into the interactive shell of the new tab, which stays open by itself
  q="${1//\\/\\\\}"; q="${q//\"/\\\"}"
  if _darwin_has_iterm; then
    osascript <<OSA
tell application "iTerm"
  activate
  try
    tell current window to set newTab to (create tab with default profile)
    set s to current session of newTab
  on error
    create window with default profile
    set s to current session of current window
  end try
  repeat 100 times
    try
      if is at shell prompt of s then exit repeat
    on error
      delay 1.0
      exit repeat
    end try
    delay 0.05
  end repeat
  tell s to write text ((character id 21) & "$q")
end tell
OSA
  else
    osascript -e 'tell application "Terminal" to activate' -e "tell application \"Terminal\" to do script \"$q\""
  fi
}
