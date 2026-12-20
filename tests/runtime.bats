#!/usr/bin/env bats
# runtime.bats - Version 1.0.0
# Created: 2026-12-19
# Standalone behavioral and fault-injection test suite for .bashrc.d v4 runtime.
#
# Usage:
#   bats tests/runtime.bats
#
# Features:
#   - Verifies loader guards, trust checks, config parsing, modules, and decoupling in mode-0700 fixtures
#   - Proves complete runtime decoupling with bash-k, jq, and flock absent
#   - Tests file-trust guards, non-executing config parsing, caching, and lazy stubs
#
# Author: Carlos HRG
# Role: Software Developer
# Organization: SYSETUP.COM
# License: MIT

load 'test_helper'
bats_require_minimum_version 1.5.0

setup() {
  fixture_setup
  fixture_install_runtime
  unset -v NVM_DIR MYIP_URL BASH_COMPLETION_VERSINFO LS_COLORS
  MOCK_BIN="${TEST_FIXTURE_ROOT}/mock_bin"
  MINIMAL_BIN="${TEST_FIXTURE_ROOT}/minimal_bin"
  mkdir -m '0700' -- "${MOCK_BIN}" "${MINIMAL_BIN}"
}

teardown() {
  fixture_teardown
}

# Write config.conf from stdin with strict mode 0600.
write_config() {
  local conf="${HOME}/.bashrc.d/config.conf"
  cat >"${conf}"
  chmod '0600' -- "${conf}"
}

# Create a mode-0700 executable Bash mock in <dir>/<name> from stdin.
create_mock_cmd() {
  local dir="$1" name="$2" target=''
  target="${dir}/${name}"
  {
    printf '#!/bin/bash\n'
    cat
  } >"${target}"
  chmod '0700' -- "${target}"
}

# Populate MINIMAL_BIN with symlinks to core POSIX/GNU utilities only.
# Explicitly excludes bash-k, jq, flock, eza, zoxide, direnv, fzf, bat, batcat,
# fd, fdfind, thefuck, duf, lazygit, figlet, tput, tealdeer, and tldr.
build_minimal_bin() {
  local cmd='' target=''
  for cmd in bash stat mkdir chmod rm mv mktemp cat ls grep find clear pwd sleep kill; do
    target="$(type -P "${cmd}")" || return 1
    ln -s -- "${target}" "${MINIMAL_BIN}/${cmd}"
  done
}

# --- Interactive guard, reload idempotency, and re-entrancy ---

@test 'loader: non-interactive shell exits 0 with only ok on stdout, zero stderr, and unset functions' {
  run --separate-stderr /usr/bin/bash --noprofile --norc -c \
    '. "${HOME}/.bashrc.d/loader.sh"; echo ok; ! declare -F config_get >/dev/null && ! declare -F reload >/dev/null' \
    </dev/null
  [ "${status}" -eq 0 ]
  [[ "${output}" == 'ok' ]]
  [[ -z "${stderr}" ]]
}

@test 'loader: repeated sourcing of loader.sh is idempotent and applies updated config' {
  run --separate-stderr /usr/bin/bash --noprofile --norc -ic '
    . "${HOME}/.bashrc.d/loader.sh"
    printf "first:%s:%s:%s\n" "${EDITOR}" "$(config_get THEME)" "$(theme_get user)"
    cat >"${HOME}/.bashrc.d/config.conf" <<'"'"'EOF'"'"'
EDITOR=vim
THEME=ocean
BANNER_LOGO=reloaded
EOF
    chmod 0600 -- "${HOME}/.bashrc.d/config.conf"
    . "${HOME}/.bashrc.d/loader.sh"
    rc=$?
    printf "second:%d:%s:%s:%s:%s:%s\n" \
      "${rc}" "${EDITOR}" "$(config_get THEME)" "$(theme_get user)" \
      "$(config_get BANNER_LOGO)" "${_BASHRC_D_LOADING:-unset}"
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${lines[0]}" == 'first:nano:mono:1;37' ]]
  [[ "${lines[1]}" == 'second:0:vim:ocean:0;34:reloaded:unset' ]]
}

@test 'loader: recursive sourcing from custom.d stops cleanly via re-entrancy guard' {
  cat >"${HOME}/.bashrc.d/custom.d/recurse.sh" <<'EOF'
#!/bin/bash
_recurse_hits=$(( ${_recurse_hits:-0} + 1 ))
. "${HOME}/.bashrc.d/loader.sh"
EOF
  chmod '0600' -- "${HOME}/.bashrc.d/custom.d/recurse.sh"

  run --separate-stderr /usr/bin/bash --noprofile --norc -ic '
    _recurse_hits=0
    . "${HOME}/.bashrc.d/loader.sh"
    printf "first=%d:guard=%s\n" "${_recurse_hits}" "${_BASHRC_D_LOADING:-unset}"
    . "${HOME}/.bashrc.d/loader.sh"
    printf "second=%d\n" "${_recurse_hits}"
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${lines[0]}" == 'first=1:guard=unset' ]]
  [[ "${lines[1]}" == 'second=2' ]]
}

# --- File-trust verification ---

@test 'safe_source: mode 0644 config.conf and custom.d module are accepted cleanly' {
  write_config <<'EOF'
EDITOR=vi
THEME=green
EOF
  chmod '0644' -- "${HOME}/.bashrc.d/config.conf"

  cat >"${HOME}/.bashrc.d/custom.d/ok_644.sh" <<'EOF'
#!/bin/bash
custom_644_fn() {
  printf 'accepted_644\n'
}
EOF
  chmod '0644' -- "${HOME}/.bashrc.d/custom.d/ok_644.sh"

  run --separate-stderr /usr/bin/bash --noprofile --norc -ic '
    . "${HOME}/.bashrc.d/loader.sh"
    printf "%s:%s:%s\n" "${EDITOR}" "$(config_get THEME)" "$(custom_644_fn)"
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${output}" == 'vi:green:accepted_644' ]]
}

@test 'safe_source: mode 0666 custom.d module is rejected with stderr warning while valid modules load' {
  cat >"${HOME}/.bashrc.d/custom.d/bad_666.sh" <<'EOF'
#!/bin/bash
printf 'ran\n' >"${HOME}/bad_666_ran"
bad_666_fn() {
  printf 'bad\n'
}
EOF
  chmod '0666' -- "${HOME}/.bashrc.d/custom.d/bad_666.sh"

  cat >"${HOME}/.bashrc.d/custom.d/good_600.sh" <<'EOF'
#!/bin/bash
good_600_fn() {
  printf 'good_loaded\n'
}
EOF
  chmod '0600' -- "${HOME}/.bashrc.d/custom.d/good_600.sh"

  run --separate-stderr /usr/bin/bash --noprofile --norc -ic '
    . "${HOME}/.bashrc.d/loader.sh"
    ! declare -F bad_666_fn >/dev/null
    good_600_fn
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ "${output}" == 'good_loaded' ]]
  [[ "${stderr}" == *'skipped unsafe file'*'bad_666.sh'*'unsafe mode 666'* ]]
  [ ! -e "${HOME}/bad_666_ran" ]
}

@test 'safe_source: mode 0666 config.conf is rejected with stderr warning while defaults and modules load' {
  write_config <<'EOF'
EDITOR=vim
THEME=ocean
EOF
  chmod '0666' -- "${HOME}/.bashrc.d/config.conf"

  run --separate-stderr /usr/bin/bash --noprofile --norc -ic '
    . "${HOME}/.bashrc.d/loader.sh"
    printf "%s:%s:%s\n" "${EDITOR}" "$(config_get THEME)" "$(type -t reload)"
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ "${output}" == 'nano:mono:function' ]]
  [[ "${stderr}" == *'skipped unsafe file'*'config.conf'*'unsafe mode 666'* ]]
}

