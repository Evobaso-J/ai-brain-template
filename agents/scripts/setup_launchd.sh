#!/bin/bash
# Installs launchd file watcher for auto git sync (macOS).
# Run once after cloning: bash agents/scripts/setup_launchd.sh

REPO="$(cd "$(dirname "$0")/../.." && pwd)"
SCRIPTS="$REPO/agents/scripts"
LOG="$SCRIPTS/sync.log"

chmod +x "$SCRIPTS/watch_and_push.sh"
chmod +x "$SCRIPTS/eod_snapshot.sh"

CURRENT_PATH="$PATH"

# Clean up any legacy cron-style agents from earlier setup
for legacy in com.ai-brain.daily-sync com.ai-brain.periodic-pull; do
  launchctl unload "$HOME/Library/LaunchAgents/${legacy}.plist" 2>/dev/null
  rm -f "$HOME/Library/LaunchAgents/${legacy}.plist"
done

install_plist() {
  local label="$1" plist_content="$2"
  local plist_path="$HOME/Library/LaunchAgents/${label}.plist"
  launchctl unload "$plist_path" 2>/dev/null
  echo "$plist_content" > "$plist_path"
  launchctl load "$plist_path"
  echo "Loaded: $label"
}

install_plist "com.ai-brain.watch-and-push" "<?xml version=\"1.0\" encoding=\"UTF-8\"?>
<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">
<plist version=\"1.0\">
<dict>
  <key>Label</key>
  <string>com.ai-brain.watch-and-push</string>
  <key>EnvironmentVariables</key>
  <dict>
    <key>PATH</key>
    <string>$CURRENT_PATH</string>
  </dict>
  <key>ProgramArguments</key>
  <array>
    <string>/bin/bash</string>
    <string>$SCRIPTS/watch_and_push.sh</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <true/>
  <key>ThrottleInterval</key>
  <integer>10</integer>
  <key>StandardOutPath</key>
  <string>$LOG</string>
  <key>StandardErrorPath</key>
  <string>$LOG</string>
</dict>
</plist>"

# Calendar jobs below: no KeepAlive and no RunAtLoad (that would fire them at install
# time). launchd runs a missed calendar job on wake, so a closed laptop delays the run
# instead of skipping it.

# Weekday 18:00 end-of-day snapshot. Later than this and the laptop is often already shut,
# which is exactly the case this job exists to cover. It skips itself when /eod was run by hand.
# Only when a client can run it headless (setup.sh writes the file).
if [ -s "$HOME/.config/ai-brain/agent" ]; then
EOD_LOG="$SCRIPTS/eod.log"
install_plist "com.ai-brain.eod" "<?xml version=\"1.0\" encoding=\"UTF-8\"?>
<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">
<plist version=\"1.0\">
<dict>
  <key>Label</key>
  <string>com.ai-brain.eod</string>
  <key>EnvironmentVariables</key>
  <dict>
    <key>PATH</key>
    <string>$CURRENT_PATH</string>
  </dict>
  <key>ProgramArguments</key>
  <array>
    <string>/bin/bash</string>
    <string>$SCRIPTS/eod_snapshot.sh</string>
  </array>
  <key>StartCalendarInterval</key>
  <array>
    <dict><key>Weekday</key><integer>1</integer><key>Hour</key><integer>18</integer><key>Minute</key><integer>0</integer></dict>
    <dict><key>Weekday</key><integer>2</integer><key>Hour</key><integer>18</integer><key>Minute</key><integer>0</integer></dict>
    <dict><key>Weekday</key><integer>3</integer><key>Hour</key><integer>18</integer><key>Minute</key><integer>0</integer></dict>
    <dict><key>Weekday</key><integer>4</integer><key>Hour</key><integer>18</integer><key>Minute</key><integer>0</integer></dict>
    <dict><key>Weekday</key><integer>5</integer><key>Hour</key><integer>18</integer><key>Minute</key><integer>0</integer></dict>
  </array>
  <key>RunAtLoad</key>
  <false/>
  <key>StandardOutPath</key>
  <string>$EOD_LOG</string>
  <key>StandardErrorPath</key>
  <string>$EOD_LOG</string>
</dict>
</plist>"
fi

