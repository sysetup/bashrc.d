#!/usr/bin/env bats
# store_compiler.bats - Version 1.0.0
# Created: 2026-12-19
# Behavioral, concurrency, security, and fault-injection test suite for
# bash-k state store (bash_k_store.sh) and deterministic compiler (bash_k_render.sh).
#
# Usage:
#   bats tests/store_compiler.bats
#
# Features:
#   - Verifies alias/function/config CRUD, locking, rollback, and security in mode-0700 fixtures
#   - Tests alias/function CRUD, quoting safety, bash -n gate, and SC-003 config round-trips
#   - Proves flock serialization, mode/symlink enforcement, rollback, rebuild, and immutability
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
  RENDER_LIB="${REPO_ROOT}/bash-k/lib/bash/bash_k_render.sh"
  STORE_LIB="${REPO_ROOT}/bash-k/lib/bash/bash_k_store.sh"
  TARGET_DIR="${HOME}/.bashrc.d"
  STATE_DIR="${XDG_STATE_HOME}/bash-k"
  MOCK_BIN="${TEST_FIXTURE_ROOT}/mock_bin"
  mkdir -m '0700' -- "${MOCK_BIN}"
  unset -v BASH_K_STORE_LOCK_TIMEOUT
  builtin 'source' "${RENDER_LIB}"
  builtin 'source' "${STORE_LIB}"
}

teardown() {
  local pid_file="${TEST_FIXTURE_ROOT:-}/lock_holder.pid"
  local holder_pid=''
  if [[ -n "${TEST_FIXTURE_ROOT:-}" && -f "${pid_file}" ]]; then
    IFS= read -r holder_pid <"${pid_file}" || true
    if [[ "${holder_pid}" =~ ^[1-9][0-9]*$ ]]; then
      kill "${holder_pid}" 2>/dev/null || true
      wait "${holder_pid}" 2>/dev/null || true
    fi
  fi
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

# --- 1. Sourcing invariance (BASH2-012) & state/target resolution (SC-006) ---

@test 'BASH2-012: sourcing bash_k_render.sh and bash_k_store.sh (including repeat) emits zero output and preserves caller state' {
  local work_dir="${TEST_FIXTURE_ROOT}/caller_cwd"
  mkdir -m '0700' -- "${work_dir}"

  run --separate-stderr /usr/bin/bash --noprofile --norc -c '
    cd -- "$1" || exit 1
    set -euo pipefail
    shopt -s nullglob dotglob globstar
    IFS=":"
    umask 027
    b_flags="$-"
    b_seto="$(shopt -o -p)"
    b_shopt="$(shopt -p)"
    b_pwd="${PWD}"
    b_ifs="${IFS}"
    b_umask="$(umask)"
    builtin source "$2"
    builtin source "$3"
    builtin source "$2"
    builtin source "$3"
    a_flags="$-"
    a_seto="$(shopt -o -p)"
    a_shopt="$(shopt -p)"
    a_pwd="${PWD}"
    a_ifs="${IFS}"
    a_umask="$(umask)"
    [[ "${b_flags}" == "${a_flags}" ]] || { printf "flags changed\n" >&2; exit 1; }
    [[ "${b_seto}" == "${a_seto}" ]] || { printf "set -o changed\n" >&2; exit 1; }
    [[ "${b_shopt}" == "${a_shopt}" ]] || { printf "shopt changed\n" >&2; exit 1; }
    [[ "${b_pwd}" == "${a_pwd}" ]] || { printf "pwd changed\n" >&2; exit 1; }
    [[ "${b_ifs}" == "${a_ifs}" ]] || { printf "ifs changed\n" >&2; exit 1; }
    [[ "${b_umask}" == "${a_umask}" ]] || { printf "umask changed\n" >&2; exit 1; }
    printf "state_invariant\n"
  ' _ "${work_dir}" "${RENDER_LIB}" "${STORE_LIB}" </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${output}" == 'state_invariant' ]]
}

@test 'SC-006: bash_k_store_state_dir honors absolute XDG_STATE_HOME and falls back when unset, empty, or relative' {
  local custom_state="${TEST_FIXTURE_ROOT}/custom_xdg_state"
  mkdir -m '0700' -- "${custom_state}"

  # Absolute XDG_STATE_HOME (trailing slash stripped)
  run --separate-stderr env XDG_STATE_HOME="${custom_state}/" /usr/bin/bash --noprofile --norc -c '
    builtin source "$1"
    builtin source "$2"
    out=""
    bash_k_store_state_dir out
    printf "%s\n" "${out}"
  ' _ "${RENDER_LIB}" "${STORE_LIB}" </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${output}" == "${custom_state}/bash-k" ]]

  # Unset XDG_STATE_HOME -> $HOME/.local/state/bash-k
  run --separate-stderr env -u XDG_STATE_HOME /usr/bin/bash --noprofile --norc -c '
    builtin source "$1"
    builtin source "$2"
    out=""
    bash_k_store_state_dir out
    printf "%s\n" "${out}"
  ' _ "${RENDER_LIB}" "${STORE_LIB}" </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${output}" == "${HOME}/.local/state/bash-k" ]]

  # Empty XDG_STATE_HOME -> $HOME/.local/state/bash-k
  run --separate-stderr env XDG_STATE_HOME='' /usr/bin/bash --noprofile --norc -c '
    builtin source "$1"
    builtin source "$2"
    out=""
    bash_k_store_state_dir out
    printf "%s\n" "${out}"
  ' _ "${RENDER_LIB}" "${STORE_LIB}" </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${output}" == "${HOME}/.local/state/bash-k" ]]

  # Relative XDG_STATE_HOME -> $HOME/.local/state/bash-k
  run --separate-stderr env XDG_STATE_HOME='relative/state' /usr/bin/bash --noprofile --norc -c '
    builtin source "$1"
    builtin source "$2"
    out=""
    bash_k_store_state_dir out
    printf "%s\n" "${out}"
  ' _ "${RENDER_LIB}" "${STORE_LIB}" </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${output}" == "${HOME}/.local/state/bash-k" ]]

  # Relative HOME and relative XDG_STATE_HOME -> fail closed (exit 1)
  run --separate-stderr env HOME='rel/home' XDG_STATE_HOME='rel/state' /usr/bin/bash --noprofile --norc -c '
    builtin source "$1"
    builtin source "$2"
    out=""
    bash_k_store_state_dir out
  ' _ "${RENDER_LIB}" "${STORE_LIB}" </dev/null
  [ "${status}" -eq 1 ]
  [[ "${stderr}" == *'unable to resolve state directory'* ]]
}

@test 'SC-006: bash_k_render_target_dir follows explicit > BASH_K_DIR > HOME/.bashrc.d and rejects relative paths with exit 2' {
  local explicit_dir="${TEST_FIXTURE_ROOT}/explicit_target"
  local env_dir="${TEST_FIXTURE_ROOT}/env_target"

  # Precedence 1: explicit_dir overrides BASH_K_DIR and HOME
  run --separate-stderr env BASH_K_DIR="${env_dir}" /usr/bin/bash --noprofile --norc -c '
    builtin source "$1"
    out=""
    bash_k_render_target_dir out "$2"
    printf "%s\n" "${out}"
  ' _ "${RENDER_LIB}" "${explicit_dir}/" </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${output}" == "${explicit_dir}" ]]

  # Precedence 2: BASH_K_DIR overrides HOME when explicit_dir omitted
  run --separate-stderr env BASH_K_DIR="${env_dir}/" /usr/bin/bash --noprofile --norc -c '
    builtin source "$1"
    out=""
    bash_k_render_target_dir out
    printf "%s\n" "${out}"
  ' _ "${RENDER_LIB}" </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${output}" == "${env_dir}" ]]

  # Precedence 3: fallback to $HOME/.bashrc.d when both unset
  run --separate-stderr env -u BASH_K_DIR /usr/bin/bash --noprofile --norc -c '
    builtin source "$1"
    out=""
    bash_k_render_target_dir out
    printf "%s\n" "${out}"
  ' _ "${RENDER_LIB}" </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${output}" == "${HOME}/.bashrc.d" ]]

  # Reject relative explicit_dir with exit 2
  run --separate-stderr env BASH_K_DIR="${env_dir}" /usr/bin/bash --noprofile --norc -c '
    builtin source "$1"
    out=""
    bash_k_render_target_dir out "relative/target"
  ' _ "${RENDER_LIB}" </dev/null
  [ "${status}" -eq 2 ]
  [[ "${stderr}" == *'must be absolute'* ]]

  # Reject relative BASH_K_DIR with exit 2
  run --separate-stderr env BASH_K_DIR='relative/bkdir' /usr/bin/bash --noprofile --norc -c '
    builtin source "$1"
    out=""
    bash_k_render_target_dir out
  ' _ "${RENDER_LIB}" </dev/null
  [ "${status}" -eq 2 ]
  [[ "${stderr}" == *'must be absolute'* ]]

  # Reject relative HOME when explicit and BASH_K_DIR unset with exit 2
  run --separate-stderr env -u BASH_K_DIR HOME='relative/home' /usr/bin/bash --noprofile --norc -c '
    builtin source "$1"
    out=""
    bash_k_render_target_dir out
  ' _ "${RENDER_LIB}" </dev/null
  [ "${status}" -eq 2 ]
  [[ "${stderr}" == *'must be absolute'* ]]
}

# --- 2. Alias CRUD & quoting safety ---

@test 'alias: add, update, disable, enable (idempotent), rm, list, and show lifecycle with sorting and loader.sh load' {
  local aliases_file="${TARGET_DIR}/managed.d/aliases.sh"
  local audit_file="${STATE_DIR}/audit.jsonl"

  # Add out of alphabetical order, including mixed-case lS and hyphenated my-alias
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'alias' 'my-alias' 'printf "my_v1\n"' '' 'Hyphenated alias'
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]

  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'alias' 'lS' 'printf "ls_size\n"' '' 'Mixed case size view'
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]

  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'alias' 'alpha' 'printf "alpha_ok\n"' '' 'First alpha'
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]

  # Verify header, mode 0600, bash -n syntax, and deterministic alphabetical order
  [ -f "${aliases_file}" ]
  [[ "$(file_mode "${aliases_file}")" == '0600' ]]
  bash --noprofile --norc -n "${aliases_file}"
  grep -Fq '# AUTO-GENERATED BY bash-k' "${aliases_file}"

  local alias_order=''
  alias_order="$(awk '/^alias -- / { sub(/^alias -- /, ""); sub(/=.*/, ""); print }' "${aliases_file}")"
  local expected_order=$'alpha\nlS\nmy-alias'
  [[ "${alias_order}" == "${expected_order}" ]]

  # Verify list and show
  run --separate-stderr bash_k_store_list 'alias'
  [ "${status}" -eq 0 ]
  [[ "$(jq -c 'keys' <<<"${output}")" == '["alpha","lS","my-alias"]' ]]

  run --separate-stderr bash_k_store_show 'alias' 'lS'
  [ "${status}" -eq 0 ]
  [[ "$(jq -r '[.command,.description,(.enabled|tostring)] | join("|")' <<<"${output}")" == 'printf "ls_size\n"|Mixed case size view|true' ]]

  # Update my-alias and verify compiled output and show
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'update' 'alias' 'my-alias' 'printf "my_v2\n"' '' 'Updated hyphenated'
  [ "${status}" -eq 0 ]
  run --separate-stderr bash_k_store_show 'alias' 'my-alias'
  [ "${status}" -eq 0 ]
  [[ "$(jq -r '[.command,.description,(.enabled|tostring)] | join("|")' <<<"${output}")" == 'printf "my_v2\n"|Updated hyphenated|true' ]]

  # Load in interactive loader.sh and invoke lS and my-alias via sourced probe
  local probe="${TEST_FIXTURE_ROOT}/probe_aliases.sh"
  cat >"${probe}" <<'EOF'