@test 'safe_source: symlinked custom.d file and symlinked managed.d directory are rejected with warnings' {
  local ext_file="${TEST_FIXTURE_ROOT}/ext_custom.sh"
  local ext_dir="${TEST_FIXTURE_ROOT}/ext_managed"

  cat >"${ext_file}" <<'EOF'
#!/bin/bash
printf 'ran\n' >"${HOME}/symlink_file_ran"
EOF
  chmod '0600' -- "${ext_file}"
  ln -s -- "${ext_file}" "${HOME}/.bashrc.d/custom.d/link.sh"

  mkdir -m '0700' -- "${ext_dir}"
  cat >"${ext_dir}/from_link.sh" <<'EOF'
#!/bin/bash
printf 'ran\n' >"${HOME}/symlink_dir_ran"
EOF
  chmod '0600' -- "${ext_dir}/from_link.sh"
  rm -rf -- "${HOME}/.bashrc.d/managed.d"
  ln -s -- "${ext_dir}" "${HOME}/.bashrc.d/managed.d"

  cat >"${HOME}/.bashrc.d/custom.d/valid.sh" <<'EOF'
#!/bin/bash
printf 'valid_ok\n'
EOF
  chmod '0600' -- "${HOME}/.bashrc.d/custom.d/valid.sh"

  run --separate-stderr /usr/bin/bash --noprofile --norc -ic '. "${HOME}/.bashrc.d/loader.sh"' </dev/null
  [ "${status}" -eq 0 ]
  [[ "${output}" == 'valid_ok' ]]
  [[ "${stderr}" == *'skipped unsafe dir'*'managed.d'*'symlink forbidden'* ]]
  [[ "${stderr}" == *'skipped unsafe file'*'custom.d/link.sh'*'symlink forbidden'* ]]
  [ ! -e "${HOME}/symlink_file_ran" ]
  [ ! -e "${HOME}/symlink_dir_ran" ]
}

@test 'safe_source: world-writable custom.d directory rejects files inside without breaking startup' {
  cat >"${HOME}/.bashrc.d/custom.d/inside.sh" <<'EOF'
#!/bin/bash
printf 'ran\n' >"${HOME}/world_dir_ran"
EOF
  chmod '0600' -- "${HOME}/.bashrc.d/custom.d/inside.sh"
  chmod 'a=rwx' -- "${HOME}/.bashrc.d/custom.d"
  [[ "$(stat -c '%a' -- "${HOME}/.bashrc.d/custom.d")" == '777' ]]

  run --separate-stderr /usr/bin/bash --noprofile --norc -ic '
    . "${HOME}/.bashrc.d/loader.sh"
    type -t reload
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ "${output}" == 'function' ]]
  [[ "${stderr}" == *'skipped unsafe file'*'custom.d/inside.sh'* ]]
  [ ! -e "${HOME}/world_dir_ran" ]
}

# --- Non-executing config.conf parser (SC-003 through SC-005) ---

@test 'config: command substitution payload in config.conf does not execute and stays literal' {
  write_config <<'EOF'
BANNER_LOGO=$(touch "${HOME}/pwned")
BANNER_MESSAGE=`touch "${HOME}/pwned2"`
EOF

  run --separate-stderr /usr/bin/bash --noprofile --norc -ic '
    . "${HOME}/.bashrc.d/loader.sh"
    config_get BANNER_LOGO
    config_get BANNER_MESSAGE
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [ ! -e "${HOME}/pwned" ]
  [ ! -e "${HOME}/pwned2" ]
  [[ "${lines[0]}" == '$(touch "${HOME}/pwned")' ]]
  [[ "${lines[1]}" == '`touch "${HOME}/pwned2"`' ]]
}

@test 'config: literal values after first = preserve spaces, quotes, and embedded =' {
  printf '# Leading comment and blank line below\n\nBANNER_MESSAGE=a = b\nBANNER_LOGO=  "raw = value"  \n' \
    >"${HOME}/.bashrc.d/config.conf"
  chmod '0600' -- "${HOME}/.bashrc.d/config.conf"

  run --separate-stderr /usr/bin/bash --noprofile --norc -ic '
    . "${HOME}/.bashrc.d/loader.sh"
    printf "|%s|\n" "$(config_get BANNER_MESSAGE)"
    printf "|%s|\n" "$(config_get BANNER_LOGO)"
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${lines[0]}" == '|a = b|' ]]
  [[ "${lines[1]}" == '|  "raw = value"  |' ]]
}

@test 'config: unknown key, duplicate key, and missing = are rejected atomically' {
  local conf="${HOME}/.bashrc.d/config.conf"
  local case_name=''

  for case_name in unknown duplicate no_equals; do
    case "${case_name}" in
      unknown)
        printf 'EDITOR=vim\nUNKNOWN_KEY=foo\n' >"${conf}"
        ;;
      duplicate)
        printf 'EDITOR=vim\nEDITOR=vi\n' >"${conf}"
        ;;
      no_equals)
        printf 'EDITOR=vim\nMALFORMED_LINE\n' >"${conf}"
        ;;
    esac
    chmod '0600' -- "${conf}"

    run --separate-stderr /usr/bin/bash --noprofile --norc -c '
      . "${HOME}/.bashrc.d/lib/config.sh"
      config_reset
      rc=0
      config_load "${HOME}/.bashrc.d/config.conf" || rc=$?
      printf "%d:%s\n" "${rc}" "$(config_get EDITOR)"
    ' </dev/null
    [ "${status}" -eq 0 ]
    [[ "${output}" == '1:nano' ]]
    [[ "${stderr}" == *'config_load:'* ]]
  done
}

@test 'config: CRLF, UTF-8 BOM, and NUL bytes are rejected atomically' {
  local conf="${HOME}/.bashrc.d/config.conf"
  local case_name=''

  for case_name in crlf bom nul; do
    case "${case_name}" in
      crlf)
        printf 'EDITOR=vim\r\n' >"${conf}"
        ;;
      bom)
        printf '\xef\xbb\xbfEDITOR=vim\n' >"${conf}"
        ;;
      nul)
        printf 'EDITOR=vim\nBANNER_LOGO=a\0b\n' >"${conf}"
        ;;
    esac
    chmod '0600' -- "${conf}"

    run --separate-stderr /usr/bin/bash --noprofile --norc -c '
      . "${HOME}/.bashrc.d/lib/config.sh"
      config_reset
      rc=0
      config_load "${HOME}/.bashrc.d/config.conf" || rc=$?
      printf "%d:%s\n" "${rc}" "$(config_get EDITOR)"
    ' </dev/null
    [ "${status}" -eq 0 ]
    [[ "${output}" == '1:nano' ]]
    [[ "${stderr}" == *'config_load:'* ]]
  done
}

