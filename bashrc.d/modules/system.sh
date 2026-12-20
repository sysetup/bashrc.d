#!/bin/bash
# system.sh - Version 1.1.0
# Created: 2026-12-19
# Provides core shell shortcuts (c, h, p), Wayland/X11 clipboard helpers (clip, pc, cliprun), and safe exec-based shell reload.
#
# Usage:
#   Sourced by loader.sh when system is listed in MODULES_ENABLED.
#
# Features:
#   - Preserves c, h, and p shortcuts as thin lowercase Bash functions
#   - Provides portable Wayland/X11 clipboard helpers (clip, pc, cliprun) over wl-copy, xclip, and xsel
#   - Guards reload against active background jobs unless --force is passed
#
# Author: Carlos HRG
# Role: Software Developer
# Organization: SYSETUP.COM
# License: MIT

# Purpose: Write stdin to the active Wayland or X11 system clipboard.
# In: trim ('true' | 'false') and stdin; Out: stderr on missing backend; Status: backend exit or 127.
# Globals: reads WAYLAND_DISPLAY, DISPLAY; Prereqs: wl-copy, xclip, or xsel; Effects: updates system clipboard.
_system_clip_write() {
  local trim="${1:-false}"
  if [[ -n "${WAYLAND_DISPLAY:-}" ]] && command -v 'wl-copy' >/dev/null 2>&1; then
    if [[ "${trim}" == 'true' ]]; then
      wl-copy --trim-newline
    else
      wl-copy
    fi
  elif [[ -n "${DISPLAY:-}" ]] && command -v 'xclip' >/dev/null 2>&1; then
    if [[ "${trim}" == 'true' ]]; then
      xclip -selection 'clipboard' -rmlastnl >/dev/null
    else
      xclip -selection 'clipboard' >/dev/null
    fi
  elif [[ -n "${DISPLAY:-}" ]] && command -v 'xsel' >/dev/null 2>&1; then
    if [[ "${trim}" == 'true' ]]; then
      xsel --clipboard --input --trim
    else
      xsel --clipboard --input
    fi
  else
    printf 'clip: no Wayland/X11 clipboard tool available (wl-copy, xclip, or xsel)\n' >&2
    return 127
  fi
}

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

# Purpose: Copy stdin to the Wayland or X11 system clipboard.
# In: optional -n/--trim or -h/--help and non-TTY stdin; Out: stdout help, stderr error; Status: 0, 2 usage, or backend/127.
# Globals: reads WAYLAND_DISPLAY, DISPLAY; Prereqs: wl-copy, xclip, or xsel; Effects: updates system clipboard.
clip() {
  local trim='false'
  if (( $# > 1 )); then
    printf 'clip: usage: clip [-n|--trim]\n' >&2
    return 2
  fi
  case "${1:-}" in
    '') ;;
    -h | --help)
      printf 'Usage: clip [-n|--trim]\n'
      return 0
      ;;
    -n | --trim)
      trim='true'
      ;;
    *)
      printf 'clip: unknown option: %s\n' "$1" >&2
      return 2
      ;;
  esac
  if [[ -t 0 ]]; then
    printf 'clip: expected piped or redirected stdin (usage: <cmd> | clip [-n|--trim])\n' >&2
    return 2
  fi
  _system_clip_write "${trim}"
}

# Purpose: Print current working directory and copy it to clipboard without trailing newline.
# In: pwd args; Out: stdout path, stderr on error; Status: pwd exit or clipboard status.
# Globals: reads PWD, WAYLAND_DISPLAY, DISPLAY; Prereqs: wl-copy, xclip, or xsel; Effects: updates system clipboard.
pc() {
  local dir=''
  dir="$(pwd "$@")" || return "$?"
  printf '%s\n' "${dir}"
  printf '%s' "${dir}" | _system_clip_write 'false'
}

# Purpose: Run a command, print its stdout, and copy stdout to clipboard on success.
# In: [-n|--trim] [-h|--help] [--] <command> [args...]; Out: command stdout/stderr; Status: command exit, 2 usage, or clipboard status.
# Globals: reads WAYLAND_DISPLAY, DISPLAY; Prereqs: wl-copy, xclip, or xsel; Effects: runs command and updates clipboard on exit 0.
cliprun() {
  local trim='false' out='' rc=0 sub_rc=0
  while (( $# > 0 )); do
    case "$1" in
      -h | --help)
        printf 'Usage: cliprun [-n|--trim] [--] <command> [args...]\n'
        return 0
        ;;
      -n | --trim)
        trim='true'
        shift
        ;;
      --)
        shift
        break
        ;;
      -*)
        printf 'cliprun: unknown option: %s\n' "$1" >&2
        return 2
        ;;
      *)
        break
        ;;
    esac
  done
  if (( $# == 0 )); then
    printf 'cliprun: usage: cliprun [-n|--trim] [--] <command> [args...]\n' >&2
    return 2
  fi
  if out="$(
    sub_rc=0
    "$@" || sub_rc="$?"
    printf 'x'
    exit "${sub_rc}"
  )"; then
    rc=0
  else
    rc="$?"
  fi
  out="${out%x}"
  printf '%s' "${out}"
  if (( rc != 0 )); then
    return "${rc}"
  fi
  printf '%s' "${out}" | _system_clip_write "${trim}"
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
