#!/bin/bash
# theme.sh - Version 2.0.0
# Created: 2026-12-19
# Loads semantic color palettes from non-executing custom.d/color_palettes
# data files and publishes THEME_PS1_* and THEME_ANSI_* escape variables.
#
# Usage:
#   Sourced by loader.sh when theme is listed in MODULES_ENABLED.
#
# Features:
#   - Parses UTF-8/LF KEY=SGR palette files as strict data with zero eval/source
#   - Publishes pre-wrapped THEME_PS1_* and raw THEME_ANSI_* semantic variables
#   - Degrades cleanly on THEME=0, dumb terminals, or missing/invalid palettes
#
# Author: Carlos HRG
# Role: Software Developer
# Organization: SYSETUP.COM
# License: MIT

# Configuration
# Internal semantic slot order and neutral mono SGR fallback constants.
declare -g -a _THEME_SLOTS=(
  'PRIMARY'
  'SECONDARY'
  'ACCENT'
  'MUTED'
  'CONTEXT'
  'ERROR'
)
declare -g -A _THEME_MONO_DEFAULTS=(
  ['PRIMARY']='1;37'
  ['SECONDARY']='0;37'
  ['ACCENT']='2;37'
  ['MUTED']='0;37'
  ['CONTEXT']='0;37'
  ['ERROR']='1;37'
)
# Active SGR slot values and cached terminal color support state.
declare -g -A THEME_COLORS=()
_THEME_COLOR_TERM=''
_THEME_COLOR_OK=''
# Deferred globals: THEME_PS1_{PRIMARY,SECONDARY,ACCENT,MUTED,CONTEXT,ERROR,RESET}
# and THEME_ANSI_{PRIMARY,SECONDARY,ACCENT,MUTED,CONTEXT,ERROR,RESET} are
# published in _theme_publish_vars via printf -v after theme_apply resolves
# runtime THEME and TERM color capability.

# Purpose: Emit theme diagnostic message to stderr and return 1.
# In: message; Out: stderr; Status: 1. Globals: none; Prereqs: none; Effects: none.
_theme_warn() {
  printf 'theme: %s\n' "$1" >&2
  return 1
}

# Purpose: Publish THEME_PS1_* and THEME_ANSI_* variables from THEME_COLORS.
# In: none; Out: none; Status: 0.
# Globals: reads _THEME_SLOTS, THEME_COLORS; writes THEME_PS1_*, THEME_ANSI_*; Prereqs: none; Effects: updates theme globals.
_theme_publish_vars() {
  local slot sgr ps1_var ansi_var any_active='false'
  for slot in "${_THEME_SLOTS[@]}"; do
    sgr="${THEME_COLORS["${slot}"]:-}"
    ps1_var="THEME_PS1_${slot}"
    ansi_var="THEME_ANSI_${slot}"
    if [[ -n "${sgr}" ]]; then
      printf -v "${ps1_var}" '%s' "\\[\\033[${sgr}m\\]"
      printf -v "${ansi_var}" '%s' $'\033['"${sgr}"'m'
      any_active='true'
    else
      printf -v "${ps1_var}" '%s' ''
      printf -v "${ansi_var}" '%s' ''
    fi
  done
  ps1_var='THEME_PS1_RESET'
  ansi_var='THEME_ANSI_RESET'
  if [[ "${any_active}" == 'true' ]]; then
    printf -v "${ps1_var}" '%s' '\[\033[0m\]'
    printf -v "${ansi_var}" '%s' $'\033[0m'
  else
    printf -v "${ps1_var}" '%s' ''
    printf -v "${ansi_var}" '%s' ''
  fi
}

# Purpose: Clear all active SGR slots and published THEME_PS1_*/THEME_ANSI_* vars.
# In: none; Out: none; Status: 0. Globals: reads _THEME_SLOTS, writes THEME_COLORS, THEME_PS1_*, THEME_ANSI_*; Prereqs: none; Effects: clears theme vars.
_theme_clear_vars() {
  local slot
  THEME_COLORS=()
  for slot in "${_THEME_SLOTS[@]}"; do
    THEME_COLORS["${slot}"]=''
  done
  _theme_publish_vars
}

# Purpose: Apply built-in neutral monochrome palette fallback.
# In: none; Out: none; Status: 0. Globals: reads _THEME_SLOTS, _THEME_MONO_DEFAULTS; writes THEME_COLORS, THEME_PS1_*, THEME_ANSI_*; Prereqs: none; Effects: updates theme vars.
_theme_apply_mono() {
  local slot
  THEME_COLORS=()
  for slot in "${_THEME_SLOTS[@]}"; do
    THEME_COLORS["${slot}"]="${_THEME_MONO_DEFAULTS["${slot}"]}"
  done
  _theme_publish_vars
}