@test 'config: invalid booleans and invalid MODULES_ENABLED are rejected atomically' {
  local conf="${HOME}/.bashrc.d/config.conf"
  local case_name=''

  for case_name in bool_one bool_yes mod_unknown mod_dup mod_trailing_comma; do
    case "${case_name}" in
      bool_one)
        printf 'EDITOR=vim\nBANNER=1\n' >"${conf}"
        ;;
      bool_yes)
        printf 'EDITOR=vim\nBANNER=yes\n' >"${conf}"
        ;;
      mod_unknown)
        printf 'EDITOR=vim\nMODULES_ENABLED=theme,nonexistent\n' >"${conf}"
        ;;
      mod_dup)
        printf 'EDITOR=vim\nMODULES_ENABLED=theme,theme\n' >"${conf}"
        ;;
      mod_trailing_comma)
        printf 'EDITOR=vim\nMODULES_ENABLED=theme,\n' >"${conf}"
        ;;
    esac
    chmod '0600' -- "${conf}"

    run --separate-stderr /usr/bin/bash --noprofile --norc -c '
      . "${HOME}/.bashrc.d/lib/config.sh"
      config_reset
      rc=0
      config_load "${HOME}/.bashrc.d/config.conf" || rc=$?
      printf "%d:%s:%s\n" "${rc}" "$(config_get EDITOR)" "$(config_get BANNER)"
    ' </dev/null
    [ "${status}" -eq 0 ]
    [[ "${output}" == '1:nano:false' ]]
    [[ "${stderr}" == *'config_load:'* ]]
  done
}

# --- Deterministic load order and caller state invariance ---

@test 'load order: custom MODULES_ENABLED=theme,prompt loads only listed modules and skips others' {
  write_config <<'EOF'
MODULES_ENABLED=theme,prompt
EOF

  run --separate-stderr /usr/bin/bash --noprofile --norc -ic '
    . "${HOME}/.bashrc.d/loader.sh"
    declare -F theme_apply >/dev/null
    declare -F prompt_apply >/dev/null
    for skipped in gs ll reload u myip f shellopts_apply history_apply banner_render; do
      if declare -F "${skipped}" >/dev/null; then
        printf "unexpected:%s\n" "${skipped}"
        exit 1
      fi
    done
    printf "strict_ok\n"
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${output}" == 'strict_ok' ]]
}

@test 'load order: empty MODULES_ENABLED loads 0 core modules while still loading managed.d and custom.d' {
  write_config <<'EOF'
MODULES_ENABLED=
EOF
  cat >"${HOME}/.bashrc.d/managed.d/m1.sh" <<'EOF'
#!/bin/bash
managed_only_fn() {
  printf 'managed_ok\n'
}
EOF
  chmod '0600' -- "${HOME}/.bashrc.d/managed.d/m1.sh"

  cat >"${HOME}/.bashrc.d/custom.d/c1.sh" <<'EOF'
#!/bin/bash
custom_only_fn() {
  printf 'custom_ok\n'
}
EOF
  chmod '0600' -- "${HOME}/.bashrc.d/custom.d/c1.sh"

  run --separate-stderr /usr/bin/bash --noprofile --norc -ic '
    . "${HOME}/.bashrc.d/loader.sh"
    for core_fn in theme_apply prompt_apply reload gs ll; do
      ! declare -F "${core_fn}" >/dev/null
    done
    printf "%s:%s\n" "$(managed_only_fn)" "$(custom_only_fn)"
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${output}" == 'managed_ok:custom_ok' ]]
}

@test 'load order: deterministic load order runs core -> managed.d/*.sh -> custom.d/*.sh' {
  write_config <<'EOF'
MODULES_ENABLED=theme,prompt
EOF
  cat >"${HOME}/.bashrc.d/managed.d/01_first.sh" <<'EOF'
#!/bin/bash
declare -F theme_get >/dev/null && declare -F prompt_apply >/dev/null || return 1
_ORDER_LOG="${_ORDER_LOG:+${_ORDER_LOG},}managed01"
layer_probe() {
  printf 'from_managed\n'
}
EOF
  chmod '0600' -- "${HOME}/.bashrc.d/managed.d/01_first.sh"

  cat >"${HOME}/.bashrc.d/managed.d/02_second.sh" <<'EOF'
#!/bin/bash
_ORDER_LOG="${_ORDER_LOG:+${_ORDER_LOG},}managed02"
EOF
  chmod '0600' -- "${HOME}/.bashrc.d/managed.d/02_second.sh"

  cat >"${HOME}/.bashrc.d/custom.d/01_override.sh" <<'EOF'
#!/bin/bash
declare -F theme_get >/dev/null && declare -F layer_probe >/dev/null || return 1
_ORDER_LOG="${_ORDER_LOG:+${_ORDER_LOG},}custom01"
layer_probe() {
  printf 'from_custom\n'
}
EOF
  chmod '0600' -- "${HOME}/.bashrc.d/custom.d/01_override.sh"

  run --separate-stderr /usr/bin/bash --noprofile --norc -ic '
    _ORDER_LOG=""
    . "${HOME}/.bashrc.d/loader.sh"
    printf "%s|%s\n" "${_ORDER_LOG}" "$(layer_probe)"
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${output}" == 'managed01,managed02,custom01|from_custom' ]]
}

@test 'load order: absent managed.d directory does not error' {
  rm -rf -- "${HOME}/.bashrc.d/managed.d"
  cat >"${HOME}/.bashrc.d/custom.d/still_runs.sh" <<'EOF'
#!/bin/bash
printf 'custom_ran\n'
EOF
  chmod '0600' -- "${HOME}/.bashrc.d/custom.d/still_runs.sh"

  run --separate-stderr /usr/bin/bash --noprofile --norc -ic '
    . "${HOME}/.bashrc.d/loader.sh"
    type -t reload
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${lines[0]}" == 'custom_ran' ]]
  [[ "${lines[1]}" == 'function' ]]
}

@test 'caller state: caller set flags, unrelated shopt options, PWD, IFS, and exit status are preserved' {
  local work_dir="${TEST_FIXTURE_ROOT}/caller_cwd"
  mkdir -m '0700' -- "${work_dir}"

  run --separate-stderr /usr/bin/bash --noprofile --norc -ic '
    cd -- "'"${work_dir}"'" || exit 1
    set -o pipefail
    shopt -s nullglob dotglob globstar
    IFS=":"
    before_flags="$-"
    before_pipefail="$(shopt -o -p pipefail)"
    before_shopt="$(shopt -p nullglob dotglob globstar nocaseglob nocasematch failglob)"
    before_pwd="${PWD}"
    before_ifs="${IFS}"
    . "${HOME}/.bashrc.d/loader.sh"
    rc=$?
    after_flags="$-"
    after_pipefail="$(shopt -o -p pipefail)"
    after_shopt="$(shopt -p nullglob dotglob globstar nocaseglob nocasematch failglob)"
    after_pwd="${PWD}"
    after_ifs="${IFS}"
    (( rc == 0 )) || { printf "rc=%d\n" "${rc}" >&2; exit 1; }
    [[ "${before_flags}" == "${after_flags}" ]] || { printf "flags:%s!=%s\n" "${before_flags}" "${after_flags}" >&2; exit 1; }
    [[ "${before_pipefail}" == "${after_pipefail}" ]] || { printf "pipefail changed\n" >&2; exit 1; }
    [[ "${before_shopt}" == "${after_shopt}" ]] || { printf "shopt changed\n" >&2; exit 1; }
    [[ "${before_pwd}" == "${after_pwd}" ]] || { printf "pwd:%s!=%s\n" "${before_pwd}" "${after_pwd}" >&2; exit 1; }
    [[ "${before_ifs}" == "${after_ifs}" ]] || { printf "ifs changed\n" >&2; exit 1; }
    printf "state_preserved\n"
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${output}" == 'state_preserved' ]]
}

