#!/bin/bash
# net.sh - Version 1.0.0
# Created: 2026-12-19
# Provides generic opt-in network helpers requiring explicit --run confirmation.
#
# Usage:
#   Sourced by loader.sh when net is listed in MODULES_ENABLED.
#
# Features:
#   - Enforces HTTPS-only endpoint and IP syntax validation in myip --run
#   - Supports speedtest or speedtest-cli in secure mode via st --run
#
# Author: Carlos HRG
# Role: Software Developer
# Organization: SYSETUP.COM
# License: MIT

# Purpose: Query and print public IP over HTTPS with explicit --run guard.
# In: --run or -h/--help; Out: IP stdout or usage/stderr; Status: 0 ok/help, 1 fetch/parse fail, 2 invalid, 127 missing.
# Globals: reads MYIP_URL; Prereqs: curl or wget; Effects: outbound HTTPS request.
myip() {
  local url='' ip=''
  if (( $# == 0 )) || { (( $# == 1 )) && [[ "$1" == -h || "$1" == --help ]]; }; then
    printf 'Usage: myip --run\n'
    return 0
  fi
  if (( $# != 1 )) || [[ "$1" != --run ]]; then
    printf 'myip: expected --run\n' >&2
    return 2
  fi
  url="${MYIP_URL:-https://checkip.amazonaws.com}"
  if [[ "${url}" != https://* ]]; then
    printf 'myip: MYIP_URL must use https://\n' >&2
    return 2
  fi
  if command -v 'curl' >/dev/null 2>&1; then
    ip="$(curl -fsS --max-time 5 -- "${url}" 2>/dev/null)" || ip=''
  elif command -v 'wget' >/dev/null 2>&1; then
    ip="$(wget -qO- --timeout=5 --tries=1 -- "${url}" 2>/dev/null)" || ip=''
  else
    printf 'myip: curl/wget: command not found\n' >&2
    return 127
  fi
  ip="${ip//$'\r'/}"
  ip="${ip%$'\n'}"
  if [[ -z "${ip}" || ! "${ip}" =~ ^[0-9A-Fa-f:.]+$ ]]; then
    printf 'myip: unavailable\n' >&2
    return 1
  fi
  printf '%s\n' "${ip}"
}

# Purpose: Run bandwidth test in secure mode with explicit --run guard.
# In: --run or -h/--help; Out: speedtest output or usage/stderr; Status: 0 help, 2 invalid, 127 missing, tool exit.
# Globals: none; Prereqs: speedtest or speedtest-cli; Effects: outbound network bandwidth test.
st() {
  if (( $# == 0 )) || { (( $# == 1 )) && [[ "$1" == -h || "$1" == --help ]]; }; then
    printf 'Usage: st --run\n'
    return 0
  fi
  if (( $# != 1 )) || [[ "$1" != --run ]]; then
    printf 'st: expected --run\n' >&2
    return 2
  fi
  if command -v 'speedtest' >/dev/null 2>&1; then
    speedtest --secure
  elif command -v 'speedtest-cli' >/dev/null 2>&1; then
    speedtest-cli --secure
  else
    printf 'st: speedtest/speedtest-cli: command not found\n' >&2
    return 127
  fi
}