# Purpose: Parse a validated palette .conf file as non-executing data and publish it.
# In: file path; Out: stderr on error; Status: 0 ok, 1 fail-closed.
# Globals: reads _THEME_SLOTS, _THEME_MONO_DEFAULTS; writes THEME_COLORS, THEME_PS1_*, THEME_ANSI_* on success; Prereqs: none; Effects: updates theme vars atomically.
_theme_parse_palette() {
  local file="$1" raw='' line='' key='' val='' line_no=0
  local sgr_re='^[0-9;]*$'
  local -A staged=() seen=()
  [[ -f "${file}" && -r "${file}" ]] \
    || _theme_warn "unreadable palette: ${file}; falling back to mono" \
    || return 1
  if IFS= read -r -d '' raw <"${file}"; then
    _theme_warn "${file}: NUL byte rejected; falling back to mono"
    return 1
  fi
  if [[ "${raw}" == $'\xef\xbb\xbf'* || "${raw}" == *$'\r'* ]]; then
    _theme_warn "${file}: BOM or CR rejected; falling back to mono"
    return 1
  fi
  while IFS= read -r line || [[ -n "${line}" ]]; do
    line_no=$(( line_no + 1 ))
    [[ -z "${line}" || "${line}" == '#'* ]] && continue
    [[ "${line}" == *'='* ]] \
      || _theme_warn "${file}:${line_no}: expected KEY=value; falling back to mono" \
      || return 1
    key="${line%%=*}"
    val="${line#*=}"
    [[ "${key}" =~ ^[A-Z][A-Z0-9_]*$ && -v "_THEME_MONO_DEFAULTS[${key}]" ]] \
      || _theme_warn "${file}:${line_no}: unknown key ${key}; falling back to mono" \
      || return 1
    [[ ! -v "seen[${key}]" ]] \
      || _theme_warn "${file}:${line_no}: duplicate key ${key}; falling back to mono" \
      || return 1
    [[ "${val}" =~ ${sgr_re} ]] \
      || _theme_warn "${file}:${line_no}: invalid SGR value for ${key}; falling back to mono" \
      || return 1
    seen["${key}"]=1
    staged["${key}"]="${val}"
  done <"${file}"
  THEME_COLORS=()
  for key in "${_THEME_SLOTS[@]}"; do
    THEME_COLORS["${key}"]="${staged["${key}"]:-}"
  done
  _theme_publish_vars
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

# Purpose: Read an active theme SGR slot into an output variable or stdout.
# In: slot, optional out_var; Out: stdout if 1 arg; Status: 0 found, 1 invalid slot or out_var.
# Globals: reads THEME_COLORS, _THEME_MONO_DEFAULTS; Prereqs: theme_apply; Effects: sets out_var if given.
theme_get() {
  local _theme_slot="${1:-}"
  [[ "${_theme_slot}" =~ ^[A-Z][A-Z0-9_]*$ && -v "_THEME_MONO_DEFAULTS[${_theme_slot}]" ]] || return 1
  if (( $# >= 2 )); then
    [[ "$2" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || return 1
    printf -v "$2" '%s' "${THEME_COLORS["${_theme_slot}"]:-}"
  else
    printf '%s\n' "${THEME_COLORS["${_theme_slot}"]:-}"
  fi
}

# Purpose: Resolve configured THEME palette and publish THEME_PS1_*/THEME_ANSI_* vars.
# In: none; Out: stderr on invalid/missing non-mono palette; Status: 0.
# Globals: reads _bashrc_d_root, HOME, config_get, safe_source_check; writes THEME_COLORS, THEME_PS1_*, THEME_ANSI_*; Prereqs: config.sh, safe_source.sh; Effects: updates theme vars.
theme_apply() {
  local theme='mono' root='' file=''
  if declare -F 'config_get' >/dev/null 2>&1; then
    config_get 'THEME' 'theme' || theme='mono'
  fi
  if [[ "${theme}" == 0 ]] || ! theme_supports_color; then
    _theme_clear_vars
    return 0
  fi
  if [[ ! "${theme}" =~ ^[a-z0-9][a-z0-9_]*$ ]]; then
    _theme_warn "invalid theme name: ${theme}; falling back to mono" || true
    _theme_apply_mono
    return 0
  fi
  if [[ -n "${_bashrc_d_root:-}" ]]; then
    root="${_bashrc_d_root%/}"
  elif [[ -n "${HOME:-}" && "${HOME}" == /* ]]; then
    root="${HOME%/}/.bashrc.d"
  fi
  if [[ -n "${root}" ]]; then
    file="${root}/custom.d/color_palettes/${theme}.conf"
    if [[ -e "${file}" || -L "${file}" ]]; then
      if ! declare -F 'safe_source_check' >/dev/null 2>&1; then
        _theme_warn 'safe_source_check unavailable; falling back to mono' || true
        _theme_apply_mono
        return 0
      fi
      if safe_source_check "${file}" "${root}" && _theme_parse_palette "${file}"; then
        return 0
      fi
      _theme_apply_mono
      return 0
    fi
  fi
  if [[ "${theme}" != 'mono' ]]; then
    _theme_warn "palette not found: ${theme}; falling back to mono" || true
  fi
  _theme_apply_mono
}

theme_apply
