#!/usr/bin/env bash
# OS adapter loader. Source it to get the os_* functions for this machine:
#   source agents/scripts/os/detect.sh
# or run one of them from another language (brain_health.py does):
#   bash agents/scripts/os/detect.sh status
#   bash agents/scripts/os/detect.sh notify TITLE MESSAGE SUBTITLE
#
# Every adapter implements the same interface; the core never branches on the OS.
#   os_install_deps            install the file watcher the sync needs (fswatch, inotify-tools...)
#   os_schedule NAME LOG WHEN CMD...
#                              install (or replace) job NAME running CMD, output appended to LOG.
#                              WHEN: "always" (start at login, restart on exit),
#                                    "weekdays HH:MM", or "fri HH:MM" (a missed run fires on wake)
#                              returns 1 when this OS cannot schedule it (caller skips its summary)
#   os_unschedule NAME         remove job NAME if installed
#   os_jobs_status             one line per installed job: NAME LOADED(yes|no) LAST_EXIT(n|-) RUNNING(yes|no)
#   os_notify TITLE MSG SUB    desktop notification; silent no-op where there is none
#   os_vscode_dir              VS Code user settings directory
#   os_open_terminal CWD CMD   run shell command CMD in CWD in a new terminal tab or window, which
#                              stays open on a shell after CMD exits; returns 1 when there is no terminal.
#                              Keep CMD simple (e.g. `bash SCRIPT`): Windows re-parses quotes in it.
# Adding an OS = one new file here with these seven functions.
# Shared helper, not per OS: brain_python prints the Python interpreter to use.

case "$(uname -s)" in
  Darwin) BRAIN_OS=darwin ;;
  Linux)  BRAIN_OS=linux ;;
  MINGW*|MSYS*) BRAIN_OS=windows ;;  # Git Bash from Git for Windows
  *)      BRAIN_OS=unsupported ;;
esac

if [ "$BRAIN_OS" = unsupported ]; then
  os_install_deps() { echo "==> WARN: $(uname -s) is not supported yet: no file watcher installed"; }
  os_schedule()     { echo "skip   job $1 ($(uname -s) is not supported yet)"; return 1; }
  os_unschedule()   { :; }
  os_jobs_status()  { :; }
  os_notify()       { :; }
  os_vscode_dir()   { :; }
  os_open_terminal() { echo "no terminal support on $(uname -s): run it by hand: cd $1 && $2" >&2; return 1; }
else
  # shellcheck source=/dev/null
  source "$(dirname "${BASH_SOURCE[0]}")/$BRAIN_OS.sh"
fi

# brain_python: the Python to run the brain's scripts with. On Windows `python3` is often the
# Microsoft Store stub, which exits 9009, and the real one is `python` or the `py` launcher.
brain_python() {
  local p
  for p in python3 python py; do
    "$p" -c 'import sys; sys.exit(sys.version_info < (3, 8))' >/dev/null 2>&1 && { command -v "$p"; return 0; }
  done
  return 1
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  cmd="${1:-}"; shift || true
  case "$cmd" in
    status) os_jobs_status ;;
    notify) os_notify "$@" ;;
    os)     echo "$BRAIN_OS" ;;
    *) echo "usage: detect.sh status | notify TITLE MSG SUB | os" >&2; exit 2 ;;
  esac
fi
