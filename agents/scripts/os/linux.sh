#!/usr/bin/env bash
# Linux adapter: systemd user units, notify-send, inotify-tools from the distro.
# Sourced by detect.sh; see the interface there.
# shortcut: calendar jobs (eod, health, cleanup) are not scheduled on Linux yet, only the
# always-on watcher; add systemd timers here when Linux reaches parity.

_LINUX_UNITS="${BH_SELFTEST_JOBS_DIR:-$HOME/.config/systemd/user}"

os_install_deps() {
  if command -v inotifywait >/dev/null 2>&1; then
    echo "==> inotifywait already installed"
  elif command -v apt-get >/dev/null 2>&1; then
    echo "==> Installing inotify-tools..."; sudo apt-get install -y inotify-tools
  elif command -v dnf >/dev/null 2>&1; then
    echo "==> Installing inotify-tools..."; sudo dnf install -y inotify-tools
  else
    echo "==> WARN: could not install inotify-tools (auto-push on edit won't work)"
  fi
}

os_schedule() {
  local name="$1" log="$2" when="$3"; shift 3
  if [ "$when" != always ]; then
    echo "skip   job $name (scheduled jobs on Linux: not yet, run it by hand)"
    return 1
  fi
  local unit="ai-brain-$name.service" q="" a
  for a in "$@"; do q="$q \"$a\""; done
  mkdir -p "$_LINUX_UNITS"
  cat >"$_LINUX_UNITS/$unit" <<UNIT
[Unit]
Description=AI Brain $name

[Service]
Type=simple
Environment="PATH=$PATH"
ExecStart=$q
Restart=on-failure
RestartSec=10
StandardOutput=append:$log
StandardError=append:$log

[Install]
WantedBy=default.target
UNIT
  systemctl --user daemon-reload
  systemctl --user enable --now "$unit" || return 1
  echo "Loaded: $unit"
}

os_unschedule() {
  local unit="ai-brain-$1.service"
  [ -f "$_LINUX_UNITS/$unit" ] || return 0
  systemctl --user disable --now "$unit" 2>/dev/null
  rm -f "$_LINUX_UNITS/$unit"
  systemctl --user daemon-reload
  echo "Removed: $unit"
}

os_jobs_status() {
  local f name load active result exit
  for f in "$_LINUX_UNITS"/ai-brain-*.service; do
    [ -e "$f" ] || continue
    name="$(basename "$f" .service)"; name="${name#ai-brain-}"
    load="$(systemctl --user show "ai-brain-$name.service" -p LoadState --value 2>/dev/null)"
    [ "$load" = loaded ] || { echo "$name no - no"; continue; }
    active="$(systemctl --user show "ai-brain-$name.service" -p ActiveState --value)"
    exit="$(systemctl --user show "ai-brain-$name.service" -p ExecMainStatus --value)"
    echo "$name yes ${exit:--} $([ "$active" = active ] && echo yes || echo no)"
  done
}

os_notify() {
  command -v notify-send >/dev/null 2>&1 && notify-send "$1" "$2 ($3)" >/dev/null 2>&1 || true
}

os_vscode_dir() { echo "${XDG_CONFIG_HOME:-$HOME/.config}/Code/User"; }
