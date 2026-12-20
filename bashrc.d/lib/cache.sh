#!/bin/bash
# cache.sh - Version 1.0.0
# Created: 2026-12-19
# Regenerable init-hook cache storing syntax-checked tool initialization scripts
# under $XDG_CACHE_HOME/bashrc.d keyed by binary path, mtime, and size.
#
# Usage:
#   builtin 'source' "${HOME}/.bashrc.d/lib/cache.sh"
#
# Features:
#   - Enforces XDG_CACHE_HOME absolute-path validation with $HOME/.cache fallback
#   - Invalidates cached hooks automatically when binary path, mtime, or size changes
#   - Writes mode-0600 files atomically after bash -n syntax verification
#
# Author: Carlos HRG
# Role: Software Developer
# Organization: SYSETUP.COM
# License: MIT

# Purpose: Resolve bashrc.d cache directory per SC-006 XDG rules.
# In: out_var; Out: none; Status: 0 ok, 1 missing HOME. Globals: reads XDG_CACHE_HOME, HOME; Prereqs: none; Effects: sets out_var.
cache_dir() {
  local _cache_out="$1" _cache_base=''
  if [[ -n "${XDG_CACHE_HOME:-}" && "${XDG_CACHE_HOME}" == /* ]]; then
    _cache_base="${XDG_CACHE_HOME%/}"
  elif [[ -n "${HOME:-}" && "${HOME}" == /* ]]; then
    _cache_base="${HOME%/}/.cache"
  else
    return 1
  fi
  printf -v "${_cache_out}" '%s' "${_cache_base}/bashrc.d"
}

# Purpose: Ensure cache directory exists as an owned mode-0700 non-symlink dir.
# In: dir path; Out: stderr on unsafe dir; Status: 0 ok, 1 fail-closed.
# Globals: none; Prereqs: mkdir, chmod, stat; Effects: may create mode-0700 dir.
cache_ensure_dir() {
  local dir="$1" mode='' perm_g perm_o
  if [[ ! -e "${dir}" && ! -L "${dir}" ]]; then
    if ! (
      umask 077
      mkdir -p -- "${dir}"
    ); then
      return 1
    fi
    chmod '0700' -- "${dir}" || return 1
  fi
  if [[ -L "${dir}" || ! -d "${dir}" || ! -O "${dir}" ]]; then
    printf 'bashrc.d: unsafe cache dir: %s\n' "${dir}" >&2
    return 1
  fi
  if declare -F '_safe_source_get_mode' >/dev/null 2>&1; then
    _safe_source_get_mode "${dir}" 'mode' || return 1
  else
    mode="$(stat -c '%a' -- "${dir}" 2>/dev/null)" || return 1
  fi
  [[ "${mode}" =~ ^[0-7]{3,4}$ ]] || return 1
  perm_g="${mode: -2:1}"
  perm_o="${mode: -1:1}"
  if (( perm_g != 0 || perm_o != 0 )); then
    printf 'bashrc.d: cache dir must be owner-only: %s (%s)\n' "${dir}" "${mode}" >&2
    return 1
  fi
}

# Purpose: Ensure fresh syntax-checked cached hook file for a binary command.
# In: name, bin_path, out_file_var, gen_cmd...; Out: stderr on reject; Status: 0 ok, 1 fail.
# Globals: reads XDG_CACHE_HOME, HOME; Prereqs: stat, mktemp, bash, mv, safe_source_check; Effects: writes cache file.
cache_ensure_hook() {
  local _ch_name="$1" _ch_bin="$2" _ch_out="$3"
  shift 3
  local _ch_dir='' _ch_file='' _ch_meta='' _ch_key='' _ch_line='' _ch_tmp=''
  [[ "${_ch_name}" =~ ^[a-z][a-z0-9_]*$ && -n "${_ch_bin}" && -e "${_ch_bin}" ]] || return 1
  (( $# > 0 )) || return 1
  cache_dir '_ch_dir' || return 1
  cache_ensure_dir "${_ch_dir}" || return 1
  _ch_meta="$(stat -L -c '%Y:%s' -- "${_ch_bin}" 2>/dev/null)" || return 1
  _ch_key="${_ch_bin}:${_ch_meta}"
  _ch_file="${_ch_dir}/${_ch_name}.sh"
  if [[ -L "${_ch_file}" || -f "${_ch_file}" ]]; then
    safe_source_check "${_ch_file}" "${_ch_dir}" || return 1
    IFS= read -r _ch_line <"${_ch_file}" || _ch_line=''
    if [[ "${_ch_line}" == "# cache-key: ${_ch_key}" ]]; then
      printf -v "${_ch_out}" '%s' "${_ch_file}"
      return 0
    fi
  fi
  _ch_tmp="$(mktemp -- "${_ch_dir}/.${_ch_name}.XXXXXX" 2>/dev/null)" || return 1
  if ! chmod '0600' -- "${_ch_tmp}" 2>/dev/null \
    || ! {
      printf '# cache-key: %s\n' "${_ch_key}"
      "$@" 2>/dev/null
    } >"${_ch_tmp}" \
    || ! bash --noprofile --norc -n "${_ch_tmp}" 2>/dev/null \
    || ! mv -f -- "${_ch_tmp}" "${_ch_file}" 2>/dev/null; then
    rm -f -- "${_ch_tmp}"
    return 1
  fi
  printf -v "${_ch_out}" '%s' "${_ch_file}"
}
