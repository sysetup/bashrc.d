#!/bin/bash
# git.sh - Version 1.0.0
# Created: 2026-12-19
# Provides thin interactive Git shortcut functions and conditional lazygit binding.
#
# Usage:
#   Sourced by loader.sh when git is listed in MODULES_ENABLED.
#
# Features:
#   - Preserves gs, gl, gb, gco, gr, gd, ga, gaa, gc, and gac as thin Bash functions
#   - Enforces single non-option ref validation in gco and -- path guarding in ga
#   - Exposes lg conditionally when lazygit is available
#
# Author: Carlos HRG
# Role: Software Developer
# Organization: SYSETUP.COM
# License: MIT

# Purpose: Show Git working-tree status. In: args; Out: stdout; Status: git exit.
# Globals: none; Prereqs: git; Effects: none.
gs() {
  git 'status' "$@"
}

# Purpose: Show concise one-line Git commit log. In: args; Out: stdout; Status: git exit.
# Globals: none; Prereqs: git; Effects: none.
gl() {
  git 'log' --oneline "$@"
}

# Purpose: Create and switch to a new Git branch. In: args; Out: stdout/stderr; Status: git exit.
# Globals: none; Prereqs: git; Effects: creates branch.
gb() {
  git 'checkout' -b "$@"
}

# Purpose: Check out a single validated non-option Git ref.
# In: ref or -h/--help; Out: usage or stderr; Status: 0 help/ok, 2 invalid args, git exit. Globals: none; Prereqs: git; Effects: updates HEAD.
gco() {
  if (( $# == 0 )) || { (( $# == 1 )) && [[ "$1" == -h || "$1" == --help ]]; }; then
    printf 'Usage: gco <commit|branch|tag>\n'
    return 0
  fi
  if (( $# != 1 )) || [[ "$1" == -* ]]; then
    printf 'gco: expected one non-option Git ref\n' >&2
    return 2
  fi
  git 'checkout' "$1"
}

# Purpose: Restore working-tree or staged files via git restore. In: args; Out: stdout/stderr; Status: git exit.
# Globals: none; Prereqs: git; Effects: restores paths.
gr() {
  git 'restore' "$@"
}

# Purpose: Show Git diffs. In: args; Out: stdout; Status: git exit.
# Globals: none; Prereqs: git; Effects: none.
gd() {
  git 'diff' "$@"
}

# Purpose: Stage current directory when no args given, else stage explicit paths safely.
# In: optional paths; Out: stdout/stderr; Status: git exit. Globals: none; Prereqs: git; Effects: updates index.
ga() {
  if (( $# == 0 )); then
    git 'add' '.'
  else
    git 'add' -- "$@"
  fi
}

# Purpose: Stage all changes across the repository. In: args; Out: stdout/stderr; Status: git exit.
# Globals: none; Prereqs: git; Effects: updates index.
gaa() {
  git 'add' --all "$@"
}

# Purpose: Commit staged changes with message arguments. In: message or -h/--help; Out: usage/git; Status: 0 help, git exit.
# Globals: none; Prereqs: git; Effects: creates Git commit.
gc() {
  if (( $# == 0 )) || [[ "$1" == -h || "$1" == --help ]]; then
    printf 'Usage: gc <message>\n'
    return 0
  fi
  git 'commit' -m "$*"
}

# Purpose: Stage current directory and commit with message arguments. In: message or -h/--help; Out: usage/git; Status: 0 help, git exit.
# Globals: none; Prereqs: git; Effects: stages files and creates Git commit.
gac() {
  if (( $# == 0 )) || [[ "$1" == -h || "$1" == --help ]]; then
    printf 'Usage: gac <message>\n'
    return 0
  fi
  git 'add' '.' && git 'commit' -m "$*"
}

if command -v 'lazygit' >/dev/null 2>&1; then
  # Purpose: Launch lazygit interactive terminal client. In: args; Out: TUI; Status: lazygit exit.
  # Globals: none; Prereqs: lazygit; Effects: runs lazygit.
  lg() {
    lazygit "$@"
  }
fi