# --- Prompt, theme, and banner ---

@test 'appearance: twoline_color wraps all ANSI escapes in \[...\] for mono, green, and ocean themes' {
  local theme='' expected_sgr=''

  for theme in mono green ocean; do
    case "${theme}" in
      mono) expected_sgr='1;37' ;;
      green) expected_sgr='0;32' ;;
      ocean) expected_sgr='0;34' ;;
    esac
    write_config <<EOF
PROMPT_STYLE=twoline_color
THEME=${theme}
MODULES_ENABLED=theme,prompt
EOF

    run --separate-stderr env TERM='xterm-256color' /usr/bin/bash --noprofile --norc -ic '
      . "${HOME}/.bashrc.d/loader.sh"
      printf "%s\n" "${PS1}"
    ' </dev/null
    [ "${status}" -eq 0 ]
    [[ -z "${stderr}" ]]
    [[ "${output}" == *"\[\033[${expected_sgr}m\]"* ]]
    [[ "${output}" == *'\[\033[0m\]'* ]]
    # Strip every properly wrapped \[\033[...m\] token and ensure zero raw escapes remain.
    local stripped="${output}"
    while [[ "${stripped}" =~ \\\[\\033\[[0-9\;]*m\\\] ]]; do
      stripped="${stripped/"${BASH_REMATCH[0]}"/}"
    done
    [[ "${stripped}" != *'\033'* && "${stripped}" != *$'\033'* && "${stripped}" != *'\e'* ]]
  done
}

@test 'appearance: TERM=dumb and THEME=0 strip ANSI escapes and fall back to plain twoline' {
  local expected_plain='┌──[${debian_chroot:+($debian_chroot)}\u@\h]─[\W]\n└──╼➤ '

  write_config <<'EOF'
PROMPT_STYLE=twoline_color
THEME=green
MODULES_ENABLED=theme,prompt
EOF
  run --separate-stderr env TERM='dumb' /usr/bin/bash --noprofile --norc -ic '
    . "${HOME}/.bashrc.d/loader.sh"
    printf "%s" "${PS1}"
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${output}" == "${expected_plain}" ]]
  [[ "${output}" != *'\033'* && "${output}" != *$'\033'* && "${output}" != *'\['* ]]

  write_config <<'EOF'
PROMPT_STYLE=twoline_color
THEME=0
MODULES_ENABLED=theme,prompt
EOF
  run --separate-stderr env TERM='xterm-256color' /usr/bin/bash --noprofile --norc -ic '
    . "${HOME}/.bashrc.d/loader.sh"
    printf "%s" "${PS1}"
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${output}" == "${expected_plain}" ]]
  [[ "${output}" != *'\033'* && "${output}" != *$'\033'* && "${output}" != *'\['* ]]
}

@test 'appearance: PROMPT_STYLE=distro leaves pre-existing PS1 untouched' {
  write_config <<'EOF'
PROMPT_STYLE=distro
MODULES_ENABLED=theme,prompt
EOF

  run --separate-stderr /usr/bin/bash --noprofile --norc -ic '
    PS1="KEEP_DISTRO_PS1$ "
    . "${HOME}/.bashrc.d/loader.sh"
    printf "%s" "${PS1}"
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${output}" == 'KEEP_DISTRO_PS1$ ' ]]
}

@test 'appearance: BANNER=false outputs nothing; BANNER=true uses figlet -f font -- logo and degrades without figlet' {
  # Case 1: BANNER=false produces zero output.
  write_config <<'EOF'
BANNER=false
MODULES_ENABLED=theme,banner
EOF
  run --separate-stderr /usr/bin/bash --noprofile --norc -ic '. "${HOME}/.bashrc.d/loader.sh"' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${output}" ]]
  [[ -z "${stderr}" ]]

  # Case 2: BANNER=true invokes mock figlet with exact -f <font> -- <logo> args.
  local figlet_log="${TEST_FIXTURE_ROOT}/figlet.args"
  create_mock_cmd "${MOCK_BIN}" 'figlet' <<EOF
printf '%s\n' "\$@" >'${figlet_log}'
printf 'MOCK_FIGLET_ART\n'
EOF
  write_config <<'EOF'
BANNER=true
BANNER_LOGO=HostBox
BANNER_MESSAGE=Ops Ready
BANNER_FONT=standard
THEME=0
MODULES_ENABLED=theme,banner
EOF
  run --separate-stderr env PATH="${MOCK_BIN}:${PATH}" /usr/bin/bash --noprofile --norc -ic \
    '. "${HOME}/.bashrc.d/loader.sh"' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${output}" == *'MOCK_FIGLET_ART'* ]]
  [[ "${output}" == *'Ops Ready'* ]]
  local expected_args=$'-f\nstandard\n--\nHostBox'
  [[ "$(cat -- "${figlet_log}")" == "${expected_args}" ]]

  # Case 3: BANNER=true without figlet falls back cleanly to plain logo and message.
  build_minimal_bin
  run --separate-stderr env PATH="${MINIMAL_BIN}" /usr/bin/bash --noprofile --norc -ic \
    '. "${HOME}/.bashrc.d/loader.sh"' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${output}" == *'HostBox'* ]]
  [[ "${output}" == *'Ops Ready'* ]]
}

# --- reload function ---

@test 'reload: warns and returns 1 without execing when a background job is active' {
  run --separate-stderr /usr/bin/bash --noprofile --norc -ic '
    . "${HOME}/.bashrc.d/loader.sh"
    sleep 30 </dev/null >/dev/null 2>&1 &
    bg_pid=$!
    rc=0
    reload || rc=$?
    kill "${bg_pid}" 2>/dev/null || true
    wait "${bg_pid}" 2>/dev/null || true
    printf "after_reload_rc=%d\n" "${rc}"
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ "${output}" == *'after_reload_rc=1'* ]]
  [[ "${stderr}" == *'active background jobs'* ]]
}

@test 'reload: --force execs bash even with an active background job' {
  local exec_log="${TEST_FIXTURE_ROOT}/reload_force.log"
  local pid_file="${TEST_FIXTURE_ROOT}/bg_force.pid"

  create_mock_cmd "${MOCK_BIN}" 'bash' <<EOF
printf 'ARGC=%d ARGS=%s\n' "\$#" "\$*" >'${exec_log}'
EOF

  run --separate-stderr /usr/bin/bash --noprofile --norc -ic '
    . "${HOME}/.bashrc.d/loader.sh"
    sleep 30 </dev/null >/dev/null 2>&1 &
    printf "%s\n" "$!" >"'"${pid_file}"'"
    PATH="'"${MOCK_BIN}"':${PATH}"
    reload --force
  ' </dev/null

  if [[ -f "${pid_file}" ]]; then
    local bg_pid=''
    IFS= read -r bg_pid <"${pid_file}" || true
    [[ -n "${bg_pid}" ]] && kill "${bg_pid}" 2>/dev/null || true
  fi

  [ "${status}" -eq 0 ]
  [ -f "${exec_log}" ]
  [[ "$(cat -- "${exec_log}")" == 'ARGC=0 ARGS=' ]]
}

