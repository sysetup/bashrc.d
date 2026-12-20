#!/bin/bash
# files.sh - Version 1.0.0
# Created: 2026-12-19
# Provides file listing views, safe LS_COLORS loading, bat normalization, and trash/dfh helpers.
#
# Usage:
#   Sourced by loader.sh when files is listed in MODULES_ENABLED.
#
# Features:
#   - Initializes LS_COLORS via dircolors -b using pure Bash parameter expansion
#   - Prefers eza for listing/tree views with GNU ls and tree fallbacks, keeping lmax/lsafe on GNU ls
#   - Normalizes Debian batcat to bat and provides trash and conditional dfh helpers
#
# Author: Carlos HRG
# Role: Software Developer
# Organization: SYSETUP.COM
# License: MIT

# Purpose: Initialize LS_COLORS from dircolors without eval when unset.
# In: none; Out: none; Status: 0. Globals: reads/exports LS_COLORS, reads HOME; Prereqs: optional dircolors; Effects: exports LS_COLORS.
_files_init_ls_colors() {
  local raw='' line='' val=''
  if [[ -n "${LS_COLORS:-}" ]] || ! command -v 'dircolors' >/dev/null 2>&1; then
    return 0
  fi
  if [[ -f "${HOME}/.dircolors" && -r "${HOME}/.dircolors" ]]; then
    raw="$(dircolors -b -- "${HOME}/.dircolors" 2>/dev/null)" || raw=''
  else
    raw="$(dircolors -b 2>/dev/null)" || raw=''
  fi
  while IFS= read -r line; do
    if [[ "${line}" == "LS_COLORS='"*"';" ]]; then
      val="${line#"LS_COLORS='"}"
      LS_COLORS="${val%"';"}"
      export LS_COLORS
      break
    fi
  done <<<"${raw}"
}

# Purpose: Run GNU ls with standard interactive flags.
# In: ls args; Out: stdout; Status: ls exit. Globals: none; Prereqs: ls; Effects: none.
_files_ls_gnu() {
  command 'ls' --color=auto --hyperlink=auto --group-directories-first --indicator-style=classify "$@"
}

# Purpose: Dispatch named listing view to eza when available or GNU ls fallback.
# In: view kind, listing args; Out: stdout; Status: eza/ls exit. Globals: none; Prereqs: eza or ls; Effects: none.
_files_view() {
  local kind="$1"
  shift
  if command -v 'eza' >/dev/null 2>&1; then
    case "${kind}" in
      ls) eza --group-directories-first --color=auto "$@" ;;
      ll) eza -l --group-directories-first --color=auto "$@" ;;
      la) eza -la --group-directories-first --color=auto "$@" ;;
      lt) eza -la --group-directories-first --color=auto --sort=modified --reverse "$@" ;;
      lsize) eza -la --group-directories-first --color=auto --sort=size --reverse "$@" ;;
      lr) eza -la --group-directories-first --color=auto --reverse "$@" ;;
      l1) eza -1 --group-directories-first --color=auto "$@" ;;
      *) return 2 ;;
    esac
  else
    case "${kind}" in
      ls) _files_ls_gnu "$@" ;;
      ll) _files_ls_gnu -lh --time-style=long-iso "$@" ;;
      la) _files_ls_gnu -lAh --time-style=long-iso "$@" ;;
      lt) _files_ls_gnu -lAh --time-style=long-iso -t "$@" ;;
      lsize) _files_ls_gnu -lAh --time-style=long-iso -S "$@" ;;
      lr) _files_ls_gnu -lAh --time-style=long-iso -r "$@" ;;
      l1) _files_ls_gnu -1 "$@" ;;
      *) return 2 ;;
    esac
  fi
}

# Purpose: List directory entries preferring eza with GNU ls fallback. In: args; Out: stdout; Status: tool exit.
# Globals: none; Prereqs: eza or ls; Effects: none.
ls() {
  _files_view 'ls' "$@"
}

# Purpose: Long directory listing preferring eza with GNU ls fallback. In: args; Out: stdout; Status: tool exit.
# Globals: none; Prereqs: eza or ls; Effects: none.
ll() {
  _files_view 'll' "$@"
}