alpha
lS
my-alias
EOF
  chmod '0600' -- "${probe}"

  run --separate-stderr /usr/bin/bash --noprofile --norc -ic '
    . "${HOME}/.bashrc.d/loader.sh"
    . "'"${probe}"'"
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${lines[0]}" == 'alpha_ok' ]]
  [[ "${lines[1]}" == 'ls_size' ]]
  [[ "${lines[2]}" == 'my_v2' ]]

  # Disable my-alias, then repeat disable (idempotent: audit line count unchanged)
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'disable' 'alias' 'my-alias'
  [ "${status}" -eq 0 ]
  ! grep -Fq 'alias -- my-alias=' "${aliases_file}"
  run --separate-stderr bash_k_store_show 'alias' 'my-alias'
  [ "${status}" -eq 0 ]
  [[ "$(jq -r '.enabled' <<<"${output}")" == 'false' ]]

  local count_after_disable=''
  count_after_disable="$(wc -l <"${audit_file}")"
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'disable' 'alias' 'my-alias'
  [ "${status}" -eq 0 ]
  [[ "$(wc -l <"${audit_file}")" == "${count_after_disable}" ]]

  # Enable my-alias, then repeat enable (idempotent: audit line count unchanged)
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'enable' 'alias' 'my-alias'
  [ "${status}" -eq 0 ]
  grep -Fq 'alias -- my-alias=' "${aliases_file}"
  local count_after_enable=''
  count_after_enable="$(wc -l <"${audit_file}")"
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'enable' 'alias' 'my-alias'
  [ "${status}" -eq 0 ]
  [[ "$(wc -l <"${audit_file}")" == "${count_after_enable}" ]]

  # Remove my-alias -> show fails (1) and removed from aliases.sh
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'rm' 'alias' 'my-alias'
  [ "${status}" -eq 0 ]
  ! grep -Fq 'alias -- my-alias=' "${aliases_file}"
  run --separate-stderr bash_k_store_show 'alias' 'my-alias'
  [ "${status}" -eq 1 ]
}

@test 'alias: quoting safety prevents code execution on source and preserves quotes, expansions, pipes, and metacharacters' {
  local aliases_file="${TARGET_DIR}/managed.d/aliases.sh"
  local pwn1="${HOME}/alias_pwn_cmdsub"
  local pwn2="${HOME}/alias_pwn_backtick"
  local tricky_cmd=''
  tricky_cmd="echo 'single' \"double\" \$HOME \$(touch \"${pwn1}\") ; printf 'a' | cat && echo \`touch \"${pwn2}\"\`"
  local safe_exec_cmd="printf '%s\\n' \"it's ok\" | cat && printf '%s\\n' 'literal \$HOME; end'"

  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'alias' 'tricky' "${tricky_cmd}" '' 'Quoting edge cases'
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]

  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'alias' 'qrun' "${safe_exec_cmd}" '' 'Executable quoting test'
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]

  [[ "$(file_mode "${aliases_file}")" == '0600' ]]
  bash --noprofile --norc -n "${aliases_file}"
  grep -Fq '# AUTO-GENERATED BY bash-k' "${aliases_file}"

  local probe="${TEST_FIXTURE_ROOT}/probe_qrun.sh"
  cat >"${probe}" <<'EOF'
qrun
EOF
  chmod '0600' -- "${probe}"

  run --separate-stderr /usr/bin/bash --noprofile --norc -ic '
    . "${HOME}/.bashrc.d/loader.sh"
    alias -- tricky
    . "'"${probe}"'"
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [ ! -e "${pwn1}" ]
  [ ! -e "${pwn2}" ]
  [[ "${lines[0]}" == *'tricky='*'$HOME'*'$(touch'*' ; '*' | '*' && '*'`touch'* ]]
  [[ "${lines[1]}" == "it's ok" ]]
  [[ "${lines[2]}" == 'literal $HOME; end' ]]
}

@test 'alias: --tool guard defines alias in interactive loader.sh iff tool exists on PATH' {
  create_mock_cmd "${MOCK_BIN}" 'mytool_present' <<'EOF'
printf 'tool_ran\n'
EOF

  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'alias' 'guarded_yes' 'mytool_present' 'mytool_present' 'Present tool alias'
  [ "${status}" -eq 0 ]

  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'alias' 'guarded_no' 'mytool_absent' 'mytool_absent' 'Absent tool alias'
  [ "${status}" -eq 0 ]

  bash --noprofile --norc -n "${TARGET_DIR}/managed.d/aliases.sh"

  local probe="${TEST_FIXTURE_ROOT}/probe_tool_alias.sh"
  cat >"${probe}" <<'EOF'
guarded_yes
EOF
  chmod '0600' -- "${probe}"

  # With MOCK_BIN on PATH: guarded_yes defined and runs; guarded_no not defined
  run --separate-stderr env PATH="${MOCK_BIN}:${PATH}" /usr/bin/bash --noprofile --norc -ic '
    . "${HOME}/.bashrc.d/loader.sh"
    alias -- guarded_yes >/dev/null
    ! alias -- guarded_no >/dev/null 2>&1
    . "'"${probe}"'"
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${output}" == 'tool_ran' ]]

  # Without MOCK_BIN on PATH: neither guarded alias is defined
  run --separate-stderr /usr/bin/bash --noprofile --norc -ic '
    . "${HOME}/.bashrc.d/loader.sh"
    ! alias -- guarded_yes >/dev/null 2>&1
    ! alias -- guarded_no >/dev/null 2>&1
    printf "both_absent\n"
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${output}" == 'both_absent' ]]
}

@test 'alias: validation rejects bad names, reserved words, builtins, bad tools/payloads/desc (exit 2) and duplicates/collisions (exit 1)' {
  local bad_name=''
  for bad_name in '' '1bad' 'a;b' 'a b' '-dash' 'if' 'for' 'esac' 'function' 'eval' 'source' 'alias'; do
    run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'alias' "${bad_name}" 'echo ok' '' ''
    [ "${status}" -eq 2 ]
    [[ -n "${stderr}" ]]
  done

  # Invalid tool tokens -> exit 2
  local bad_tool=''
  for bad_tool in '-flag' 'a;b' 'bin/ls' 'two words'; do
    run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'alias' 'good_a' 'echo ok' "${bad_tool}" ''
    [ "${status}" -eq 2 ]
    [[ -n "${stderr}" ]]
  done

  # Empty, whitespace-only, multiline, and CR-bearing alias commands -> exit 2
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'alias' 'good_a' '' '' ''
  [ "${status}" -eq 2 ]
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'alias' 'good_a' '   ' '' ''
  [ "${status}" -eq 2 ]
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'alias' 'good_a' $'echo one\necho two' '' ''
  [ "${status}" -eq 2 ]
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'alias' 'good_a' $'echo one\r' '' ''
  [ "${status}" -eq 2 ]

  # Control characters in description -> exit 2
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'alias' 'good_a' 'echo ok' '' $'bad\x07desc'
  [ "${status}" -eq 2 ]
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'alias' 'good_a' 'echo ok' '' $'bad\ndesc'
  [ "${status}" -eq 2 ]

  # Validation rejections must not have created state_dir
  [ ! -e "${STATE_DIR}" ]

  # Duplicate alias add -> exit 1
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'alias' 'dup_a' 'echo one' '' ''
  [ "${status}" -eq 0 ]
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'alias' 'dup_a' 'echo two' '' ''
  [ "${status}" -eq 1 ]
  [[ -n "${stderr}" ]]

  # Cross-kind collision: alias vs function in both directions -> exit 1
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'function' 'dup_a' 'printf "fn\n"' '' ''
  [ "${status}" -eq 1 ]
  [[ -n "${stderr}" ]]

  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'function' 'only_fn' 'printf "fn\n"' '' ''
  [ "${status}" -eq 0 ]
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'alias' 'only_fn' 'echo collide' '' ''
  [ "${status}" -eq 1 ]
  [[ -n "${stderr}" ]]
}

