#!/bin/bash
# bash_k_render.sh - Version 1.0.0
# Created: 2026-12-19
# Deterministic compiler and config renderer for bash-k producing syntax-gated
# managed.d/*.sh files and SC-003 compliant config.conf via atomic commits.
#
# Usage:
#   builtin 'source' "${BASH_K_LIB_DIR}/bash_k_render.sh"
#
# Features:
#   - Compiles sorted enabled aliases and functions via jq with @sh quoting
#   - Enforces fail-closed bash -n syntax and SC-003 config round-trip gates
#   - Commits mode-0600 files atomically without touching custom.d or modules
#
# Author: Carlos HRG
# Role: Software Developer
# Organization: SYSETUP.COM
# License: MIT

# Configuration
# Canonical config.conf key order and built-in declarative defaults.
declare -g -a _BASH_K_RENDER_CONF_KEYS=(
  'EDITOR' 'BANNER' 'BANNER_LOGO' 'BANNER_MESSAGE'
  'BANNER_FONT' 'PROMPT_STYLE' 'THEME' 'MODULES_ENABLED'
)
declare -g -A _BASH_K_RENDER_CONF_DEFAULTS=(
  ['EDITOR']='nano'
  ['BANNER']='false'
  ['BANNER_LOGO']='bash'
  ['BANNER_MESSAGE']=''
  ['BANNER_FONT']='smslant'
  ['PROMPT_STYLE']='twoline_color'
  ['THEME']='mono'
  ['MODULES_ENABLED']='shellopts,history,theme,banner,prompt,system,files,nav,search,git,pkg,net,tools'
)

# Purpose: Emit bash_k_render diagnostic to stderr and return status (default 1).
# In: msg, opt status | Out: stderr | Status: status | Globals/Prereqs/Effects: none.
_bash_k_render_err() {
  printf 'bash_k_render: %s\n' "$1" >&2
  return "${2:-1}"
}

# Purpose: Verify path octal mode has neither group-write nor world-write bits.
# In: path | Out: stderr on error | Status: 0/1 | Prereqs: stat.
_bash_k_render_check_mode() {
  local path="$1" mode='' perm_g perm_o
  mode="$(stat -c '%a' -- "${path}" 2>/dev/null)" || _bash_k_render_err "stat failed: ${path}" || return 1
  [[ "${mode}" =~ ^[0-7]{3,4}$ ]] || _bash_k_render_err "invalid mode ${mode}: ${path}" || return 1
  perm_g="${mode: -2:1}"
  perm_o="${mode: -1:1}"
  (( (perm_g & 2) == 0 && (perm_o & 2) == 0 )) || _bash_k_render_err "unsafe mode ${mode}: ${path}" || return 1
}

# Purpose: Create a mode-0600 temp file under dir without mutating caller umask.
# In: dir, prefix, out_var | Out: stderr on error | Status: 0/1 | Prereqs: mktemp, chmod.
_bash_k_render_mktemp() {
  local _bkt_dir="$1" _bkt_pfx="$2" _bkt_out="$3" _bkt_tmp=''
  if ! _bkt_tmp="$(
    umask 077
    mktemp -- "${_bkt_dir}/.${_bkt_pfx}.XXXXXX"
  )"; then
    _bash_k_render_err "mktemp failed in ${_bkt_dir}"
    return 1
  fi
  if ! chmod '0600' -- "${_bkt_tmp}"; then
    rm -f -- "${_bkt_tmp}"
    return 1
  fi
  printf -v "${_bkt_out}" '%s' "${_bkt_tmp}"
}

