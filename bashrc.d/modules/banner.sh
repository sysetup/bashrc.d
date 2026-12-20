#!/bin/bash
# banner.sh - Version 1.0.0
# Created: 2026-12-19
# Renders an opt-in interactive figlet banner driven strictly by config.conf.
#
# Usage:
#   Sourced by loader.sh when banner is listed in MODULES_ENABLED.
#
# Features:
#   - Activates solely when BANNER is literal true in config.conf
#   - Uses figlet with configured font/logo and tput-gated theme colors
#
# Author: Carlos HRG
# Role: Software Developer
# Organization: SYSETUP.COM
# License: MIT

# Purpose: Render configured startup banner when BANNER is literal true.
# In: none; Out: stdout; Status: 0. Globals: reads config_get, theme_get; Prereqs: config.sh, optional figlet/theme.sh; Effects: none.
banner_render() {
  local enabled='false' logo='bash' message='' font='smslant' theme='mono'
  local sgr_logo='' sgr_msg='' c_logo='' c_msg='' c_reset=''
  local sgr_re='^[0-9;]+$'
  if declare -F config_get >/dev/null 2>&1; then
    config_get 'BANNER' 'enabled' || enabled='false'
    config_get 'BANNER_LOGO' 'logo' || logo='bash'
    config_get 'BANNER_MESSAGE' 'message' || message=''
    config_get 'BANNER_FONT' 'font' || font='smslant'
    config_get 'THEME' 'theme' || theme='mono'
  fi
  if [[ "${enabled}" != 'true' ]]; then
    return 0
  fi
  if [[ -z "${logo}" ]]; then
    logo='bash'
  fi
  if [[ "${theme}" != 0 ]] && declare -F theme_supports_color >/dev/null 2>&1 && theme_supports_color; then
    theme_get 'banner_logo' 'sgr_logo'
    theme_get 'banner_msg' 'sgr_msg'
    if [[ "${sgr_logo}" =~ ${sgr_re} ]]; then
      c_logo=$'\033['"${sgr_logo}"'m'
      c_reset=$'\033[0m'
    fi
    if [[ "${sgr_msg}" =~ ${sgr_re} ]]; then
      c_msg=$'\033['"${sgr_msg}"'m'
      c_reset=$'\033[0m'
    fi
  fi
  if command -v 'figlet' >/dev/null 2>&1; then
    printf '%s' "${c_logo}"
    figlet -f "${font}" -- "${logo}" 2>/dev/null || printf '%s\n' "${logo}"
    printf '%s' "${c_reset}"
  else
    printf '%s%s%s\n' "${c_logo}" "${logo}" "${c_reset}"
  fi
  if [[ -n "${message}" ]]; then
    printf '%s%s%s\n' "${c_msg}" "${message}" "${c_msg:+${c_reset}}"
  fi
  printf '\n'
}

banner_render
