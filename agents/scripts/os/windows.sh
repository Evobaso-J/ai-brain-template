#!/usr/bin/env bash
# Windows adapter, for the bash that ships with Git for Windows (Git Bash, MINGW64).
# Jobs are Task Scheduler tasks in folder \ai-brain\, created through PowerShell; each runs a
# small wrapper script in ~/.config/ai-brain/jobs/ through a hidden console.
# Sourced by detect.sh; see the interface there.
# Unverified on a real machine until the first Windows test: see the PR that added this file.

# Make `ln -s` create a real NTFS symlink or fail. The MSYS default silently copies, which
# would fork the brain's files. Native symlinks need Developer Mode.
export MSYS=winsymlinks:nativestrict

# Without Developer Mode a folder falls back to a junction (no privilege needed); a file cannot
# be linked at all.
os_make_link() {
  ln -s "$1" "$2" 2>/dev/null && return 0
  if [ -d "$1" ]; then
    cmd //c mklink //J "$(cygpath -w "$2")" "$(cygpath -w "$1")" >/dev/null && return 0
  fi
  echo "warn   $(basename "$2") (Windows refused the link: turn on Developer Mode in Settings > System > For developers, then re-run setup.sh)"
  return 1
}
# a junction reads as a folder, not a symlink: compare where both resolve
os_is_link_to() {
  { [ -L "$1" ] && [ "$(readlink "$1")" = "$2" ]; } ||
    { [ -d "$1" ] && [ -d "$2" ] && [ "$(cd "$1" && pwd -P)" = "$(cd "$2" && pwd -P)" ]; }
}

_WIN_JOBS="${BH_SELFTEST_JOBS_DIR:-$HOME/.config/ai-brain/jobs}"

_ps() { powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command "$1"; }
# single quotes inside a PowerShell '...' literal are doubled
_psq() { local q="'"; printf "'%s'" "${1//$q/$q$q}"; }

os_install_deps() {
  # no watcher package: watch_and_push.sh falls back to polling `git status` without fswatch/inotifywait
  echo "==> File watcher: polling (no fswatch or inotify on Windows)"
}

os_schedule() {
  local name="$1" log="$2" when="$3"; shift 3
  local wrapper="$_WIN_JOBS/$name.sh" a cmd="" trigger settings days time
  for a in "$@"; do cmd="$cmd $(printf '%q' "$a")"; done
  mkdir -p "$_WIN_JOBS"
  # the wrapper carries PATH and UTF-8 mode: the task starts with neither
  cat >"$wrapper" <<WRAP
#!/usr/bin/env bash
export PATH=$(printf '%q' "$PATH")
export PYTHONUTF8=1
exec$cmd >>$(printf '%q' "$log") 2>&1
WRAP
  if [ "$when" = always ]; then
    trigger='New-ScheduledTaskTrigger -AtLogOn -User $env:USERNAME'
    settings='New-ScheduledTaskSettingsSet -StartWhenAvailable -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1) -ExecutionTimeLimit ([TimeSpan]::Zero) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries'
  else
    case "${when%% *}" in
      weekdays) days="Monday,Tuesday,Wednesday,Thursday,Friday" ;;
      fri)      days="Friday" ;;
      *) echo "os_schedule: unknown WHEN '$when'" >&2; return 1 ;;
    esac
    time="${when#* }"
    trigger="New-ScheduledTaskTrigger -Weekly -DaysOfWeek $days -At '$time'"
    # StartWhenAvailable: a run missed while the machine was off fires when it is back
    settings='New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries'
  fi
  # conhost --headless keeps a console window from popping up every time a job runs
  _ps "\$ErrorActionPreference = 'Stop';
try {
\$a = New-ScheduledTaskAction -Execute 'conhost.exe' -Argument ('--headless \"' + $(_psq "$(cygpath -w /usr/bin/bash.exe)") + '\" \"' + $(_psq "$(cygpath -w "$wrapper")") + '\"');
\$t = $trigger;
\$s = $settings;
Register-ScheduledTask -TaskPath '\\ai-brain\\' -TaskName $(_psq "$name") -Action \$a -Trigger \$t -Settings \$s -Force | Out-Null;
if ('$when' -eq 'always') { Start-ScheduledTask -TaskPath '\\ai-brain\\' -TaskName $(_psq "$name") }
} catch { Write-Error \$_; exit 1 }" || return 1
  echo "Loaded: \\ai-brain\\$name ($when)"
}

os_unschedule() {
  [ -f "$_WIN_JOBS/$1.sh" ] || return 0
  _ps "Unregister-ScheduledTask -TaskPath '\\ai-brain\\' -TaskName $(_psq "$1") -Confirm:\$false -ErrorAction SilentlyContinue" >/dev/null 2>&1
  rm -f "$_WIN_JOBS/$1.sh"
  echo "Removed: \\ai-brain\\$1"
}

os_jobs_status() {
  local f names="" line
  for f in "$_WIN_JOBS"/*.sh; do [ -e "$f" ] && names="$names,$(_psq "$(basename "$f" .sh)")"; done
  [ -n "$names" ] || return 0
  # one PowerShell call for every job: it takes about a second to start
  # 267011 = SCHED_S_TASK_HAS_NOT_RUN, 267009 = SCHED_S_TASK_RUNNING: no exit code yet
  _ps "foreach (\$n in @(${names#,})) {
  \$t = Get-ScheduledTask -TaskPath '\\ai-brain\\' -TaskName \$n -ErrorAction SilentlyContinue;
  if (-not \$t -or \$t.State -eq 'Disabled') { \"\$n no - no\"; continue }
  \$i = \$t | Get-ScheduledTaskInfo;
  \$e = if (\$i.LastTaskResult -in 267011, 267009) { '-' } else { \$i.LastTaskResult };
  \$r = if (\$t.State -eq 'Running') { 'yes' } else { 'no' };
  \"\$n yes \$e \$r\" }" | tr -d '\r'
}

os_notify() {
  local t m
  t="$(_psq "$1")"; m="$(_psq "$2 ($3)")"
  _ps "Add-Type -AssemblyName System.Windows.Forms; \$n = New-Object System.Windows.Forms.NotifyIcon;
\$n.Icon = [System.Drawing.SystemIcons]::Information; \$n.Visible = \$true;
\$n.ShowBalloonTip(10000, $t, $m, 'None'); Start-Sleep -Seconds 10; \$n.Dispose()" >/dev/null 2>&1 &
}

os_vscode_dir() { echo "$(cygpath -u "$APPDATA")/Code/User"; }

# Windows Terminal if present, else a console window running Git Bash. CMD must not contain
# double quotes: cmd.exe's `start` re-parses them (open_session.sh passes `bash SCRIPT`).
os_open_terminal() {
  local line="$1; exec bash" bash
  bash="$(cygpath -w "$(command -v bash)")"
  if command -v wt.exe >/dev/null 2>&1; then
    # wt splits its command line on ';': escape it so CMD reaches bash whole
    wt.exe -w 0 new-tab "$bash" -lc "${line//;/\\;}"
  else
    cmd //c start "" "$bash" -lc "$line"
  fi
}
