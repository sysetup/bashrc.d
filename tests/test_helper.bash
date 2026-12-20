#!/bin/bash
# test_helper.bash - Version 1.0.0
# Created: 2026-12-19
# Bats fixture helper creating isolated mode-0700 disposable $HOME, XDG, and
# TMPDIR environments under <repo>/.agent-tmp/ per EXB-008.
#
# Usage:
#   load 'test_helper' (in tests/*.bats) or . tests/test_helper.bash
#
# Features:
#   - Creates verified mode-0700 $HOME, XDG_*, BASH_K_DIR, and TMPDIR fixtures
#   - Installs bashrc.d runtime files with strict 0700 dir and 0600 file modes
#   - Deletes strictly task-owned fixtures and empty task-created .agent-tmp/
#
# Author: Carlos HRG
# Role: Software Developer
# Organization: SYSETUP.COM
# License: MIT

# Configuration
# REPO_ROOT resolves from BASH_SOURCE[0]; fixture paths initialize in fixture_setup.
_test_helper_dir="$(dirname -- "${BASH_SOURCE[0]}")"
REPO_ROOT="$(cd -- "${_test_helper_dir}/.." && pwd -P)"
TEST_FIXTURE_ROOT="${TEST_FIXTURE_ROOT:-}"
export REPO_ROOT TEST_FIXTURE_ROOT
unset _test_helper_dir
_test_helper_created_tmp_base="${_test_helper_created_tmp_base:-false}"