# --- 3. Function CRUD, multiline preservation & bash -n fail-closed gate ---

@test 'fn: multiline function CRUD preserves quotes, positional args, loops, column-0 heredoc, and --tool guard in loader.sh' {
  local fns_file="${TARGET_DIR}/managed.d/functions.sh"
  local audit_file="${STATE_DIR}/audit.jsonl"
  local multi_body=''
  multi_body="$(cat <<'BODY'
local arg="${1:-none}" item=''
printf "arg='%s'\n" "${arg}"
for item in one two; do
  printf 'loop:%s\n' "${item}"
done
cat <<'EOF'
heredoc_line_1
heredoc_literal_$HOME
EOF
BODY
)"

  create_mock_cmd "${MOCK_BIN}" 'fn_tool_ok' <<'EOF'
printf 'fn_tool_ran\n'
EOF

  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'function' 'multi_demo' "${multi_body}" '' 'Multiline heredoc function'
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]

  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'function' 'guarded_fn_yes' 'fn_tool_ok' 'fn_tool_ok' 'Guarded present'
  [ "${status}" -eq 0 ]

  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'function' 'guarded_fn_no' 'printf "nope\n"' 'fn_tool_missing' 'Guarded absent'
  [ "${status}" -eq 0 ]

  [[ "$(file_mode "${fns_file}")" == '0600' ]]
  bash --noprofile --norc -n "${fns_file}"
  grep -Fq '# AUTO-GENERATED BY bash-k' "${fns_file}"

  # Load in interactive loader.sh and execute functions
  run --separate-stderr env PATH="${MOCK_BIN}:${PATH}" /usr/bin/bash --noprofile --norc -ic '
    . "${HOME}/.bashrc.d/loader.sh"
    multi_demo "hello world"
    guarded_fn_yes
    ! declare -F guarded_fn_no >/dev/null
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${lines[0]}" == "arg='hello world'" ]]
  [[ "${lines[1]}" == 'loop:one' ]]
  [[ "${lines[2]}" == 'loop:two' ]]
  [[ "${lines[3]}" == 'heredoc_line_1' ]]
  [[ "${lines[4]}" == 'heredoc_literal_$HOME' ]]
  [[ "${lines[5]}" == 'fn_tool_ran' ]]

  # Verify list and show
  run --separate-stderr bash_k_store_list 'function'
  [ "${status}" -eq 0 ]
  [[ "$(jq -c 'keys' <<<"${output}")" == '["guarded_fn_no","guarded_fn_yes","multi_demo"]' ]]

  run --separate-stderr bash_k_store_show 'function' 'multi_demo'
  [ "${status}" -eq 0 ]
  [[ "$(jq -r '.enabled' <<<"${output}")" == 'true' ]]

  # Update, disable (idempotent), enable (idempotent), and rm
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'update' 'function' 'multi_demo' 'printf "updated:%s\n" "$1"' '' 'Updated fn'
  [ "${status}" -eq 0 ]
  run --separate-stderr /usr/bin/bash --noprofile --norc -ic '
    . "${HOME}/.bashrc.d/loader.sh"
    multi_demo v2
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ "${output}" == 'updated:v2' ]]

  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'disable' 'function' 'multi_demo'
  [ "${status}" -eq 0 ]
  ! grep -Fq 'multi_demo() {' "${fns_file}"
  local lines_dis=''
  lines_dis="$(wc -l <"${audit_file}")"
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'disable' 'function' 'multi_demo'
  [ "${status}" -eq 0 ]
  [[ "$(wc -l <"${audit_file}")" == "${lines_dis}" ]]

  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'enable' 'function' 'multi_demo'
  [ "${status}" -eq 0 ]
  grep -Fq 'multi_demo() {' "${fns_file}"
  local lines_en=''
  lines_en="$(wc -l <"${audit_file}")"
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'enable' 'function' 'multi_demo'
  [ "${status}" -eq 0 ]
  [[ "$(wc -l <"${audit_file}")" == "${lines_en}" ]]

  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'rm' 'function' 'multi_demo'
  [ "${status}" -eq 0 ]
  run --separate-stderr bash_k_store_show 'function' 'multi_demo'
  [ "${status}" -eq 1 ]
}

@test 'fn: validation rejects hyphenated names, reserved words, and builtins with exit 2' {
  local bad_fn=''
  for bad_fn in 'my-fn' '' '1fn' 'fn;bad' 'if' 'for' 'esac' 'function' 'eval' 'source' 'alias'; do
    run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'function' "${bad_fn}" 'printf "ok\n"' '' ''
    [ "${status}" -eq 2 ]
    [[ -n "${stderr}" ]]
  done
  [ ! -e "${STATE_DIR}" ]
}

@test 'fn: fault-injection bash -n gate rejects broken fn add and update with zero mutation and zero leftover temp files' {
  local reg_file="${STATE_DIR}/registry.json"
  local audit_file="${STATE_DIR}/audit.jsonl"
  local aliases_file="${TARGET_DIR}/managed.d/aliases.sh"
  local fns_file="${TARGET_DIR}/managed.d/functions.sh"

  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'alias' 'keep_a' 'printf "keep_alias\n"' '' 'Valid alias'
  [ "${status}" -eq 0 ]
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'function' 'keep_fn' 'printf "keep_fn_ok\n"' '' 'Valid fn'
  [ "${status}" -eq 0 ]

  local sha_reg='' sha_aud='' sha_ali='' sha_fn=''
  sha_reg="$(file_sha256 "${reg_file}")"
  sha_aud="$(file_sha256 "${audit_file}")"
  sha_ali="$(file_sha256 "${aliases_file}")"
  sha_fn="$(file_sha256 "${fns_file}")"

  # Fault 1: fn add with unclosed if block
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'function' 'bad_if' 'if true; then echo oops' '' ''
  [ "${status}" -ne 0 ]
  [[ -n "${stderr}" ]]
  [[ "$(file_sha256 "${reg_file}")" == "${sha_reg}" ]]
  [[ "$(file_sha256 "${audit_file}")" == "${sha_aud}" ]]
  [[ "$(file_sha256 "${aliases_file}")" == "${sha_ali}" ]]
  [[ "$(file_sha256 "${fns_file}")" == "${sha_fn}" ]]
  [[ -z "$(find "${STATE_DIR}" -maxdepth 1 -name '.*')" ]]
  [[ -z "$(find "${TARGET_DIR}/managed.d" -maxdepth 1 -name '.*' ! -name '.gitkeep')" ]]

  # Fault 2: fn add with unclosed double quote
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'function' 'bad_quote' 'printf "unterminated' '' ''
  [ "${status}" -ne 0 ]
  [[ -n "${stderr}" ]]
  [[ "$(file_sha256 "${reg_file}")" == "${sha_reg}" ]]
  [[ "$(file_sha256 "${audit_file}")" == "${sha_aud}" ]]
  [[ "$(file_sha256 "${aliases_file}")" == "${sha_ali}" ]]
  [[ "$(file_sha256 "${fns_file}")" == "${sha_fn}" ]]
  [[ -z "$(find "${STATE_DIR}" -maxdepth 1 -name '.*')" ]]
  [[ -z "$(find "${TARGET_DIR}/managed.d" -maxdepth 1 -name '.*' ! -name '.gitkeep')" ]]

  # Fault 3: fn update of existing valid function with broken loop syntax
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'update' 'function' 'keep_fn' 'for i in a b; do echo "${i}"' '' ''
  [ "${status}" -ne 0 ]
  [[ -n "${stderr}" ]]
  [[ "$(file_sha256 "${reg_file}")" == "${sha_reg}" ]]
  [[ "$(file_sha256 "${audit_file}")" == "${sha_aud}" ]]
  [[ "$(file_sha256 "${aliases_file}")" == "${sha_ali}" ]]
  [[ "$(file_sha256 "${fns_file}")" == "${sha_fn}" ]]
  [[ -z "$(find "${STATE_DIR}" -maxdepth 1 -name '.*')" ]]
  [[ -z "$(find "${TARGET_DIR}/managed.d" -maxdepth 1 -name '.*' ! -name '.gitkeep')" ]]

  # Live managed files remain cleanly loadable in interactive loader.sh
  run --separate-stderr /usr/bin/bash --noprofile --norc -ic '
    . "${HOME}/.bashrc.d/loader.sh"
    keep_fn
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${output}" == 'keep_fn_ok' ]]
}