@test 'reload: invokes exec bash for non-login shells and exec bash -l for login shells' {
  local exec_log="${TEST_FIXTURE_ROOT}/reload_mode.log"

  create_mock_cmd "${MOCK_BIN}" 'bash' <<EOF
printf 'ARGC=%d ARGS=%s\n' "\$#" "\$*" >'${exec_log}'
EOF

  # Non-login interactive shell
  run --separate-stderr /usr/bin/bash --noprofile --norc -ic '
    . "${HOME}/.bashrc.d/loader.sh"
    PATH="'"${MOCK_BIN}"':${PATH}"
    reload
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "$(cat -- "${exec_log}")" == 'ARGC=0 ARGS=' ]]

  rm -f -- "${exec_log}"

  # Login interactive shell
  run --separate-stderr /usr/bin/bash --noprofile --norc -lic '
    . "${HOME}/.bashrc.d/loader.sh"
    PATH="'"${MOCK_BIN}"':${PATH}"
    reload
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "$(cat -- "${exec_log}")" == 'ARGC=1 ARGS=-l' ]]
}

@test 'reload: rejects unknown options with exit 2 and supports --help' {
  run --separate-stderr /usr/bin/bash --noprofile --norc -ic '
    . "${HOME}/.bashrc.d/loader.sh"
    reload --bogus
  ' </dev/null
  [ "${status}" -eq 2 ]
  [[ "${stderr}" == *'unknown option'* ]]

  run --separate-stderr /usr/bin/bash --noprofile --norc -ic '
    . "${HOME}/.bashrc.d/loader.sh"
    reload --help
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ "${output}" == *'Usage: reload'* ]]
}

# --- Core shortcut inventory and helper contracts ---

@test 'shortcuts: all required generic core functions exist and retired symbols are absent' {
  build_minimal_bin

  run --separate-stderr env PATH="${MINIMAL_BIN}" /usr/bin/bash --noprofile --norc -ic '
    . "${HOME}/.bashrc.d/loader.sh"
    required=(
      ls ll la l lt lsize lr l1 tree tree2 tree3 lmax lsafe
      c h p clip pc cliprun reload
      u as ai
      myip st
      gs gl gb gco gr gd ga gaa gc gac
      f gt gtl rg rgc rgall hg
      trash
    )
    for fn in "${required[@]}"; do
      if [[ "$(type -t "${fn}" 2>/dev/null)" != "function" ]]; then
        printf "missing:%s\n" "${fn}" >&2
        exit 1
      fi
    done
    retired=(j)
    for old in "${retired[@]}"; do
      if type -t "${old}" >/dev/null 2>&1; then
        printf "retired_present:%s\n" "${old}" >&2
        exit 1
      fi
    done
    printf "inventory_ok:%d\n" "${#required[@]}"
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${output}" == 'inventory_ok:43' ]]
}

@test 'clipboard: clip, pc, and cliprun dispatch to wl-copy under WAYLAND_DISPLAY with trim support' {
  build_minimal_bin
  local wl_args="${TEST_FIXTURE_ROOT}/wl_copy.args"
  local wl_data="${TEST_FIXTURE_ROOT}/wl_copy.data"

  create_mock_cmd "${MOCK_BIN}" 'wl-copy' <<EOF
printf '%s\n' "\$*" >'${wl_args}'
cat >'${wl_data}'
EOF

  # clip preserves stdin verbatim by default and passes --trim-newline with -n.
  run --separate-stderr env PATH="${MOCK_BIN}:${MINIMAL_BIN}" WAYLAND_DISPLAY='wayland-0' DISPLAY='' \
    /usr/bin/bash --noprofile --norc -ic '
      . "${HOME}/.bashrc.d/loader.sh"
      printf "hello\n" | clip
    ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "$(cat -- "${wl_args}")" == '' ]]
  [[ "$(cat -- "${wl_data}")" == 'hello' ]]
  [[ "$(wc -c <"${wl_data}")" -eq 6 ]]

  run --separate-stderr env PATH="${MOCK_BIN}:${MINIMAL_BIN}" WAYLAND_DISPLAY='wayland-0' DISPLAY='' \
    /usr/bin/bash --noprofile --norc -ic '
      . "${HOME}/.bashrc.d/loader.sh"
      printf "trimmed\n" | clip -n
    ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "$(cat -- "${wl_args}")" == '--trim-newline' ]]
  [[ "$(cat -- "${wl_data}")" == 'trimmed' ]]

  # pc prints pwd with newline and pipes path without trailing newline to clipboard.
  local work_dir="${TEST_FIXTURE_ROOT}/clip_cwd"
  mkdir -m '0700' -- "${work_dir}"
  run --separate-stderr env PATH="${MOCK_BIN}:${MINIMAL_BIN}" WAYLAND_DISPLAY='wayland-0' DISPLAY='' \
    /usr/bin/bash --noprofile --norc -ic '
      . "${HOME}/.bashrc.d/loader.sh"
      cd -- "'"${work_dir}"'" || exit 1
      pc
    ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${output}" == "${work_dir}" ]]
  [[ "$(cat -- "${wl_args}")" == '' ]]
  [[ "$(cat -- "${wl_data}")" == "${work_dir}" ]]
  [[ "$(wc -c <"${wl_data}")" -eq "${#work_dir}" ]]

  # cliprun executes a command, prints its stdout, and copies stdout with optional -n trim.
  run --separate-stderr env PATH="${MOCK_BIN}:${MINIMAL_BIN}" WAYLAND_DISPLAY='wayland-0' DISPLAY='' \
    /usr/bin/bash --noprofile --norc -ic '
      . "${HOME}/.bashrc.d/loader.sh"
      cliprun -n -- printf "line1\nline2\n"
    ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${lines[0]}" == 'line1' ]]
  [[ "${lines[1]}" == 'line2' ]]
  [[ "$(cat -- "${wl_args}")" == '--trim-newline' ]]
  [[ "$(cat -- "${wl_data}")" == $'line1\nline2' ]]
  [[ "$(wc -c <"${wl_data}")" -eq 12 ]]
}

@test 'clipboard: clip falls back to xclip and xsel under DISPLAY when Wayland is inactive' {
  build_minimal_bin
  local xclip_args="${TEST_FIXTURE_ROOT}/xclip.args"
  local xclip_data="${TEST_FIXTURE_ROOT}/xclip.data"
  local xsel_args="${TEST_FIXTURE_ROOT}/xsel.args"
  local xsel_data="${TEST_FIXTURE_ROOT}/xsel.data"

  create_mock_cmd "${MOCK_BIN}" 'xclip' <<EOF
printf '%s\n' "\$*" >'${xclip_args}'
cat >'${xclip_data}'
EOF
  create_mock_cmd "${MOCK_BIN}" 'xsel' <<EOF
printf '%s\n' "\$*" >'${xsel_args}'
cat >'${xsel_data}'
EOF

  # Prefer xclip when DISPLAY is set and WAYLAND_DISPLAY is empty.
  run --separate-stderr env PATH="${MOCK_BIN}:${MINIMAL_BIN}" WAYLAND_DISPLAY='' DISPLAY=':0' \
    /usr/bin/bash --noprofile --norc -ic '
      . "${HOME}/.bashrc.d/loader.sh"
      printf "x11_val\n" | clip --trim
    ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "$(cat -- "${xclip_args}")" == '-selection clipboard -rmlastnl' ]]
  [[ "$(cat -- "${xclip_data}")" == 'x11_val' ]]
  [ ! -e "${xsel_args}" ]

  # Fall back to xsel when xclip is absent.
  rm -f -- "${MOCK_BIN}/xclip"
  run --separate-stderr env PATH="${MOCK_BIN}:${MINIMAL_BIN}" WAYLAND_DISPLAY='' DISPLAY=':0' \
    /usr/bin/bash --noprofile --norc -ic '
      . "${HOME}/.bashrc.d/loader.sh"
      printf "xsel_val\n" | clip -n
    ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "$(cat -- "${xsel_args}")" == '--clipboard --input --trim' ]]
  [[ "$(cat -- "${xsel_data}")" == 'xsel_val' ]]
}