# Friday 09:00 cleanup of worktrees whose PR is merged/closed. Deterministic, no claude.
# Engineering pack only: the script exists once packs/engineering is installed.
if [ -f "$SCRIPTS/worktree_cleanup.sh" ]; then
WT_LOG="$SCRIPTS/worktree_cleanup.log"
chmod +x "$SCRIPTS/worktree_cleanup.sh"
install_plist "com.ai-brain.worktree-cleanup" "<?xml version=\"1.0\" encoding=\"UTF-8\"?>
<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">
<plist version=\"1.0\">
<dict>
  <key>Label</key>
  <string>com.ai-brain.worktree-cleanup</string>
  <key>EnvironmentVariables</key>
  <dict>
    <key>PATH</key>
    <string>$CURRENT_PATH</string>
  </dict>
  <key>ProgramArguments</key>
  <array>
    <string>/bin/bash</string>
    <string>$SCRIPTS/worktree_cleanup.sh</string>
  </array>
  <key>StartCalendarInterval</key>
  <dict><key>Weekday</key><integer>5</integer><key>Hour</key><integer>9</integer><key>Minute</key><integer>0</integer></dict>
  <key>RunAtLoad</key>
  <false/>
  <key>StandardOutPath</key>
  <string>$WT_LOG</string>
  <key>StandardErrorPath</key>
  <string>$WT_LOG</string>
</dict>
</plist>"
fi

# Weekday 10:00 health check: covers last evening's eod and the night's sync.
# Notifies only when a check fails (agents/scripts/brain_health.py).
HEALTH_LOG="$SCRIPTS/health.log"
install_plist "com.ai-brain.health" "<?xml version=\"1.0\" encoding=\"UTF-8\"?>
<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">
<plist version=\"1.0\">
<dict>
  <key>Label</key>
  <string>com.ai-brain.health</string>
  <key>EnvironmentVariables</key>
  <dict>
    <key>PATH</key>
    <string>$CURRENT_PATH</string>
  </dict>
  <key>ProgramArguments</key>
  <array>
    <string>/usr/bin/env</string>
    <string>python3</string>
    <string>$SCRIPTS/brain_health.py</string>
  </array>
  <key>StartCalendarInterval</key>
  <array>
    <dict><key>Weekday</key><integer>1</integer><key>Hour</key><integer>10</integer><key>Minute</key><integer>0</integer></dict>
    <dict><key>Weekday</key><integer>2</integer><key>Hour</key><integer>10</integer><key>Minute</key><integer>0</integer></dict>
    <dict><key>Weekday</key><integer>3</integer><key>Hour</key><integer>10</integer><key>Minute</key><integer>0</integer></dict>
    <dict><key>Weekday</key><integer>4</integer><key>Hour</key><integer>10</integer><key>Minute</key><integer>0</integer></dict>
    <dict><key>Weekday</key><integer>5</integer><key>Hour</key><integer>10</integer><key>Minute</key><integer>0</integer></dict>
  </array>
  <key>RunAtLoad</key>
  <false/>
  <key>StandardOutPath</key>
  <string>$HEALTH_LOG</string>
  <key>StandardErrorPath</key>
  <string>$HEALTH_LOG</string>
</dict>
</plist>"

echo ""
echo "Repo:  $REPO"
echo "Agent: watch-and-push (pull + push on every edit, 30s debounce)"
echo "Log:   $LOG"
if [ -s "$HOME/.config/ai-brain/agent" ]; then
  echo "Agent: eod (/eod --auto with $(cat "$HOME/.config/ai-brain/agent") -> operations/streams, Mon-Fri 18:00)"
  echo "Log:   $EOD_LOG"
  echo "       safety net for the days /eod was not run by hand; /pickup reads what it writes"
fi
if [ -f "$SCRIPTS/worktree_cleanup.sh" ]; then
  echo "Agent: worktree-cleanup (remove worktrees with merged/closed PR, Fri 09:00)"
  echo "Log:   $WT_LOG"
  echo "       dry run by hand: bash agents/scripts/worktree_cleanup.sh --dry-run"
fi
echo "Agent: health (brain health check, notifies on failure, Mon-Fri 10:00)"
echo "Log:   $HEALTH_LOG"