# Purpose: Resolve absolute target .bashrc.d directory path.
# In: out_var, opt explicit_dir | Out: stderr | Status: 0/2 | Globals: BASH_K_DIR, HOME.
bash_k_render_target_dir() {
  local _bkr_out="${1:-}" _bkr_dir="${2:-}"
  [[ -n "${_bkr_out}" ]] || return 2
  if [[ -z "${_bkr_dir}" ]]; then
    if [[ -n "${BASH_K_DIR:-}" ]]; then
      _bkr_dir="${BASH_K_DIR}"
    elif [[ -n "${HOME:-}" && "${HOME}" == /* ]]; then
      _bkr_dir="${HOME%/}/.bashrc.d"
    fi
  fi
  [[ -n "${_bkr_dir}" && "${_bkr_dir}" == /* ]] \
    || _bash_k_render_err "target directory must be absolute: ${_bkr_dir}" 2 \
    || return 2
  printf -v "${_bkr_out}" '%s' "${_bkr_dir%/}"
}

# Purpose: Validate target .bashrc.d directory is a safe owned non-symlink dir.
# In: target_dir | Out: stderr on reject | Status: 0/1 | Prereqs: stat.
bash_k_render_check_target() {
  local dir="${1:-}"
  [[ -n "${dir}" && "${dir}" == /* && ! -L "${dir}" && -d "${dir}" && -O "${dir}" ]] \
    || _bash_k_render_err "target dir must be an owned real absolute dir: ${dir}" \
    || return 1
  _bash_k_render_check_mode "${dir}"
}

# Purpose: Validate one config.conf key and literal value per SC-003 contract.
# In: key, value | Out: stderr on invalid | Status: 0/2 | Globals: _BASH_K_RENDER_CONF_DEFAULTS.
bash_k_render_validate_config_kv() {
  local key="${1:-}" val="${2:-}" mod=''
  local -a mods=()
  local -A seen=()
  [[ "${key}" =~ ^[A-Z][A-Z0-9_]*$ && -v "_BASH_K_RENDER_CONF_DEFAULTS[${key}]" ]] \
    || _bash_k_render_err "unknown config key: ${key}" 2 \
    || return 2
  [[ "${val}" != *$'\r'* && "${val}" != *$'\n'* ]] \
    || _bash_k_render_err "multiline or CR value rejected for ${key}" 2 \
    || return 2
  case "${key}" in
    EDITOR) [[ "${val}" =~ ^[A-Za-z0-9._/-]+$ ]] && return 0 ;;
    BANNER) [[ "${val}" == 'true' || "${val}" == 'false' ]] && return 0 ;;
    BANNER_LOGO) (( ${#val} <= 64 )) && [[ ! "${val}" =~ [[:cntrl:]] ]] && return 0 ;;
    BANNER_MESSAGE) (( ${#val} <= 120 )) && [[ ! "${val}" =~ [[:cntrl:]] ]] && return 0 ;;
    BANNER_FONT) [[ "${val}" =~ ^[A-Za-z0-9._-]+$ ]] && return 0 ;;
    PROMPT_STYLE) [[ "${val}" == 'twoline_color' || "${val}" == 'twoline' || "${val}" == 'distro' ]] && return 0 ;;
    THEME) [[ "${val}" == 'mono' || "${val}" == 'green' || "${val}" == 'ocean' || "${val}" == 0 ]] && return 0 ;;
    MODULES_ENABLED)
      [[ -z "${val}" ]] && return 0
      if [[ "${val}" =~ ^(shellopts|history|theme|banner|prompt|system|files|nav|search|git|pkg|net|tools)(,(shellopts|history|theme|banner|prompt|system|files|nav|search|git|pkg|net|tools))*$ ]]; then
        IFS=',' read -r -a mods <<<"${val}"
        for mod in "${mods[@]}"; do
          [[ ! -v "seen[${mod}]" ]] || _bash_k_render_err "duplicate module in ${key}: ${mod}" 2 || return 2
          seen["${mod}"]=1
        done
        return 0
      fi
      ;;
  esac
  _bash_k_render_err "invalid value for ${key}" 2
  return 2
}

# Purpose: Parse one config.conf file strictly as data and emit 8-key JSON.
# In: file, opt --optional | Out: JSON stdout | Status: 0/1 | Globals: _BASH_K_RENDER_CONF_* | Prereqs: jq, stat.
_bash_k_render_parse_conf_file() {
  local file="${1:-}" optional="${2:-}" raw='' line='' key='' val='' line_no=0
  local -A values=() seen=()
  local -a jq_args=()
  for key in "${_BASH_K_RENDER_CONF_KEYS[@]}"; do
    values["${key}"]="${_BASH_K_RENDER_CONF_DEFAULTS["${key}"]}"
  done
  if [[ ! -e "${file}" && ! -L "${file}" ]]; then
    [[ "${optional}" == '--optional' ]] || _bash_k_render_err "missing config file: ${file}" || return 1
  else
    [[ ! -L "${file}" && -f "${file}" && -r "${file}" && -O "${file}" ]] \
      || _bash_k_render_err "unsafe or unreadable config file: ${file}" \
      || return 1
    _bash_k_render_check_mode "${file}" || return 1
    if IFS= read -r -d '' raw <"${file}"; then
      _bash_k_render_err "${file}: NUL byte rejected"
      return 1
    fi
    [[ "${raw}" != $'\xef\xbb\xbf'* && "${raw}" != *$'\r'* ]] \
      || _bash_k_render_err "${file}: BOM or CR rejected" \
      || return 1
    while IFS= read -r line || [[ -n "${line}" ]]; do
      line_no=$(( line_no + 1 ))
      [[ -z "${line}" || "${line}" == '#'* ]] && continue
      [[ "${line}" == *'='* ]] || _bash_k_render_err "${file}:${line_no}: expected KEY=value" || return 1
      key="${line%%=*}"
      val="${line#*=}"
      [[ "${key}" =~ ^[A-Z][A-Z0-9_]*$ && -v "_BASH_K_RENDER_CONF_DEFAULTS[${key}]" ]] \
        || _bash_k_render_err "${file}:${line_no}: unknown key ${key}" \
        || return 1
      [[ ! -v "seen[${key}]" ]] || _bash_k_render_err "${file}:${line_no}: duplicate key ${key}" || return 1
      bash_k_render_validate_config_kv "${key}" "${val}" 2>/dev/null \
        || _bash_k_render_err "${file}:${line_no}: invalid value for ${key}" \
        || return 1
      seen["${key}"]=1
      values["${key}"]="${val}"
    done <"${file}"
  fi
  for key in "${_BASH_K_RENDER_CONF_KEYS[@]}"; do
    jq_args+=(--arg "${key}" "${values["${key}"]}")
  done
  jq -cn "${jq_args[@]}" '$ARGS.named'
}

# Purpose: Read effective config.conf from target_dir as a canonical JSON object.
# In: target_dir | Out: JSON stdout | Status: 0/1 | Prereqs: jq, stat.
bash_k_render_read_config_json() {
  bash_k_render_check_target "${1:-}" || return 1
  _bash_k_render_parse_conf_file "${1:-}/config.conf" '--optional'
}

# Purpose: Deterministically compile enabled aliases or functions from registry.json.
# In: kind ('aliases'|'functions'), reg_file, out_file | Out: stderr | Status: 0/1 | Prereqs: jq.
_bash_k_render_managed_file() {
  local kind="$1" reg_file="$2" out_file="$3"
  [[ -f "${reg_file}" && -r "${reg_file}" && -n "${out_file}" ]] \
    || _bash_k_render_err 'invalid arguments to managed renderer' \
    || return 1
  if ! jq -er --arg 'kind' "${kind}" '
    def valid_tool: (. == "" or test("^[A-Za-z0-9_][A-Za-z0-9._+-]*$"));
    def valid_desc: (explode | all(. >= 32 and . != 127));
    if (type != "object" or .schema_version != 1 or (.[$kind] | type) != "object") then error("invalid schema") else . end
    | [
        .[$kind] | to_entries | sort_by(.key)[]
        | select(.value.enabled == true)
        | if ((.value.tool | type) != "string" or (.value.tool | valid_tool | not)) then error("invalid tool") else . end
        | if ((.value.description | type) != "string" or (.value.description | valid_desc | not)) then error("invalid desc") else . end
        | (if .value.description != "" then "# " + .value.description + "\n" else "" end) as $hdr
        | if $kind == "aliases" then
            if (.key | test("^[A-Za-z_][A-Za-z0-9_-]*$") | not) then error("invalid alias name") else . end
            | if ((.value.command | type) != "string" or (.value.command | test("[^ \\t]") | not) or (.value.command | explode | any(. == 0 or . == 10 or . == 13))) then error("invalid alias cmd") else . end
            | $hdr + (if .value.tool != "" then
                "if command -v -- " + (.value.tool | @sh) + " >/dev/null 2>&1; then\n  alias -- " + .key + "=" + (.value.command | @sh) + "\nfi"
              else "alias -- " + .key + "=" + (.value.command | @sh) end)
          else
            if (.key | test("^[A-Za-z_][A-Za-z0-9_]*$") | not) then error("invalid fn name") else . end
            | if ((.value.body | type) != "string" or (.value.body | test("[^ \\t\\n]") | not) or (.value.body | explode | any(. == 0 or . == 13))) then error("invalid fn body") else . end
            | (.value.body | sub("\n+$"; "")) as $body
            | $hdr + (if .value.tool != "" then
                "if command -v -- " + (.value.tool | @sh) + " >/dev/null 2>&1; then\n" + .key + "() {\n" + $body + "\n}\nfi"
              else .key + "() {\n" + $body + "\n}" end)
          end
      ]
    | "#!/bin/bash\n# AUTO-GENERATED BY bash-k -- DO NOT EDIT MANUALLY.\n# Source of truth: $XDG_STATE_HOME/bash-k/registry.json\n"
      + (if length == 0 then "\n# No enabled managed " + $kind + "." else "\n" + join("\n\n") end)
  ' "${reg_file}" >"${out_file}"; then
    _bash_k_render_err "failed to render ${kind} from ${reg_file}"
    return 1
  fi
}

# Purpose: Run fail-closed Bash syntax gate on one compiled file.
# In: file path | Out: stderr on syntax error | Status: 0/1 | Prereqs: bash.
bash_k_render_verify_bash() {
  local file="${1:-}"
  [[ -f "${file}" && -r "${file}" ]] || _bash_k_render_err "missing file for syntax gate: ${file}" || return 1
  bash --noprofile --norc -n "${file}"
}

# Purpose: Stage and bash -n syntax-gate managed.d/{aliases,functions}.sh temp files.
# In: reg_file, target_dir, out_a_var, out_f_var | Out: stderr | Status: 0/1 | Prereqs: jq, mktemp, bash.
bash_k_render_stage_managed() {
  local _bkrs_reg="${1:-}" _bkrs_target="${2:-}" _bkrs_a_out="${3:-}" _bkrs_f_out="${4:-}"
  local _bkrs_dir='' _bkrs_tmp_a='' _bkrs_tmp_f=''
  [[ -n "${_bkrs_a_out}" && -n "${_bkrs_f_out}" ]] || return 1
  bash_k_render_check_target "${_bkrs_target}" || return 1
  _bkrs_dir="${_bkrs_target}/managed.d"
  if [[ ! -e "${_bkrs_dir}" && ! -L "${_bkrs_dir}" ]]; then
    if ! (
      umask 077
      mkdir -m '0700' -- "${_bkrs_dir}"
    ); then
      _bash_k_render_err "failed to create ${_bkrs_dir}"
      return 1
    fi
  fi
  [[ ! -L "${_bkrs_dir}" && -d "${_bkrs_dir}" && -O "${_bkrs_dir}" ]] \
    || _bash_k_render_err "managed.d must be an owned real dir: ${_bkrs_dir}" \
    || return 1
  _bash_k_render_check_mode "${_bkrs_dir}" || return 1
  [[ ! -L "${_bkrs_dir}/aliases.sh" && ! -L "${_bkrs_dir}/functions.sh" ]] \
    || _bash_k_render_err "refusing symlink destination in ${_bkrs_dir}" \
    || return 1
  _bash_k_render_mktemp "${_bkrs_dir}" 'aliases' '_bkrs_tmp_a' || return 1
  if ! _bash_k_render_mktemp "${_bkrs_dir}" 'functions' '_bkrs_tmp_f'; then
    rm -f -- "${_bkrs_tmp_a}"
    return 1
  fi
  if ! _bash_k_render_managed_file 'aliases' "${_bkrs_reg}" "${_bkrs_tmp_a}" \
    || ! _bash_k_render_managed_file 'functions' "${_bkrs_reg}" "${_bkrs_tmp_f}" \
    || ! bash_k_render_verify_bash "${_bkrs_tmp_a}" \
    || ! bash_k_render_verify_bash "${_bkrs_tmp_f}"; then
    rm -f -- "${_bkrs_tmp_a}" "${_bkrs_tmp_f}"
    return 1
  fi
  printf -v "${_bkrs_a_out}" '%s' "${_bkrs_tmp_a}"
  printf -v "${_bkrs_f_out}" '%s' "${_bkrs_tmp_f}"
}

# Purpose: Compile, syntax-gate, and atomically commit managed.d/*.sh files.
# In: reg_file, target_dir | Out: stderr | Status: 0/1 | Prereqs: jq, mktemp, bash, mv.
bash_k_render_compile_managed() {
  local reg_file="${1:-}" target_dir="${2:-}" tmp_a='' tmp_f=''
  bash_k_render_stage_managed "${reg_file}" "${target_dir}" 'tmp_a' 'tmp_f' || return 1
  if ! mv -f -- "${tmp_a}" "${target_dir}/managed.d/aliases.sh" \
    || ! mv -f -- "${tmp_f}" "${target_dir}/managed.d/functions.sh"; then
    rm -f -- "${tmp_a}" "${tmp_f}"
    _bash_k_render_err "atomic commit failed in ${target_dir}/managed.d"
    return 1
  fi
}

# Purpose: Render, validate round-trip, and atomically commit config.conf.
# In: cfg_json, target_dir | Out: stderr | Status: 0/1/2 | Prereqs: jq, mktemp, mv.
bash_k_render_commit_config() {
  local cfg_json="${1:-}" target_dir="${2:-}" rendered='' tmp_conf='' roundtrip='' dest=''
  bash_k_render_check_target "${target_dir}" || return 1
  dest="${target_dir}/config.conf"
  [[ ! -L "${dest}" ]] || _bash_k_render_err "refusing symlink destination: ${dest}" || return 1
  if ! rendered="$(jq -er '
    ["EDITOR","BANNER","BANNER_LOGO","BANNER_MESSAGE","BANNER_FONT","PROMPT_STYLE","THEME","MODULES_ENABLED"] as $keys
    | if (type != "object" or (keys | sort) != ($keys | sort)) then error("invalid config keys") else . end
    | . as $cfg
    | [
        "# .bashrc.d v4 declarative configuration.",
        "# Managed atomically by bash-k (manual KEY=value edits remain supported).",
        ($keys[] | . as $k | if (($cfg[$k] | type) != "string" or ($cfg[$k] | explode | any(. == 0 or . == 10 or . == 13))) then error("invalid value") else ($k + "=" + $cfg[$k]) end)
      ]
    | join("\n")
  ' <<<"${cfg_json}" 2>/dev/null)"; then
    _bash_k_render_err 'config payload must be an 8-key single-line string JSON object' 2
    return 2
  fi
  _bash_k_render_mktemp "${target_dir}" 'config.conf' 'tmp_conf' || return 1
  if ! printf '%s\n' "${rendered}" >"${tmp_conf}" \
    || ! roundtrip="$(_bash_k_render_parse_conf_file "${tmp_conf}")"; then
    rm -f -- "${tmp_conf}"
    return 2
  fi
  if ! jq -ne --argjson 'a' "${cfg_json}" --argjson 'b' "${roundtrip}" '$a == $b' >/dev/null 2>&1; then
    rm -f -- "${tmp_conf}"
    _bash_k_render_err 'config round-trip verification mismatch'
    return 1
  fi
  if ! mv -f -- "${tmp_conf}" "${dest}"; then
    rm -f -- "${tmp_conf}"
    _bash_k_render_err "atomic commit failed: ${dest}"
    return 1
  fi
}