@test 'clipboard: clip, pc, and cliprun fail closed on missing backend, bad options, and failed commands' {
  build_minimal_bin
  local wl_marker="${TEST_FIXTURE_ROOT}/wl_called"

  # Missing backend returns 127 cleanly for clip and pc.
  run -127 --separate-stderr env PATH="${MINIMAL_BIN}" WAYLAND_DISPLAY='wayland-0' DISPLAY=':0' \
    /usr/bin/bash --noprofile --norc -ic '
      . "${HOME}/.bashrc.d/loader.sh"
      printf "x" | clip
    ' </dev/null
  [[ "${stderr}" == *'no Wayland/X11 clipboard tool available'* ]]

  # Help and usage validation for clip and cliprun.
  run --separate-stderr env PATH="${MINIMAL_BIN}" /usr/bin/bash --noprofile --norc -ic '
    . "${HOME}/.bashrc.d/loader.sh"
    clip --help
    cliprun --help
    clip --bogus 2>/dev/null; printf "clip_bad=%d\n" "$?"
    cliprun --bogus true 2>/dev/null; printf "cliprun_bad=%d\n" "$?"
    cliprun 2>/dev/null; printf "cliprun_empty=%d\n" "$?"
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ "${lines[0]}" == 'Usage: clip [-n|--trim]' ]]
  [[ "${lines[1]}" == 'Usage: cliprun [-n|--trim] [--] <command> [args...]' ]]
  [[ "${lines[2]}" == 'clip_bad=2' ]]
  [[ "${lines[3]}" == 'cliprun_bad=2' ]]
  [[ "${lines[4]}" == 'cliprun_empty=2' ]]

  # cliprun must preserve failing command exit status and not touch clipboard.
  create_mock_cmd "${MOCK_BIN}" 'wl-copy' <<EOF
printf 'called\n' >'${wl_marker}'
cat >/dev/null
EOF
  run --separate-stderr env PATH="${MOCK_BIN}:${MINIMAL_BIN}" WAYLAND_DISPLAY='wayland-0' DISPLAY='' \
    /usr/bin/bash --noprofile --norc -ic '
      . "${HOME}/.bashrc.d/loader.sh"
      fail_cmd() { printf "partial_out\n"; return 42; }
      cliprun fail_cmd
    ' </dev/null
  [ "${status}" -eq 42 ]
  [[ "${output}" == 'partial_out' ]]
  [ ! -e "${wl_marker}" ]
}

@test 'shortcuts: ls/ll/tree2 prefer eza while lmax and lsafe always invoke GNU ls' {
  build_minimal_bin
  create_mock_cmd "${MOCK_BIN}" 'eza' <<'EOF'
printf 'MOCK_EZA:%s\n' "$*"
EOF
  create_mock_cmd "${MOCK_BIN}" 'ls' <<'EOF'
printf 'MOCK_LS:%s\n' "$*"
EOF

  run --separate-stderr env PATH="${MOCK_BIN}:${MINIMAL_BIN}" /usr/bin/bash --noprofile --norc -ic '
    . "${HOME}/.bashrc.d/loader.sh"
    ls target_a
    ll target_b
    tree2 target_c
    lmax target_d
    lsafe target_e
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${lines[0]}" == 'MOCK_EZA:--group-directories-first --color=auto target_a' ]]
  [[ "${lines[1]}" == 'MOCK_EZA:-l --group-directories-first --color=auto target_b' ]]
  [[ "${lines[2]}" == 'MOCK_EZA:--tree --group-directories-first --color=auto -L 2 target_c' ]]
  [[ "${lines[3]}" == 'MOCK_LS:'*'--full-time'*'target_d' ]]
  [[ "${lines[4]}" == 'MOCK_LS:'*'-lbAh'*'target_e' ]]
}

@test 'shortcuts: gco, u, myip, as, ai, and st enforce option validation and mock dispatch' {
  build_minimal_bin
  create_mock_cmd "${MOCK_BIN}" 'git' <<'EOF'
printf 'MOCK_GIT:%s\n' "$*"
EOF
  create_mock_cmd "${MOCK_BIN}" 'apt-cache' <<'EOF'
printf 'MOCK_APTCACHE:%s\n' "$*"
EOF
  create_mock_cmd "${MOCK_BIN}" 'apt' <<'EOF'
printf 'MOCK_APT:%s\n' "$*"
EOF
  create_mock_cmd "${MOCK_BIN}" 'curl' <<'EOF'
printf '203.0.113.42\r\n'
EOF
  create_mock_cmd "${MOCK_BIN}" 'speedtest' <<'EOF'
printf 'MOCK_SPEEDTEST:%s\n' "$*"
EOF

  run --separate-stderr env PATH="${MOCK_BIN}:${MINIMAL_BIN}" /usr/bin/bash --noprofile --norc -ic '
    . "${HOME}/.bashrc.d/loader.sh"
    gco -bad 2>/dev/null; printf "gco_bad=%d\n" "$?"
    printf "gco_ok=%s\n" "$(gco main)"
    printf "u_help=%s:%d\n" "$(u)" "$?"
    u --bad 2>/dev/null; printf "u_bad=%d\n" "$?"
    MYIP_URL="http://example.com" myip --run 2>/dev/null; printf "myip_http=%d\n" "$?"
    printf "myip_ok=%s\n" "$(MYIP_URL="https://example.invalid/ip" myip --run)"
    as -x 2>/dev/null; printf "as_bad=%d\n" "$?"
    printf "as_ok=%s\n" "$(as ripgrep)"
    ai foo -x 2>/dev/null; printf "ai_bad=%d\n" "$?"
    printf "ai_ok=%s\n" "$(ai jq)"
    printf "st_ok=%s\n" "$(st --run)"
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${lines[0]}" == 'gco_bad=2' ]]
  [[ "${lines[1]}" == 'gco_ok=MOCK_GIT:checkout main' ]]
  [[ "${lines[2]}" == 'u_help=Usage: u --run:0' ]]
  [[ "${lines[3]}" == 'u_bad=2' ]]
  [[ "${lines[4]}" == 'myip_http=2' ]]
  [[ "${lines[5]}" == 'myip_ok=203.0.113.42' ]]
  [[ "${lines[6]}" == 'as_bad=2' ]]
  [[ "${lines[7]}" == 'as_ok=MOCK_APTCACHE:search -- ripgrep' ]]
  [[ "${lines[8]}" == 'ai_bad=2' ]]
  [[ "${lines[9]}" == 'ai_ok=MOCK_APT:install -- jq' ]]
  [[ "${lines[10]}" == 'st_ok=MOCK_SPEEDTEST:--secure' ]]
}

# --- Standalone decoupling, tool normalizations, cache, lazy stubs, and fzf ---

