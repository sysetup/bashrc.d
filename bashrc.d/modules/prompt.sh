#!/bin/bash
# prompt.sh - Version 1.0.0
# Created: 2026-12-19
# Configures interactive PS1 supporting distro, twoline, and twoline_color.
#
# Usage:
#   Sourced by loader.sh when prompt is listed in MODULES_ENABLED.
#
# Features:
#   - Wraps every ANSI SGR sequence inside \[...\] for accurate line wrapping
#   - Degrades cleanly to plain twoline on TERM=dumb or THEME=0
#
# Author: Carlos HRG
# Role: Software Developer
# Organization: SYSETUP.COM
# License: MIT

# Purpose: Apply configured interactive PS1 style with proper ANSI wrapping.
# In: none; Out: none; Status: 0. Globals: reads config_get, theme_get, writes PS1; Prereqs: config.sh, optional theme.sh; Effects: updates PS1.
prompt_apply() {
  local style='twoline_color' theme='mono' d='$' prompt_chroot=''
  local s_user='' s_host='' s_sep='' s_path='' s_chroot='' s_frame=''
  local esc='\[\033[' end='m\]' reset=''
  if declare -F config_get >/dev/null 2>&1; then
    config_get 'PROMPT_STYLE' 'style' || style='twoline_color'
    config_get 'THEME' 'theme' || theme='mono'
  fi
  if [[ "${style}" == 'distro' ]]; then
    return 0
  fi
  prompt_chroot="${d}{debian_chroot:+(${d}debian_chroot)}"
  PS1="┌──[${prompt_chroot}\\u@\\h]─[\\W]\\n└──╼➤ "
  if [[ "${style}" != 'twoline_color' || "${theme}" == 0 ]]; then
    return 0
  fi
  if ! declare -F theme_supports_color >/dev/null 2>&1 || ! theme_supports_color; then
    return 0
  fi
  theme_get 'user' 's_user'
  theme_get 'host' 's_host'
  theme_get 'sep' 's_sep'
  theme_get 'path' 's_path'
  theme_get 'chroot' 's_chroot'
  theme_get 'frame' 's_frame'
  if [[ -z "${s_user}" || -z "${s_frame}" ]]; then
    return 0
  fi
  reset="${esc}0${end}"
  PS1="${esc}${s_frame}${end}┌──[${esc}${s_chroot}${end}${prompt_chroot}${esc}${s_frame}${end}${esc}${s_user}${end}\\u${esc}${s_sep}${end}@${esc}${s_host}${end}\\h${esc}${s_frame}${end}]─[${esc}${s_path}${end}\\W${esc}${s_frame}${end}]\\n${esc}${s_frame}${end}└──╼➤${reset} "
}

prompt_apply
