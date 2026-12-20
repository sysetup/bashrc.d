#!/bin/bash
# nav.sh - Version 1.0.0
# Created: 2026-12-19
# Integrates zoxide navigation (z, zi) via mtime-keyed cached shell initialization.
#
# Usage:
#   Sourced by loader.sh when nav is listed in MODULES_ENABLED.
#
# Features:
#   - Caches zoxide init bash via cache_ensure_hook and sources at top-level scope
#   - Degrades silently when zoxide is absent from PATH
#
# Author: Carlos HRG
# Role: Software Developer
# Organization: SYSETUP.COM
# License: MIT

if command -v 'zoxide' >/dev/null 2>&1 && declare -F 'cache_ensure_hook' >/dev/null 2>&1; then
  _nav_bin="$(command -v 'zoxide')" || _nav_bin=''
  _nav_cache=''
  if [[ -n "${_nav_bin}" ]] && cache_ensure_hook 'zoxide' "${_nav_bin}" '_nav_cache' 'zoxide' 'init' 'bash'; then
    builtin 'source' "${_nav_cache}"
  fi
  unset -v _nav_bin _nav_cache
fi