@test 'decoupling: runtime loads cleanly without bash-k, jq, flock, or optional tools and runs managed.d artifacts' {
  build_minimal_bin

  cat >"${HOME}/.bashrc.d/managed.d/aliases.sh" <<'EOF'
#!/bin/bash
# AUTO-GENERATED BY bash-k
alias greet_managed='printf "managed_alias_ok\n"'
EOF
  chmod '0600' -- "${HOME}/.bashrc.d/managed.d/aliases.sh"

  cat >"${HOME}/.bashrc.d/managed.d/functions.sh" <<'EOF'
#!/bin/bash
# AUTO-GENERATED BY bash-k
managed_fn() {
  printf 'managed_fn_ok:%s\n' "$1"
}
EOF
  chmod '0600' -- "${HOME}/.bashrc.d/managed.d/functions.sh"

  local probe="${TEST_FIXTURE_ROOT}/probe_managed.sh"
  cat >"${probe}" <<'EOF'
greet_managed
managed_fn standalone
EOF
  chmod '0600' -- "${probe}"

  run --separate-stderr env PATH="${MINIMAL_BIN}" /usr/bin/bash --noprofile --norc -ic '
    for absent in bash-k jq flock eza zoxide direnv fzf bat batcat fd fdfind thefuck duf lazygit figlet tput; do
      if command -v "${absent}" >/dev/null 2>&1; then
        printf "tool_leaked:%s\n" "${absent}" >&2
        exit 1
      fi
    done
    . "${HOME}/.bashrc.d/loader.sh"
    rc=$?
    printf "loader_rc=%d\n" "${rc}"
    . "'"${probe}"'"
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${lines[0]}" == 'loader_rc=0' ]]
  [[ "${lines[1]}" == 'managed_alias_ok' ]]
  [[ "${lines[2]}" == 'managed_fn_ok:standalone' ]]
}

@test 'tools: Debian binary normalizations delegate batcat->bat, fdfind->fd, and tealdeer->tldr' {
  build_minimal_bin
  create_mock_cmd "${MOCK_BIN}" 'batcat' <<'EOF'
printf 'MOCK_BATCAT:%s\n' "$*"
EOF
  create_mock_cmd "${MOCK_BIN}" 'fdfind' <<'EOF'
printf 'MOCK_FDFIND:%s\n' "$*"
EOF
  create_mock_cmd "${MOCK_BIN}" 'tealdeer' <<'EOF'
printf 'MOCK_TEALDEER:%s\n' "$*"
EOF

  run --separate-stderr env PATH="${MOCK_BIN}:${MINIMAL_BIN}" /usr/bin/bash --noprofile --norc -ic '
    . "${HOME}/.bashrc.d/loader.sh"
    printf "%s:%s:%s\n" "$(type -t bat)" "$(type -t fd)" "$(type -t tldr)"
    bat --plain README.md
    fd -H pattern
    tldr tar
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${lines[0]}" == 'function:function:function' ]]
  [[ "${lines[1]}" == 'MOCK_BATCAT:--plain README.md' ]]
  [[ "${lines[2]}" == 'MOCK_FDFIND:-H pattern' ]]
  [[ "${lines[3]}" == 'MOCK_TEALDEER:tar' ]]
}

@test 'tools: zoxide and direnv init-hook cache creates 0700/0600 files, hits warm cache, and invalidates on binary change' {
  build_minimal_bin
  local zox_count="${TEST_FIXTURE_ROOT}/zoxide.count"
  local dir_count="${TEST_FIXTURE_ROOT}/direnv.count"

  create_mock_cmd "${MOCK_BIN}" 'zoxide' <<EOF
n=0
[[ -f '${zox_count}' ]] && IFS= read -r n <'${zox_count}'
printf '%d\n' "\$(( n + 1 ))" >'${zox_count}'
cat <<'HOOK'
z() {
  printf 'z_ran:%s\n' "\$*"
}
zi() {
  printf 'zi_ran:%s\n' "\$*"
}
HOOK
EOF

  create_mock_cmd "${MOCK_BIN}" 'direnv' <<EOF
n=0
[[ -f '${dir_count}' ]] && IFS= read -r n <'${dir_count}'
printf '%d\n' "\$(( n + 1 ))" >'${dir_count}'
cat <<'HOOK'
_direnv_hook() {
  printf 'direnv_hook_ran\n'
}
HOOK
EOF

  # Load 1: cold cache generation
  run --separate-stderr env PATH="${MOCK_BIN}:${MINIMAL_BIN}" /usr/bin/bash --noprofile --norc -ic '
    . "${HOME}/.bashrc.d/loader.sh"
    z alpha
    _direnv_hook
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${lines[0]}" == 'z_ran:alpha' ]]
  [[ "${lines[1]}" == 'direnv_hook_ran' ]]
  [[ "$(stat -c '%04a' -- "${XDG_CACHE_HOME}/bashrc.d")" == '0700' ]]
  [[ "$(stat -c '%04a' -- "${XDG_CACHE_HOME}/bashrc.d/zoxide.sh")" == '0600' ]]
  [[ "$(stat -c '%04a' -- "${XDG_CACHE_HOME}/bashrc.d/direnv.sh")" == '0600' ]]
  [[ "$(cat -- "${zox_count}")" == '1' ]]
  [[ "$(cat -- "${dir_count}")" == '1' ]]

  # Load 2: warm cache hit (counters must stay at 1)
  run --separate-stderr env PATH="${MOCK_BIN}:${MINIMAL_BIN}" /usr/bin/bash --noprofile --norc -ic '
    . "${HOME}/.bashrc.d/loader.sh"
    z beta
    _direnv_hook
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${lines[0]}" == 'z_ran:beta' ]]
  [[ "${lines[1]}" == 'direnv_hook_ran' ]]
  [[ "$(cat -- "${zox_count}")" == '1' ]]
  [[ "$(cat -- "${dir_count}")" == '1' ]]

  # Load 3: modifying mock binaries invalidates cache (counters increment to 2)
  printf '# bump v2\n' >>"${MOCK_BIN}/zoxide"
  printf '# bump v2\n' >>"${MOCK_BIN}/direnv"
  run --separate-stderr env PATH="${MOCK_BIN}:${MINIMAL_BIN}" /usr/bin/bash --noprofile --norc -ic '
    . "${HOME}/.bashrc.d/loader.sh"
    z gamma
    _direnv_hook
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${lines[0]}" == 'z_ran:gamma' ]]
  [[ "${lines[1]}" == 'direnv_hook_ran' ]]
  [[ "$(cat -- "${zox_count}")" == '2' ]]
  [[ "$(cat -- "${dir_count}")" == '2' ]]
}

