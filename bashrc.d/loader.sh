#!/bin/bash
# loader.sh - Version 1.0.0
# Created: 2026-12-19
# Single interactive entrypoint for .bashrc.d v4 orchestrating trust checks,
# non-executing config parsing, core modules, managed.d, and custom.d.
#
# Usage:
#   . "${HOME}/.bashrc.d/loader.sh"
#
# Features:
#   - Exits silently with status 0 on non-interactive shells and re-entrant calls
#   - Enforces file-trust verification and deterministic MODULES_ENABLED loading
#   - Supports idempotent re-sourcing while preserving caller shell state
#
# Author: Carlos HRG
# Role: Software Developer
# Organization: SYSETUP.COM
# License: MIT

case "$-" in
  *i*) ;;
  *) return 0 ;;
esac
[[ -z "${_BASHRC_D_LOADING:-}" ]] || return 0
_BASHRC_D_LOADING=1

_bashrc_d_src="${BASH_SOURCE[0]}"
_bashrc_d_dir="${_bashrc_d_src%/*}"
[[ "${_bashrc_d_dir}" == "${_bashrc_d_src}" ]] && _bashrc_d_dir='.'
_bashrc_d_root="$(cd -- "${_bashrc_d_dir}" 2>/dev/null && pwd -P)" || _bashrc_d_root=''
_bashrc_d_safe="${_bashrc_d_root}/lib/safe_source.sh"
_bashrc_d_ok='false'

if [[ -n "${_bashrc_d_root}" && -d "${_bashrc_d_root}" && ! -L "${_bashrc_d_root}" && -O "${_bashrc_d_root}" ]] \
  && [[ -d "${_bashrc_d_root}/lib" && ! -L "${_bashrc_d_root}/lib" && -O "${_bashrc_d_root}/lib" ]] \
  && [[ -f "${_bashrc_d_safe}" && ! -L "${_bashrc_d_safe}" && -r "${_bashrc_d_safe}" && -O "${_bashrc_d_safe}" ]]; then
  _bashrc_d_mode="$(stat -c '%a' -- "${_bashrc_d_root}" "${_bashrc_d_root}/lib" "${_bashrc_d_safe}" 2>/dev/null)" || _bashrc_d_mode=''
  _bashrc_d_ok='true'
  _bashrc_d_mods=0
  while IFS= read -r _bashrc_d_mod; do
    _bashrc_d_mods=$(( _bashrc_d_mods + 1 ))
    if [[ ! "${_bashrc_d_mod}" =~ ^[0-7]{3,4}$ ]] \
      || (( (${_bashrc_d_mod: -2:1} & 2) != 0 || (${_bashrc_d_mod: -1:1} & 2) != 0 )); then
      _bashrc_d_ok='false'
      break
    fi
  done <<<"${_bashrc_d_mode}"
  (( _bashrc_d_mods == 3 )) || _bashrc_d_ok='false'
fi

if [[ "${_bashrc_d_ok}" == 'true' ]]; then
  builtin 'source' "${_bashrc_d_safe}"
  if [[ -n "${XDG_CACHE_HOME:-}" && "${XDG_CACHE_HOME}" == /* ]]; then
    _bashrc_d_cache="${XDG_CACHE_HOME%/}/bashrc.d"
  elif [[ -n "${HOME:-}" && "${HOME}" == /* ]]; then
    _bashrc_d_cache="${HOME%/}/.cache/bashrc.d"
  else
    _bashrc_d_cache=''
  fi
  safe_source_preload_modes \
    "${_bashrc_d_root}" \
    "${_bashrc_d_root}/lib" \
    "${_bashrc_d_root}/modules" \
    "${_bashrc_d_root}/managed.d" \
    "${_bashrc_d_root}/custom.d" \
    "${_bashrc_d_root}/config.conf" \
    "${_bashrc_d_root}/lib/config.sh" \
    "${_bashrc_d_root}/lib/cache.sh" \
    "${_bashrc_d_root}/modules"/*.sh \
    "${_bashrc_d_root}/managed.d"/*.sh \
    "${_bashrc_d_root}/custom.d"/*.sh \
    "${_bashrc_d_cache}" \
    "${_bashrc_d_cache:+${_bashrc_d_cache}/zoxide.sh}" \
    "${_bashrc_d_cache:+${_bashrc_d_cache}/direnv.sh}" \
    /usr/share/bash-completion/bash_completion \
    /etc/bash_completion \
    /usr/share/doc/fzf/examples/key-bindings.bash \
    /usr/share/doc/fzf/examples/completion.bash

  if safe_source_check "${_bashrc_d_root}/lib/config.sh" "${_bashrc_d_root}"; then
    builtin 'source' "${_bashrc_d_root}/lib/config.sh"
    if safe_source_check "${_bashrc_d_root}/lib/cache.sh" "${_bashrc_d_root}"; then
      builtin 'source' "${_bashrc_d_root}/lib/cache.sh"
    fi
    config_reset
    _bashrc_d_conf="${_bashrc_d_root}/config.conf"
    if [[ -e "${_bashrc_d_conf}" || -L "${_bashrc_d_conf}" ]]; then
      if safe_source_check "${_bashrc_d_conf}" "${_bashrc_d_root}"; then
        config_load "${_bashrc_d_conf}" || true
      fi
    fi
    _bashrc_d_mods=''
    config_get 'MODULES_ENABLED' '_bashrc_d_mods'
    if [[ -n "${_bashrc_d_mods}" ]]; then
      IFS=',' read -r -a _bashrc_d_mod_list <<<"${_bashrc_d_mods}"
      for _bashrc_d_mod in "${_bashrc_d_mod_list[@]}"; do
        _bashrc_d_file="${_bashrc_d_root}/modules/${_bashrc_d_mod}.sh"
        if [[ -z "${_bashrc_d_mod}" ]] || [[ ! -e "${_bashrc_d_file}" && ! -L "${_bashrc_d_file}" ]]; then
          continue
        fi
        if safe_source_check "${_bashrc_d_file}" "${_bashrc_d_root}"; then
          builtin 'source' "${_bashrc_d_file}"
        fi
      done
    fi
    for _bashrc_d_dir in "${_bashrc_d_root}/managed.d" "${_bashrc_d_root}/custom.d"; do
      if [[ -L "${_bashrc_d_dir}" ]]; then
        printf 'bashrc.d: skipped unsafe dir: %s (symlink forbidden)\n' "${_bashrc_d_dir}" >&2
        continue
      fi
      [[ -d "${_bashrc_d_dir}" && -O "${_bashrc_d_dir}" ]] || continue
      for _bashrc_d_file in "${_bashrc_d_dir}"/*.sh; do
        [[ -e "${_bashrc_d_file}" || -L "${_bashrc_d_file}" ]] || continue
        safe_source_check "${_bashrc_d_file}" "${_bashrc_d_root}" && builtin 'source' "${_bashrc_d_file}"
      done
    done
  fi
  safe_source_clear_cache
elif [[ -n "${_bashrc_d_root}" ]]; then
  printf 'bashrc.d: skipped unsafe loader library: %s\n' "${_bashrc_d_safe}" >&2
fi

unset -v _BASHRC_D_LOADING _bashrc_d_src _bashrc_d_dir _bashrc_d_root \
  _bashrc_d_safe _bashrc_d_ok _bashrc_d_mode _bashrc_d_conf _bashrc_d_cache \
  _bashrc_d_mods _bashrc_d_mod_list _bashrc_d_mod _bashrc_d_file
return 0
