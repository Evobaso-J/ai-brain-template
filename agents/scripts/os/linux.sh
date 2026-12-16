#!/usr/bin/env bash
# Linux adapter: systemd user units and timers, notify-send, inotify-tools from the distro.
# Sourced by detect.sh; see the interface there.

_LINUX_UNITS="${BH_SELFTEST_JOBS_DIR:-$HOME/.config/systemd/user}"

os_install_deps() {
  local pm cmd
  if command -v inotifywait >/dev/null 2>&1; then
    echo "==> inotifywait already installed"
  else
    for pm in apt-get dnf pacman zypper apk; do command -v "$pm" >/dev/null 2>&1 && break; pm=""; done
    case "$pm" in
      apt-get) cmd="sudo apt-get install -y inotify-tools" ;;
      dnf)     cmd="sudo dnf install -y inotify-tools" ;;
      pacman)  cmd="sudo pacman -S --needed --noconfirm inotify-tools" ;;
      zypper)  cmd="sudo zypper --non-interactive install inotify-tools" ;;
      apk)     cmd="sudo apk add inotify-tools" ;;
      *) echo "==> WARN: no known package manager: install inotify-tools by hand (auto-push on edit won't work)"; return 0 ;;
    esac
    echo "==> Installing inotify-tools..."
    [ "$pm" = apt-get ] && sudo apt-get update -qq
    $cmd || echo "==> WARN: '$cmd' failed (auto-push on edit won't work)"
  fi
  # user timers and services run only while the owner is logged in, unless lingering is on
  if command -v loginctl >/dev/null 2>&1 && [ "$(loginctl show-user "${USER:-$(id -un)}" -p Linger --value 2>/dev/null)" = no ]; then
    echo "==> Note: jobs run only while you are logged in. To run them always: loginctl enable-linger ${USER:-$(id -un)}"
  fi
}

# systemd expands % specifiers in every unit value: double them to keep them literal
_sd() { printf '%s' "${1//%/%%}"; }
# ExecStart args are also quoted and $-expanded: escape \ and " too, and double $
_sd_arg() { local v; v="$(_sd "$1")"; v="${v//\\/\\\\}"; v="${v//\"/\\\"}"; printf '%s' "${v//\$/\$\$}"; }

# _sd_calendar "weekdays 18:00" -> "Mon..Fri 18:00:00"
_sd_calendar() {
  case "${1%% *}" in
    weekdays) echo "Mon..Fri ${1#* }:00" ;;
    fri)      echo "Fri ${1#* }:00" ;;
    *) echo "os_schedule: unknown WHEN '$1'" >&2; return 1 ;;
  esac
}

os_schedule() {
  local name="$1" log="$2" when="$3"; shift 3
  local svc="ai-brain-$name.service" timer="ai-brain-$name.timer" exec="" a cal
  for a in "$@"; do exec="$exec \"$(_sd_arg "$a")\""; done
  mkdir -p "$_LINUX_UNITS"
  # switching a job between always and calendar: stop what runs now before rewriting it
  # one unit per call: disable aborts the whole call when one of the units does not exist
  systemctl --user disable --now "$timer" 2>/dev/null
  systemctl --user disable --now "$svc" 2>/dev/null
  if [ "$when" = always ]; then
    rm -f "$_LINUX_UNITS/$timer"
    cat >"$_LINUX_UNITS/$svc" <<UNIT
[Unit]
Description=AI Brain $name

[Service]
Type=simple
Environment="PATH=$(_sd "$PATH")"
ExecStart=$exec
Restart=on-failure
RestartSec=10
StandardOutput=append:$(_sd "$log")
StandardError=append:$(_sd "$log")

[Install]
WantedBy=default.target
UNIT
    systemctl --user daemon-reload
    systemctl --user enable --now "$svc" || return 1
    echo "Loaded: $svc"
    return 0
  fi
  cal="$(_sd_calendar "$when")" || return 1
  cat >"$_LINUX_UNITS/$svc" <<UNIT
[Unit]
Description=AI Brain $name

[Service]
Type=oneshot
Environment="PATH=$(_sd "$PATH")"
ExecStart=$exec
StandardOutput=append:$(_sd "$log")
StandardError=append:$(_sd "$log")
UNIT
  # Persistent: a run missed while the machine was off or asleep fires at the next start
  cat >"$_LINUX_UNITS/$timer" <<UNIT
[Unit]
Description=AI Brain $name ($when)

[Timer]
OnCalendar=$cal
Persistent=true

[Install]
WantedBy=timers.target
UNIT
  systemctl --user daemon-reload
  systemctl --user enable --now "$timer" || return 1
  echo "Loaded: $timer ($cal)"
}

os_unschedule() {
  local svc="ai-brain-$1.service" timer="ai-brain-$1.timer" f removed=0
  for f in "$timer" "$svc"; do
    [ -f "$_LINUX_UNITS/$f" ] || continue
    systemctl --user disable --now "$f" 2>/dev/null
    rm -f "$_LINUX_UNITS/$f"; removed=1
  done
  [ $removed -eq 1 ] || return 0
  systemctl --user daemon-reload
  echo "Removed: ai-brain-$1"
}

_sd_show() { systemctl --user show "$1" -p "$2" --value 2>/dev/null; }

os_jobs_status() {
  local f name svc unit load exit running
  for f in "$_LINUX_UNITS"/ai-brain-*.timer; do
    # a timer whose service file is gone fires nothing useful
    [ -e "$f" ] && [ ! -e "${f%.timer}.service" ] && { name="$(basename "$f" .timer)"; echo "${name#ai-brain-} no - no"; }
  done
  for f in "$_LINUX_UNITS"/ai-brain-*.service; do
    [ -e "$f" ] || continue
    svc="$(basename "$f")"; name="${svc%.service}"; name="${name#ai-brain-}"
    # a calendar job is loaded when its timer is; an always-on job when its service is
    unit="$svc"; [ -f "$_LINUX_UNITS/ai-brain-$name.timer" ] && unit="ai-brain-$name.timer"
    load="$(_sd_show "$unit" LoadState)"
    if [ "$load" != loaded ] || ! systemctl --user is-enabled -q "$unit" 2>/dev/null; then
      echo "$name no - no"; continue
    fi
    exit="-"
    [ -n "$(_sd_show "$svc" ExecMainStartTimestamp)" ] && exit="$(_sd_show "$svc" ExecMainStatus)"
    running=no; [ "$(_sd_show "$svc" ActiveState)" = active ] && running=yes
    echo "$name yes ${exit:--} $running"
  done
}

os_notify() {
  command -v notify-send >/dev/null 2>&1 && notify-send "$1" "$2 ($3)" >/dev/null 2>&1 || true
}

os_vscode_dir() { echo "${XDG_CONFIG_HOME:-$HOME/.config}/Code/User"; }

# First terminal found; the window keeps a shell open after CMD exits.
os_open_terminal() {
  local line
  printf -v line 'cd %q && %s; exec "${SHELL:-bash}"' "$1" "$2"
  if command -v x-terminal-emulator >/dev/null 2>&1; then
    setsid x-terminal-emulator -e bash -lc "$line" >/dev/null 2>&1 &
  elif command -v gnome-terminal >/dev/null 2>&1; then
    gnome-terminal -- bash -lc "$line"
  elif command -v konsole >/dev/null 2>&1; then
    setsid konsole -e bash -lc "$line" >/dev/null 2>&1 &
  else
    echo "os_open_terminal: no terminal found (x-terminal-emulator, gnome-terminal, konsole)" >&2
    return 1
  fi
}
