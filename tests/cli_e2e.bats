#!/usr/bin/env bats
# cli_e2e.bats - Version 1.0.0
# Created: 2026-12-20
# End-to-end behavioral, argument-boundary, fault-injection, immutability,
# manual-render, and attach/detach integration test suite for bash-k CLI.
#
# Usage:
#   bats tests/cli_e2e.bats
#
# Features:
#   - Verifies CLI parsing, CRUD, config, diagnostics, manual, decoupling, and BASH3-001..008
#   - Tests empty-PATH info routes, native parsing, --, CRUD, config, and doctor
#   - Proves immutability, groff manual rendering, and decoupled detach operation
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
  BASH_K_BIN="${REPO_ROOT}/bash-k/bin/bash_k"
  TARGET_DIR="${HOME}/.bashrc.d"
  STATE_DIR="${XDG_STATE_HOME}/bash-k"
  CACHE_DIR="${XDG_CACHE_HOME}/bashrc.d"
  MOCK_BIN="${TEST_FIXTURE_ROOT}/mock_bin"
  mkdir -m '0700' -- "${MOCK_BIN}"
  unset -v EDITOR BASH_K_STORE_LOCK_TIMEOUT NVM_DIR MYIP_URL BASH_COMPLETION_VERSINFO LS_COLORS
}

