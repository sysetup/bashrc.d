#!/bin/bash
# pkg.sh - Version 1.0.0
# Created: 2026-12-19
# Provides guarded Debian APT shortcut functions for updates, search, and installation.
#
# Usage:
#   Sourced by loader.sh when pkg is listed in MODULES_ENABLED.
#
# Features:
#   - Requires explicit --run confirmation before running sudo apt update/full-upgrade
#   - Guards apt-cache search (as) and apt install (ai) against option injection
#
# Author: Carlos HRG
# Role: Software Developer
# Organization: SYSETUP.COM
# License: MIT

# Purpose: Run apt update and full-upgrade only with explicit --run confirmation.
# In: --run or -h/--help; Out: usage or apt output; Status: 0 help/ok, 2 invalid args, apt exit.
# Globals: none; Prereqs: sudo, apt; Effects: updates package index and upgrades packages.
u() {
  if (( $# == 0 )) || { (( $# == 1 )) && [[ "$1" == -h || "$1" == --help ]]; }; then
    printf 'Usage: u --run\n'
    return 0
  fi
  if (( $# != 1 )) || [[ "$1" != --run ]]; then
    printf 'u: expected --run\n' >&2
    return 2
  fi
  sudo 'apt' 'update' && sudo 'apt' 'full-upgrade'
}

# Purpose: Search APT package metadata with leading-option rejection.
# In: pattern terms or -h/--help; Out: search results or usage/stderr; Status: 0 help, 2 option arg, apt-cache exit.
# Globals: none; Prereqs: apt-cache; Effects: none.
as() {
  if (( $# == 0 )) || [[ "$1" == -h || "$1" == --help ]]; then
    printf 'Usage: as <pattern...>\n'
    return 0
  fi
  if [[ "$1" == -* ]]; then
    printf 'as: options are not supported; use apt-cache directly\n' >&2
    return 2
  fi
  apt-cache 'search' -- "$@"
}

# Purpose: Install APT packages after rejecting any option-like arguments.
# In: package names or -h/--help; Out: usage or apt output/stderr; Status: 0 help, 2 option arg, apt exit.
# Globals: none; Prereqs: apt; Effects: installs packages when permitted.
ai() {
  local pkg=''
  if (( $# == 0 )) || [[ "$1" == -h || "$1" == --help ]]; then
    printf 'Usage: ai <package...>\n'
    return 0
  fi
  for pkg in "$@"; do
    if [[ "${pkg}" == -* ]]; then
      printf 'ai: options are not supported; use apt directly\n' >&2
      return 2
    fi
  done
  apt 'install' -- "$@"
}