@test 'tools (SC-006): relative XDG_CACHE_HOME falls back to HOME/.cache/bashrc.d and tampered cache is rejected' {
  build_minimal_bin
  create_mock_cmd "${MOCK_BIN}" 'zoxide' <<'EOF'
printf 'z() { printf "z_ok\n"; }\n'
EOF
  create_mock_cmd "${MOCK_BIN}" 'direnv' <<'EOF'
printf '_direnv_hook() { printf "direnv_ok\n"; }\n'
EOF

  # Relative XDG_CACHE_HOME must fall back to $HOME/.cache/bashrc.d.
  run --separate-stderr env PATH="${MOCK_BIN}:${MINIMAL_BIN}" XDG_CACHE_HOME='rel/cache' \
    /usr/bin/bash --noprofile --norc -ic '
      cd -- "'"${TEST_FIXTURE_ROOT}"'" || exit 1
      . "${HOME}/.bashrc.d/loader.sh"
      z
      _direnv_hook
    ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${lines[0]}" == 'z_ok' ]]
  [[ "${lines[1]}" == 'direnv_ok' ]]
  [ -f "${HOME}/.cache/bashrc.d/zoxide.sh" ]
  [ -f "${HOME}/.cache/bashrc.d/direnv.sh" ]
  [ ! -e "${TEST_FIXTURE_ROOT}/rel" ]

  # Tampered mode-0666 cache file and symlinked cache file must be rejected.
  printf 'printf "pwned\n" >"%s/cache_pwn1"\n' "${HOME}" >"${XDG_CACHE_HOME}/bashrc.d/zoxide.sh"
  chmod '0666' -- "${XDG_CACHE_HOME}/bashrc.d/zoxide.sh"

  local poison_target="${TEST_FIXTURE_ROOT}/poison_cache.sh"
  printf 'printf "pwned\n" >"%s/cache_pwn2"\n' "${HOME}" >"${poison_target}"
  chmod '0600' -- "${poison_target}"
  rm -f -- "${XDG_CACHE_HOME}/bashrc.d/direnv.sh"
  ln -s -- "${poison_target}" "${XDG_CACHE_HOME}/bashrc.d/direnv.sh"

  run --separate-stderr env PATH="${MOCK_BIN}:${MINIMAL_BIN}" /usr/bin/bash --noprofile --norc -ic \
    '. "${HOME}/.bashrc.d/loader.sh"' </dev/null
  [ "${status}" -eq 0 ]
  [[ "${stderr}" == *'skipped unsafe file'*'zoxide.sh'*'unsafe mode 666'* ]]
  [[ "${stderr}" == *'skipped unsafe file'*'direnv.sh'*'symlink forbidden'* ]]
  [ ! -e "${HOME}/cache_pwn1" ]
  [ ! -e "${HOME}/cache_pwn2" ]
}

@test 'tools: lazy nvm stub defers load until first call, replaces itself, and rejects mode-0666 nvm.sh' {
  build_minimal_bin
  local nvm_count="${TEST_FIXTURE_ROOT}/nvm.count"
  mkdir -m '0700' -- "${HOME}/.nvm"
  cat >"${HOME}/.nvm/nvm.sh" <<EOF
#!/bin/bash
n=0
[[ -f '${nvm_count}' ]] && IFS= read -r n <'${nvm_count}'
printf '%d\n' "\$(( n + 1 ))" >'${nvm_count}'
nvm() {
  printf 'REAL_NVM:%s\n' "\$*"
}
EOF
  chmod '0600' -- "${HOME}/.nvm/nvm.sh"

  run --separate-stderr env PATH="${MINIMAL_BIN}" /usr/bin/bash --noprofile --norc -ic '
    . "${HOME}/.bashrc.d/loader.sh"
    [[ ! -e "'"${nvm_count}"'" ]] || { printf "nvm_eager\n" >&2; exit 1; }
    [[ "$(type -t nvm)" == "function" ]]
    nvm use 22
    nvm current
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${lines[0]}" == 'REAL_NVM:use 22' ]]
  [[ "${lines[1]}" == 'REAL_NVM:current' ]]
  [[ "$(cat -- "${nvm_count}")" == '1' ]]

  # Unsafe mode-0666 nvm.sh must be rejected on first call.
  rm -f -- "${nvm_count}"
  chmod '0666' -- "${HOME}/.nvm/nvm.sh"
  run --separate-stderr env PATH="${MINIMAL_BIN}" /usr/bin/bash --noprofile --norc -ic '
    . "${HOME}/.bashrc.d/loader.sh"
    nvm use 22
  ' </dev/null
  [ "${status}" -eq 1 ]
  [[ "${stderr}" == *'skipped unsafe file'*'nvm.sh'*'unsafe mode 666'* ]]
  [ ! -e "${nvm_count}" ]
}

@test 'tools: lazy thefuck stub defers alias generation, caches hook via cache_ensure_hook, and replaces itself' {
  build_minimal_bin
  local tf_count="${TEST_FIXTURE_ROOT}/thefuck.count"
  create_mock_cmd "${MOCK_BIN}" 'thefuck' <<EOF
[[ "\${1:-}" == '--alias' ]] || exit 2
n=0
[[ -f '${tf_count}' ]] && IFS= read -r n <'${tf_count}'
printf '%d\n' "\$(( n + 1 ))" >'${tf_count}'
cat <<'HOOK'
fuck() {
  printf 'REAL_FUCK:%s\n' "\$*"
}
HOOK
EOF

  run --separate-stderr env PATH="${MOCK_BIN}:${MINIMAL_BIN}" /usr/bin/bash --noprofile --norc -ic '
    . "${HOME}/.bashrc.d/loader.sh"
    [[ ! -e "'"${tf_count}"'" ]] || { printf "thefuck_eager\n" >&2; exit 1; }
    [[ ! -e "${XDG_CACHE_HOME}/bashrc.d/thefuck.sh" ]] || { printf "thefuck_cached_early\n" >&2; exit 1; }
    [[ "$(type -t fuck)" == "function" ]]
    fuck --yeah
    fuck again
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${lines[0]}" == 'REAL_FUCK:--yeah' ]]
  [[ "${lines[1]}" == 'REAL_FUCK:again' ]]
  [[ "$(cat -- "${tf_count}")" == '1' ]]
  [[ "$(stat -c '%04a' -- "${XDG_CACHE_HOME}/bashrc.d/thefuck.sh")" == '0600' ]]
}

@test 'tools: fzf helpers frg, fman, and fkill enforce -- guards and signal validation' {
  build_minimal_bin
  local rg_args="${TEST_FIXTURE_ROOT}/rg.args"
  local man_k_args="${TEST_FIXTURE_ROOT}/man_k.args"
  local man_open_args="${TEST_FIXTURE_ROOT}/man_open.args"

  create_mock_cmd "${MOCK_BIN}" 'fzf' <<'EOF'
IFS= read -r line || exit 1
printf '%s\n' "${line}"
EOF
  create_mock_cmd "${MOCK_BIN}" 'rg' <<EOF
printf '%s\n' "\$@" >'${rg_args}'
printf 'demo.txt:7:-pattern match\n'
EOF
  create_mock_cmd "${MOCK_BIN}" 'man' <<EOF
if [[ "\${1:-}" == '-k' ]]; then
  printf '%s\n' "\$@" >'${man_k_args}'
  printf 'bash (1) - GNU Bourne-Again SHell\n'
else
  printf '%s\n' "\$@" >'${man_open_args}'
  printf 'MAN_OPEN:%s\n' "\$*"
fi
EOF

  run --separate-stderr env PATH="${MOCK_BIN}:${MINIMAL_BIN}" /usr/bin/bash --noprofile --norc -ic '
    . "${HOME}/.bashrc.d/loader.sh"
    frg -- -pattern
    fman -- -weird
    fkill --bad 2>/dev/null; printf "fkill_bad=%d\n" "$?"
    fkill TERM extra 2>/dev/null; printf "fkill_extra=%d\n" "$?"
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${lines[0]}" == 'demo.txt:7:-pattern match' ]]
  [[ "${lines[1]}" == 'MAN_OPEN:-- bash' ]]
  [[ "${lines[2]}" == 'fkill_bad=2' ]]
  [[ "${lines[3]}" == 'fkill_extra=2' ]]

  local expected_rg=$'--line-number\n--no-heading\n--color=never\n--smart-case\n--\n-pattern\n.'
  local expected_man_k=$'-k\n--\n-weird'
  local expected_man_open=$'--\nbash'
  [[ "$(cat -- "${rg_args}")" == "${expected_rg}" ]]
  [[ "$(cat -- "${man_k_args}")" == "${expected_man_k}" ]]
  [[ "$(cat -- "${man_open_args}")" == "${expected_man_open}" ]]
}
