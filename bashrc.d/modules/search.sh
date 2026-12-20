#!/bin/bash
# search.sh - Version 1.0.0
# Created: 2026-12-19
# Provides file/text/history search wrappers, Debian fd normalization, and guarded fzf helpers.
#
# Usage:
#   Sourced by loader.sh when search is listed in MODULES_ENABLED.
#
# Features:
#   - Provides f, gt, gtl, rg, rgc, rgall, and hg with -- option-injection guards
#   - Normalizes Debian fdfind to fd when fd is unavailable
#   - Integrates Debian fzf scripts and frg, fkill, and fman helpers when fzf is installed
#
# Author: Carlos HRG
# Role: Software Developer
# Organization: SYSETUP.COM
# License: MIT

# Purpose: Shared recursive case-insensitive grep helper for gt and gtl.
# In: flags, usage_name, pattern, optional paths; Out: matches/usage; Status: 0 help, grep exit.
# Globals: none; Prereqs: grep; Effects: none.
_search_grep() {
  local flags="$1" name="$2" pattern=''
  shift 2
  if (( $# == 0 )) || [[ "$1" == -h || "$1" == --help ]]; then
    printf 'Usage: %s <pattern> [path...]\n' "${name}"
    return 0
  fi
  pattern="$1"
  shift
  if (( $# == 0 )); then
    grep "${flags}" --color=always -- "${pattern}" '.'
  else
    grep "${flags}" --color=always -- "${pattern}" "$@"
  fi
}

# Purpose: Find files by case-insensitive name pattern under current directory.
# In: pattern or -h/--help; Out: matching paths or usage; Status: 0 help/ok, find exit. Globals: none; Prereqs: find; Effects: none.
f() {
  if (( $# == 0 )) || [[ "$1" == -h || "$1" == --help ]]; then
    printf 'Usage: f <pattern>\n'
    return 0
  fi
  find '.' -iname "*$**" 2>/dev/null
}

# Purpose: Recursively grep text case-insensitively with file and line numbers.
# In: pattern and optional paths, or -h/--help; Out: matches or usage; Status: 0 help, grep exit. Globals: none; Prereqs: grep; Effects: none.
gt() {
  _search_grep -iIHrn 'gt' "$@"
}

# Purpose: Recursively grep text case-insensitively printing only matching filenames.
# In: pattern and optional paths, or -h/--help; Out: filenames or usage; Status: 0 help, grep exit. Globals: none; Prereqs: grep; Effects: none.
gtl() {
  _search_grep -iIHrnl 'gtl' "$@"
}

# Purpose: Invoke ripgrep with smart-case matching enabled.
# In: rg args; Out: stdout; Status: rg exit. Globals: none; Prereqs: rg; Effects: none.
rg() {
  command 'rg' -S "$@"
}

# Purpose: Invoke ripgrep with 4 lines of surrounding context and smart-case.
# In: rg args; Out: stdout; Status: rg exit. Globals: none; Prereqs: rg; Effects: none.
rgc() {
  command 'rg' -C 4 --smart-case "$@"
}

# Purpose: Invoke ripgrep across hidden and ignored files.
# In: rg args; Out: stdout; Status: rg exit. Globals: none; Prereqs: rg; Effects: none.
rgall() {
  command 'rg' --no-ignore --hidden "$@"
}

# Purpose: Filter interactive shell history case-insensitively.
# In: pattern or -h/--help; Out: matching history lines or usage; Status: 0 help, grep exit. Globals: none; Prereqs: grep; Effects: none.
hg() {
  local hist=''
  if (( $# == 0 )) || [[ "$1" == -h || "$1" == --help ]]; then
    printf 'Usage: hg <pattern>\n'
    return 0
  fi
  hist="$(history)" || return 1
  grep -i --color=auto -- "$*" <<<"${hist}"
}

if ! command -v 'fd' >/dev/null 2>&1 && command -v 'fdfind' >/dev/null 2>&1; then
  # Purpose: Normalize Debian fdfind binary to fd.
  # In: fdfind args; Out: stdout; Status: fdfind exit. Globals: none; Prereqs: fdfind; Effects: none.
  fd() {
    fdfind "$@"
  }
fi

if command -v 'fzf' >/dev/null 2>&1; then
  # Purpose: Fuzzy-filter ripgrep matches and print selected line.
  # In: optional pattern or -h/--help; Out: selected match or stderr; Status: 0 ok/cancel, 127 missing tool. Globals: none; Prereqs: rg, fzf; Effects: none.
  frg() {
    local results='' match=''
    if (( $# == 1 )) && [[ "$1" == -h || "$1" == --help ]]; then
      printf 'Usage: frg [pattern]\n'
      return 0
    fi
    [[ "${1:-}" == -- ]] && shift
    if ! type -P 'rg' >/dev/null 2>&1 || ! command -v 'fzf' >/dev/null 2>&1; then
      printf 'frg: rg and fzf are required\n' >&2
      return 127
    fi
    results="$(command 'rg' --line-number --no-heading --color=never --smart-case -- "$*" '.' 2>/dev/null)" || results=''
    [[ -n "${results}" ]] || return 0
    match="$(fzf --delimiter=':' <<<"${results}")" || return 0
    [[ -n "${match}" ]] && printf '%s\n' "${match}"
    return 0
  }

  # Purpose: Fuzzy-select user processes and send a validated signal.
  # In: optional signal name/number or -h/--help; Out: usage or stderr; Status: 0 ok/cancel, 1 kill err, 2 invalid, 127 missing.
  # Globals: reads USER; Prereqs: ps, fzf; Effects: sends signal to selected PIDs.
  fkill() {
    local sig="${1:-TERM}" user_name="${USER:-}" procs='' sel='' line='' pid=''
    local -a cols=() pids=()
    if (( $# == 1 )) && [[ "$1" == -h || "$1" == --help ]]; then
      printf 'Usage: fkill [signal]\n'
      return 0
    fi
    if (( $# > 1 )) || [[ ! "${sig}" =~ ^[A-Za-z0-9]+$ ]]; then
      printf 'fkill: invalid signal or arguments\n' >&2
      return 2
    fi
    if ! command -v 'fzf' >/dev/null 2>&1; then
      printf 'fkill: fzf: command not found\n' >&2
      return 127
    fi
    [[ -n "${user_name}" ]] || user_name="$(id -un 2>/dev/null)" || user_name=''
    if [[ -n "${user_name}" ]]; then
      procs="$(ps -u "${user_name}" -o 'pid=,comm=,args=' 2>/dev/null)" || return 1
    else
      procs="$(ps -o 'pid=,comm=,args=' 2>/dev/null)" || return 1
    fi
    [[ -n "${procs}" ]] || return 0
    sel="$(fzf -m <<<"${procs}")" || return 0
    while IFS= read -r line; do
      read -r -a cols <<<"${line}"
      pid="${cols[0]:-}"
      [[ "${pid}" =~ ^[0-9]+$ ]] && pids+=("${pid}")
    done <<<"${sel}"
    for pid in "${pids[@]}"; do
      kill -s "${sig}" -- "${pid}" || return 1
    done
    return 0
  }

  # Purpose: Fuzzy-select and open a manual page safely with -- guard.
  # In: optional query or -h/--help; Out: man pager or stderr; Status: 0 ok/cancel, man exit, 127 missing tool. Globals: none; Prereqs: man, fzf; Effects: opens man pager.
  fman() {
    local query='.' pages='' sel='' page=''
    local -a cols=()
    if (( $# == 1 )) && [[ "$1" == -h || "$1" == --help ]]; then
      printf 'Usage: fman [query]\n'
      return 0
    fi
    [[ "${1:-}" == -- ]] && shift
    if ! command -v 'man' >/dev/null 2>&1 || ! command -v 'fzf' >/dev/null 2>&1; then
      printf 'fman: man and fzf are required\n' >&2
      return 127
    fi
    (( $# > 0 )) && query="$*"
    pages="$(man -k -- "${query}" 2>/dev/null)" || pages=''
    [[ -n "${pages}" ]] || return 0
    sel="$(fzf <<<"${pages}")" || return 0
    read -r -a cols <<<"${sel}"
    page="${cols[0]:-}"
    page="${page%%(*}"
    [[ -n "${page}" && "${page}" != -* && "${page}" =~ ^[A-Za-z0-9._:+-]+$ ]] || return 0
    man -- "${page}"
  }

  if declare -F 'safe_source_check_system' >/dev/null 2>&1; then
    _search_ifs_set='false'
    _search_old_ifs=''
    if [[ -v IFS ]]; then
      _search_ifs_set='true'
      _search_old_ifs="${IFS}"
    fi
    IFS=$' \t\n'
    for _search_fzf_file in /usr/share/doc/fzf/examples/key-bindings.bash /usr/share/doc/fzf/examples/completion.bash; do
      if safe_source_check_system "${_search_fzf_file}"; then
        builtin 'source' "${_search_fzf_file}"
      fi
    done
    if [[ "${_search_ifs_set}" == 'true' ]]; then
      IFS="${_search_old_ifs}"
    else
      unset -v IFS
    fi
    unset -v _search_fzf_file _search_ifs_set _search_old_ifs
  fi
fi
