#!/bin/bash
# prompt.sh - Version 2.0.0
# Created: 2026-12-19
# Applies interactive PS1 via built-in styles or trusted prompt_styles modules.
#
# Usage:
#   Sourced by loader.sh when prompt is listed in MODULES_ENABLED.
#
# Features:
#   - Supports distro (no-op), built-in default, and custom prompt_styles/*.sh
#   - Consumes THEME_PS1_* semantic variables with zero hardcoded color codes
#   - Falls back safely to built-in default on missing, untrusted, or bad styles
#
# Author: Carlos HRG
# Role: Software Developer
# Organization: SYSETUP.COM
# License: MIT

# Purpose: Emit prompt diagnostic message to stderr and return 1.
# In: message; Out: stderr; Status: 1. Globals: none; Prereqs: none; Effects: none.
_prompt_warn() {
  printf 'prompt: %s\n' "$1" >&2
  return 1
}

# Purpose: Render minimal built-in neutral PS1 consuming THEME_PS1_* slots.
# In: none; Out: none; Status: 0. Globals: reads THEME_PS1_*, writes PS1; Prereqs: optional theme.sh; Effects: updates PS1.
_prompt_render_default() {
  local d='$' chroot=''
  chroot="${d}{debian_chroot:+(${d}debian_chroot)}"
  PS1="${THEME_PS1_CONTEXT:-}${chroot}${THEME_PS1_PRIMARY:-}\\u${THEME_PS1_MUTED:-}@${THEME_PS1_SECONDARY:-}\\h${THEME_PS1_MUTED:-}:${THEME_PS1_ACCENT:-}\\w${THEME_PS1_RESET:-}\\$ "
}

# Purpose: Apply configured PROMPT_STYLE (distro, default, or custom style).
# In: none; Out: stderr on fallback; Status: 0.
# Globals: reads _bashrc_d_root, HOME, config_get, safe_source_check, THEME_PS1_*; writes PS1; Prereqs: config.sh, safe_source.sh, optional theme.sh; Effects: updates PS1.
prompt_apply() {
  local style='default' root='' file=''
  if declare -F 'config_get' >/dev/null 2>&1; then
    config_get 'PROMPT_STYLE' 'style' || style='default'
  fi
  if [[ "${style}" == 'distro' ]]; then
    return 0
  fi
  if [[ "${style}" == 'default' ]]; then
    _prompt_render_default
    return 0
  fi
  if [[ ! "${style}" =~ ^[a-z0-9][a-z0-9_]*$ ]]; then
    _prompt_warn "invalid prompt style: ${style}; falling back to default" || true
    _prompt_render_default
    return 0
  fi
  if [[ -n "${_bashrc_d_root:-}" ]]; then
    root="${_bashrc_d_root%/}"
  elif [[ -n "${HOME:-}" && "${HOME}" == /* ]]; then
    root="${HOME%/}/.bashrc.d"
  else
    _prompt_warn "unable to resolve root for style ${style}; falling back to default" || true
    _prompt_render_default
    return 0
  fi
  unset -f prompt_style_render 2>/dev/null || true
  file="${root}/custom.d/prompt_styles/${style}.sh"
  if [[ ! -e "${file}" && ! -L "${file}" ]]; then
    _prompt_warn "style not found: ${style}; falling back to default" || true
    _prompt_render_default
    return 0
  fi
  if ! declare -F 'safe_source_check' >/dev/null 2>&1; then
    _prompt_warn "safe_source_check unavailable for style ${style}; falling back to default" || true
    _prompt_render_default
    return 0
  fi
  if ! safe_source_check "${file}" "${root}"; then
    _prompt_render_default
    return 0
  fi
  if ! builtin 'source' "${file}"; then
    unset -f prompt_style_render 2>/dev/null || true
    _prompt_warn "failed to source style ${style}; falling back to default" || true
    _prompt_render_default
    return 0
  fi
  if ! declare -F 'prompt_style_render' >/dev/null 2>&1; then
    _prompt_warn "style ${style} missing prompt_style_render; falling back to default" || true
    _prompt_render_default
    return 0
  fi
  if ! prompt_style_render; then
    _prompt_warn "style ${style} failed to render; falling back to default" || true
    _prompt_render_default
    return 0
  fi
}

prompt_apply
