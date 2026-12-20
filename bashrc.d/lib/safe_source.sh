#!/bin/bash
# safe_source.sh - Version 1.0.0
# Created: 2026-12-19
# Runtime file-trust verifier enforcing regular-file, non-symlink, ownership,
# and non-group/world-writable checks before sourcing interactive Bash files.
#
# Usage:
#   builtin 'source' "${HOME}/.bashrc.d/lib/safe_source.sh"
#
# Features:
#   - Rejects symlinks, non-regular files, wrong owners, and mode & 022 != 0
#   - Supports single-fork batch stat mode preloading for fast shell startup
#   - Verifies strict ancestor ownership and safe mode inside an allowed root
#
# Author: Carlos HRG
# Role: Software Developer
# Organization: SYSETUP.COM
# License: MIT

# Configuration
# Runtime mode cache populated optionally by loader.sh and cleared after load.
declare -g -A _SAFE_SOURCE_MODES=()

# Purpose: Preload octal modes for candidate paths via one stat call.
# In: paths; Out: none; Status: 0. Globals: writes _SAFE_SOURCE_MODES; Prereqs: stat; Effects: none.
safe_source_preload_modes() {
  local path entry mode out=''
  local -a existing=()
  for path in "$@"; do
    [[ -n "${path}" && -e "${path}" && ! -L "${path}" ]] && existing+=("${path}")
  done
  (( ${#existing[@]} > 0 )) || return 0
  out="$(stat -c '%a:%n' -- "${existing[@]}" 2>/dev/null)" || return 0
  while IFS= read -r entry; do
    mode="${entry%%:*}"
    path="${entry#*:}"
    [[ -n "${path}" && "${mode}" =~ ^[0-7]{3,4}$ ]] && _SAFE_SOURCE_MODES["${path}"]="${mode}"
  done <<<"${out}"
  return 0
}

# Purpose: Clear preloaded file-mode cache after loader completion.
# In: none; Out: none; Status: 0. Globals: clears _SAFE_SOURCE_MODES; Prereqs: none; Effects: none.
safe_source_clear_cache() {
  _SAFE_SOURCE_MODES=()
}

# Purpose: Verify octal mode has neither group-write nor world-write bits.
# In: octal mode string; Out: none; Status: 0 safe, 1 unsafe. Globals: none; Prereqs: none; Effects: none.
_safe_source_mode_ok() {
  local mode="$1" perm_g perm_o
  [[ "${mode}" =~ ^[0-7]{3,4}$ ]] || return 1
  perm_g="${mode: -2:1}"
  perm_o="${mode: -1:1}"
  (( (perm_g & 2) == 0 && (perm_o & 2) == 0 ))
}

# Purpose: Fetch octal mode from preload cache or stat.
# In: path, out_var; Out: none; Status: 0 ok, 1 stat failed. Globals: reads _SAFE_SOURCE_MODES; Prereqs: stat; Effects: sets out_var.
_safe_source_get_mode() {
  local _ss_path="$1" _ss_out="$2" _ss_val=''
  if [[ -v "_SAFE_SOURCE_MODES[${_ss_path}]" ]]; then
    _ss_val="${_SAFE_SOURCE_MODES["${_ss_path}"]}"
  else
    _ss_val="$(stat -c '%a' -- "${_ss_path}" 2>/dev/null)" || return 1
  fi
  printf -v "${_ss_out}" '%s' "${_ss_val}"
}

# Purpose: Verify target path stays inside owned non-symlink safe-mode root.
# In: file path, allowed_root; Out: none; Status: 0 contained, 1 rejected. Globals: reads _SAFE_SOURCE_MODES; Prereqs: stat; Effects: none.
_safe_source_within_root() {
  local file="$1" root="${2%/}" dir mode=''
  [[ -n "${root}" && -d "${root}" && ! -L "${root}" && -O "${root}" ]] || return 1
  _safe_source_get_mode "${root}" 'mode' && _safe_source_mode_ok "${mode}" || return 1
  [[ "${file}" == "${root}/"* && "${file}" != *'/../'* && "${file}" != *'/..' ]] || return 1
  dir="${file%/*}"
  while [[ "${dir}" != "${root}" ]]; do
    [[ -d "${dir}" && ! -L "${dir}" && -O "${dir}" ]] || return 1
    _safe_source_get_mode "${dir}" 'mode' && _safe_source_mode_ok "${mode}" || return 1
    dir="${dir%/*}"
  done
}

# Purpose: Emit standardized stderr warning and return 1 for rejected path.
# In: file path, reason; Out: stderr; Status: 1. Globals: none; Prereqs: none; Effects: none.
_safe_source_reject() {
  printf 'bashrc.d: skipped unsafe file: %s (%s)\n' "$1" "$2" >&2
  return 1
}

# Purpose: Validate user-owned file before sourcing into interactive shell.
# In: file path, optional allowed_root; Out: stderr on reject; Status: 0 safe, 1 reject.
# Globals: reads _SAFE_SOURCE_MODES; Prereqs: stat if uncached; Effects: none.
safe_source_check() {
  local file="${1:-}" root="${2:-}" mode=''
  [[ -n "${file}" ]] || _safe_source_reject '' 'empty path' || return 1
  [[ ! -L "${file}" ]] || _safe_source_reject "${file}" 'symlink forbidden' || return 1
  [[ -f "${file}" ]] || _safe_source_reject "${file}" 'not a regular file' || return 1
  [[ -r "${file}" ]] || _safe_source_reject "${file}" 'unreadable' || return 1
  [[ -O "${file}" ]] || _safe_source_reject "${file}" 'not owned by active user' || return 1
  if [[ -n "${root}" ]]; then
    _safe_source_within_root "${file}" "${root}" || _safe_source_reject "${file}" 'outside allowed root' || return 1
  fi
  _safe_source_get_mode "${file}" 'mode' || _safe_source_reject "${file}" 'stat failed' || return 1
  _safe_source_mode_ok "${mode}" || _safe_source_reject "${file}" "unsafe mode ${mode}" || return 1
}

# Purpose: Validate readable system script is regular and not group/world-writable.
# In: system file path; Out: stderr on unsafe mode; Status: 0 safe, 1 skip/reject.
# Globals: reads _SAFE_SOURCE_MODES; Prereqs: stat if uncached; Effects: none.
safe_source_check_system() {
  local file="${1:-}" mode=''
  [[ -n "${file}" && -f "${file}" && -r "${file}" ]] || return 1
  _safe_source_get_mode "${file}" 'mode' || return 1
  _safe_source_mode_ok "${mode}" || _safe_source_reject "${file}" "unsafe system mode ${mode}" || return 1
}