@test 'fn: disabling or removing the last enabled alias and function rewrites header-only managed.d/*.sh cleanly' {
  local aliases_file="${TARGET_DIR}/managed.d/aliases.sh"
  local fns_file="${TARGET_DIR}/managed.d/functions.sh"

  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'alias' 'sole_a' 'printf "a\n"' '' ''
  [ "${status}" -eq 0 ]
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'function' 'sole_fn' 'printf "f\n"' '' ''
  [ "${status}" -eq 0 ]

  # Disable both last enabled items
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'disable' 'alias' 'sole_a'
  [ "${status}" -eq 0 ]
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'disable' 'function' 'sole_fn'
  [ "${status}" -eq 0 ]

  bash --noprofile --norc -n "${aliases_file}"
  bash --noprofile --norc -n "${fns_file}"
  grep -Fq '# AUTO-GENERATED BY bash-k' "${aliases_file}"
  grep -Fq '# No enabled managed aliases.' "${aliases_file}"
  grep -Fq '# AUTO-GENERATED BY bash-k' "${fns_file}"
  grep -Fq '# No enabled managed functions.' "${fns_file}"

  run --separate-stderr /usr/bin/bash --noprofile --norc -ic '
    . "${HOME}/.bashrc.d/loader.sh"
    ! alias -- sole_a >/dev/null 2>&1
    ! declare -F sole_fn >/dev/null
    printf "disabled_clean\n"
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${output}" == 'disabled_clean' ]]

  # Re-enable then remove both last items
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'enable' 'alias' 'sole_a'
  [ "${status}" -eq 0 ]
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'enable' 'function' 'sole_fn'
  [ "${status}" -eq 0 ]
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'rm' 'alias' 'sole_a'
  [ "${status}" -eq 0 ]
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'rm' 'function' 'sole_fn'
  [ "${status}" -eq 0 ]

  bash --noprofile --norc -n "${aliases_file}"
  bash --noprofile --norc -n "${fns_file}"
  grep -Fq '# No enabled managed aliases.' "${aliases_file}"
  grep -Fq '# No enabled managed functions.' "${fns_file}"

  run --separate-stderr /usr/bin/bash --noprofile --norc -ic '
    . "${HOME}/.bashrc.d/loader.sh"
    ! alias -- sole_a >/dev/null 2>&1
    ! declare -F sole_fn >/dev/null
    printf "removed_clean\n"
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${output}" == 'removed_clean' ]]
}

# --- 4. Config mutations & SC-003 round-trip validation ---

@test 'config: bash_k_store_config_set updates all allowlisted keys with 0600 mode, audit snapshots, and non-executing loader.sh load' {
  local conf_file="${TARGET_DIR}/config.conf"
  local audit_file="${STATE_DIR}/audit.jsonl"
  local cfg_pwn="${HOME}/cfg_pwn"
  local tricky_logo='ops = $(touch "${HOME}/cfg_pwn")'
  local init_logo=''
  init_logo="$(bash_k_render_read_config_json "${TARGET_DIR}" | jq -r '.BANNER_LOGO')"

  run --separate-stderr bash_k_store_config_set "${TARGET_DIR}" 'BANNER' 'true'
  [ "${status}" -eq 0 ]
  run --separate-stderr bash_k_store_config_set "${TARGET_DIR}" 'BANNER_LOGO' "${tricky_logo}"
  [ "${status}" -eq 0 ]
  run --separate-stderr bash_k_store_config_set "${TARGET_DIR}" 'BANNER_MESSAGE' 'Ready = 100%'
  [ "${status}" -eq 0 ]
  run --separate-stderr bash_k_store_config_set "${TARGET_DIR}" 'BANNER_FONT' 'standard'
  [ "${status}" -eq 0 ]
  run --separate-stderr bash_k_store_config_set "${TARGET_DIR}" 'PROMPT_STYLE' 'twoline'
  [ "${status}" -eq 0 ]
  run --separate-stderr bash_k_store_config_set "${TARGET_DIR}" 'EDITOR' 'vim'
  [ "${status}" -eq 0 ]

  local th=''
  for th in 'green' 'ocean' '0' 'mono'; do
    run --separate-stderr bash_k_store_config_set "${TARGET_DIR}" 'THEME' "${th}"
    [ "${status}" -eq 0 ]
    [[ "$(file_mode "${conf_file}")" == '0600' ]]
  done

  # Verify audit snapshot before/after for BANNER_LOGO (event 2) and final THEME (event 10)
  run --separate-stderr jq -sre '
    (.[1].op == "set" and .[1].kind == "config" and .[1].name == "BANNER_LOGO"
      and .[1].before.BANNER_LOGO == $init_logo and .[1].after.BANNER_LOGO == $logo)
    and (.[-1].op == "set" and .[-1].kind == "config" and .[-1].name == "THEME"
      and .[-1].before.THEME == "0" and .[-1].after.THEME == "mono")
  ' --arg 'init_logo' "${init_logo}" --arg 'logo' "${tricky_logo}" "${audit_file}"
  [ "${status}" -eq 0 ]

  # Verify clean non-executing load in interactive loader.sh (disable banner module output noise or keep BANNER=true)
  run --separate-stderr bash_k_store_config_set "${TARGET_DIR}" 'BANNER' 'false'
  [ "${status}" -eq 0 ]

  run --separate-stderr /usr/bin/bash --noprofile --norc -ic '
    . "${HOME}/.bashrc.d/loader.sh"
    printf "%s\n" "$(config_get BANNER)"
    printf "%s\n" "$(config_get BANNER_LOGO)"
    printf "%s\n" "$(config_get BANNER_MESSAGE)"
    printf "%s\n" "$(config_get BANNER_FONT)"
    printf "%s\n" "$(config_get PROMPT_STYLE)"
    printf "%s\n" "$(config_get THEME)"
    printf "%s\n" "$(config_get EDITOR)"
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [ ! -e "${cfg_pwn}" ]
  [[ "${lines[0]}" == 'false' ]]
  [[ "${lines[1]}" == "${tricky_logo}" ]]
  [[ "${lines[2]}" == 'Ready = 100%' ]]
  [[ "${lines[3]}" == 'standard' ]]
  [[ "${lines[4]}" == 'twoline' ]]
  [[ "${lines[5]}" == 'mono' ]]
  [[ "${lines[6]}" == 'vim' ]]
}

@test 'config: bash_k_store_config_set rejects invalid keys and values with exit 2 and zero mutation' {
  local conf_file="${TARGET_DIR}/config.conf"
  local audit_file="${STATE_DIR}/audit.jsonl"

  # Seed one valid mutation so audit.jsonl exists
  run --separate-stderr bash_k_store_config_set "${TARGET_DIR}" 'THEME' 'green'
  [ "${status}" -eq 0 ]
  [ -f "${audit_file}" ]
  grep -Fxq 'THEME=green' "${conf_file}"

  local sha_conf='' sha_aud=''
  sha_conf="$(file_sha256 "${conf_file}")"
  sha_aud="$(file_sha256 "${audit_file}")"

  local long65='' long121=''
  printf -v long65 '%65s' ''
  long65="${long65// /a}"
  printf -v long121 '%121s' ''
  long121="${long121// /b}"

  local -a bad_pairs=(
    'UNKNOWN_KEY=foo'
    'BANNER=yes'
    'BANNER=1'
    'THEME=neon'
    'PROMPT_STYLE=powerline'
    'EDITOR=vim;id'
    'BANNER_FONT=bad font'
    "BANNER_LOGO=${long65}"
    "BANNER_MESSAGE=${long121}"
    'MODULES_ENABLED=theme,bogus'
    'MODULES_ENABLED=theme,theme'
  )
  local pair='' k='' v=''
  for pair in "${bad_pairs[@]}"; do
    k="${pair%%=*}"
    v="${pair#*=}"
    run --separate-stderr bash_k_store_config_set "${TARGET_DIR}" "${k}" "${v}"
    [ "${status}" -eq 2 ]
    [[ -n "${stderr}" ]]
  done

  # Multiline and control characters rejected with exit 2
  run --separate-stderr bash_k_store_config_set "${TARGET_DIR}" 'BANNER_LOGO' $'line1\nline2'
  [ "${status}" -eq 2 ]
  run --separate-stderr bash_k_store_config_set "${TARGET_DIR}" 'BANNER_LOGO' $'bad\x07ctrl'
  [ "${status}" -eq 2 ]

  [[ "$(file_sha256 "${conf_file}")" == "${sha_conf}" ]]
  [[ "$(file_sha256 "${audit_file}")" == "${sha_aud}" ]]
}