teardown() {
  fixture_teardown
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

# Return the hex SHA-256 digest of a single file.
file_sha256() {
  local sum=''
  [[ -f "$1" ]] || return 1
  sum="$(sha256sum -- "$1")" || return 1
  printf '%s' "${sum%% *}"
}

# Return zero-padded 4-digit octal file mode.
file_mode() {
  stat -c '%04a' -- "$1"
}

# Populate <dir> with symlinks to strictly specified host binaries.
build_restricted_bin() {
  local dest="$1" cmd='' target=''
  shift
  mkdir -m '0700' -- "${dest}"
  for cmd in "$@"; do
    target="$(type -P "${cmd}")" || return 1
    ln -s -- "${target}" "${dest}/${cmd}"
  done
}

# Write opt-in .bashrc.d v4 loader hook to $HOME/.bashrc with mode 0600.
write_bashrc_hook() {
  cat >"${HOME}/.bashrc" <<'EOF'
# User interactive shell configuration.
if [[ -f "${HOME}/.bashrc.d/loader.sh" ]]; then
  . "${HOME}/.bashrc.d/loader.sh"
fi
EOF
  chmod '0600' -- "${HOME}/.bashrc"
}

# Emit sorted SHA-256 manifest for $HOME/.bashrc, modules/*.sh, and custom.d/*.sh.
immutable_tree_manifest() {
  local -a paths=()
  local file=''
  if [[ -f "${HOME}/.bashrc" ]]; then
    paths+=("${HOME}/.bashrc")
  fi
  for file in "${TARGET_DIR}/modules"/*.sh "${TARGET_DIR}/custom.d"/*.sh; do
    if [[ -f "${file}" ]]; then
      paths+=("${file}")
    fi
  done
  sha256sum -- "${paths[@]}" | LC_ALL=C sort
}

# Assert that an invalid syntax + help invocation exits 2 with stderr synopsis and zero stdout.
assert_bad_help_exits_2() {
  run --separate-stderr env -i PATH='' /bin/bash "${BASH_K_BIN}" "$@" </dev/null
  [ "${status}" -eq 2 ]
  [[ -z "${output}" ]]
  [[ "${stderr}" == *'bash-k:'* ]]
  [[ "${stderr}" == *'Usage:'* ]]
  [[ "${stderr}" == *'--help'* ]]
}

# Assert that an invalid CLI invocation exits 2 with stderr diagnostic + synopsis and zero stdout.
assert_usage_err() {
  run --separate-stderr "${BASH_K_BIN}" "$@" </dev/null
  [ "${status}" -eq 2 ]
  [[ -z "${output}" ]]
  [[ "${stderr}" == *'bash-k:'* ]]
  [[ "${stderr}" == *'Usage:'* ]]
}

# --- 1. Safe Information Routes (BASH3-003, BASH3-004) ---

@test 'BASH3-004: zero-argument invocation works with empty PATH, writes stdout, exits 0, zero stderr, and creates zero state' {
  local conf_sha=''
  conf_sha="$(file_sha256 "${TARGET_DIR}/config.conf")"

  run --separate-stderr env -i PATH='' /bin/bash "${BASH_K_BIN}" </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${lines[0]}" == 'bash-k 1.0.0 - Manage .bashrc.d v4 aliases, functions, settings, and state' ]]
  [[ "${lines[1]}" == 'Usage: bash-k [--dir <path>] <command> [options] [args]' ]]
  [[ "${lines[2]}" == "Run 'bash-k --help' or 'bash-k <command> --help' for details." ]]
  [ ! -e "${STATE_DIR}" ]
  [ ! -e "${TARGET_DIR}/managed.d/aliases.sh" ]
  [ ! -e "${TARGET_DIR}/managed.d/functions.sh" ]
  [[ "$(file_sha256 "${TARGET_DIR}/config.conf")" == "${conf_sha}" ]]
}

@test 'BASH3-003/BASH3-004: top-level and all command/subcommand help routes succeed with empty PATH and zero side effects' {
  local conf_sha=''
  conf_sha="$(file_sha256 "${TARGET_DIR}/config.conf")"

  # Top-level -h and --help
  local flag=''
  for flag in '-h' '--help'; do
    run --separate-stderr env -i PATH='' /bin/bash "${BASH_K_BIN}" "${flag}" </dev/null
    [ "${status}" -eq 0 ]
    [[ -z "${stderr}" ]]
    [[ "${output}" == *'Usage:'*'bash-k [--dir <path>] <command> [options] [args]'* ]]
    [[ "${output}" == *'Global options'*'--dir <path>'* ]]
    [[ "${output}" == *'Commands:'*'alias'*'fn'*'banner'*'theme'*'prompt'*'mod'*'rebuild'*'history'*'rollback'*'status'*'list'*'doctor'* ]]
    [[ "${output}" == *'Exit status:'*'0  Success'*'1  Operational failure'*'2  Usage or input validation error'* ]]
  done

  # Valid absolute --dir combined with -h must not probe nonexistent path
  run --separate-stderr env -i PATH='' /bin/bash "${BASH_K_BIN}" --dir '/nonexistent/abs/path' -h </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${output}" == *'Usage:'* ]]

  # Every command and subcommand help route with zero external tools on PATH
  local -a help_cases=(
    'alias -h'
    'alias --help'
    'alias add -h'
    'alias update --help'
    'fn --help'
    'fn -h'
    'fn add -h'
    'fn edit -h'
    'banner -h'
    'banner set -h'
    'theme -h'
    'theme set -h'
    'prompt -h'
    'prompt set -h'
    'mod -h'
    'mod enable -h'
    'rebuild -h'
    'rebuild --help'
    'history -h'
    'history --help'
    'rollback -h'
    'rollback --help'
    'status -h'
    'status --help'
    'list -h'
    'list --help'
    'doctor -h'
    'doctor --help'
  )
  local spec=''
  local -a argv=()
  for spec in "${help_cases[@]}"; do
    IFS=' ' read -r -a argv <<<"${spec}"
    run --separate-stderr env -i PATH='' /bin/bash "${BASH_K_BIN}" "${argv[@]}" </dev/null
    [ "${status}" -eq 0 ]
    [[ -z "${stderr}" ]]
    [[ "${output}" == *"bash-k ${argv[0]} - Command help"* ]]
    [[ "${output}" == *'Usage:'* ]]
  done

  [ ! -e "${STATE_DIR}" ]
  [[ "$(file_sha256 "${TARGET_DIR}/config.conf")" == "${conf_sha}" ]]
}

@test 'BASH3-004/BASH3-005: invalid syntax combined with help exits 2 with stderr diagnostic and synopsis and zero effects' {
  local conf_sha=''
  conf_sha="$(file_sha256 "${TARGET_DIR}/config.conf")"

  assert_bad_help_exits_2 --bogus -h
  assert_bad_help_exits_2 -h --bogus
  assert_bad_help_exits_2 -h extra
  assert_bad_help_exits_2 bogus -h
  assert_bad_help_exits_2 --dir rel -h
  assert_bad_help_exits_2 --dir -h
  assert_bad_help_exits_2 alias --bogus -h
  assert_bad_help_exits_2 alias bogus -h
  assert_bad_help_exits_2 alias -h extra
  assert_bad_help_exits_2 alias add --tool 'bad tool!' -h
  assert_bad_help_exits_2 fn add --file a --stdin -h
  assert_bad_help_exits_2 history --limit 0 -h
  assert_bad_help_exits_2 status -h extra

  [ ! -e "${STATE_DIR}" ]
  [[ "$(file_sha256 "${TARGET_DIR}/config.conf")" == "${conf_sha}" ]]
}

# --- 2. Argument Parsing, Boundaries, & Exit Status (BASH3-002, BASH3-005) ---

@test 'BASH3-002/BASH3-005: unknown tokens, missing/extra operands, missing values, duplicate singletons, and conflicting flags exit 2' {
  # Unknown commands, subcommands, and options
  assert_usage_err bogus
  assert_usage_err --dir "${TARGET_DIR}"
  assert_usage_err --unknown status
  assert_usage_err alias bogus
  assert_usage_err fn bogus
  assert_usage_err banner bogus
  assert_usage_err theme bogus
  assert_usage_err prompt bogus
  assert_usage_err mod bogus
  assert_usage_err alias add --bogus a 'echo x'
  assert_usage_err fn add --bogus myfn
  assert_usage_err banner set --bogus host
  assert_usage_err theme list --bogus
  assert_usage_err prompt show --bogus
  assert_usage_err mod list --bogus
  assert_usage_err history --bogus
  assert_usage_err rollback --bogus last
  assert_usage_err status --bogus

  # Options disallowed for specific subcommands
  assert_usage_err alias rm --tool git a
  assert_usage_err alias list --desc hi
  assert_usage_err fn rm --file a myfn
  assert_usage_err fn rm --stdin myfn
  assert_usage_err fn edit --editor myfn

  # Missing subcommands and missing operands
  assert_usage_err alias
  assert_usage_err fn
  assert_usage_err banner
  assert_usage_err theme
  assert_usage_err prompt
  assert_usage_err mod
  assert_usage_err alias add onlyname
  assert_usage_err alias update onlyname
  assert_usage_err alias rm
  assert_usage_err alias enable
  assert_usage_err alias disable
  assert_usage_err alias show
  assert_usage_err fn add
  assert_usage_err fn edit
  assert_usage_err fn rm
  assert_usage_err fn show
  assert_usage_err banner set
  assert_usage_err banner msg
  assert_usage_err banner font
  assert_usage_err theme set
  assert_usage_err prompt set
  assert_usage_err mod enable
  assert_usage_err mod disable
  assert_usage_err rollback

  # Extra operands
  assert_usage_err alias add a b c
  assert_usage_err alias list extra
  assert_usage_err alias show a extra
  assert_usage_err fn add a extra
  assert_usage_err fn list extra
  assert_usage_err banner on extra
  assert_usage_err banner off extra
  assert_usage_err banner set a b
  assert_usage_err theme list extra
  assert_usage_err theme set mono extra
  assert_usage_err prompt show extra
  assert_usage_err prompt set twoline extra
  assert_usage_err mod list extra
  assert_usage_err mod enable git extra
  assert_usage_err rebuild extra
  assert_usage_err status extra
  assert_usage_err list extra
  assert_usage_err doctor extra
  assert_usage_err history extra
  assert_usage_err rollback last extra

  # Missing option values
  assert_usage_err --dir
  assert_usage_err alias add --tool
  assert_usage_err alias add --desc
  assert_usage_err fn add --file
  assert_usage_err fn add --tool
  assert_usage_err fn add --desc
  assert_usage_err history --limit

  # Duplicate singletons
  assert_usage_err --dir "${TARGET_DIR}" --dir "${TARGET_DIR}" status
  assert_usage_err alias add --tool git --tool eza a 'echo x'
  assert_usage_err alias add --desc one --desc two a 'echo x'
  assert_usage_err fn add --tool git --tool eza myfn
  assert_usage_err fn add --desc one --desc two myfn
  assert_usage_err history --limit 1 --limit 2

  # Conflicting input flags
  assert_usage_err fn add --file a --stdin myfn
  assert_usage_err fn add --file a --editor myfn
  assert_usage_err fn add --stdin --editor myfn
  assert_usage_err fn add --file a --file b myfn
  assert_usage_err fn add --stdin --stdin myfn
  assert_usage_err fn add --editor --editor myfn
  assert_usage_err fn edit --file a --stdin myfn
  assert_usage_err fn edit --editor myfn

  [ ! -e "${STATE_DIR}" ]
}

@test 'BASH3-002: -- option terminator enforces literal operands across top-level, alias, banner, and history' {
  # Top-level -- -h treats -h as unknown command -> exit 2
  run --separate-stderr "${BASH_K_BIN}" -- -h </dev/null
  [ "${status}" -eq 2 ]
  [[ -z "${output}" ]]
  [[ "${stderr}" == *'unknown command: -h'* ]]

  # alias add -- -h 'echo' treats -h as operand -> rejected as invalid alias identifier (exit 2)
  run --separate-stderr "${BASH_K_BIN}" alias add -- -h 'echo' </dev/null
  [ "${status}" -eq 2 ]
  [[ -z "${output}" ]]
  [[ -n "${stderr}" ]]

  # alias add -- dashcmd '-h --help' preserves literal '-h --help'
  run --separate-stderr "${BASH_K_BIN}" alias add -- dashcmd '-h --help' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${output}" == 'alias add: dashcmd' ]]

  run --separate-stderr "${BASH_K_BIN}" alias show dashcmd </dev/null
  [ "${status}" -eq 0 ]
  [[ "${output}" == *$'\ncommand: -h --help\n'* ]]
  grep -Fq "alias -- dashcmd='-h --help'" "${TARGET_DIR}/managed.d/aliases.sh"

  # banner msg -- '--dash-subtitle' stores literal '--dash-subtitle'
  run --separate-stderr "${BASH_K_BIN}" banner msg -- '--dash-subtitle' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${output}" == 'BANNER_MESSAGE=--dash-subtitle' ]]
  grep -Fxq 'BANNER_MESSAGE=--dash-subtitle' "${TARGET_DIR}/config.conf"

  # history -- succeeds; history -- extra exits 2
  run --separate-stderr "${BASH_K_BIN}" history -- </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${output}" == *'#1'*'dashcmd'* ]]

  run --separate-stderr "${BASH_K_BIN}" history -- extra </dev/null
  [ "${status}" -eq 2 ]
  [[ -z "${output}" ]]
  [[ "${stderr}" == *'unexpected argument: extra'* ]]
}

@test 'cli target: precedence (--dir > BASH_K_DIR > HOME/.bashrc.d) and relative path rejection' {
  local dir_flag="${TEST_FIXTURE_ROOT}/target_flag"
  local dir_env="${TEST_FIXTURE_ROOT}/target_env"
  mkdir -m '0700' -- "${dir_flag}" "${dir_env}"
  cp -R -- "${TARGET_DIR}/." "${dir_flag}/"
  cp -R -- "${TARGET_DIR}/." "${dir_env}/"
  find "${dir_flag}" "${dir_env}" -type 'd' -exec 'chmod' '0700' -- '{}' '+'
  find "${dir_flag}" "${dir_env}" -type 'f' -exec 'chmod' '0600' -- '{}' '+'

  # Configure distinct themes in each directory
  run --separate-stderr "${BASH_K_BIN}" --dir "${dir_flag}" theme set ocean </dev/null
  [ "${status}" -eq 0 ]
  run --separate-stderr env BASH_K_DIR="${dir_env}" "${BASH_K_BIN}" theme set green </dev/null
  [ "${status}" -eq 0 ]
  run --separate-stderr env -u BASH_K_DIR "${BASH_K_BIN}" theme set mono </dev/null
  [ "${status}" -eq 0 ]

  # --dir overrides BASH_K_DIR and $HOME/.bashrc.d
  run --separate-stderr env BASH_K_DIR="${dir_env}" "${BASH_K_BIN}" --dir "${dir_flag}" status </dev/null
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"target_dir: ${dir_flag}"* ]]
  [[ "${output}" == *'theme: ocean'* ]]

  # BASH_K_DIR overrides $HOME/.bashrc.d when --dir is omitted
  run --separate-stderr env BASH_K_DIR="${dir_env}" "${BASH_K_BIN}" status </dev/null
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"target_dir: ${dir_env}"* ]]
  [[ "${output}" == *'theme: green'* ]]

  # Unset BASH_K_DIR falls back to $HOME/.bashrc.d
  run --separate-stderr env -u BASH_K_DIR "${BASH_K_BIN}" status </dev/null
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"target_dir: ${TARGET_DIR}"* ]]
  [[ "${output}" == *'theme: mono'* ]]

  # Relative --dir exits 2
  run --separate-stderr "${BASH_K_BIN}" --dir 'relative/dir' status </dev/null
  [ "${status}" -eq 2 ]
  [[ -z "${output}" ]]
  [[ "${stderr}" == *'must be absolute'* ]]

  # Relative BASH_K_DIR exits 2
  run --separate-stderr env BASH_K_DIR='relative/dir' "${BASH_K_BIN}" status </dev/null
  [ "${status}" -eq 2 ]
  [[ -z "${output}" ]]
  [[ "${stderr}" == *'must be absolute'* ]]
}

# --- 3. alias CRUD ---

@test 'alias: add, show, list, update (preserve/clear --tool and --desc), idempotent disable/enable, and rm' {
  local tricky_cmd="echo 'single' \"double\" \$VAR ; printf 'with spaces'"
  local audit_file="${STATE_DIR}/audit.jsonl"

  # Empty list initially
  run --separate-stderr "${BASH_K_BIN}" alias list </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${output}" == 'No managed aliases.' ]]

  # Add alias with --tool, --desc, and tricky quoting
  run --separate-stderr "${BASH_K_BIN}" alias add --tool eza --desc 'Tricky quote alias' qtest "${tricky_cmd}" </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${output}" == 'alias add: qtest' ]]

  # Show verifies exact preservation
  run --separate-stderr "${BASH_K_BIN}" alias show qtest </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${lines[0]}" == 'name: qtest' ]]
  [[ "${lines[1]}" == 'status: enabled' ]]
  [[ "${lines[2]}" == "command: ${tricky_cmd}" ]]
  [[ "${lines[3]}" == 'tool: eza' ]]
  [[ "${lines[4]}" == 'description: Tricky quote alias' ]]

  # List verifies tab-delimited fields
  run --separate-stderr "${BASH_K_BIN}" alias list </dev/null
  [ "${status}" -eq 0 ]
  [[ "${output}" == $'qtest\tenabled\teza\t'"${tricky_cmd}" ]]

  # Update omitting --tool and --desc preserves both
  run --separate-stderr "${BASH_K_BIN}" alias update qtest "printf 'v2\n'" </dev/null
  [ "${status}" -eq 0 ]
  [[ "${output}" == 'alias update: qtest' ]]

  run --separate-stderr "${BASH_K_BIN}" alias show qtest </dev/null
  [ "${status}" -eq 0 ]
  [[ "${lines[2]}" == "command: printf 'v2\n'" ]]
  [[ "${lines[3]}" == 'tool: eza' ]]
  [[ "${lines[4]}" == 'description: Tricky quote alias' ]]

  # Update explicitly clearing --desc '' preserves --tool
  run --separate-stderr "${BASH_K_BIN}" alias update --desc '' qtest "printf 'v3\n'" </dev/null
  [ "${status}" -eq 0 ]
  run --separate-stderr "${BASH_K_BIN}" alias show qtest </dev/null
  [ "${status}" -eq 0 ]
  [[ "${lines[3]}" == 'tool: eza' ]]
  [[ "${lines[4]}" == 'description: -' ]]

  # Update explicitly clearing --tool ''
  run --separate-stderr "${BASH_K_BIN}" alias update --tool '' qtest "printf 'v4\n'" </dev/null
  [ "${status}" -eq 0 ]
  run --separate-stderr "${BASH_K_BIN}" alias show qtest </dev/null
  [ "${status}" -eq 0 ]
  [[ "${lines[3]}" == 'tool: -' ]]
  [[ "${lines[4]}" == 'description: -' ]]

  # Disable and idempotent repeat disable (audit count unchanged)
  run --separate-stderr "${BASH_K_BIN}" alias disable qtest </dev/null
  [ "${status}" -eq 0 ]
  [[ "${output}" == 'alias disable: qtest' ]]
  ! grep -Fq 'alias -- qtest=' "${TARGET_DIR}/managed.d/aliases.sh"
  run --separate-stderr "${BASH_K_BIN}" alias show qtest </dev/null
  [[ "${lines[1]}" == 'status: disabled' ]]

  local cnt_dis=''
  cnt_dis="$(wc -l <"${audit_file}")"
  run --separate-stderr "${BASH_K_BIN}" alias disable qtest </dev/null
  [ "${status}" -eq 0 ]
  [[ "$(wc -l <"${audit_file}")" == "${cnt_dis}" ]]

  # Enable and idempotent repeat enable (audit count unchanged)
  run --separate-stderr "${BASH_K_BIN}" alias enable qtest </dev/null
  [ "${status}" -eq 0 ]
  [[ "${output}" == 'alias enable: qtest' ]]
  grep -Fq 'alias -- qtest=' "${TARGET_DIR}/managed.d/aliases.sh"

  local cnt_en=''
  cnt_en="$(wc -l <"${audit_file}")"
  run --separate-stderr "${BASH_K_BIN}" alias enable qtest </dev/null
  [ "${status}" -eq 0 ]
  [[ "$(wc -l <"${audit_file}")" == "${cnt_en}" ]]

  # Remove and confirm absence
  run --separate-stderr "${BASH_K_BIN}" alias rm qtest </dev/null
  [ "${status}" -eq 0 ]
  [[ "${output}" == 'alias rm: qtest' ]]

  run --separate-stderr "${BASH_K_BIN}" alias show qtest </dev/null
  [ "${status}" -eq 1 ]
  [[ -n "${stderr}" ]]

  run --separate-stderr "${BASH_K_BIN}" alias list </dev/null
  [ "${status}" -eq 0 ]
  [[ "${output}" == 'No managed aliases.' ]]
}

@test 'alias: rejects reserved words/builtins, invalid identifiers, multiline commands (exit 2), and duplicates/missing/collisions (exit 1)' {
  local bad=''
  for bad in 'if' 'eval' 'alias' 'return' 'for' 'source' '1bad' 'bad;id' 'bad id' ''; do
    run --separate-stderr "${BASH_K_BIN}" alias add "${bad}" 'echo ok' </dev/null
    [ "${status}" -eq 2 ]
    [[ -z "${output}" ]]
    [[ -n "${stderr}" ]]
  done

  # Multiline and CR-bearing alias commands -> exit 2
  run --separate-stderr "${BASH_K_BIN}" alias add multi_bad $'echo one\necho two' </dev/null
  [ "${status}" -eq 2 ]
  [[ -n "${stderr}" ]]

  run --separate-stderr "${BASH_K_BIN}" alias add cr_bad $'echo one\r' </dev/null
  [ "${status}" -eq 2 ]
  [[ -n "${stderr}" ]]

  # Duplicate add -> exit 1
  run --separate-stderr "${BASH_K_BIN}" alias add dup_al 'echo one' </dev/null
  [ "${status}" -eq 0 ]
  run --separate-stderr "${BASH_K_BIN}" alias add dup_al 'echo two' </dev/null
  [ "${status}" -eq 1 ]
  [[ -n "${stderr}" ]]

  # Missing rm -> exit 1
  run --separate-stderr "${BASH_K_BIN}" alias rm missing_al </dev/null
  [ "${status}" -eq 1 ]
  [[ -n "${stderr}" ]]

  # Collision with existing managed function -> exit 1
  run --separate-stderr "${BASH_K_BIN}" fn add --stdin clash_name <<<'printf "fn\n"'
  [ "${status}" -eq 0 ]
  run --separate-stderr "${BASH_K_BIN}" alias add clash_name 'echo clash' </dev/null
  [ "${status}" -eq 1 ]
  [[ -n "${stderr}" ]]
}

# --- 4. fn CRUD ---

@test 'fn: add supports --file, --file -, --stdin, piped non-TTY stdin, and --editor (0600 temp file cleanup), plus show/list/disable/enable/rm' {
  local body_file="${TEST_FIXTURE_ROOT}/fn_file.body"
  local editor_log="${TEST_FIXTURE_ROOT}/editor_add.log"
  local audit_file="${STATE_DIR}/audit.jsonl"

  cat >"${body_file}" <<'EOF'
local target="${1:-.}"
printf "dir='%s'\n" "${target}"
for item in a b; do
  printf 'item:%s\n' "${item}"
done
EOF
  chmod '0600' -- "${body_file}"

  # Empty list initially
  run --separate-stderr "${BASH_K_BIN}" fn list </dev/null
  [ "${status}" -eq 0 ]
  [[ "${output}" == 'No managed functions.' ]]

  # 1. --file <path>
  run --separate-stderr "${BASH_K_BIN}" fn add --file "${body_file}" --tool git --desc 'From file' fn_file </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${output}" == 'fn add: fn_file' ]]

  run --separate-stderr "${BASH_K_BIN}" fn show fn_file </dev/null
  [ "${status}" -eq 0 ]
  [[ "${output}" == *'name: fn_file'* ]]
  [[ "${output}" == *'tool: git'* ]]
  [[ "${output}" == *'description: From file'* ]]
  [[ "${output}" == *"printf \"dir='%s'\\n\" \"\${target}\""* ]]
  [[ "${output}" == *'for item in a b; do'* ]]

  # 2. --file -
  run --separate-stderr /bin/bash -c 'printf "%s\n" '\''printf "dash_file\n"'\'' | "$1" fn add --file - fn_dash' _ "${BASH_K_BIN}"
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  run --separate-stderr "${BASH_K_BIN}" fn show fn_dash </dev/null
  [ "${status}" -eq 0 ]
  [[ "${output}" == *'printf "dash_file\n"'* ]]

  # 3. --stdin
  run --separate-stderr "${BASH_K_BIN}" fn add --stdin fn_stdin <<<$'printf "stdin_1\\n"\nprintf "stdin_2\\n"'
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  run --separate-stderr "${BASH_K_BIN}" fn show fn_stdin </dev/null
  [ "${status}" -eq 0 ]
  [[ "${output}" == *'stdin_1'*'stdin_2'* ]]

  # 4. Piped non-TTY stdin without explicit input flag
  run --separate-stderr /bin/bash -c 'printf "%s\n" '\''printf "piped_body\n"'\'' | "$1" fn add fn_piped' _ "${BASH_K_BIN}"
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  run --separate-stderr "${BASH_K_BIN}" fn show fn_piped </dev/null
  [ "${status}" -eq 0 ]
  [[ "${output}" == *'printf "piped_body\n"'* ]]

  # 5. --editor with mock EDITOR verifying 0600 temp file in $TMPDIR and post-exit cleanup
  create_mock_cmd "${MOCK_BIN}" 'mock_ed_add' <<EOF
tmp="\$1"
mode="\$(stat -c '%04a' -- "\${tmp}")"
printf '%s|%s\n' "\${tmp}" "\${mode}" >'${editor_log}'
cat >"\${tmp}" <<'BODY'
local msg="\${1:-ed}"
printf 'from_editor:%s\n' "\${msg}"
BODY
EOF

  run --separate-stderr env EDITOR="${MOCK_BIN}/mock_ed_add" "${BASH_K_BIN}" fn add --editor --desc 'Editor fn' fn_ed </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${output}" == 'fn add: fn_ed' ]]

  [ -f "${editor_log}" ]
  local ed_line='' ed_tmp='' ed_mode=''
  IFS= read -r ed_line <"${editor_log}"
  ed_tmp="${ed_line%%|*}"
  ed_mode="${ed_line#*|}"
  [[ "${ed_tmp}" == "${TMPDIR%/}/bash_k_fn."* ]]
  [[ "${ed_mode}" == '0600' ]]
  [ ! -e "${ed_tmp}" ]
  [[ -z "$(find "${TMPDIR}" -maxdepth 1 -name 'bash_k_fn.*')" ]]

  run --separate-stderr "${BASH_K_BIN}" fn show fn_ed </dev/null
  [ "${status}" -eq 0 ]
  [[ "${output}" == *'description: Editor fn'* ]]
  [[ "${output}" == *'from_editor:%s'* ]]

  # List shows all 5 sorted functions
  run --separate-stderr "${BASH_K_BIN}" fn list </dev/null
  [ "${status}" -eq 0 ]
  [ "${#lines[@]}" -eq 5 ]
  [[ "${lines[0]}" == $'fn_dash\tenabled\t-\t-' ]]
  [[ "${lines[1]}" == $'fn_ed\tenabled\t-\tEditor fn' ]]
  [[ "${lines[2]}" == $'fn_file\tenabled\tgit\tFrom file' ]]
  [[ "${lines[3]}" == $'fn_piped\tenabled\t-\t-' ]]
  [[ "${lines[4]}" == $'fn_stdin\tenabled\t-\t-' ]]

  # Disable (idempotent), enable (idempotent), and rm
  run --separate-stderr "${BASH_K_BIN}" fn disable fn_ed </dev/null
  [ "${status}" -eq 0 ]
  ! grep -Fq 'fn_ed() {' "${TARGET_DIR}/managed.d/functions.sh"
  local cnt_dis=''
  cnt_dis="$(wc -l <"${audit_file}")"
  run --separate-stderr "${BASH_K_BIN}" fn disable fn_ed </dev/null
  [ "${status}" -eq 0 ]
  [[ "$(wc -l <"${audit_file}")" == "${cnt_dis}" ]]

  run --separate-stderr "${BASH_K_BIN}" fn enable fn_ed </dev/null
  [ "${status}" -eq 0 ]
  grep -Fq 'fn_ed() {' "${TARGET_DIR}/managed.d/functions.sh"
  local cnt_en=''
  cnt_en="$(wc -l <"${audit_file}")"
  run --separate-stderr "${BASH_K_BIN}" fn enable fn_ed </dev/null
  [ "${status}" -eq 0 ]
  [[ "$(wc -l <"${audit_file}")" == "${cnt_en}" ]]

  run --separate-stderr "${BASH_K_BIN}" fn rm fn_ed </dev/null
  [ "${status}" -eq 0 ]
  run --separate-stderr "${BASH_K_BIN}" fn show fn_ed </dev/null
  [ "${status}" -eq 1 ]
}

@test 'fn: edit works via mock EDITOR (pre-populated body), --file, and --stdin while preserving or clearing --tool/--desc' {
  local init_seen="${TEST_FIXTURE_ROOT}/editor_init.seen"
  local edit_log="${TEST_FIXTURE_ROOT}/editor_edit.log"
  local new_file="${TEST_FIXTURE_ROOT}/fn_edit.body"

  run --separate-stderr "${BASH_K_BIN}" fn add --stdin --tool bash --desc 'Keep me' ed_fn <<<$'printf "init_line_1\\n"\nprintf "init_line_2\\n"'
  [ "${status}" -eq 0 ]

  # Edit via mock EDITOR: verify pre-populated existing body, mode 0600, cleanup, and preserved metadata
  create_mock_cmd "${MOCK_BIN}" 'mock_ed_edit' <<EOF
tmp="\$1"
mode="\$(stat -c '%04a' -- "\${tmp}")"
printf '%s|%s\n' "\${tmp}" "\${mode}" >'${edit_log}'
cp -- "\${tmp}" '${init_seen}'
cat >"\${tmp}" <<'BODY'
printf 'edited_line_1\n'
printf 'edited_line_2\n'
BODY
EOF

  run --separate-stderr env EDITOR="${MOCK_BIN}/mock_ed_edit" "${BASH_K_BIN}" fn edit ed_fn </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${output}" == 'fn edit: ed_fn' ]]

  local ed_line='' ed_tmp='' ed_mode=''
  IFS= read -r ed_line <"${edit_log}"
  ed_tmp="${ed_line%%|*}"
  ed_mode="${ed_line#*|}"
  [[ "${ed_tmp}" == "${TMPDIR%/}/bash_k_fn."* ]]
  [[ "${ed_mode}" == '0600' ]]
  [ ! -e "${ed_tmp}" ]
  grep -Fq 'init_line_1' "${init_seen}"
  grep -Fq 'init_line_2' "${init_seen}"

  run --separate-stderr "${BASH_K_BIN}" fn show ed_fn </dev/null
  [ "${status}" -eq 0 ]
  [[ "${output}" == *'tool: bash'* ]]
  [[ "${output}" == *'description: Keep me'* ]]
  [[ "${output}" == *'edited_line_1'*'edited_line_2'* ]]

  # Edit via --file and clear --desc '' while preserving --tool
  cat >"${new_file}" <<'EOF'
printf 'file_edit_v2\n'
EOF
  chmod '0600' -- "${new_file}"

  run --separate-stderr "${BASH_K_BIN}" fn edit --file "${new_file}" --desc '' ed_fn </dev/null
  [ "${status}" -eq 0 ]
  run --separate-stderr "${BASH_K_BIN}" fn show ed_fn </dev/null
  [ "${status}" -eq 0 ]
  [[ "${output}" == *'tool: bash'* ]]
  [[ "${output}" == *'description: -'* ]]
  [[ "${output}" == *'file_edit_v2'* ]]

  # Edit via --stdin and clear --tool ''
  run --separate-stderr "${BASH_K_BIN}" fn edit --stdin --tool '' ed_fn <<<'printf "stdin_edit_v3\n"'
  [ "${status}" -eq 0 ]
  run --separate-stderr "${BASH_K_BIN}" fn show ed_fn </dev/null
  [ "${status}" -eq 0 ]
  [[ "${output}" == *'tool: -'* ]]
  [[ "${output}" == *'stdin_edit_v3'* ]]
}

@test 'fn: pre-commit bash -n gate and failing mock EDITOR fail closed with exit 1, zero temp residue, and unchanged live SHA-256' {
  local reg_file="${STATE_DIR}/registry.json"
  local audit_file="${STATE_DIR}/audit.jsonl"
  local fns_file="${TARGET_DIR}/managed.d/functions.sh"
  local fail_log="${TEST_FIXTURE_ROOT}/editor_fail.log"

  run --separate-stderr "${BASH_K_BIN}" fn add --stdin good_fn <<<'printf "healthy\n"'
  [ "${status}" -eq 0 ]

  local sha_reg='' sha_aud='' sha_fns=''
  sha_reg="$(file_sha256 "${reg_file}")"
  sha_aud="$(file_sha256 "${audit_file}")"
  sha_fns="$(file_sha256 "${fns_file}")"

  # 1. Malformed body on fn add -> exit 1, live files unchanged
  run --separate-stderr "${BASH_K_BIN}" fn add --stdin broken_add <<<'if true; then echo missing_fi'
  [ "${status}" -eq 1 ]
  [[ -n "${stderr}" ]]
  [[ "$(file_sha256 "${reg_file}")" == "${sha_reg}" ]]
  [[ "$(file_sha256 "${audit_file}")" == "${sha_aud}" ]]
  [[ "$(file_sha256 "${fns_file}")" == "${sha_fns}" ]]

  # 2. Malformed body on fn edit -> exit 1, live files unchanged
  run --separate-stderr "${BASH_K_BIN}" fn edit --stdin good_fn <<<'for i in 1 2; do echo "$i"'
  [ "${status}" -eq 1 ]
  [[ -n "${stderr}" ]]
  [[ "$(file_sha256 "${reg_file}")" == "${sha_reg}" ]]
  [[ "$(file_sha256 "${audit_file}")" == "${sha_aud}" ]]
  [[ "$(file_sha256 "${fns_file}")" == "${sha_fns}" ]]

  # 3. Failing mock EDITOR on fn add and fn edit -> exit 1, temp file cleaned up, live files unchanged
  create_mock_cmd "${MOCK_BIN}" 'mock_ed_fail' <<EOF
printf '%s\n' "\$1" >'${fail_log}'
printf 'printf "partial"\n' >"\$1"
exit 1
EOF

  run --separate-stderr env EDITOR="${MOCK_BIN}/mock_ed_fail" "${BASH_K_BIN}" fn add --editor ed_fail_fn </dev/null
  [ "${status}" -eq 1 ]
  [[ "${stderr}" == *'editor exited with error'* ]]
  local failed_tmp=''
  IFS= read -r failed_tmp <"${fail_log}"
  [ ! -e "${failed_tmp}" ]
  [[ -z "$(find "${TMPDIR}" -maxdepth 1 -name 'bash_k_fn.*')" ]]
  [[ "$(file_sha256 "${reg_file}")" == "${sha_reg}" ]]
  [[ "$(file_sha256 "${audit_file}")" == "${sha_aud}" ]]
  [[ "$(file_sha256 "${fns_file}")" == "${sha_fns}" ]]

  run --separate-stderr env EDITOR="${MOCK_BIN}/mock_ed_fail" "${BASH_K_BIN}" fn edit good_fn </dev/null
  [ "${status}" -eq 1 ]
  [[ "${stderr}" == *'editor exited with error'* ]]
  IFS= read -r failed_tmp <"${fail_log}"
  [ ! -e "${failed_tmp}" ]
  [[ -z "$(find "${TMPDIR}" -maxdepth 1 -name 'bash_k_fn.*')" ]]
  [[ "$(file_sha256 "${reg_file}")" == "${sha_reg}" ]]
  [[ "$(file_sha256 "${audit_file}")" == "${sha_aud}" ]]
  [[ "$(file_sha256 "${fns_file}")" == "${sha_fns}" ]]
}

# --- 5. Configuration Commands ---

@test 'config: banner, theme, prompt, and mod commands update config.conf, preserve canonical module order, and reject invalid values' {
  local conf_file="${TARGET_DIR}/config.conf"
  local audit_file="${STATE_DIR}/audit.jsonl"

  # banner: set, msg, empty msg clear, font, on, off
  run --separate-stderr "${BASH_K_BIN}" banner set devbox </dev/null
  [ "${status}" -eq 0 ]
  [[ "${output}" == 'BANNER_LOGO=devbox' ]]
  grep -Fxq 'BANNER_LOGO=devbox' "${conf_file}"

  run --separate-stderr "${BASH_K_BIN}" banner msg 'Welcome team' </dev/null
  [ "${status}" -eq 0 ]
  grep -Fxq 'BANNER_MESSAGE=Welcome team' "${conf_file}"

  run --separate-stderr "${BASH_K_BIN}" banner msg '' </dev/null
  [ "${status}" -eq 0 ]
  grep -Fxq 'BANNER_MESSAGE=' "${conf_file}"

  run --separate-stderr "${BASH_K_BIN}" banner font standard </dev/null
  [ "${status}" -eq 0 ]
  grep -Fxq 'BANNER_FONT=standard' "${conf_file}"

  run --separate-stderr "${BASH_K_BIN}" banner on </dev/null
  [ "${status}" -eq 0 ]
  grep -Fxq 'BANNER=true' "${conf_file}"

  run --separate-stderr "${BASH_K_BIN}" banner off </dev/null
  [ "${status}" -eq 0 ]
  grep -Fxq 'BANNER=false' "${conf_file}"

  # banner invalid values -> exit 2
  local long65='' long121=''
  printf -v long65 '%65s' ''
  long65="${long65// /a}"
  printf -v long121 '%121s' ''
  long121="${long121// /b}"
  run --separate-stderr "${BASH_K_BIN}" banner font 'bad font!' </dev/null
  [ "${status}" -eq 2 ]
  run --separate-stderr "${BASH_K_BIN}" banner set "${long65}" </dev/null
  [ "${status}" -eq 2 ]
  run --separate-stderr "${BASH_K_BIN}" banner msg "${long121}" </dev/null
  [ "${status}" -eq 2 ]

  # theme: list active marker and set all valid themes
  local th=''
  for th in 'mono' 'green' 'ocean' '0'; do
    run --separate-stderr "${BASH_K_BIN}" theme set "${th}" </dev/null
    [ "${status}" -eq 0 ]
    [[ "${output}" == "THEME=${th}" ]]
    run --separate-stderr "${BASH_K_BIN}" theme list </dev/null
    [ "${status}" -eq 0 ]
    grep -Fxq "* ${th}" <<<"${output}"
    [ "$(grep -c '^\* ' <<<"${output}")" -eq 1 ]
  done
  run --separate-stderr "${BASH_K_BIN}" theme set neon </dev/null
  [ "${status}" -eq 2 ]

  # prompt: show and set all valid styles
  local ps=''
  for ps in 'twoline' 'distro' 'twoline_color'; do
    run --separate-stderr "${BASH_K_BIN}" prompt set "${ps}" </dev/null
    [ "${status}" -eq 0 ]
    [[ "${output}" == "PROMPT_STYLE=${ps}" ]]
    run --separate-stderr "${BASH_K_BIN}" prompt show </dev/null
    [ "${status}" -eq 0 ]
    [[ "${lines[0]}" == "PROMPT_STYLE=${ps}" ]]
    [[ "${lines[1]}" == 'THEME=0' ]]
  done
  run --separate-stderr "${BASH_K_BIN}" prompt set powerline </dev/null
  [ "${status}" -eq 2 ]

  # mod: list, disable (idempotent), enable (canonical order restored & idempotent), unknown -> exit 2
  run --separate-stderr "${BASH_K_BIN}" mod list </dev/null
  [ "${status}" -eq 0 ]
  [ "${#lines[@]}" -eq 13 ]
  grep -Fxq $'banner\tenabled\tpresent' <<<"${output}"

  run --separate-stderr "${BASH_K_BIN}" mod disable banner </dev/null
  [ "${status}" -eq 0 ]
  run --separate-stderr "${BASH_K_BIN}" mod list </dev/null
  grep -Fxq $'banner\tdisabled\tpresent' <<<"${output}"

  local cnt_dis=''
  cnt_dis="$(wc -l <"${audit_file}")"
  run --separate-stderr "${BASH_K_BIN}" mod disable banner </dev/null
  [ "${status}" -eq 0 ]
  [[ "$(wc -l <"${audit_file}")" == "${cnt_dis}" ]]

  # Disable theme as well, then re-enable banner before theme -> canonical order must still place theme before banner
  run --separate-stderr "${BASH_K_BIN}" mod disable theme </dev/null
  [ "${status}" -eq 0 ]
  run --separate-stderr "${BASH_K_BIN}" mod enable banner </dev/null
  [ "${status}" -eq 0 ]
  run --separate-stderr "${BASH_K_BIN}" mod enable theme </dev/null
  [ "${status}" -eq 0 ]
  grep -Fxq 'MODULES_ENABLED=shellopts,history,theme,banner,prompt,system,files,nav,search,git,pkg,net,tools' "${conf_file}"

  local cnt_en=''
  cnt_en="$(wc -l <"${audit_file}")"
  run --separate-stderr "${BASH_K_BIN}" mod enable theme </dev/null
  [ "${status}" -eq 0 ]
  [[ "$(wc -l <"${audit_file}")" == "${cnt_en}" ]]

  run --separate-stderr "${BASH_K_BIN}" mod disable unknown_mod </dev/null
  [ "${status}" -eq 2 ]
  run --separate-stderr "${BASH_K_BIN}" mod enable unknown_mod </dev/null
  [ "${status}" -eq 2 ]
}

# --- 6. rebuild, history, rollback, status, list ---

@test 'rebuild: recovers deleted and corrupted managed.d/*.sh deterministically with header and mode 0600' {
  local aliases_file="${TARGET_DIR}/managed.d/aliases.sh"
  local fns_file="${TARGET_DIR}/managed.d/functions.sh"

  run --separate-stderr "${BASH_K_BIN}" alias add --desc 'Rebuilt alias' rb_a 'echo rebuilt_a' </dev/null
  [ "${status}" -eq 0 ]
  run --separate-stderr "${BASH_K_BIN}" fn add --stdin --desc 'Rebuilt fn' rb_fn <<<'printf "rebuilt_fn\n"'
  [ "${status}" -eq 0 ]

  local sha_a='' sha_f=''
  sha_a="$(file_sha256 "${aliases_file}")"
  sha_f="$(file_sha256 "${fns_file}")"

  # Delete aliases.sh and corrupt functions.sh
  rm -f -- "${aliases_file}"
  printf '# corrupted\nif then broken\n' >"${fns_file}"

  run --separate-stderr "${BASH_K_BIN}" rebuild </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${output}" == "rebuilt: ${TARGET_DIR}/managed.d/{aliases,functions}.sh" ]]

  [ -f "${aliases_file}" ]
  [ -f "${fns_file}" ]
  [[ "$(file_sha256 "${aliases_file}")" == "${sha_a}" ]]
  [[ "$(file_sha256 "${fns_file}")" == "${sha_f}" ]]
  [[ "$(file_mode "${aliases_file}")" == '0600' ]]
  [[ "$(file_mode "${fns_file}")" == '0600' ]]
  grep -Fq '# AUTO-GENERATED BY bash-k' "${aliases_file}"
  grep -Fq '# AUTO-GENERATED BY bash-k' "${fns_file}"
  bash --noprofile --norc -n "${aliases_file}"
  bash --noprofile --norc -n "${fns_file}"
}

@test 'history/rollback: history (--limit) and rollback (last and event-id) across alias, function, and config keep audit.jsonl monotonic' {
  local audit_file="${STATE_DIR}/audit.jsonl"

  # Empty history initially
  run --separate-stderr "${BASH_K_BIN}" history </dev/null
  [ "${status}" -eq 0 ]
  [[ "${output}" == 'No audit events recorded.' ]]

  # Invalid limits -> exit 2
  run --separate-stderr "${BASH_K_BIN}" history --limit 0 </dev/null
  [ "${status}" -eq 2 ]
  run --separate-stderr "${BASH_K_BIN}" history --limit abc </dev/null
  [ "${status}" -eq 2 ]

  # Record 4 mutations across alias, function, config, alias update
  run --separate-stderr "${BASH_K_BIN}" alias add rb_al 'echo v1' </dev/null
  [ "${status}" -eq 0 ]
  run --separate-stderr "${BASH_K_BIN}" fn add --stdin rb_fn <<<'printf "fn_v1\n"'
  [ "${status}" -eq 0 ]
  run --separate-stderr "${BASH_K_BIN}" theme set ocean </dev/null
  [ "${status}" -eq 0 ]
  run --separate-stderr "${BASH_K_BIN}" alias update rb_al 'echo v2' </dev/null
  [ "${status}" -eq 0 ]

  # Full history has 4 events; --limit 2 shows only #3 and #4
  run --separate-stderr "${BASH_K_BIN}" history </dev/null
  [ "${status}" -eq 0 ]
  [ "${#lines[@]}" -eq 4 ]
  [[ "${lines[0]}" == '#1'*$'\tadd\talias\trb_al' ]]
  [[ "${lines[3]}" == '#4'*$'\tupdate\talias\trb_al' ]]

  run --separate-stderr "${BASH_K_BIN}" history --limit 2 </dev/null
  [ "${status}" -eq 0 ]
  [ "${#lines[@]}" -eq 2 ]
  [[ "${lines[0]}" == '#3'*$'\tset\tconfig\tTHEME' ]]
  [[ "${lines[1]}" == '#4'*$'\tupdate\talias\trb_al' ]]

  # Rollback last (event #4: alias update -> restores echo v1)
  run --separate-stderr "${BASH_K_BIN}" rollback last </dev/null
  [ "${status}" -eq 0 ]
  [[ "${output}" == 'rolled back: last' ]]
  run --separate-stderr "${BASH_K_BIN}" alias show rb_al </dev/null
  [ "${status}" -eq 0 ]
  [[ "${output}" == *$'\ncommand: echo v1\n'* ]]

  # Rollback event #3 (config THEME -> restores mono)
  run --separate-stderr "${BASH_K_BIN}" rollback 3 </dev/null
  [ "${status}" -eq 0 ]
  [[ "${output}" == 'rolled back: 3' ]]
  run --separate-stderr "${BASH_K_BIN}" theme list </dev/null
  [ "${status}" -eq 0 ]
  grep -Fxq '* mono' <<<"${output}"

  # Rollback event #2 (fn add rb_fn -> removes rb_fn)
  run --separate-stderr "${BASH_K_BIN}" rollback 2 </dev/null
  [ "${status}" -eq 0 ]
  [[ "${output}" == 'rolled back: 2' ]]
  run --separate-stderr "${BASH_K_BIN}" fn show rb_fn </dev/null
  [ "${status}" -eq 1 ]

  # Verify audit.jsonl grew monotonically to 7 events (never truncated) with target_event_id
  [ "$(wc -l <"${audit_file}")" -eq 7 ]
  jq -se '
    [.[].id] == [1,2,3,4,5,6,7]
    and .[4].op == "rollback" and .[4].target_event_id == 4
    and .[5].op == "rollback" and .[5].target_event_id == 3
    and .[6].op == "rollback" and .[6].target_event_id == 2
  ' "${audit_file}" >/dev/null

  run --separate-stderr "${BASH_K_BIN}" history --limit 3 </dev/null
  [ "${status}" -eq 0 ]
  [[ "${lines[0]}" == '#5'*$'\ttarget=#4' ]]
  [[ "${lines[1]}" == '#6'*$'\ttarget=#3' ]]
  [[ "${lines[2]}" == '#7'*$'\ttarget=#2' ]]

  # Invalid rollback selectors
  run --separate-stderr "${BASH_K_BIN}" rollback 0 </dev/null
  [ "${status}" -eq 2 ]
  run --separate-stderr "${BASH_K_BIN}" rollback nope </dev/null
  [ "${status}" -eq 2 ]
  run --separate-stderr "${BASH_K_BIN}" rollback 999 </dev/null
  [ "${status}" -eq 1 ]
}

@test 'status: reports target/state dirs, config settings, managed counts, compiled files, custom count, and audit count accurately' {
  printf '#!/bin/bash\n' >"${TARGET_DIR}/custom.d/one.sh"
  printf '#!/bin/bash\n' >"${TARGET_DIR}/custom.d/two.sh"
  chmod '0600' -- "${TARGET_DIR}/custom.d/one.sh" "${TARGET_DIR}/custom.d/two.sh"

  run --separate-stderr "${BASH_K_BIN}" alias add st_a1 'echo 1' </dev/null
  [ "${status}" -eq 0 ]
  run --separate-stderr "${BASH_K_BIN}" alias add st_a2 'echo 2' </dev/null
  [ "${status}" -eq 0 ]
  run --separate-stderr "${BASH_K_BIN}" alias disable st_a2 </dev/null
  [ "${status}" -eq 0 ]
  run --separate-stderr "${BASH_K_BIN}" fn add --stdin st_fn <<<'printf "fn\n"'
  [ "${status}" -eq 0 ]
  run --separate-stderr "${BASH_K_BIN}" theme set green </dev/null
  [ "${status}" -eq 0 ]
  run --separate-stderr "${BASH_K_BIN}" prompt set twoline </dev/null
  [ "${status}" -eq 0 ]
  run --separate-stderr "${BASH_K_BIN}" banner set statusbox </dev/null
  [ "${status}" -eq 0 ]

  run --separate-stderr "${BASH_K_BIN}" status </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  grep -Fxq "target_dir: ${TARGET_DIR}" <<<"${output}"
  grep -Fxq "state_dir: ${STATE_DIR}" <<<"${output}"
  grep -Fxq 'config_file: present' <<<"${output}"
  grep -Fxq 'theme: green' <<<"${output}"
  grep -Fxq 'prompt: twoline' <<<"${output}"
  grep -Fxq 'banner: false (logo=statusbox, font=smslant)' <<<"${output}"
  grep -Fxq 'modules_enabled: 13/13' <<<"${output}"
  grep -Fxq 'managed_aliases: 1/2 enabled' <<<"${output}"
  grep -Fxq 'managed_functions: 1/1 enabled' <<<"${output}"
  grep -Fxq 'compiled_aliases: present' <<<"${output}"
  grep -Fxq 'compiled_functions: present' <<<"${output}"
  grep -Fxq 'custom_files: 2' <<<"${output}"
  grep -Fxq 'audit_events: 7 (latest: #7 (set config BANNER_LOGO))' <<<"${output}"
}

@test 'list: displays [managed], [manual] (without executing custom.d/canary.sh), and [core] (excluding _ private helpers)' {
  local canary_marker="${HOME}/canary_executed"

  run --separate-stderr "${BASH_K_BIN}" alias add m_alias 'echo managed_ok' </dev/null
  [ "${status}" -eq 0 ]
  run --separate-stderr "${BASH_K_BIN}" fn add --stdin --tool bash m_fn <<<'printf "managed_fn\n"'
  [ "${status}" -eq 0 ]

  cat >"${TARGET_DIR}/custom.d/canary.sh" <<EOF
#!/bin/bash
printf 'SIDE_EFFECT\n' >'${canary_marker}'
alias manual_al='echo from_manual'
manual_fn() {
  printf 'manual_fn\n'
}
EOF
  chmod '0600' -- "${TARGET_DIR}/custom.d/canary.sh"

  run --separate-stderr "${BASH_K_BIN}" list </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [ ! -e "${canary_marker}" ]

  grep -Fxq $'[managed]\talias\tm_alias\tenabled\techo managed_ok' <<<"${output}"
  grep -Fxq $'[managed]\tfunction\tm_fn\tenabled\ttool=bash' <<<"${output}"
  grep -Fxq $'[manual]\talias\tmanual_al\tcustom.d/canary.sh' <<<"${output}"
  grep -Fxq $'[manual]\tfunction\tmanual_fn\tcustom.d/canary.sh' <<<"${output}"
  grep -Fxq $'[core]\tfunction\treload\tmodules/system.sh' <<<"${output}"

  # Private _* helpers from modules/*.sh must be excluded
  ! grep -Fq '_files_init_ls_colors' <<<"${output}"
  ! grep -Fq '_files_ls_gnu' <<<"${output}"
  ! grep -Fq '_files_view' <<<"${output}"
  ! grep -Fq '_search_grep' <<<"${output}"
}

# --- 7. doctor Diagnostics ---

@test 'doctor: exits 0 with 0 warnings and 0 failures on a healthy fixture with .bashrc hook' {
  write_bashrc_hook
  run --separate-stderr "${BASH_K_BIN}" alias add --tool bash doc_ok 'echo ok' </dev/null
  [ "${status}" -eq 0 ]

  run --separate-stderr "${BASH_K_BIN}" doctor </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${output}" == *"[OK] target directory: ${TARGET_DIR}"* ]]
  [[ "${output}" == *'[OK] config.conf parsed cleanly'* ]]
  [[ "${output}" == *'[OK] registry.json schema valid'* ]]
  [[ "${output}" == *'[OK] audit.jsonl integrity valid'* ]]
  [[ "${output}" == *'[OK] .bashrc loader hook detected'* ]]
  [[ "${output}" == *'0 warnings, 0 failures'* ]]
}

@test 'doctor: reports [WARN] and exits 0 for missing .bashrc hook, missing --tool, stale cache, and 0644 file' {
  # Missing .bashrc hook (do not create $HOME/.bashrc)
  # Missing declared --tool binary
  run --separate-stderr "${BASH_K_BIN}" alias add --tool missing_bin_xyz_987 warn_al 'echo hi' </dev/null
  [ "${status}" -eq 0 ]

  # Stale cache entry in $XDG_CACHE_HOME/bashrc.d/
  mkdir -m '0700' -- "${CACHE_DIR}"
  cat >"${CACHE_DIR}/zoxide.sh" <<'EOF'
# cache-key: /nonexistent/bin/zoxide:12345:67
:
EOF
  chmod '0600' -- "${CACHE_DIR}/zoxide.sh"

  # Group/other-readable 0644 runtime file
  printf '#!/bin/bash\n:\n' >"${TARGET_DIR}/custom.d/readable.sh"
  chmod '0644' -- "${TARGET_DIR}/custom.d/readable.sh"

  run --separate-stderr "${BASH_K_BIN}" doctor </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${output}" == *'[WARN] .bashrc loader hook not detected'* ]]
  [[ "${output}" == *'[WARN] missing declared tool: missing_bin_xyz_987'* ]]
  [[ "${output}" == *"[WARN] stale cache entry: ${CACHE_DIR}/zoxide.sh"* ]]
  [[ "${output}" == *"[WARN] group/other readable mode (644; recommend 0700/0600): ${TARGET_DIR}/custom.d/readable.sh"* ]]
  [[ "${output}" == *'4 warnings, 0 failures'* ]]
}

@test 'doctor: reports [FAIL] and exits 1 for 0666 file, custom.d symlink, syntax error, bad config.conf, corrupt registry.json, 0755 state dir, and missing jq' {
  write_bashrc_hook
  run --separate-stderr "${BASH_K_BIN}" alias add seed_al 'echo seed' </dev/null
  [ "${status}" -eq 0 ]

  # 1. Group/world-writable 0666 file
  printf '#!/bin/bash\n:\n' >"${TARGET_DIR}/custom.d/world.sh"
  chmod '0666' -- "${TARGET_DIR}/custom.d/world.sh"
  run --separate-stderr "${BASH_K_BIN}" doctor </dev/null
  [ "${status}" -eq 1 ]
  [[ "${output}" == *"[FAIL] group/world-writable mode (666): ${TARGET_DIR}/custom.d/world.sh"* ]]
  rm -f -- "${TARGET_DIR}/custom.d/world.sh"

  # 2. Symlink in custom.d/
  printf '#!/bin/bash\n:\n' >"${TEST_FIXTURE_ROOT}/ext_target.sh"
  chmod '0600' -- "${TEST_FIXTURE_ROOT}/ext_target.sh"
  ln -s -- "${TEST_FIXTURE_ROOT}/ext_target.sh" "${TARGET_DIR}/custom.d/link.sh"
  run --separate-stderr "${BASH_K_BIN}" doctor </dev/null
  [ "${status}" -eq 1 ]
  [[ "${output}" == *"[FAIL] symlink forbidden: ${TARGET_DIR}/custom.d/link.sh"* ]]
  rm -f -- "${TARGET_DIR}/custom.d/link.sh"

  # 3. Syntax error in custom.d/broken.sh
  printf '#!/bin/bash\nif true; then echo unclosed\n' >"${TARGET_DIR}/custom.d/broken.sh"
  chmod '0600' -- "${TARGET_DIR}/custom.d/broken.sh"
  run --separate-stderr "${BASH_K_BIN}" doctor </dev/null
  [ "${status}" -eq 1 ]
  [[ "${output}" == *"[FAIL] bash syntax error: ${TARGET_DIR}/custom.d/broken.sh"* ]]
  rm -f -- "${TARGET_DIR}/custom.d/broken.sh"

  # 4. Invalid config.conf
  local conf_backup="${TEST_FIXTURE_ROOT}/config.conf.bak"
  cp -- "${TARGET_DIR}/config.conf" "${conf_backup}"
  printf 'UNKNOWN_KEY=invalid\n' >"${TARGET_DIR}/config.conf"
  chmod '0600' -- "${TARGET_DIR}/config.conf"
  run --separate-stderr "${BASH_K_BIN}" doctor </dev/null
  [ "${status}" -eq 1 ]
  [[ "${output}" == *"[FAIL] invalid config.conf: ${TARGET_DIR}/config.conf"* ]]
  cp -- "${conf_backup}" "${TARGET_DIR}/config.conf"
  chmod '0600' -- "${TARGET_DIR}/config.conf"

  # 5. Corrupt registry.json
  local reg_backup="${TEST_FIXTURE_ROOT}/registry.json.bak"
  cp -- "${STATE_DIR}/registry.json" "${reg_backup}"
  printf '{not-valid-json\n' >"${STATE_DIR}/registry.json"
  chmod '0600' -- "${STATE_DIR}/registry.json"
  run --separate-stderr "${BASH_K_BIN}" doctor </dev/null
  [ "${status}" -eq 1 ]
  [[ "${output}" == *'[FAIL] registry.json invalid or unreadable'* ]]
  cp -- "${reg_backup}" "${STATE_DIR}/registry.json"
  chmod '0600' -- "${STATE_DIR}/registry.json"

  # 6. Unsafe 0755 state dir
  chmod '0755' -- "${STATE_DIR}"
  run --separate-stderr "${BASH_K_BIN}" doctor </dev/null
  [ "${status}" -eq 1 ]
  [[ "${output}" == *"[FAIL] owner-only mode required (755): ${STATE_DIR}"* ]]
  chmod '0700' -- "${STATE_DIR}"

  # 7. Missing jq in PATH
  local no_jq_bin="${TEST_FIXTURE_ROOT}/no_jq_bin"
  build_restricted_bin "${no_jq_bin}" bash flock stat sha256sum mktemp mv date
  run --separate-stderr env PATH="${no_jq_bin}" /bin/bash "${BASH_K_BIN}" doctor </dev/null
  [ "${status}" -eq 1 ]
  [[ "${output}" == *'[FAIL] missing required tool: jq'* ]]
}

# --- 8. Immutability & Manual Render (BASH3-006) ---

@test 'immutability: HOME/.bashrc, modules/*.sh, and custom.d/*.sh remain byte-identical across full CLI lifecycle' {
  write_bashrc_hook
  cat >"${TARGET_DIR}/custom.d/user_custom.sh" <<'EOF'
#!/bin/bash
alias custom_keep='echo untouched'
custom_keep_fn() {
  printf 'untouched\n'
}
EOF
  chmod '0600' -- "${TARGET_DIR}/custom.d/user_custom.sh"

  local manifest_before='' manifest_after=''
  manifest_before="$(immutable_tree_manifest)"

  run --separate-stderr "${BASH_K_BIN}" alias add imm_al 'echo one' </dev/null
  [ "${status}" -eq 0 ]
  run --separate-stderr "${BASH_K_BIN}" alias update --desc 'Updated' imm_al 'echo two' </dev/null
  [ "${status}" -eq 0 ]
  run --separate-stderr "${BASH_K_BIN}" alias disable imm_al </dev/null
  [ "${status}" -eq 0 ]
  run --separate-stderr "${BASH_K_BIN}" alias enable imm_al </dev/null
  [ "${status}" -eq 0 ]
  run --separate-stderr "${BASH_K_BIN}" fn add --stdin imm_fn <<<'printf "v1\n"'
  [ "${status}" -eq 0 ]
  run --separate-stderr "${BASH_K_BIN}" fn edit --stdin imm_fn <<<'printf "v2\n"'
  [ "${status}" -eq 0 ]
  run --separate-stderr "${BASH_K_BIN}" banner set immbox </dev/null
  [ "${status}" -eq 0 ]
  run --separate-stderr "${BASH_K_BIN}" banner msg 'Immutable test' </dev/null
  [ "${status}" -eq 0 ]
  run --separate-stderr "${BASH_K_BIN}" banner on </dev/null
  [ "${status}" -eq 0 ]
  run --separate-stderr "${BASH_K_BIN}" banner off </dev/null
  [ "${status}" -eq 0 ]
  run --separate-stderr "${BASH_K_BIN}" theme set ocean </dev/null
  [ "${status}" -eq 0 ]
  run --separate-stderr "${BASH_K_BIN}" prompt set distro </dev/null
  [ "${status}" -eq 0 ]
  run --separate-stderr "${BASH_K_BIN}" mod disable banner </dev/null
  [ "${status}" -eq 0 ]
  run --separate-stderr "${BASH_K_BIN}" mod enable banner </dev/null
  [ "${status}" -eq 0 ]
  run --separate-stderr "${BASH_K_BIN}" rebuild </dev/null
  [ "${status}" -eq 0 ]
  run --separate-stderr "${BASH_K_BIN}" history </dev/null
  [ "${status}" -eq 0 ]
  run --separate-stderr "${BASH_K_BIN}" rollback last </dev/null
  [ "${status}" -eq 0 ]
  run --separate-stderr "${BASH_K_BIN}" status </dev/null
  [ "${status}" -eq 0 ]
  run --separate-stderr "${BASH_K_BIN}" list </dev/null
  [ "${status}" -eq 0 ]
  run --separate-stderr "${BASH_K_BIN}" doctor </dev/null
  [ "${status}" -eq 0 ]
  run --separate-stderr "${BASH_K_BIN}" alias rm imm_al </dev/null
  [ "${status}" -eq 0 ]
  run --separate-stderr "${BASH_K_BIN}" fn rm imm_fn </dev/null
  [ "${status}" -eq 0 ]

  manifest_after="$(immutable_tree_manifest)"
  [[ "${manifest_after}" == "${manifest_before}" ]]
}

@test 'manual (BASH3-006): bash-k/man/bash-k.1 renders via groff -ww -T utf8 -man with 0 stderr bytes and all 7 mandatory .SH sections in exact order' {
  local man_src="${REPO_ROOT}/bash-k/man/bash-k.1"
  local expected_sections=$'NAME\nSYNOPSIS\nDESCRIPTION\nOPTIONS\nEXIT STATUS\nEXAMPLES\nSEE ALSO'

  # Verify raw .SH section headers in exact mandatory order
  local raw_sections=''
  raw_sections="$(awk '/^\.SH / { sub(/^\.SH /, ""); print }' "${man_src}")"
  [[ "${raw_sections}" == "${expected_sections}" ]]

  # Verify groff render exits 0 with strictly 0 stderr bytes
  run --separate-stderr groff -ww -T utf8 -man "${man_src}" </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ -n "${output}" ]]

  # Verify rendered plain-text section headers appear in exact mandatory order
  local plain_out='' rendered_sections=''
  plain_out="$(printf '%s\n' "${output}" | sed $'s/\033\\[[0-9;]*m//g')"
  rendered_sections="$(printf '%s\n' "${plain_out}" | grep -E '^[A-Z][A-Z ]+$')"
  [[ "${rendered_sections}" == "${expected_sections}" ]]
  [[ "${plain_out}" == *'BASH-K(1)'* ]]
  [[ "${plain_out}" == *'bash-k 1.0.0'* ]]
}

# --- 9. Decoupled Attach/Detach E2E Integration ---

@test 'decoupling: manual install, live bash -ic and bash -c execution, and full detach without bash-k, jq, or flock' {
  local inst_bin="${HOME}/.local/bin/bash-k"
  local inst_share="${HOME}/.local/share/bash-k"
  local inst_lib="${inst_share}/lib"
  local inst_state="${HOME}/.local/state/bash-k"
  local detached_bin="${TEST_FIXTURE_ROOT}/detached_bin"

  # 1. Simulate manual user installation inside fixture
  cp -- "${REPO_ROOT}/bash-k/bin/bash_k" "${inst_bin}"
  chmod '0700' -- "${inst_bin}"
  mkdir -m '0700' -p -- "${HOME}/.local/share" "${inst_share}" "${inst_lib}"
  cp -- "${REPO_ROOT}/bash-k/lib/bash/bash_k_render.sh" "${inst_lib}/bash_k_render.sh"
  cp -- "${REPO_ROOT}/bash-k/lib/bash/bash_k_store.sh" "${inst_lib}/bash_k_store.sh"
  chmod '0600' -- "${inst_lib}/bash_k_render.sh" "${inst_lib}/bash_k_store.sh"
  write_bashrc_hook

  # 2. Mutate via installed $HOME/.local/bin/bash-k (unset BASH_K_DIR so $HOME/.bashrc.d default is exercised)
  run --separate-stderr env -u BASH_K_DIR PATH="${HOME}/.local/bin:${PATH}" "${inst_bin}" \
    alias add --desc 'Attached alias' hi_al "printf 'hello_from_alias\n'" </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]

  run --separate-stderr env -u BASH_K_DIR PATH="${HOME}/.local/bin:${PATH}" "${inst_bin}" \
    fn add --stdin --desc 'Attached multiline fn' hi_fn <<'EOF'
local who="${1:-world}"
printf 'fn_line1:%s\n' "${who}"
printf 'fn_line2:ok\n'
EOF
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]

  run --separate-stderr env -u BASH_K_DIR PATH="${HOME}/.local/bin:${PATH}" "${inst_bin}" \
    theme set ocean </dev/null
  [ "${status}" -eq 0 ]
  run --separate-stderr env -u BASH_K_DIR PATH="${HOME}/.local/bin:${PATH}" "${inst_bin}" \
    banner set 'detached-box' </dev/null
  [ "${status}" -eq 0 ]
  run --separate-stderr env -u BASH_K_DIR PATH="${HOME}/.local/bin:${PATH}" "${inst_bin}" \
    banner msg 'Standalone runtime' </dev/null
  [ "${status}" -eq 0 ]

  # 3. Verify live interactive bash -ic executes managed alias, multiline function, and updated config
  run --separate-stderr env -u BASH_K_DIR PATH="${HOME}/.local/bin:${PATH}" /usr/bin/bash -ic '
    hi_al
    hi_fn alice
    printf "cfg:%s:%s:%s\n" "$(config_get THEME)" "$(config_get BANNER_LOGO)" "$(config_get BANNER_MESSAGE)"
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${lines[0]}" == 'hello_from_alias' ]]
  [[ "${lines[1]}" == 'fn_line1:alice' ]]
  [[ "${lines[2]}" == 'fn_line2:ok' ]]
  [[ "${lines[3]}" == 'cfg:ocean:detached-box:Standalone runtime' ]]

  # 4. Verify non-interactive bash -c 'echo ok' outputs strictly 'ok' with zero stderr
  run --separate-stderr env -u BASH_K_DIR PATH="${HOME}/.local/bin:${PATH}" /usr/bin/bash -c 'echo ok' </dev/null
  [ "${status}" -eq 0 ]
  [[ "${output}" == 'ok' ]]
  [[ -z "${stderr}" ]]

  run --separate-stderr env -u BASH_K_DIR PATH="${HOME}/.local/bin:${PATH}" /usr/bin/bash -c '. "${HOME}/.bashrc"; echo ok' </dev/null
  [ "${status}" -eq 0 ]
  [[ "${output}" == 'ok' ]]
  [[ -z "${stderr}" ]]

  # 5. Detach: remove bash-k binary, libs, and state completely
  rm -rf -- "${inst_bin}" "${inst_share}" "${inst_state}"
  [ ! -e "${inst_bin}" ]
  [ ! -e "${inst_share}" ]
  [ ! -e "${inst_state}" ]

  # 6. Run live interactive bash -ic under restricted PATH with NO bash-k, NO jq, and NO flock
  build_restricted_bin "${detached_bin}" bash stat mkdir chmod rm mv mktemp cat ls grep find clear pwd sleep kill

  run --separate-stderr env -u BASH_K_DIR PATH="${detached_bin}" /usr/bin/bash -ic '
    ! command -v bash-k >/dev/null 2>&1 || { printf "bash-k unexpectedly present\n" >&2; exit 1; }
    ! command -v jq >/dev/null 2>&1 || { printf "jq unexpectedly present\n" >&2; exit 1; }
    ! command -v flock >/dev/null 2>&1 || { printf "flock unexpectedly present\n" >&2; exit 1; }
    hi_al
    hi_fn detached
    printf "cfg:%s:%s:%s\n" "$(config_get THEME)" "$(config_get BANNER_LOGO)" "$(config_get BANNER_MESSAGE)"
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${lines[0]}" == 'hello_from_alias' ]]
  [[ "${lines[1]}" == 'fn_line1:detached' ]]
  [[ "${lines[2]}" == 'fn_line2:ok' ]]
  [[ "${lines[3]}" == 'cfg:ocean:detached-box:Standalone runtime' ]]

  # Non-interactive shell also remains strictly clean after detach
  run --separate-stderr env -u BASH_K_DIR PATH="${detached_bin}" /usr/bin/bash -c 'echo ok' </dev/null
  [ "${status}" -eq 0 ]
  [[ "${output}" == 'ok' ]]
  [[ -z "${stderr}" ]]
}
