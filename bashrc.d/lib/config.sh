#!/bin/bash
# config.sh - Version 1.0.0
# Created: 2026-12-19
# Strict non-executing KEY=value configuration parser enforcing SC-003 through
# SC-005 allowlists, type validation, and atomic staged loading.
#
# Usage:
#   builtin 'source' "${HOME}/.bashrc.d/lib/config.sh"
#
# Features:
#   - Parses UTF-8/LF KEY=value data via read -r with zero source or eval
#   - Rejects BOM, CR, NUL, unknown keys, duplicate keys, and invalid values
#   - Preserves valid defaults atomically on malformed or unreadable input
#
# Author: Carlos HRG
# Role: Software Developer
# Organization: SYSETUP.COM
# License: MIT

# Configuration
# Internal defaults allowlist and mutable runtime values map.
declare -g -A _CONFIG_DEFAULTS=(
  ['EDITOR']='nano'
  ['BANNER']='false'
  ['BANNER_LOGO']='bash'
  ['BANNER_MESSAGE']=''
  ['BANNER_FONT']='smslant'
  ['PROMPT_STYLE']='twoline_color'
  ['THEME']='mono'
  ['MODULES_ENABLED']='shellopts,history,theme,banner,prompt,system,files,nav,search,git,pkg,net,tools'
)
declare -g -A CONFIG_VALUES=()

# Purpose: Reset CONFIG_VALUES to built-in declarative defaults.
# In: none; Out: none; Status: 0. Globals: reads _CONFIG_DEFAULTS, writes CONFIG_VALUES; Prereqs: none; Effects: none.
config_reset() {
  local key
  CONFIG_VALUES=()
  for key in "${!_CONFIG_DEFAULTS[@]}"; do
    CONFIG_VALUES["${key}"]="${_CONFIG_DEFAULTS["${key}"]}"
  done
}

# Purpose: Read a validated config value into an output variable or stdout.
# In: key, optional out_var; Out: stdout if 1 arg; Status: 0 found, 1 unknown.
# Globals: reads CONFIG_VALUES, _CONFIG_DEFAULTS; Prereqs: none; Effects: sets out_var if given.
config_get() {
  local _cfg_key="${1:-}"
  [[ "${_cfg_key}" =~ ^[A-Z][A-Z0-9_]*$ && -v "_CONFIG_DEFAULTS[${_cfg_key}]" ]] || return 1
  if (( $# >= 2 )); then
    printf -v "$2" '%s' "${CONFIG_VALUES["${_cfg_key}"]:-}"
  else
    printf '%s\n' "${CONFIG_VALUES["${_cfg_key}"]:-}"
  fi
}

# Purpose: Emit config_load diagnostic to stderr and return 1.
# In: message; Out: stderr; Status: 1. Globals: none; Prereqs: none; Effects: none.
_config_fail() {
  printf 'config_load: %s\n' "$1" >&2
  return 1
}

# Purpose: Validate comma-separated MODULES_ENABLED list against allowlist.
# In: csv string; Out: none; Status: 0 valid, 1 invalid. Globals: none; Prereqs: none; Effects: none.
_config_validate_modules() {
  local csv="$1" mod
  local -a mods=()
  local -A seen=()
  [[ -n "${csv}" ]] || return 0
  [[ "${csv}" != ','* && "${csv}" != *',' && "${csv}" != *',,'* ]] || return 1
  IFS=',' read -r -a mods <<<"${csv}"
  for mod in "${mods[@]}"; do
    case "${mod}" in
      shellopts | history | theme | banner | prompt | system | files | nav | search | git | pkg | net | tools) ;;
      *) return 1 ;;
    esac
    [[ ! -v "seen[${mod}]" ]] || return 1
    seen["${mod}"]=1
  done
}

# Purpose: Validate one config value strictly against its key contract.
# In: key, literal value; Out: none; Status: 0 valid, 1 invalid. Globals: none; Prereqs: none; Effects: none.
_config_validate_value() {
  local key="$1" val="$2"
  case "${key}" in
    EDITOR) [[ "${val}" =~ ^[A-Za-z0-9._/-]+$ ]] ;;
    BANNER) [[ "${val}" == 'true' || "${val}" == 'false' ]] ;;
    BANNER_LOGO) (( ${#val} <= 64 )) && [[ ! "${val}" =~ [[:cntrl:]] ]] ;;
    BANNER_MESSAGE) (( ${#val} <= 120 )) && [[ ! "${val}" =~ [[:cntrl:]] ]] ;;
    BANNER_FONT) [[ "${val}" =~ ^[A-Za-z0-9._-]+$ ]] ;;
    PROMPT_STYLE) [[ "${val}" == 'twoline_color' || "${val}" == 'twoline' || "${val}" == 'distro' ]] ;;
    THEME) [[ "${val}" == 'mono' || "${val}" == 'green' || "${val}" == 'ocean' || "${val}" == 0 ]] ;;
    MODULES_ENABLED) _config_validate_modules "${val}" ;;
    *) return 1 ;;
  esac
}

# Purpose: Parse and atomically apply a config.conf file without executing it.
# In: file path, optional --optional; Out: stderr on error; Status: 0 ok, 1 fail-closed.
# Globals: reads _CONFIG_DEFAULTS, writes CONFIG_VALUES; Prereqs: none; Effects: none.
config_load() {
  local file="${1:-}" optional="${2:-}" raw='' line='' key='' val='' line_no=0
  local -A staged=() seen=()
  [[ -n "${file}" ]] || _config_fail 'missing config path' || return 1
  if [[ ! -e "${file}" && ! -L "${file}" ]]; then
    [[ "${optional}" == '--optional' ]] && return 0
    _config_fail "missing file: ${file}"
    return 1
  fi
  [[ -f "${file}" && -r "${file}" ]] || _config_fail "unreadable file: ${file}" || return 1
  if IFS= read -r -d '' raw <"${file}"; then
    _config_fail "${file}: NUL byte rejected"
    return 1
  fi
  if [[ "${raw}" == $'\xef\xbb\xbf'* || "${raw}" == *$'\r'* ]]; then
    _config_fail "${file}: BOM or CR rejected"
    return 1
  fi
  while IFS= read -r line || [[ -n "${line}" ]]; do
    line_no=$(( line_no + 1 ))
    [[ -z "${line}" || "${line}" == '#'* ]] && continue
    [[ "${line}" == *'='* ]] || _config_fail "${file}:${line_no}: expected KEY=value" || return 1
    key="${line%%=*}"
    val="${line#*=}"
    [[ "${key}" =~ ^[A-Z][A-Z0-9_]*$ && -v "_CONFIG_DEFAULTS[${key}]" ]] \
      || _config_fail "${file}:${line_no}: unknown key ${key}" \
      || return 1
    [[ ! -v "seen[${key}]" ]] || _config_fail "${file}:${line_no}: duplicate key ${key}" || return 1
    _config_validate_value "${key}" "${val}" \
      || _config_fail "${file}:${line_no}: invalid value for ${key}" \
      || return 1
    seen["${key}"]=1
    staged["${key}"]="${val}"
  done <"${file}"
  for key in "${!staged[@]}"; do
    CONFIG_VALUES["${key}"]="${staged["${key}"]}"
  done
}