@test 'config: bash_k_store_mod_toggle disables theme/banner, restores theme canonically before prompt, and rejects unknown modules' {
  local conf_file="${TARGET_DIR}/config.conf"
  local audit_file="${STATE_DIR}/audit.jsonl"

  run --separate-stderr bash_k_store_mod_toggle "${TARGET_DIR}" 'disable' 'theme'
  [ "${status}" -eq 0 ]
  run --separate-stderr bash_k_store_mod_toggle "${TARGET_DIR}" 'disable' 'banner'
  [ "${status}" -eq 0 ]

  local mods_after_disable=''
  mods_after_disable="$(bash_k_render_read_config_json "${TARGET_DIR}" | jq -r '.MODULES_ENABLED')"
  [[ "${mods_after_disable}" == 'shellopts,history,prompt,system,files,nav,search,git,pkg,net,tools' ]]

  # Re-enable theme -> must land canonically immediately before prompt
  run --separate-stderr bash_k_store_mod_toggle "${TARGET_DIR}" 'enable' 'theme'
  [ "${status}" -eq 0 ]
  local mods_after_reenable=''
  mods_after_reenable="$(bash_k_render_read_config_json "${TARGET_DIR}" | jq -r '.MODULES_ENABLED')"
  [[ "${mods_after_reenable}" == 'shellopts,history,theme,prompt,system,files,nav,search,git,pkg,net,tools' ]]

  # Interactive loader.sh loads theme and prompt while skipping banner
  run --separate-stderr /usr/bin/bash --noprofile --norc -ic '
    . "${HOME}/.bashrc.d/loader.sh"
    declare -F theme_apply >/dev/null
    declare -F prompt_apply >/dev/null
    ! declare -F banner_render >/dev/null
    printf "mod_toggle_ok\n"
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${output}" == 'mod_toggle_ok' ]]

  # Reject unknown module and unknown action with exit 2 and zero mutation
  local sha_conf='' sha_aud=''
  sha_conf="$(file_sha256 "${conf_file}")"
  sha_aud="$(file_sha256 "${audit_file}")"

  run --separate-stderr bash_k_store_mod_toggle "${TARGET_DIR}" 'disable' 'nonexistent_mod'
  [ "${status}" -eq 2 ]
  [[ -n "${stderr}" ]]

  run --separate-stderr bash_k_store_mod_toggle "${TARGET_DIR}" 'toggle' 'theme'
  [ "${status}" -eq 2 ]
  [[ -n "${stderr}" ]]

  [[ "$(file_sha256 "${conf_file}")" == "${sha_conf}" ]]
  [[ "$(file_sha256 "${audit_file}")" == "${sha_aud}" ]]
}

@test 'config (SC-003): mutations fail closed when existing config.conf is malformed or symlinked' {
  local conf_file="${TARGET_DIR}/config.conf"
  local audit_file="${STATE_DIR}/audit.jsonl"

  # Case 1: malformed config.conf (unknown key)
  printf 'EDITOR=nano\nUNKNOWN_KEY=bad\n' >"${conf_file}"
  chmod '0600' -- "${conf_file}"
  local sha_malformed=''
  sha_malformed="$(file_sha256 "${conf_file}")"

  run --separate-stderr bash_k_store_config_set "${TARGET_DIR}" 'THEME' 'ocean'
  [ "${status}" -eq 1 ]
  [[ -n "${stderr}" ]]
  [[ "$(file_sha256 "${conf_file}")" == "${sha_malformed}" ]]
  [ ! -e "${audit_file}" ]

  # Case 2: malformed config.conf (CRLF)
  printf 'EDITOR=nano\r\n' >"${conf_file}"
  chmod '0600' -- "${conf_file}"
  local sha_crlf=''
  sha_crlf="$(file_sha256 "${conf_file}")"

  run --separate-stderr bash_k_store_mod_toggle "${TARGET_DIR}" 'disable' 'banner'
  [ "${status}" -eq 1 ]
  [[ -n "${stderr}" ]]
  [[ "$(file_sha256 "${conf_file}")" == "${sha_crlf}" ]]
  [ ! -e "${audit_file}" ]

  # Case 3: symlinked config.conf
  local ext_conf="${TEST_FIXTURE_ROOT}/external.conf"
  printf 'EDITOR=nano\nTHEME=mono\n' >"${ext_conf}"
  chmod '0600' -- "${ext_conf}"
  local sha_ext=''
  sha_ext="$(file_sha256 "${ext_conf}")"
  rm -f -- "${conf_file}"
  ln -s -- "${ext_conf}" "${conf_file}"

  run --separate-stderr bash_k_store_config_set "${TARGET_DIR}" 'THEME' 'ocean'
  [ "${status}" -eq 1 ]
  [[ -n "${stderr}" ]]
  [ -L "${conf_file}" ]
  [[ "$(file_sha256 "${ext_conf}")" == "${sha_ext}" ]]
  [ ! -e "${audit_file}" ]
}

# --- 5. Locking, concurrency & permissions ---

@test 'permissions: state dir, state files, managed.d, compiled scripts, and config.conf enforce strict 0700/0600 modes' {
  # Remove managed.d and config.conf so compiler creates both fresh with strict modes
  rm -rf -- "${TARGET_DIR}/managed.d" "${TARGET_DIR}/config.conf"

  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'alias' 'mode_a' 'printf "ok\n"' '' ''
  [ "${status}" -eq 0 ]
  run --separate-stderr bash_k_store_config_set "${TARGET_DIR}" 'THEME' 'ocean'
  [ "${status}" -eq 0 ]
  [ -f "${TARGET_DIR}/config.conf" ]
  grep -Fxq 'THEME=ocean' "${TARGET_DIR}/config.conf"

  [[ "$(file_mode "${STATE_DIR}")" == '0700' ]]
  [[ "$(file_mode "${STATE_DIR}/registry.json")" == '0600' ]]
  [[ "$(file_mode "${STATE_DIR}/audit.jsonl")" == '0600' ]]
  [[ "$(file_mode "${STATE_DIR}/state.lock")" == '0600' ]]
  [[ "$(file_mode "${TARGET_DIR}/managed.d")" == '0700' ]]
  [[ "$(file_mode "${TARGET_DIR}/managed.d/aliases.sh")" == '0600' ]]
  [[ "$(file_mode "${TARGET_DIR}/managed.d/functions.sh")" == '0600' ]]
  [[ "$(file_mode "${TARGET_DIR}/config.conf")" == '0600' ]]
}

@test 'permissions: rejects insecure state dir (0755/0777), insecure state files (0644/0666), and world-writable target_dir' {
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'alias' 'seed_perm' 'printf "ok\n"' '' ''
  [ "${status}" -eq 0 ]
  local reg_sha=''
  reg_sha="$(file_sha256 "${STATE_DIR}/registry.json")"

  # Insecure state_dir modes: 0755 and 0777
  local bad_dir_mode=''
  for bad_dir_mode in '0755' '0777'; do
    chmod "${bad_dir_mode}" -- "${STATE_DIR}"
    run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'alias' 'reject_dir' 'echo no' '' ''
    [ "${status}" -eq 1 ]
    [[ "${stderr}" == *'owner-only'* ]]
    chmod '0700' -- "${STATE_DIR}"
  done

  # Insecure state file modes: 0644 and 0666 across registry.json, audit.jsonl, and state.lock
  local st_file='' bad_file_mode=''
  for st_file in "${STATE_DIR}/registry.json" "${STATE_DIR}/audit.jsonl" "${STATE_DIR}/state.lock"; do
    for bad_file_mode in '0644' '0666'; do
      chmod "${bad_file_mode}" -- "${st_file}"
      run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'alias' 'reject_file' 'echo no' '' ''
      [ "${status}" -eq 1 ]
      [[ "${stderr}" == *'owner-only'* ]]
      chmod '0600' -- "${st_file}"
    done
  done

  # Insecure registry.json (0644) must fail closed on config_set without mutating config.conf
  local conf_sha_before=''
  conf_sha_before="$(file_sha256 "${TARGET_DIR}/config.conf")"
  chmod '0644' -- "${STATE_DIR}/registry.json"
  run --separate-stderr bash_k_store_config_set "${TARGET_DIR}" 'THEME' 'ocean'
  [ "${status}" -eq 1 ]
  [[ "${stderr}" == *'owner-only'* ]]
  [[ "$(file_sha256 "${TARGET_DIR}/config.conf")" == "${conf_sha_before}" ]]
  chmod '0600' -- "${STATE_DIR}/registry.json"

  # World-writable target_dir (0777) rejected by both mutate and config_set
  chmod 'a=rwx' -- "${TARGET_DIR}"
  [[ "$(file_mode "${TARGET_DIR}")" == '0777' ]]
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'alias' 'reject_tgt' 'echo no' '' ''
  [ "${status}" -eq 1 ]
  [[ "${stderr}" == *'unsafe mode'* ]]

  run --separate-stderr bash_k_store_config_set "${TARGET_DIR}" 'THEME' 'green'
  [ "${status}" -eq 1 ]
  [[ "${stderr}" == *'unsafe mode'* ]]
  chmod '0700' -- "${TARGET_DIR}"

  [[ "$(file_sha256 "${STATE_DIR}/registry.json")" == "${reg_sha}" ]]
}

