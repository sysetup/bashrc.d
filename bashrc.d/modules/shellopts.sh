#!/bin/bash
# shellopts.sh - Version 1.1.0
# Created: 2026-12-19
# Configures interactive Bash window sizing, EDITOR, LS_COLORS, and GPG_TTY.
#
# Usage:
#   Sourced by loader.sh when shellopts is listed in MODULES_ENABLED.
#
# Features:
#   - Enables checkwinsize and initializes LS_COLORS via dircolors without eval
#   - Exports EDITOR from config.conf and binds GPG_TTY on interactive TTYs
#
# Author: Carlos HRG
# Role: Software Developer
# Organization: SYSETUP.COM
# License: MIT

# Purpose: Initialize LS_COLORS from dircolors without eval when unset.
# In: none; Out: none; Status: 0. Globals: reads/exports LS_COLORS, reads HOME; Prereqs: optional dircolors; Effects: exports LS_COLORS.
_shellopts_init_ls_colors() {
  local raw='' line='' val=''
  if [[ -n "${LS_COLORS:-}" ]] || ! command -v 'dircolors' >/dev/null 2>&1; then
    return 0
  fi
  if [[ -n "${HOME:-}" && -f "${HOME}/.dircolors" && -r "${HOME}/.dircolors" ]]; then
    raw="$(dircolors -b -- "${HOME}/.dircolors" 2>/dev/null)" || raw=''
  else
    raw="$(dircolors -b 2>/dev/null)" || raw=''
  fi
  while IFS= read -r line; do
    if [[ "${line}" == "LS_COLORS='"*"';" ]]; then
      val="${line#"LS_COLORS='"}"
      LS_COLORS="${val%"';"}"
      export LS_COLORS
      break
    fi
  done <<<"${raw}"
}

# Purpose: Apply interactive shellopts, EDITOR, LS_COLORS, and GPG_TTY export.
# In: none; Out: none; Status: 0. Globals: reads config_get, exports EDITOR, LS_COLORS, GPG_TTY; Prereqs: config.sh, optional dircolors; Effects: enables checkwinsize.
shellopts_apply() {
  local editor='' tty_dev=''
  shopt -s checkwinsize
  if declare -F config_get >/dev/null 2>&1; then
    config_get 'EDITOR' 'editor' || editor='nano'
  fi
  EDITOR="${editor:-nano}"
  export EDITOR
  _shellopts_init_ls_colors
  if [[ -t 0 ]] && command -v 'tty' >/dev/null 2>&1; then
    tty_dev="$(tty 2>/dev/null)" || tty_dev=''
    if [[ -n "${tty_dev}" ]]; then
      GPG_TTY="${tty_dev}"
      export GPG_TTY
    fi
  fi
}

shellopts_apply
