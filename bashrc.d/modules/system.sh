#!/bin/bash
# system.sh - Version 1.0.0
# Created: 2026-12-19
# Provides core shell shortcuts (c, h, p) and safe exec-based shell reload.
#
# Usage:
#   Sourced by loader.sh when system is listed in MODULES_ENABLED.
#
# Features:
#   - Preserves c, h, and p shortcuts as thin lowercase Bash functions
#   - Guards reload against active background jobs unless --force is passed
#
# Author: Carlos HRG
# Role: Software Developer
# Organization: SYSETUP.COM
# License: MIT

# Purpose: Clear terminal screen. In: clear args; Out: stdout; Status: clear exit.
# Globals: none; Prereqs: clear; Effects: clears terminal.
c() {
  clear "$@"
}

# Purpose: Display shell command history. In: history args; Out: stdout; Status: history exit.
# Globals: none; Prereqs: none; Effects: none.
h() {
  history "$@"
}

# Purpose: Print current working directory. In: pwd args; Out: stdout; Status: pwd exit.
# Globals: reads PWD; Prereqs: none; Effects: none.
p() {
  pwd "$@"
}

# Purpose: Replace current interactive shell cleanly via exec bash or exec bash -l.
# In: optional -f/--force or -h/--help; Out: stderr on block/error; Status: 0 help, 1 jobs active, 2 usage.
# Globals: none; Prereqs: bash; Effects: replaces shell process via exec.
reload() {
  local force='false' active_jobs=''
  if (( $# > 1 )); then
    printf 'reload: usage: reload [--force]\n' >&2
    return 2
  fi
  case "${1:-}" in
    '') ;;
    -h | --help)
      printf 'Usage: reload [--force]\n'
      return 0
      ;;
    -f | --force)
      force='true'
      ;;
    *)
      printf 'reload: unknown option: %s\n' "$1" >&2
      return 2
      ;;
  esac
  active_jobs="$(jobs -p 2>/dev/null)" || active_jobs=''
  if [[ -n "${active_jobs}" && "${force}" != 'true' ]]; then
    printf 'reload: active background jobs exist; rerun with --force to replace shell\n' >&2
    return 1
  fi
  if shopt -q login_shell; then
    exec 'bash' -l
  else
    exec 'bash'
  fi
}