# Purpose: Create isolated mode-0700 fixture tree under <repo>/.agent-tmp/.
# Inputs: none | Outputs: stderr on error | Status: 0 ok, 1 fail-closed.
# Globals: reads REPO_ROOT; exports TEST_FIXTURE_ROOT, HOME, XDG_*, TMPDIR,
# BASH_K_DIR; writes _test_helper_created_tmp_base | Prereqs: real abs REPO_ROOT.
fixture_setup() {
  local tmp_base tmp_mode fixture_dir dir

  if [[ -z "${REPO_ROOT:-}" || "${REPO_ROOT}" != /* || ! -d "${REPO_ROOT}" || -L "${REPO_ROOT}" ]]; then
    printf 'fixture_setup: invalid REPO_ROOT: %s\n' "${REPO_ROOT:-}" >&2
    return 1
  fi

  tmp_base="${REPO_ROOT}/.agent-tmp"
  _test_helper_created_tmp_base='false'
  if [[ ! -e "${tmp_base}" && ! -L "${tmp_base}" ]]; then
    mkdir -m '0700' -- "${tmp_base}" || return 1
    _test_helper_created_tmp_base='true'
  fi
  if [[ ! -d "${tmp_base}" || -L "${tmp_base}" || ! -O "${tmp_base}" ]]; then
    printf 'fixture_setup: temp root must be an owned real dir: %s\n' "${tmp_base}" >&2
    return 1
  fi

  tmp_mode="$(stat -c '%04a' -- "${tmp_base}")" || return 1
  if [[ "${tmp_mode}" != '0700' ]]; then
    printf 'fixture_setup: insecure mode %s on %s (expected 0700)\n' "${tmp_mode}" "${tmp_base}" >&2
    return 1
  fi

  fixture_dir="$(mktemp -d -- "${tmp_base}/fixture.XXXXXX")" || return 1
  chmod '0700' -- "${fixture_dir}" || return 1
  export TEST_FIXTURE_ROOT="${fixture_dir}"
  export HOME="${fixture_dir}/home"
  export XDG_CONFIG_HOME="${HOME}/.config"
  export XDG_STATE_HOME="${HOME}/.local/state"
  export XDG_CACHE_HOME="${HOME}/.cache"
  export TMPDIR="${fixture_dir}/tmp"
  export BASH_K_DIR="${HOME}/.bashrc.d"

  for dir in "${HOME}" "${XDG_CONFIG_HOME}" "${HOME}/.local" "${HOME}/.local/bin" "${XDG_STATE_HOME}" "${XDG_CACHE_HOME}" "${BASH_K_DIR}" "${TMPDIR}"; do
    mkdir -m '0700' -- "${dir}" || return 1
  done
}

# Purpose: Copy bashrc.d runtime into active fixture with 0700/0600 modes.
# Inputs: none | Outputs: stderr on error | Status: 0 ok, 1 fail-closed.
# Globals: reads REPO_ROOT, TEST_FIXTURE_ROOT, HOME | Prereqs: fixture_setup
# and ${REPO_ROOT}/bashrc.d | Effects: copies files and seeds config.conf.
fixture_install_runtime() {
  local src="${REPO_ROOT:-}/bashrc.d"
  local dest="${HOME:-}/.bashrc.d"

  if [[ -z "${TEST_FIXTURE_ROOT:-}" || "${dest}" != "${TEST_FIXTURE_ROOT}/"* ]]; then
    printf 'fixture_install_runtime: fixture_setup required before install\n' >&2
    return 1
  fi
  if [[ ! -d "${src}" || -L "${src}" ]]; then
    printf 'fixture_install_runtime: missing source dir: %s\n' "${src}" >&2
    return 1
  fi

  cp -R -- "${src}/." "${dest}/" || return 1
  if [[ -f "${dest}/config.conf.example" && ! -e "${dest}/config.conf" ]]; then
    cp -- "${dest}/config.conf.example" "${dest}/config.conf" || return 1
  fi
  find "${dest}" -type 'd' -exec 'chmod' '0700' -- '{}' '+' || return 1
  find "${dest}" -type 'f' -exec 'chmod' '0600' -- '{}' '+' || return 1
}

# Purpose: Delete active fixture tree and empty task-created .agent-tmp/.
# Inputs: none | Outputs: stderr on error | Status: 0 ok (no-op if unset), 1 error.
# Globals: reads REPO_ROOT; writes TEST_FIXTURE_ROOT, _test_helper_created_tmp_base
# Prereqs: none | Effects: removes verified direct child and empty temp root.
fixture_teardown() {
  local tmp_base rel_child

  if [[ -n "${TEST_FIXTURE_ROOT:-}" ]]; then
    tmp_base="${REPO_ROOT:-}/.agent-tmp"
    rel_child="${TEST_FIXTURE_ROOT#"${tmp_base}/"}"
    if [[ -z "${REPO_ROOT:-}" || -L "${tmp_base}" || -L "${TEST_FIXTURE_ROOT}" || "${TEST_FIXTURE_ROOT}" != "${tmp_base}/"* || -z "${rel_child}" || "${rel_child}" == *'/'* || "${rel_child}" == '.' || "${rel_child}" == '..' ]]; then
      printf 'fixture_teardown: refusing unsafe path: %s\n' "${TEST_FIXTURE_ROOT}" >&2
      return 1
    fi
    if [[ -e "${TEST_FIXTURE_ROOT}" ]]; then
      find "${TEST_FIXTURE_ROOT}" -type 'd' -exec 'chmod' 'u+rwx' -- '{}' '+' 2>/dev/null || true
      rm -rf -- "${TEST_FIXTURE_ROOT}" || return 1
    fi
    if [[ -e "${TEST_FIXTURE_ROOT}" || -L "${TEST_FIXTURE_ROOT}" ]]; then
      printf 'fixture_teardown: path still exists: %s\n' "${TEST_FIXTURE_ROOT}" >&2
      return 1
    fi
    TEST_FIXTURE_ROOT=''
  fi

  if [[ "${_test_helper_created_tmp_base}" == 'true' ]]; then
    _test_helper_created_tmp_base='false'
    tmp_base="${REPO_ROOT:-}/.agent-tmp"
    if [[ -n "${REPO_ROOT:-}" && -d "${tmp_base}" && ! -L "${tmp_base}" ]]; then
      rmdir -- "${tmp_base}" 2>/dev/null || true
    fi
  fi
}
