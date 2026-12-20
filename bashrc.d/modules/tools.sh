#!/bin/bash
# tools.sh - Version 1.0.0
# Created: 2026-12-19
# Integrates bash-completion, cached direnv, lazy nvm/thefuck, and Debian tldr normalization.
#
# Usage:
#   Sourced by loader.sh when tools is listed in MODULES_ENABLED.
#
# Features:
#   - Sources system bash-completion idempotently after safe_source_check_system verification
#   - Caches direnv hook bash at top-level and lazy-loads nvm and thefuck without eval
#   - Normalizes Debian tealdeer binary to tldr when tldr is absent
#
# Author: Carlos HRG
# Role: Software Developer
# Organization: SYSETUP.COM
# License: MIT

_tools_nvm_dir="${NVM_DIR:-${HOME}/.nvm}"
if [[ -s "${_tools_nvm_dir}/nvm.sh" ]] && ! type -t 'nvm' >/dev/null 2>&1; then
  # Purpose: Lazy-load nvm after trust check and invoke it with original arguments.
  # In: nvm args; Out: nvm stdout/stderr; Status: nvm exit or 1 on load/trust failure.
  # Globals: reads/exports NVM_DIR, reads HOME; Prereqs: safe_source_check, nvm.sh; Effects: replaces stub with nvm.
  nvm() {
    local _nvm_dir="${NVM_DIR:-${HOME}/.nvm}" _nvm_script=''
    unset -f nvm
    _nvm_script="${_nvm_dir}/nvm.sh"
    if ! declare -F 'safe_source_check' >/dev/null 2>&1 || ! safe_source_check "${_nvm_script}" "${_nvm_dir}"; then
      return 1
    fi
    NVM_DIR="${_nvm_dir}"
    export NVM_DIR
    builtin 'source' "${_nvm_script}"
    if declare -F 'nvm' >/dev/null 2>&1; then
      nvm "$@"
    else
      printf 'nvm: failed to load: %s\n' "${_nvm_script}" >&2
      return 1
    fi
  }
fi
unset -v _tools_nvm_dir

if command -v 'thefuck' >/dev/null 2>&1 && ! type -t 'fuck' >/dev/null 2>&1; then
  # Purpose: Lazy-load cached thefuck shell function without eval and invoke it.
  # In: fuck args; Out: thefuck output; Status: fuck exit, 1 cache/load fail, 127 missing binary.
  # Globals: none; Prereqs: thefuck, cache_ensure_hook; Effects: caches hook and replaces stub with fuck.
  fuck() {
    local _fuck_bin='' _fuck_cache=''
    unset -f fuck
    _fuck_bin="$(command -v 'thefuck' 2>/dev/null)" || return 127
    if ! declare -F 'cache_ensure_hook' >/dev/null 2>&1; then
      return 1
    fi
    if ! cache_ensure_hook 'thefuck' "${_fuck_bin}" '_fuck_cache' 'thefuck' --alias; then
      return 1
    fi
    builtin 'source' "${_fuck_cache}"
    unset -v _fuck_bin _fuck_cache
    if declare -F 'fuck' >/dev/null 2>&1; then
      fuck "$@"
    else
      return 1
    fi
  }
fi

if ! command -v 'tldr' >/dev/null 2>&1 && command -v 'tealdeer' >/dev/null 2>&1; then
  # Purpose: Normalize Debian tealdeer binary to tldr.
  # In: tealdeer args; Out: stdout; Status: tealdeer exit. Globals: none; Prereqs: tealdeer; Effects: none.
  tldr() {
    tealdeer "$@"
  }
fi

if [[ -z "${BASH_COMPLETION_VERSINFO:-}" ]] && ! shopt -oq posix && declare -F 'safe_source_check_system' >/dev/null 2>&1; then
  _tools_ifs_set='false'
  _tools_old_ifs=''
  if [[ -v IFS ]]; then
    _tools_ifs_set='true'
    _tools_old_ifs="${IFS}"
  fi
  IFS=$' \t\n'
  if safe_source_check_system /usr/share/bash-completion/bash_completion; then
    builtin 'source' /usr/share/bash-completion/bash_completion
  elif safe_source_check_system /etc/bash_completion; then
    builtin 'source' /etc/bash_completion
  fi
  if [[ "${_tools_ifs_set}" == 'true' ]]; then
    IFS="${_tools_old_ifs}"
  else
    unset -v IFS
  fi
  unset -v _tools_ifs_set _tools_old_ifs
fi

if command -v 'direnv' >/dev/null 2>&1 && declare -F 'cache_ensure_hook' >/dev/null 2>&1; then
  _tools_bin="$(command -v 'direnv')" || _tools_bin=''
  _tools_cache=''
  if [[ -n "${_tools_bin}" ]] && cache_ensure_hook 'direnv' "${_tools_bin}" '_tools_cache' 'direnv' 'hook' 'bash'; then
    builtin 'source' "${_tools_cache}"
  fi
  unset -v _tools_bin _tools_cache
fi
