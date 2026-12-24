#!/bin/bash
# history.sh - Version 1.0.0
# Created: 2026-12-19
# Configures interactive Bash history append mode, controls, size, and timestamps.
#
# Usage:
#   Sourced by loader.sh when history is listed in MODULES_ENABLED.
#
# Features:
#   - Enables histappend with ignoreboth control to omit space-prefixed commands
#   - Sets HISTSIZE, HISTFILESIZE, and ISO-8601 HISTTIMEFORMAT defaults
#
# Author: Carlos HRG
# Role: Software Developer
# Organization: SYSETUP.COM
# License: MIT

# Purpose: Configure interactive shell history options and sizes.
# In: none; Out: none; Status: 0. Globals: sets HISTCONTROL, HISTSIZE, HISTFILESIZE, HISTTIMEFORMAT; Prereqs: none; Effects: enables histappend.
history_apply() {
  shopt -s histappend
  HISTCONTROL='ignoreboth'
  HISTSIZE=10000
  HISTFILESIZE=20000
  HISTTIMEFORMAT='%F %T '
  history -a 2>/dev/null || true
  history -n 2>/dev/null || true
}

history_apply
