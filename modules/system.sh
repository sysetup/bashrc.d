#!/bin/bash
# system.sh - Version 2.0.0
# Created: 2026-12-19
# Provides safe exec-based interactive shell reload guarded against active jobs.
#
# Usage:
#   Sourced by loader.sh when system is listed in MODULES_ENABLED.
#
# Features:
#   - Replaces the active interactive shell cleanly via exec bash or exec bash -l
#   - Guards reload against active background jobs unless --force is passed
#
# Author: Carlos HRG
# Role: Software Developer
# Organization: SYSETUP.COM
# License: MIT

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
