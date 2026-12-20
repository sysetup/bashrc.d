#!/bin/bash
# theme.sh - Version 1.0.0
# Created: 2026-12-19
# Maps the configured THEME palette to ANSI SGR codes and checks tput support.
#
# Usage:
#   Sourced by loader.sh when theme is listed in MODULES_ENABLED.
#
# Features:
#   - Supports mono, green, ocean, and 0 (no ANSI color) theme palettes
#   - Caches tput terminal color capability checks for prompt and banner modules
#
# Author: Carlos HRG
# Role: Software Developer
# Organization: SYSETUP.COM
# License: MIT

# Configuration
# Active ANSI SGR palette slots and cached terminal color support state.
declare -g -A THEME_COLORS=()
_THEME_COLOR_TERM=''
_THEME_COLOR_OK=''

# Purpose: Populate THEME_COLORS slots from config THEME value.
# In: none; Out: none; Status: 0. Globals: reads config_get, writes THEME_COLORS; Prereqs: config.sh; Effects: none.
theme_apply() {
  local theme='mono' dim=''
  if declare -F config_get >/dev/null 2>&1; then
    config_get 'THEME' 'theme' || theme='mono'
  fi
  THEME_COLORS=()
  case "${theme}" in
    0)
      THEME_COLORS=(['user']='' ['host']='' ['sep']='' ['path']='' ['chroot']='' ['frame']='' ['banner_logo']='' ['banner_msg']='')
      ;;
    green)
      dim='2;32'
      THEME_COLORS=(['user']='0;32' ['host']="${dim}" ['sep']="${dim}" ['path']="${dim}" ['chroot']="${dim}" ['frame']="${dim}" ['banner_logo']='0;32' ['banner_msg']="${dim}")
      ;;
    ocean)
      dim='2;34'
      THEME_COLORS=(['user']='0;34' ['host']="${dim}" ['sep']="${dim}" ['path']="${dim}" ['chroot']="${dim}" ['frame']="${dim}" ['banner_logo']='0;34' ['banner_msg']="${dim}")
      ;;
    *)
      THEME_COLORS=(['user']='1;37' ['host']='0;37' ['sep']='0;37' ['path']='2;37' ['chroot']='0;37' ['frame']='0;37' ['banner_logo']='1;37' ['banner_msg']='2;37')
      ;;
  esac
}

# Purpose: Read a theme color SGR slot into an output variable or stdout.
# In: slot, optional out_var; Out: stdout if 1 arg; Status: 0.
# Globals: reads THEME_COLORS; Prereqs: theme_apply; Effects: sets out_var if given.
theme_get() {
  local _theme_slot="${1:-}"
  if (( $# >= 2 )); then
    printf -v "$2" '%s' "${THEME_COLORS["${_theme_slot}"]:-}"
  else
    printf '%s\n' "${THEME_COLORS["${_theme_slot}"]:-}"
  fi
}

# Purpose: Check whether current TERM supports ANSI color via tput.
# In: none; Out: none; Status: 0 supported, 1 unsupported.
# Globals: reads TERM, reads/writes _THEME_COLOR_TERM, _THEME_COLOR_OK; Prereqs: tput; Effects: none.
theme_supports_color() {
  local cur_term="${TERM:-}"
  if [[ -z "${cur_term}" || "${cur_term}" == 'dumb' ]]; then
    return 1
  fi
  if [[ "${_THEME_COLOR_TERM}" != "${cur_term}" ]]; then
    _THEME_COLOR_TERM="${cur_term}"
    if command -v 'tput' >/dev/null 2>&1 && tput 'setaf' 1 >/dev/null 2>&1; then
      _THEME_COLOR_OK='true'
    else
      _THEME_COLOR_OK='false'
    fi
  fi
  [[ "${_THEME_COLOR_OK}" == 'true' ]]
}

theme_apply