@test 'permissions: rejects symlinked state dir, state files, managed.d, aliases.sh, functions.sh, and config.conf' {
  local ext_dir="${TEST_FIXTURE_ROOT}/ext_dir"
  local ext_file="${TEST_FIXTURE_ROOT}/ext_file"
  mkdir -m '0700' -- "${ext_dir}"
  printf '{"schema_version":1,"aliases":{},"functions":{}}\n' >"${ext_file}"
  chmod '0600' -- "${ext_file}"
  local ext_sha=''
  ext_sha="$(file_sha256 "${ext_file}")"

  # 1. Symlinked state_dir
  ln -s -- "${ext_dir}" "${STATE_DIR}"
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'alias' 'sym_a' 'echo no' '' ''
  [ "${status}" -eq 1 ]
  [[ "${stderr}" == *'symlink rejected'* ]]
  rm -f -- "${STATE_DIR}"

  # Seed legitimate state dir and files
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'alias' 'legit' 'echo ok' '' ''
  [ "${status}" -eq 0 ]

  # 2. Symlinked state files: registry.json, audit.jsonl, state.lock
  local fname='' backup=''
  for fname in 'registry.json' 'audit.jsonl' 'state.lock'; do
    backup="${TEST_FIXTURE_ROOT}/bak_${fname}"
    mv -- "${STATE_DIR}/${fname}" "${backup}"
    ln -s -- "${ext_file}" "${STATE_DIR}/${fname}"
    run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'alias' 'sym_sf' 'echo no' '' ''
    [ "${status}" -eq 1 ]
    [[ "${stderr}" == *'symlink rejected'* ]]
    [[ "$(file_sha256 "${ext_file}")" == "${ext_sha}" ]]
    rm -f -- "${STATE_DIR}/${fname}"
    mv -- "${backup}" "${STATE_DIR}/${fname}"
  done

  # 3. Symlinked managed.d directory
  local bak_managed="${TEST_FIXTURE_ROOT}/bak_managed"
  mv -- "${TARGET_DIR}/managed.d" "${bak_managed}"
  ln -s -- "${ext_dir}" "${TARGET_DIR}/managed.d"
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'alias' 'sym_md' 'echo no' '' ''
  [ "${status}" -eq 1 ]
  [[ "${stderr}" == *'managed.d must be an owned real dir'* ]]
  [ ! -e "${ext_dir}/aliases.sh" ]
  rm -f -- "${TARGET_DIR}/managed.d"
  mv -- "${bak_managed}" "${TARGET_DIR}/managed.d"

  # 4. Symlinked managed.d/aliases.sh and managed.d/functions.sh
  for fname in 'aliases.sh' 'functions.sh'; do
    backup="${TEST_FIXTURE_ROOT}/bak_${fname}"
    mv -- "${TARGET_DIR}/managed.d/${fname}" "${backup}"
    ln -s -- "${ext_file}" "${TARGET_DIR}/managed.d/${fname}"
    run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'alias' 'sym_out' 'echo no' '' ''
    [ "${status}" -eq 1 ]
    [[ "${stderr}" == *'refusing symlink destination'* ]]
    [[ "$(file_sha256 "${ext_file}")" == "${ext_sha}" ]]
    rm -f -- "${TARGET_DIR}/managed.d/${fname}"
    mv -- "${backup}" "${TARGET_DIR}/managed.d/${fname}"
  done

  # 5. Symlinked config.conf
  rm -f -- "${TARGET_DIR}/config.conf"
  ln -s -- "${ext_file}" "${TARGET_DIR}/config.conf"
  run --separate-stderr bash_k_store_config_set "${TARGET_DIR}" 'THEME' 'green'
  [ "${status}" -eq 1 ]
  [[ -n "${stderr}" ]]
  [[ "$(file_sha256 "${ext_file}")" == "${ext_sha}" ]]
}

@test 'locking: flock contention fails closed cleanly on BASH_K_STORE_LOCK_TIMEOUT=1 and succeeds once released' {
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'alias' 'base_a' 'echo base' '' ''
  [ "${status}" -eq 0 ]

  local reg_sha='' aud_sha='' ali_sha=''
  reg_sha="$(file_sha256 "${STATE_DIR}/registry.json")"
  aud_sha="$(file_sha256 "${STATE_DIR}/audit.jsonl")"
  ali_sha="$(file_sha256 "${TARGET_DIR}/managed.d/aliases.sh")"

  local holder_ready="${TEST_FIXTURE_ROOT}/lock_ready"
  local holder_pid_file="${TEST_FIXTURE_ROOT}/lock_holder.pid"
  /usr/bin/bash --noprofile --norc -c '
    exec 9>>"$1"
    flock -x 9 || exit 1
    printf "locked\n" >"$2"
    exec sleep 20
  ' _ "${STATE_DIR}/state.lock" "${holder_ready}" </dev/null >/dev/null 2>&1 3>&- &
  local holder_pid="$!"
  printf '%s\n' "${holder_pid}" >"${holder_pid_file}"

  # Wait up to 2s for holder to confirm flock acquisition
  local ticks=0
  while [[ ! -f "${holder_ready}" && "${ticks}" -lt 40 ]]; do
    sleep 0.05
    ticks=$(( ticks + 1 ))
  done
  [ -f "${holder_ready}" ]

  # Contending writer must time out cleanly after 1s with zero mutation
  run --separate-stderr env BASH_K_STORE_LOCK_TIMEOUT=1 /usr/bin/bash --noprofile --norc -c '
    builtin source "$1"
    builtin source "$2"
    bash_k_store_mutate "$3" add alias blocked_a "echo blocked" "" ""
  ' _ "${RENDER_LIB}" "${STORE_LIB}" "${TARGET_DIR}" </dev/null
  [ "${status}" -eq 1 ]
  [[ "${stderr}" == *'lock timeout (1s)'* ]]
  [[ "$(file_sha256 "${STATE_DIR}/registry.json")" == "${reg_sha}" ]]
  [[ "$(file_sha256 "${STATE_DIR}/audit.jsonl")" == "${aud_sha}" ]]
  [[ "$(file_sha256 "${TARGET_DIR}/managed.d/aliases.sh")" == "${ali_sha}" ]]

  # Release lock and verify writer now succeeds
  kill "${holder_pid}" 2>/dev/null || true
  wait "${holder_pid}" 2>/dev/null || true
  rm -f -- "${holder_pid_file}"

  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'alias' 'blocked_a' 'echo unblocked' '' ''
  [ "${status}" -eq 0 ]
  grep -Fq 'alias -- blocked_a=' "${TARGET_DIR}/managed.d/aliases.sh"
}

@test 'locking: 6 concurrent writers serialize via flock with zero lost updates and monotonic audit IDs 1..6' {
  local -a pids=()
  local i=0
  for i in 1 2 3 4 5 6; do
    BASH_K_STORE_LOCK_TIMEOUT=15 /usr/bin/bash --noprofile --norc -c '
      builtin source "$1"
      builtin source "$2"
      bash_k_store_mutate "$3" add alias "c${4}" "printf \"val_${4}\\n\"" "" "worker ${4}"
    ' _ "${RENDER_LIB}" "${STORE_LIB}" "${TARGET_DIR}" "${i}" \
      </dev/null >"${TEST_FIXTURE_ROOT}/w${i}.out" 2>"${TEST_FIXTURE_ROOT}/w${i}.err" 3>&- &
    pids+=("$!")
  done

  local pid='' rc=0
  for pid in "${pids[@]}"; do
    wait "${pid}" || rc=1
  done
  [ "${rc}" -eq 0 ]

  # Verify all 6 aliases survived in registry.json
  local reg_keys=''
  reg_keys="$(jq -c '.aliases | keys' "${STATE_DIR}/registry.json")"
  [[ "${reg_keys}" == '["c1","c2","c3","c4","c5","c6"]' ]]

  # Verify all 6 aliases exist in compiled managed.d/aliases.sh and pass bash -n
  bash --noprofile --norc -n "${TARGET_DIR}/managed.d/aliases.sh"
  local compiled_keys=''
  compiled_keys="$(awk '/^alias -- / { sub(/^alias -- /, ""); sub(/=.*/, ""); print }' "${TARGET_DIR}/managed.d/aliases.sh")"
  local expected_keys=$'c1\nc2\nc3\nc4\nc5\nc6'
  [[ "${compiled_keys}" == "${expected_keys}" ]]

  # Verify audit.jsonl has 6 valid JSON lines with strictly monotonic IDs 1..6
  [[ "$(wc -l <"${STATE_DIR}/audit.jsonl")" -eq 6 ]]
  local audit_ids=''
  audit_ids="$(jq -sc '[.[].id]' "${STATE_DIR}/audit.jsonl")"
  [[ "${audit_ids}" == '[1,2,3,4,5,6]' ]]
}

# --- 6. Rebuild, History & Rollback ---

