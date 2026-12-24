#!/bin/bash
# completion.sh - Version 1.0.0
# Created: 2026-12-22
# Loads system bash-completion idempotently after safe-source verification.
#
# Usage:
#   Sourced by loader.sh when completion is listed in MODULES_ENABLED.
#
# Features:
#   - Sources /usr/share/bash-completion/bash_completion or /etc/bash_completion
#   - Skips loading when already active or when POSIX mode is enabled
#   - Preserves caller IFS state across system completion sourcing
#
# Author: Carlos HRG
# Role: Software Developer
# Organization: SYSETUP.COM
# License: MIT

if [[ -z "${BASH_COMPLETION_VERSINFO:-}" ]] && ! shopt -oq posix && declare -F 'safe_source_check_system' >/dev/null 2>&1; then
  _completion_ifs_set='false'
  _completion_old_ifs=''
  if [[ -v IFS ]]; then
    _completion_ifs_set='true'
    _completion_old_ifs="${IFS}"
  fi
  IFS=$' \t\n'
  if safe_source_check_system /usr/share/bash-completion/bash_completion; then
    builtin 'source' /usr/share/bash-completion/bash_completion
  elif safe_source_check_system /etc/bash_completion; then
    builtin 'source' /etc/bash_completion
  fi
  if [[ "${_completion_ifs_set}" == 'true' ]]; then
    IFS="${_completion_old_ifs}"
  else
    unset -v IFS
  fi
  unset -v _completion_ifs_set _completion_old_ifs
fi