# Purpose: Long listing including dotfiles preferring eza with GNU ls fallback. In: args; Out: stdout; Status: tool exit.
# Globals: none; Prereqs: eza or ls; Effects: none.
la() {
  _files_view 'la' "$@"
}

# Purpose: Shorthand delegating to la. In: args; Out: stdout; Status: la exit.
# Globals: none; Prereqs: la; Effects: none.
l() {
  la "$@"
}

# Purpose: Long listing sorted by modification time newest first. In: args; Out: stdout; Status: tool exit.
# Globals: none; Prereqs: eza or ls; Effects: none.
lt() {
  _files_view 'lt' "$@"
}

# Purpose: Long listing sorted by file size largest first. In: args; Out: stdout; Status: tool exit.
# Globals: none; Prereqs: eza or ls; Effects: none.
lsize() {
  _files_view 'lsize' "$@"
}

# Purpose: Long listing in reverse sort order. In: args; Out: stdout; Status: tool exit.
# Globals: none; Prereqs: eza or ls; Effects: none.
lr() {
  _files_view 'lr' "$@"
}

# Purpose: Single-column directory listing. In: args; Out: stdout; Status: tool exit.
# Globals: none; Prereqs: eza or ls; Effects: none.
l1() {
  _files_view 'l1' "$@"
}

# Purpose: Tree listing preferring eza with command tree fallback. In: args; Out: stdout/stderr; Status: tool exit or 127.
# Globals: none; Prereqs: eza or tree; Effects: none.
tree() {
  if command -v 'eza' >/dev/null 2>&1; then
    eza --tree --group-directories-first --color=auto "$@"
  elif type -P 'tree' >/dev/null 2>&1; then
    command 'tree' --dirsfirst -F --noreport -C "$@"
  else
    printf 'tree: command not found\n' >&2
    return 127
  fi
}

# Purpose: Tree listing limited to depth 2. In: args; Out: stdout/stderr; Status: tree exit or 127.
# Globals: none; Prereqs: tree; Effects: none.
tree2() {
  tree -L 2 "$@"
}

# Purpose: Tree listing limited to depth 3. In: args; Out: stdout/stderr; Status: tree exit or 127.
# Globals: none; Prereqs: tree; Effects: none.
tree3() {
  tree -L 3 "$@"
}

# Purpose: Maximum-detail GNU ls listing for troubleshooting. In: args; Out: stdout; Status: ls exit.
# Globals: none; Prereqs: ls; Effects: none.
lmax() {
  _files_ls_gnu -lAhs --full-time --numeric-uid-gid --inode --context --author "$@"
}

# Purpose: Escaped non-printable filename GNU ls listing. In: args; Out: stdout; Status: ls exit.
# Globals: none; Prereqs: ls; Effects: none.
lsafe() {
  _files_ls_gnu -lbAh --time-style=long-iso "$@"
}

# Purpose: Move paths to user trash via trash-put or gio trash. In: paths or -h/--help; Out: stdout/stderr; Status: 0/tool/127.
# Globals: none; Prereqs: trash-put or gio; Effects: moves target paths to trash.
trash() {
  if (( $# == 0 )) || [[ "$1" == -h || "$1" == --help ]]; then
    printf 'Usage: trash <path...>\n'
    return 0
  fi
  if command -v 'trash-put' >/dev/null 2>&1; then
    trash-put -- "$@"
  elif command -v 'gio' >/dev/null 2>&1; then
    gio 'trash' -- "$@"
  else
    printf 'trash: trash-put/gio: command not found\n' >&2
    return 127
  fi
}

if ! command -v 'bat' >/dev/null 2>&1 && command -v 'batcat' >/dev/null 2>&1; then
  # Purpose: Normalize Debian batcat binary to bat. In: args; Out: stdout; Status: batcat exit.
  # Globals: none; Prereqs: batcat; Effects: none.
  bat() {
    batcat "$@"
  }
fi

if command -v 'duf' >/dev/null 2>&1; then
  # Purpose: Display disk usage overview via duf. In: args; Out: stdout; Status: duf exit.
  # Globals: none; Prereqs: duf; Effects: none.
  dfh() {
    duf "$@"
  }
fi

_files_init_ls_colors