@test 'rebuild: bash_k_store_rebuild produces header-only files on empty state and restores deleted/corrupted managed.d/*.sh deterministically' {
  local aliases_file="${TARGET_DIR}/managed.d/aliases.sh"
  local fns_file="${TARGET_DIR}/managed.d/functions.sh"
  local reg_file="${STATE_DIR}/registry.json"
  local audit_file="${STATE_DIR}/audit.jsonl"

  # Rebuild with absent registry.json -> valid header-only files, no registry/audit created
  run --separate-stderr bash_k_store_rebuild "${TARGET_DIR}"
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "$(file_mode "${aliases_file}")" == '0600' ]]
  [[ "$(file_mode "${fns_file}")" == '0600' ]]
  bash --noprofile --norc -n "${aliases_file}"
  bash --noprofile --norc -n "${fns_file}"
  grep -Fq '# No enabled managed aliases.' "${aliases_file}"
  grep -Fq '# No enabled managed functions.' "${fns_file}"
  [ ! -e "${reg_file}" ]
  [ ! -e "${audit_file}" ]

  # Populate registry with alias and function, then capture exact checksums
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'alias' 'rb_keep' 'printf "restored_a\n"' '' 'Keep alias'
  [ "${status}" -eq 0 ]
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'function' 'rb_keep_fn' 'printf "restored_fn\n"' '' 'Keep fn'
  [ "${status}" -eq 0 ]

  local sha_ali='' sha_fn='' sha_reg='' sha_aud=''
  sha_ali="$(file_sha256 "${aliases_file}")"
  sha_fn="$(file_sha256 "${fns_file}")"
  sha_reg="$(file_sha256 "${reg_file}")"
  sha_aud="$(file_sha256 "${audit_file}")"

  # Delete aliases.sh and corrupt functions.sh
  rm -f -- "${aliases_file}"
  printf 'CORRUPTED {{{ SYNTAX\n' >"${fns_file}"

  run --separate-stderr bash_k_store_rebuild "${TARGET_DIR}"
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "$(file_sha256 "${aliases_file}")" == "${sha_ali}" ]]
  [[ "$(file_sha256 "${fns_file}")" == "${sha_fn}" ]]
  [[ "$(file_sha256 "${reg_file}")" == "${sha_reg}" ]]
  [[ "$(file_sha256 "${audit_file}")" == "${sha_aud}" ]]
}

@test 'history: bash_k_store_history is read-only when state_dir is absent, returns exact JSONL, and validates positive int limit' {
  # Absent state_dir -> exits 0, empty stdout, does NOT create state_dir
  run --separate-stderr bash_k_store_history
  [ "${status}" -eq 0 ]
  [[ -z "${output}" ]]
  [[ -z "${stderr}" ]]
  [ ! -e "${STATE_DIR}" ]

  # Invalid limits -> exit 2, does NOT create state_dir
  local bad_lim=''
  for bad_lim in '0' '-1' 'abc' '01'; do
    run --separate-stderr bash_k_store_history "${bad_lim}"
    [ "${status}" -eq 2 ]
    [[ -n "${stderr}" ]]
  done
  [ ! -e "${STATE_DIR}" ]

  # Populate 4 events
  local idx=''
  for idx in 1 2 3 4; do
    run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'alias' "h${idx}" "echo ${idx}" '' ''
    [ "${status}" -eq 0 ]
  done

  # Full history returns all 4 exact records
  run --separate-stderr bash_k_store_history
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "$(jq -sc '[.[].id]' <<<"${output}")" == '[1,2,3,4]' ]]

  # Limited history returns exact last 2 records
  run --separate-stderr bash_k_store_history 2
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "$(jq -sc '[.[].id]' <<<"${output}")" == '[3,4]' ]]
  [[ "$(jq -sc '[.[].name]' <<<"${output}")" == '["h3","h4"]' ]]

  # Limit exceeding total count returns all 4 records cleanly
  run --separate-stderr bash_k_store_history 20
  [ "${status}" -eq 0 ]
  [[ "$(jq -sc '[.[].id]' <<<"${output}")" == '[1,2,3,4]' ]]
}

@test 'rollback: bash_k_store_rollback reverses alias add/rm/update and function update/disable with strictly append-only audit' {
  local reg_file="${STATE_DIR}/registry.json"
  local audit_file="${STATE_DIR}/audit.jsonl"
  local aliases_file="${TARGET_DIR}/managed.d/aliases.sh"
  local fns_file="${TARGET_DIR}/managed.d/functions.sh"

  # Event 1: add alias rb_a
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'alias' 'rb_a' 'printf "v1\n"' '' 'initial'
  [ "${status}" -eq 0 ]
  local prefix1=''
  prefix1="$(cat -- "${audit_file}")"

  # Event 2: rollback last (reverses add -> removes rb_a)
  run --separate-stderr bash_k_store_rollback "${TARGET_DIR}" 'last'
  [ "${status}" -eq 0 ]
  ! grep -Fq 'alias -- rb_a=' "${aliases_file}"
  [[ "$(jq -r '.aliases.rb_a // "gone"' "${reg_file}")" == 'gone' ]]
  [[ "$(wc -l <"${audit_file}")" -eq 2 ]]
  [[ "$(head -n 1 -- "${audit_file}")" == "${prefix1}" ]]

  local cur_reg_sha=''
  cur_reg_sha="$(file_sha256 "${reg_file}")"
  jq -e --arg 'sha' "${cur_reg_sha}" '
    .id == 2 and .op == "rollback" and .target_event_id == 1
    and .kind == "alias" and .name == "rb_a" and .after == null and .registry_sha256 == $sha
  ' <<<"$(tail -n 1 -- "${audit_file}")" >/dev/null

  # Event 3: rollback last AGAIN (reverses event 2 -> restores rb_a!)
  local prefix2=''
  prefix2="$(cat -- "${audit_file}")"
  run --separate-stderr bash_k_store_rollback "${TARGET_DIR}" 'last'
  [ "${status}" -eq 0 ]
  grep -Fq 'alias -- rb_a=' "${aliases_file}"
  [[ "$(jq -r '.aliases.rb_a.command' "${reg_file}")" == 'printf "v1\n"' ]]
  [[ "$(wc -l <"${audit_file}")" -eq 3 ]]
  [[ "$(head -n 2 -- "${audit_file}")" == "${prefix2}" ]]

  cur_reg_sha="$(file_sha256 "${reg_file}")"
  jq -e --arg 'sha' "${cur_reg_sha}" '
    .id == 3 and .op == "rollback" and .target_event_id == 2
    and .kind == "alias" and .name == "rb_a" and .before == null
    and .after.command == "printf \"v1\\n\"" and .registry_sha256 == $sha
  ' <<<"$(tail -n 1 -- "${audit_file}")" >/dev/null

  # Event 4: update rb_a to v2; Event 5: rm rb_a
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'update' 'alias' 'rb_a' 'printf "v2\n"' '' 'second'
  [ "${status}" -eq 0 ]
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'rm' 'alias' 'rb_a'
  [ "${status}" -eq 0 ]

  # Event 6: rollback rm (event 5) by explicit ID -> restores v2
  run --separate-stderr bash_k_store_rollback "${TARGET_DIR}" 5
  [ "${status}" -eq 0 ]
  [[ "$(jq -r '.aliases.rb_a.command' "${reg_file}")" == 'printf "v2\n"' ]]
  grep -Fq 'alias -- rb_a=' "${aliases_file}"

  # Event 7: rollback update (event 4) by explicit ID -> restores v1
  run --separate-stderr bash_k_store_rollback "${TARGET_DIR}" 4
  [ "${status}" -eq 0 ]
  [[ "$(jq -r '.aliases.rb_a.command' "${reg_file}")" == 'printf "v1\n"' ]]

  # Events 8..10: function add -> update -> disable
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'function' 'rb_fn' 'printf "fn_v1\n"' '' ''
  [ "${status}" -eq 0 ]
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'update' 'function' 'rb_fn' 'printf "fn_v2\n"' '' ''
  [ "${status}" -eq 0 ]
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'disable' 'function' 'rb_fn'
  [ "${status}" -eq 0 ]
  ! grep -Fq 'rb_fn() {' "${fns_file}"

  # Event 11: rollback disable (event 10) -> re-enables fn_v2
  local prefix10=''
  prefix10="$(cat -- "${audit_file}")"
  run --separate-stderr bash_k_store_rollback "${TARGET_DIR}" 10
  [ "${status}" -eq 0 ]
  grep -Fq 'rb_fn() {' "${fns_file}"
  [[ "$(jq -r '.functions.rb_fn.enabled' "${reg_file}")" == 'true' ]]
  [[ "$(head -n 10 -- "${audit_file}")" == "${prefix10}" ]]

  # Event 12: rollback update (event 9) -> restores fn_v1
  run --separate-stderr bash_k_store_rollback "${TARGET_DIR}" 9
  [ "${status}" -eq 0 ]
  [[ "$(jq -r '.functions.rb_fn.body' "${reg_file}")" == 'printf "fn_v1\n"' ]]
  [[ "$(wc -l <"${audit_file}")" -eq 12 ]]
  [[ "$(jq -sc '[.[].id]' "${audit_file}")" == '[1,2,3,4,5,6,7,8,9,10,11,12]' ]]

  # Verify rolled-back alias and function execute cleanly in interactive loader.sh
  local probe="${TEST_FIXTURE_ROOT}/probe_rb.sh"
  cat >"${probe}" <<'EOF'
rb_a
rb_fn
EOF
  chmod '0600' -- "${probe}"
  run --separate-stderr /usr/bin/bash --noprofile --norc -ic '
    . "${HOME}/.bashrc.d/loader.sh"
    . "'"${probe}"'"
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${lines[0]}" == 'v1' ]]
  [[ "${lines[1]}" == 'fn_v1' ]]
}

