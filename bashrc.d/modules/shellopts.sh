#!/bin/bash
# shellopts.sh - Version 1.0.0
# Created: 2026-12-19
# Configures interactive Bash window sizing, default editor, and GPG_TTY export.
#
# Usage:
#   Sourced by loader.sh when shellopts is listed in MODULES_ENABLED.
#
# Features:
#   - Enables checkwinsize for reliable terminal line wrapping
#   - Exports EDITOR from config.conf and binds GPG_TTY on interactive TTYs
#
# Author: Carlos HRG
# Role: Software Developer
# Organization: SYSETUP.COM
# License: MIT

# Purpose: Apply interactive shellopts, EDITOR, and interactive GPG_TTY export.
# In: none; Out: none; Status: 0. Globals: reads config_get, exports EDITOR, GPG_TTY; Prereqs: config.sh; Effects: enables checkwinsize.
shellopts_apply() {
  local editor='' tty_dev=''
  shopt -s checkwinsize
  if declare -F config_get >/dev/null 2>&1; then
    config_get 'EDITOR' 'editor' || editor='nano'
  fi
  EDITOR="${editor:-nano}"
  export EDITOR
  if [[ -t 0 ]] && command -v 'tty' >/dev/null 2>&1; then
    tty_dev="$(tty 2>/dev/null)" || tty_dev=''
    if [[ -n "${tty_dev}" ]]; then
      GPG_TTY="${tty_dev}"
      export GPG_TTY
    fi
  fi
}

shellopts_apply