@test 'rollback: bash_k_store_rollback restores exact prior config.conf for THEME and MODULES_ENABLED' {
  local conf_file="${TARGET_DIR}/config.conf"
  local audit_file="${STATE_DIR}/audit.jsonl"
  local reg_file="${STATE_DIR}/registry.json"

  # Event 1: THEME mono -> ocean
  run --separate-stderr bash_k_store_config_set "${TARGET_DIR}" 'THEME' 'ocean'
  [ "${status}" -eq 0 ]
  local sha_after_e1=''
  sha_after_e1="$(file_sha256 "${conf_file}")"

  # Event 2: disable banner in MODULES_ENABLED
  run --separate-stderr bash_k_store_mod_toggle "${TARGET_DIR}" 'disable' 'banner'
  [ "${status}" -eq 0 ]
  [[ "$(bash_k_render_read_config_json "${TARGET_DIR}" | jq -r '.MODULES_ENABLED')" != *'banner'* ]]

  local prefix2=''
  prefix2="$(cat -- "${audit_file}")"

  # Event 3: rollback last (reverses event 2 -> restores exact post-event-1 config.conf)
  run --separate-stderr bash_k_store_rollback "${TARGET_DIR}" 'last'
  [ "${status}" -eq 0 ]
  [[ "$(file_sha256 "${conf_file}")" == "${sha_after_e1}" ]]
  [[ "$(head -n 2 -- "${audit_file}")" == "${prefix2}" ]]
  jq -e --arg 'sha' "$(file_sha256 "${reg_file}")" '
    .id == 3 and .op == "rollback" and .target_event_id == 2
    and .kind == "config" and .name == "MODULES_ENABLED" and .registry_sha256 == $sha
  ' <<<"$(tail -n 1 -- "${audit_file}")" >/dev/null

  # Event 4: rollback event 1 -> restores THEME=mono
  run --separate-stderr bash_k_store_rollback "${TARGET_DIR}" 1
  [ "${status}" -eq 0 ]
  [[ "$(wc -l <"${audit_file}")" -eq 4 ]]
  [[ "$(file_mode "${conf_file}")" == '0600' ]]

  run --separate-stderr /usr/bin/bash --noprofile --norc -ic '
    . "${HOME}/.bashrc.d/loader.sh"
    printf "%s|%s\n" "$(config_get THEME)" "$(config_get MODULES_ENABLED)"
  ' </dev/null
  [ "${status}" -eq 0 ]
  [[ -z "${stderr}" ]]
  [[ "${output}" == 'mono|shellopts,history,theme,banner,prompt,system,files,nav,search,git,pkg,net,tools' ]]
}

@test 'rollback: bash_k_store_rollback fails closed on invalid selector, empty log, missing ID, cross-kind collision, and corrupt audit log' {
  local reg_file="${STATE_DIR}/registry.json"
  local audit_file="${STATE_DIR}/audit.jsonl"
  local aliases_file="${TARGET_DIR}/managed.d/aliases.sh"
  local fns_file="${TARGET_DIR}/managed.d/functions.sh"

  # Invalid rollback selectors -> exit 2
  local bad_sel=''
  for bad_sel in '' '0' '-3' 'bogus' '01'; do
    run --separate-stderr bash_k_store_rollback "${TARGET_DIR}" "${bad_sel}"
    [ "${status}" -eq 2 ]
    [[ -n "${stderr}" ]]
  done

  # Empty / absent audit log -> exit 1
  run --separate-stderr bash_k_store_rollback "${TARGET_DIR}" 'last'
  [ "${status}" -eq 1 ]
  [[ "${stderr}" == *'audit log is empty'* ]]

  # Seed cross-kind collision scenario:
  # Event 1: add alias clash -> Event 2: rm alias clash -> Event 3: add function clash
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'alias' 'clash' 'echo a' '' ''
  [ "${status}" -eq 0 ]
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'rm' 'alias' 'clash'
  [ "${status}" -eq 0 ]
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'function' 'clash' 'printf "f\n"' '' ''
  [ "${status}" -eq 0 ]

  local sha_reg='' sha_aud='' sha_ali='' sha_fn=''
  sha_reg="$(file_sha256 "${reg_file}")"
  sha_aud="$(file_sha256 "${audit_file}")"
  sha_ali="$(file_sha256 "${aliases_file}")"
  sha_fn="$(file_sha256 "${fns_file}")"

  # Nonexistent event ID -> exit 1, zero mutation
  run --separate-stderr bash_k_store_rollback "${TARGET_DIR}" 999
  [ "${status}" -eq 1 ]
  [[ "${stderr}" == *'audit event not found'* ]]
  [[ "$(file_sha256 "${reg_file}")" == "${sha_reg}" ]]
  [[ "$(file_sha256 "${audit_file}")" == "${sha_aud}" ]]
  [[ "$(file_sha256 "${aliases_file}")" == "${sha_ali}" ]]
  [[ "$(file_sha256 "${fns_file}")" == "${sha_fn}" ]]

  # Cross-kind collision (rollback event 2 would restore alias clash while function clash exists) -> exit 1, zero mutation
  run --separate-stderr bash_k_store_rollback "${TARGET_DIR}" 2
  [ "${status}" -eq 1 ]
  [[ -n "${stderr}" ]]
  [[ "$(file_sha256 "${reg_file}")" == "${sha_reg}" ]]
  [[ "$(file_sha256 "${audit_file}")" == "${sha_aud}" ]]
  [[ "$(file_sha256 "${aliases_file}")" == "${sha_ali}" ]]
  [[ "$(file_sha256 "${fns_file}")" == "${sha_fn}" ]]

  # Corrupt audit log -> exit 1, zero mutation to live files
  printf '{corrupt json line\n' >>"${audit_file}"
  local sha_corrupt_aud=''
  sha_corrupt_aud="$(file_sha256 "${audit_file}")"

  run --separate-stderr bash_k_store_rollback "${TARGET_DIR}" 'last'
  [ "${status}" -eq 1 ]
  [[ "${stderr}" == *'corrupt audit log'* ]]
  [[ "$(file_sha256 "${reg_file}")" == "${sha_reg}" ]]
  [[ "$(file_sha256 "${audit_file}")" == "${sha_corrupt_aud}" ]]
  [[ "$(file_sha256 "${aliases_file}")" == "${sha_ali}" ]]
  [[ "$(file_sha256 "${fns_file}")" == "${sha_fn}" ]]

  run --separate-stderr bash_k_store_rollback "${TARGET_DIR}" 1
  [ "${status}" -eq 1 ]
  [[ "${stderr}" == *'corrupt audit log'* ]]
  [[ "$(file_sha256 "${reg_file}")" == "${sha_reg}" ]]
  [[ "$(file_sha256 "${audit_file}")" == "${sha_corrupt_aud}" ]]
}

# --- 7. Immutability boundary ---

@test 'immutability: add, update, disable, config, mod, rebuild, and rollback never modify custom.d/*, modules/*, loader.sh, or ~/.bashrc' {
  local bashrc_file="${HOME}/.bashrc"
  local user_custom="${TARGET_DIR}/custom.d/user_custom.sh"

  printf '# Fixture user bashrc\n. "${HOME}/.bashrc.d/loader.sh"\n' >"${bashrc_file}"
  chmod '0600' -- "${bashrc_file}"
  printf '#!/bin/bash\nuser_custom_fn() {\n  printf "custom_untouched\\n"\n}\n' >"${user_custom}"
  chmod '0600' -- "${user_custom}"

  local before_sums=''
  before_sums="$(
    {
      find "${TARGET_DIR}/custom.d" "${TARGET_DIR}/modules" -type f
      printf '%s\n%s\n' "${TARGET_DIR}/loader.sh" "${bashrc_file}"
    } | LC_ALL=C sort | xargs -r sha256sum --
  )"
  [[ -n "${before_sums}" ]]

  # Run full gamut of store and compiler operations
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'alias' 'imm_a' 'echo one' '' 'imm test'
  [ "${status}" -eq 0 ]
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'update' 'alias' 'imm_a' 'echo two' '' 'imm upd'
  [ "${status}" -eq 0 ]
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'disable' 'alias' 'imm_a'
  [ "${status}" -eq 0 ]
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'enable' 'alias' 'imm_a'
  [ "${status}" -eq 0 ]
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'add' 'function' 'imm_fn' 'printf "ok\n"' '' ''
  [ "${status}" -eq 0 ]
  run --separate-stderr bash_k_store_mutate "${TARGET_DIR}" 'update' 'function' 'imm_fn' 'printf "ok2\n"' '' ''
  [ "${status}" -eq 0 ]
  run --separate-stderr bash_k_store_config_set "${TARGET_DIR}" 'THEME' 'ocean'
  [ "${status}" -eq 0 ]
  run --separate-stderr bash_k_store_config_set "${TARGET_DIR}" 'BANNER_LOGO' 'IMMUTABLE'
  [ "${status}" -eq 0 ]
  run --separate-stderr bash_k_store_mod_toggle "${TARGET_DIR}" 'disable' 'banner'
  [ "${status}" -eq 0 ]
  run --separate-stderr bash_k_store_mod_toggle "${TARGET_DIR}" 'enable' 'banner'
  [ "${status}" -eq 0 ]
  run --separate-stderr bash_k_store_rebuild "${TARGET_DIR}"
  [ "${status}" -eq 0 ]
  run --separate-stderr bash_k_store_rollback "${TARGET_DIR}" 'last'
  [ "${status}" -eq 0 ]
  run --separate-stderr bash_k_store_rollback "${TARGET_DIR}" 1
  [ "${status}" -eq 0 ]

  local after_sums=''
  after_sums="$(
    {
      find "${TARGET_DIR}/custom.d" "${TARGET_DIR}/modules" -type f
      printf '%s\n%s\n' "${TARGET_DIR}/loader.sh" "${bashrc_file}"
    } | LC_ALL=C sort | xargs -r sha256sum --
  )"
  [[ "${before_sums}" == "${after_sums}" ]]
}
