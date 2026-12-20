#!/bin/bash
# bash_k_store.sh - Version 1.0.0
# Created: 2026-12-19
# Transactional state engine for bash-k managing registry.json (v1), append-only
# audit.jsonl, exclusive flock serialization, and fail-closed rollback/rebuild.
#
# Usage:
#   builtin 'source' "${BASH_K_LIB_DIR}/bash_k_render.sh"
#   builtin 'source' "${BASH_K_LIB_DIR}/bash_k_store.sh"
#
# Features:
#   - Serializes mutations with flock and jq --arg against mode-0700/0600 state
#   - Stages registry and compiled managed.d/*.sh through bash -n fail-closed gates
#   - Maintains append-only audit.jsonl with lossless rollback and deterministic rebuild
#
# Author: Carlos HRG
# Role: Software Developer
# Organization: SYSETUP.COM
# License: MIT

# Configuration
# Exclusive flock acquisition timeout in seconds.
BASH_K_STORE_LOCK_TIMEOUT="${BASH_K_STORE_LOCK_TIMEOUT:-10}"

# Purpose: Emit bash_k_store diagnostic to stderr and return status (default 1).
# In: msg, opt status | Out: stderr | Status: status | Globals/Prereqs/Effects: none.
_bash_k_store_err() {
  printf 'bash_k_store: %s\n' "$1" >&2
  return "${2:-1}"
}

# Purpose: Verify required runtime binaries and renderer module are loaded.
# In: none | Out: stderr if missing | Status: 0/1 | Prereqs: jq, flock, sha256sum, stat, mktemp, mv, date, bash.
_bash_k_store_require_tools() {
  local bin=''
  for bin in 'jq' 'flock' 'sha256sum' 'stat' 'mktemp' 'mv' 'date' 'bash'; do
    command -v -- "${bin}" >/dev/null 2>&1 || _bash_k_store_err "missing required tool: ${bin}" || return 1
  done
  declare -F 'bash_k_render_stage_managed' >/dev/null 2>&1 \
    || _bash_k_store_err 'bash_k_render.sh must be sourced before bash_k_store.sh' \
    || return 1
}

# Purpose: Resolve state directory per SC-006 XDG_STATE_HOME rules.
# In: out_var | Out: stderr on error | Status: 0/1 | Globals: XDG_STATE_HOME, HOME.
bash_k_store_state_dir() {
  local _bks_out="${1:-}" _bks_base=''
  [[ -n "${_bks_out}" ]] || return 1
  if [[ -n "${XDG_STATE_HOME:-}" && "${XDG_STATE_HOME}" == /* ]]; then
    _bks_base="${XDG_STATE_HOME%/}"
  elif [[ -n "${HOME:-}" && "${HOME}" == /* ]]; then
    _bks_base="${HOME%/}/.local/state"
  else
    _bash_k_store_err 'unable to resolve state directory (unset or relative HOME)'
    return 1
  fi
  printf -v "${_bks_out}" '%s' "${_bks_base}/bash-k"
}

# Purpose: Verify state dir or optional file is owned, non-symlink, and owner-only.
# In: path, kind ('dir'|'file') | Out: stderr on reject | Status: 0/1 | Prereqs: stat.
_bash_k_store_check_owner_only() {
  local path="$1" kind="$2" mode='' perm_g perm_o
  [[ ! -L "${path}" ]] || _bash_k_store_err "symlink rejected: ${path}" || return 1
  [[ "${kind}" == 'file' && ! -e "${path}" ]] && return 0
  if [[ "${kind}" == 'dir' ]]; then
    [[ -d "${path}" && -O "${path}" ]] || _bash_k_store_err "state dir must be owned real dir: ${path}" || return 1
  else
    [[ -f "${path}" && -O "${path}" ]] || _bash_k_store_err "state file must be owned regular file: ${path}" || return 1
  fi
  mode="$(stat -c '%a' -- "${path}" 2>/dev/null)" || _bash_k_store_err "stat failed: ${path}" || return 1
  [[ "${mode}" =~ ^[0-7]{3,4}$ ]] || _bash_k_store_err "invalid mode ${mode}: ${path}" || return 1
  perm_g="${mode: -2:1}"
  perm_o="${mode: -1:1}"
  (( perm_g == 0 && perm_o == 0 )) || _bash_k_store_err "state ${kind} must be owner-only (${mode}): ${path}" || return 1
}

# Purpose: Validate alias or function identifier and reject reserved/builtin names.
# In: kind ('alias'|'function'), name | Out: stderr on invalid | Status: 0/2.
bash_k_store_validate_name() {
  local kind="${1:-}" name="${2:-}" pat=''
  (( ${#name} > 0 && ${#name} <= 64 )) || _bash_k_store_err "invalid ${kind} name length: ${name}" 2 || return 2
  case "${kind}" in
    alias) pat='^[A-Za-z_][A-Za-z0-9_-]*$' ;;
    function) pat='^[A-Za-z_][A-Za-z0-9_]*$' ;;
    *)
      _bash_k_store_err "invalid item kind: ${kind}" 2
      return 2
      ;;
  esac
  [[ "${name}" =~ ${pat} ]] || _bash_k_store_err "invalid ${kind} identifier: ${name}" 2 || return 2
  [[ ! "${name}" =~ ^(if|then|else|elif|fi|case|esac|for|select|while|until|do|done|in|function|time|coproc|alias|unalias|builtin|command|declare|eval|exec|exit|export|local|readonly|return|set|shift|shopt|source|trap|typeset|unset)$ ]] \
    || _bash_k_store_err "reserved shell word or builtin rejected: ${name}" 2 \
    || return 2
}

# Purpose: Validate item payload, optional tool token, and optional description.
# In: kind, payload, tool, desc | Out: stderr on invalid | Status: 0/2.
_bash_k_store_validate_fields() {
  local kind="$1" payload="$2" tool="$3" desc="$4"
  [[ -n "${payload}" && "${payload}" =~ [^[:space:]] && "${payload}" != *$'\r'* ]] \
    || _bash_k_store_err "empty or CR-bearing ${kind} payload rejected" 2 \
    || return 2
  [[ "${kind}" != 'alias' || "${payload}" != *$'\n'* ]] \
    || _bash_k_store_err 'multiline alias command rejected' 2 \
    || return 2
  if [[ -n "${tool}" ]]; then
    if (( ${#tool} > 64 )) || [[ ! "${tool}" =~ ^[A-Za-z0-9_][A-Za-z0-9._+-]*$ ]]; then
      _bash_k_store_err "invalid tool name: ${tool}" 2
      return 2
    fi
  fi
  if (( ${#desc} > 256 )) || [[ "${desc}" =~ [[:cntrl:]] ]]; then
    _bash_k_store_err 'invalid description (control chars or length > 256)' 2
    return 2
  fi
}

# Purpose: Validate registry.json v1 schema strictly via jq.
# In: reg_file | Out: stderr on corrupt | Status: 0/1 | Prereqs: jq.
_bash_k_store_validate_reg() {
  jq -e '
    def item_ok($pf): type == "object" and (.[$pf] | type) == "string"
      and (.tool | type) == "string" and (.description | type) == "string"
      and (.enabled | type) == "boolean" and (.updated_at | type) == "string";
    type == "object" and .schema_version == 1
    and (.aliases | type) == "object" and (.functions | type) == "object"
    and ([.aliases | to_entries[] | (.key | test("^[A-Za-z_][A-Za-z0-9_-]*$")) and (.value | item_ok("command"))] | all)
    and ([.functions | to_entries[] | (.key | test("^[A-Za-z_][A-Za-z0-9_]*$")) and (.value | item_ok("body"))] | all)
  ' "$1" >/dev/null 2>&1 || _bash_k_store_err "corrupt registry schema: $1" || return 1
}

# Purpose: Read validated registry JSON or empty v1 schema to stdout.
# In: reg_file | Out: JSON stdout | Status: 0/1 | Prereqs: jq, stat.
_bash_k_store_read_reg() {
  _bash_k_store_check_owner_only "$1" 'file' || return 1
  if [[ ! -e "$1" ]]; then
    printf '{"schema_version":1,"aliases":{},"functions":{}}\n'
    return 0
  fi
  _bash_k_store_validate_reg "$1" && cat -- "$1"
}

# Purpose: Compute next monotonic audit event ID while validating existing audit.jsonl.
# In: audit_file, out_var | Out: stderr on corrupt | Status: 0/1 | Prereqs: jq, stat.
_bash_k_store_next_id() {
  local _bkn_af="$1" _bkn_out="$2" _bkn_next=''
  _bash_k_store_check_owner_only "${_bkn_af}" 'file' || return 1
  if [[ ! -e "${_bkn_af}" || ! -s "${_bkn_af}" ]]; then
    printf -v "${_bkn_out}" '%s' 1
    return 0
  fi
  if ! _bkn_next="$(jq -sre '
    if length == 0 then 1
    elif ([.[] | type == "object" and (.id | type == "number" and floor == . and . >= 1)] | all) then (.[-1].id + 1)
    else error("corrupt") end
  ' "${_bkn_af}" 2>/dev/null)"; then
    _bash_k_store_err "corrupt audit log: ${_bkn_af}"
    return 1
  fi
  printf -v "${_bkn_out}" '%s' "${_bkn_next}"
}

# Purpose: Execute callback under exclusive flock on state_dir/state.lock (umask 077).
# In: state_dir, cmd... | Out: callback streams | Status: callback status or 1 | Globals: BASH_K_STORE_LOCK_TIMEOUT.
_bash_k_store_with_lock() {
  local state_dir="$1" timeout="${BASH_K_STORE_LOCK_TIMEOUT:-10}" lock_file=''
  shift
  [[ "${timeout}" =~ ^[1-9][0-9]*$ ]] || timeout=10
  if [[ ! -e "${state_dir}" && ! -L "${state_dir}" ]]; then
    if ! (
      umask 077
      mkdir -p -- "${state_dir}" && chmod '0700' -- "${state_dir}"
    ); then
      _bash_k_store_err "failed to create state dir: ${state_dir}"
      return 1
    fi
  fi
  _bash_k_store_check_owner_only "${state_dir}" 'dir' || return 1
  lock_file="${state_dir}/state.lock"
  _bash_k_store_check_owner_only "${lock_file}" 'file' || return 1
  (
    umask 077
    exec 9>>"${lock_file}"
    chmod '0600' -- "${lock_file}" || exit 1
    flock -x -w "${timeout}" 9 || _bash_k_store_err "lock timeout (${timeout}s): ${lock_file}" || exit 1
    "$@"
  )
}

# Purpose: Append one canonical JSON audit line to state_dir/audit.jsonl (mode 0600).
# In: audit_file, id, ts, op, kind, name, before, after, reg_sha, opt_target_id | Status: 0/1 | Prereqs: jq.
_bash_k_store_append_audit() {
  local af="$1" line=''
  if ! line="$(jq -cn \
    --argjson 'id' "$2" --arg 'ts' "$3" --arg 'op' "$4" --arg 'kind' "$5" --arg 'name' "$6" \
    --argjson 'before' "$7" --argjson 'after' "$8" --arg 'sha' "$9" --arg 'tid' "${10:-}" \
    '({id:$id,ts:$ts,op:$op,kind:$kind,name:$name}
      + (if $tid != "" then {target_event_id:($tid | tonumber)} else {} end)
      + {before:$before,after:$after,registry_sha256:$sha})')"; then
    return 1
  fi
  printf '%s\n' "${line}" >>"${af}" && chmod '0600' -- "${af}"
}

# Purpose: Stage registry + managed.d, gate via bash -n, commit atomically, and audit.
# In: state_dir, target_dir, new_reg, op, kind, name, before, after, opt_tid | Status: 0/1.
_bash_k_store_commit_reg() {
  local state_dir="$1" target_dir="$2" new_reg="$3" op="$4" kind="$5" name="$6"
  local before_json="$7" after_json="$8" tid="${9:-}"
  local reg_file="$1/registry.json" af="$1/audit.jsonl" tmp_reg='' tmp_a='' tmp_f='' next_id='' ts='' sum=''
  _bash_k_store_check_owner_only "${reg_file}" 'file' || return 1
  _bash_k_store_next_id "${af}" 'next_id' || return 1
  ts="$(date '+%Y-%m-%dT%H:%M:%S%:z')" || return 1
  tmp_reg="$(mktemp -- "${state_dir}/.registry.XXXXXX")" || return 1
  if ! chmod '0600' -- "${tmp_reg}" \
    || ! jq '.' <<<"${new_reg}" >"${tmp_reg}" \
    || ! _bash_k_store_validate_reg "${tmp_reg}" \
    || ! bash_k_render_stage_managed "${tmp_reg}" "${target_dir}" 'tmp_a' 'tmp_f' \
    || ! sum="$(sha256sum -- "${tmp_reg}")"; then
    rm -f -- "${tmp_reg}" ${tmp_a:+"${tmp_a}"} ${tmp_f:+"${tmp_f}"}
    return 1
  fi
  if ! mv -f -- "${tmp_reg}" "${reg_file}" \
    || ! mv -f -- "${tmp_a}" "${target_dir}/managed.d/aliases.sh" \
    || ! mv -f -- "${tmp_f}" "${target_dir}/managed.d/functions.sh"; then
    rm -f -- "${tmp_reg}" "${tmp_a}" "${tmp_f}"
    _bash_k_store_err 'atomic registry/managed commit failed'
    return 1
  fi
  _bash_k_store_append_audit "${af}" "${next_id}" "${ts}" "${op}" "${kind}" "${name}" \
    "${before_json}" "${after_json}" "${sum%% *}" "${tid}"
}

# Purpose: Commit config.conf atomically and append config snapshot audit record.
# In: state_dir, target_dir, op, name, before_cfg, after_cfg, opt_tid | Status: 0/1/2.
_bash_k_store_commit_cfg() {
  local state_dir="$1" target_dir="$2" op="$3" name="$4" before_cfg="$5" after_cfg="$6" tid="${7:-}"
  local af="$1/audit.jsonl" reg_file="$1/registry.json" tmp_reg='' next_id='' ts='' sum='' rc=0
  _bash_k_store_next_id "${af}" 'next_id' || return 1
  _bash_k_store_check_owner_only "${reg_file}" 'file' || return 1
  ts="$(date '+%Y-%m-%dT%H:%M:%S%:z')" || return 1
  if [[ -e "${reg_file}" ]]; then
    _bash_k_store_validate_reg "${reg_file}" || return 1
    sum="$(sha256sum -- "${reg_file}")" || return 1
  else
    tmp_reg="$(mktemp -- "${state_dir}/.registry.XXXXXX")" || return 1
    if ! chmod '0600' -- "${tmp_reg}" \
      || ! printf '{"schema_version":1,"aliases":{},"functions":{}}\n' >"${tmp_reg}" \
      || ! sum="$(sha256sum -- "${tmp_reg}")"; then
      rm -f -- "${tmp_reg}"
      return 1
    fi
  fi
  bash_k_render_commit_config "${after_cfg}" "${target_dir}" || rc="$?"
  if (( rc != 0 )); then
    [[ -n "${tmp_reg}" ]] && rm -f -- "${tmp_reg}"
    return "${rc}"
  fi
  if [[ -n "${tmp_reg}" ]] && ! mv -f -- "${tmp_reg}" "${reg_file}"; then
    rm -f -- "${tmp_reg}"
    return 1
  fi
  _bash_k_store_append_audit "${af}" "${next_id}" "${ts}" "${op}" 'config' "${name}" \
    "${before_cfg}" "${after_cfg}" "${sum%% *}" "${tid}"
}

# Purpose: Locked worker applying add/update/rm/enable/disable on alias or function.
# In: state_dir, target_dir, op, kind, name, payload, tool, desc | Out: stderr | Status: 0/1.
_bash_k_store_mutate_locked() {
  local state_dir="$1" target_dir="$2" op="$3" kind="$4" name="$5" payload="$6" tool="$7" desc="$8"
  local cur_reg='' ts='' res='' before_json='' after_json='' new_reg='' changed=''
  cur_reg="$(_bash_k_store_read_reg "${state_dir}/registry.json")" || return 1
  ts="$(date '+%Y-%m-%dT%H:%M:%S%:z')" || return 1
  if ! res="$(jq -ce \
    --arg 'op' "${op}" --arg 'kind' "${kind}" --arg 'n' "${name}" \
    --arg 'p' "${payload}" --arg 't' "${tool}" --arg 'd' "${desc}" --arg 'ts' "${ts}" '
    (if $kind == "alias" then ["aliases","functions","command"] else ["functions","aliases","body"] end) as [$c,$oc,$f]
    | .[$c][$n] as $prev
    | if ($op == "add" or $op == "update") and (.[$oc] | has($n)) then error("name collision in " + $oc)
      elif $op == "add" and $prev != null then error($kind + " already exists: " + $n)
      elif $op != "add" and $prev == null then error($kind + " not found: " + $n)
      elif $op == "rm" then {changed:true, before:$prev, after:null, reg:del(.[$c][$n])}
      elif ($op == "enable" or $op == "disable") then
        ($op == "enable") as $b
        | if $prev.enabled == $b then {changed:false, before:$prev, after:$prev, reg:.}
          else ($prev | .enabled = $b | .updated_at = $ts) as $next
            | {changed:true, before:$prev, after:$next, reg:(.[$c][$n] = $next)} end
      else
        {($f):$p, tool:$t, description:$d, enabled:(if $prev == null then true else $prev.enabled end), updated_at:$ts} as $next
        | {changed:true, before:$prev, after:$next, reg:(.[$c][$n] = $next)}
      end
  ' <<<"${cur_reg}")"; then
    return 1
  fi
  changed="$(jq -r '.changed' <<<"${res}")" || return 1
  [[ "${changed}" == 'true' ]] || return 0
  before_json="$(jq -c '.before' <<<"${res}")" || return 1
  after_json="$(jq -c '.after' <<<"${res}")" || return 1
  new_reg="$(jq -c '.reg' <<<"${res}")" || return 1
  _bash_k_store_commit_reg "${state_dir}" "${target_dir}" "${new_reg}" \
    "${op}" "${kind}" "${name}" "${before_json}" "${after_json}" ''
}

# Purpose: Transactionally add, update, remove, enable, or disable an alias or function.
# In: target_dir, op, kind, name, opt payload, opt tool, opt desc | Out: stderr | Status: 0/1/2.
bash_k_store_mutate() {
  local target_dir="${1:-}" op="${2:-}" kind="${3:-}" name="${4:-}" payload="${5:-}" tool="${6:-}" desc="${7:-}" state_dir=''
  _bash_k_store_require_tools || return 1
  case "${op}" in
    add | update | rm | enable | disable) ;;
    *)
      _bash_k_store_err "invalid mutation op: ${op}" 2
      return 2
      ;;
  esac
  bash_k_store_validate_name "${kind}" "${name}" || return "$?"
  if [[ "${op}" == 'add' || "${op}" == 'update' ]]; then
    _bash_k_store_validate_fields "${kind}" "${payload}" "${tool}" "${desc}" || return "$?"
  fi
  bash_k_store_state_dir 'state_dir' || return 1
  _bash_k_store_with_lock "${state_dir}" '_bash_k_store_mutate_locked' \
    "${state_dir}" "${target_dir}" "${op}" "${kind}" "${name}" "${payload}" "${tool}" "${desc}"
}

# Purpose: Locked worker for config_set and mod_toggle config.conf updates.
# In: state_dir, target_dir, mode ('set'|'enable'|'disable'), arg1, opt arg2 | Status: 0/1/2.
_bash_k_store_cfg_locked() {
  local state_dir="$1" target_dir="$2" mode="$3" key="$4" val="${5:-}" before_cfg='' after_cfg='' name="$4"
  before_cfg="$(bash_k_render_read_config_json "${target_dir}")" || return 1
  if [[ "${mode}" == 'set' ]]; then
    after_cfg="$(jq -c --arg 'k' "${key}" --arg 'v' "${val}" '.[$k] = $v' <<<"${before_cfg}")" || return 1
  else
    name='MODULES_ENABLED'
    if ! after_cfg="$(jq -c --arg 'act' "${mode}" --arg 'mod' "${key}" '
      ["shellopts","history","theme","banner","prompt","system","files","nav","search","git","pkg","net","tools"] as $ord
      | (.MODULES_ENABLED | split(",") | map(select(. != ""))) as $list
      | (if $act == "disable" then ($list | map(select(. != $mod)))
         elif ($list | index($mod)) != null then $list
         else ($ord | index($mod)) as $pos
           | (reduce $list[] as $m ({out:[],ins:false};
               if (.ins | not) and (($ord | index($m)) > $pos) then {out:(.out + [$mod,$m]),ins:true}
               else .out += [$m] end)
              | if .ins then .out else .out + [$mod] end)
         end | join(",")) as $csv
      | .MODULES_ENABLED = $csv
    ' <<<"${before_cfg}")"; then
      return 1
    fi
  fi
  if jq -ne --argjson 'a' "${before_cfg}" --argjson 'b' "${after_cfg}" '$a == $b' >/dev/null 2>&1 \
    && [[ -f "${target_dir}/config.conf" ]]; then
    return 0
  fi
  _bash_k_store_commit_cfg "${state_dir}" "${target_dir}" "${mode}" "${name}" "${before_cfg}" "${after_cfg}" ''
}

# Purpose: Update one allowlisted config.conf key atomically with audit logging.
# In: target_dir, key, value | Out: stderr | Status: 0/1/2.
bash_k_store_config_set() {
  local target_dir="${1:-}" key="${2:-}" val="${3:-}" state_dir=''
  _bash_k_store_require_tools || return 1
  bash_k_render_validate_config_kv "${key}" "${val}" || return "$?"
  bash_k_store_state_dir 'state_dir' || return 1
  _bash_k_store_with_lock "${state_dir}" '_bash_k_store_cfg_locked' \
    "${state_dir}" "${target_dir}" 'set' "${key}" "${val}"
}

# Purpose: Enable or disable an allowlisted core module in config.conf atomically.
# In: target_dir, action ('enable'|'disable'), mod | Out: stderr | Status: 0/1/2.
bash_k_store_mod_toggle() {
  local target_dir="${1:-}" action="${2:-}" mod="${3:-}" state_dir=''
  _bash_k_store_require_tools || return 1
  [[ "${action}" == 'enable' || "${action}" == 'disable' ]] \
    || _bash_k_store_err "invalid module action: ${action}" 2 \
    || return 2
  [[ "${mod}" =~ ^(shellopts|history|theme|banner|prompt|system|files|nav|search|git|pkg|net|tools)$ ]] \
    || _bash_k_store_err "unknown core module: ${mod}" 2 \
    || return 2
  bash_k_store_state_dir 'state_dir' || return 1
  _bash_k_store_with_lock "${state_dir}" '_bash_k_store_cfg_locked' \
    "${state_dir}" "${target_dir}" "${action}" "${mod}"
}

# Purpose: Locked worker recompiling managed.d/*.sh from registry.json (or empty v1).
# In: state_dir, target_dir | Out: stderr | Status: 0/1.
_bash_k_store_rebuild_locked() {
  local reg_file="$1/registry.json" tmp_empty=''
  _bash_k_store_check_owner_only "${reg_file}" 'file' || return 1
  if [[ -e "${reg_file}" ]]; then
    _bash_k_store_validate_reg "${reg_file}" && bash_k_render_compile_managed "${reg_file}" "$2"
    return "$?"
  fi
  tmp_empty="$(mktemp -- "$1/.empty_reg.XXXXXX")" || return 1
  if ! chmod '0600' -- "${tmp_empty}" \
    || ! printf '{"schema_version":1,"aliases":{},"functions":{}}\n' >"${tmp_empty}" \
    || ! bash_k_render_compile_managed "${tmp_empty}" "$2"; then
    rm -f -- "${tmp_empty}"
    return 1
  fi
  rm -f -- "${tmp_empty}"
}

# Purpose: Deterministically recompile managed.d/*.sh from registry.json under lock.
# In: target_dir | Out: stderr | Status: 0/1.
bash_k_store_rebuild() {
  local target_dir="${1:-}" state_dir=''
  _bash_k_store_require_tools || return 1
  bash_k_store_state_dir 'state_dir' || return 1
  _bash_k_store_with_lock "${state_dir}" '_bash_k_store_rebuild_locked' "${state_dir}" "${target_dir}"
}

# Purpose: Locked worker reversing one audited event without truncating audit.jsonl.
# In: state_dir, target_dir, selector ('last'|positive int) | Out: stderr | Status: 0/1.
_bash_k_store_rollback_locked() {
  local state_dir="$1" target_dir="$2" selector="$3" af="$1/audit.jsonl"
  local ev='' ev_id='' ev_kind='' ev_name='' ev_before='' cur_reg='' ts='' res='' cur_cfg='' new_reg='' cur_item='' next_item=''
  _bash_k_store_check_owner_only "${af}" 'file' || return 1
  [[ -e "${af}" && -s "${af}" ]] || _bash_k_store_err 'audit log is empty; nothing to roll back' || return 1
  if ! ev="$(jq -sc --arg 'sel' "${selector}" '
    if length == 0 then null
    elif $sel == "last" then .[-1]
    else ([.[] | select(.id == ($sel | tonumber))] | if length == 1 then .[0] else null end)
    end
  ' "${af}" 2>/dev/null)"; then
    _bash_k_store_err "corrupt audit log: ${af}"
    return 1
  fi
  [[ -n "${ev}" && "${ev}" != 'null' ]] || _bash_k_store_err "audit event not found: ${selector}" || return 1
  ev_id="$(jq -r '.id' <<<"${ev}")" || return 1
  [[ "${ev_id}" =~ ^[1-9][0-9]*$ ]] || _bash_k_store_err "corrupt event id in ${af}" || return 1
  ev_kind="$(jq -r '.kind' <<<"${ev}")" || return 1
  ev_name="$(jq -r '.name' <<<"${ev}")" || return 1
  ev_before="$(jq -c '.before' <<<"${ev}")" || return 1
  case "${ev_kind}" in
    alias | function)
      bash_k_store_validate_name "${ev_kind}" "${ev_name}" || return 1
      cur_reg="$(_bash_k_store_read_reg "${state_dir}/registry.json")" || return 1
      ts="$(date '+%Y-%m-%dT%H:%M:%S%:z')" || return 1
      if ! res="$(jq -ce --arg 'kind' "${ev_kind}" --arg 'n' "${ev_name}" --arg 'ts' "${ts}" --argjson 'bef' "${ev_before}" '
        (if $kind == "alias" then ["aliases","functions"] else ["functions","aliases"] end) as [$c,$oc]
        | (.[$c][$n] // null) as $cur
        | if $bef == null then {cur:$cur, next:null, reg:del(.[$c][$n])}
          elif (.[$oc] | has($n)) then error("name collision in " + $oc)
          else
            ($bef | if (.updated_at | type) == "string" then . else . + {updated_at:$ts} end) as $item
            | {cur:$cur, next:$item, reg:(.[$c][$n] = $item)}
          end
      ' <<<"${cur_reg}")"; then
        return 1
      fi
      new_reg="$(jq -c '.reg' <<<"${res}")" || return 1
      cur_item="$(jq -c '.cur' <<<"${res}")" || return 1
      next_item="$(jq -c '.next' <<<"${res}")" || return 1
      _bash_k_store_commit_reg "${state_dir}" "${target_dir}" "${new_reg}" \
        'rollback' "${ev_kind}" "${ev_name}" "${cur_item}" "${next_item}" "${ev_id}"
      ;;
    config)
      cur_cfg="$(bash_k_render_read_config_json "${target_dir}")" || return 1
      _bash_k_store_commit_cfg "${state_dir}" "${target_dir}" 'rollback' "${ev_name}" "${cur_cfg}" "${ev_before}" "${ev_id}"
      ;;
    *)
      _bash_k_store_err "unsupported audit event kind: ${ev_kind}"
      return 1
      ;;
  esac
}

# Purpose: Roll back an audited mutation by event ID or 'last' via a new audited tx.
# In: target_dir, selector ('last'|positive int) | Out: stderr | Status: 0/1/2.
bash_k_store_rollback() {
  local target_dir="${1:-}" selector="${2:-}" state_dir=''
  _bash_k_store_require_tools || return 1
  [[ "${selector}" == 'last' || "${selector}" =~ ^[1-9][0-9]*$ ]] \
    || _bash_k_store_err "invalid rollback target: ${selector}" 2 \
    || return 2
  bash_k_store_state_dir 'state_dir' || return 1
  _bash_k_store_with_lock "${state_dir}" '_bash_k_store_rollback_locked' \
    "${state_dir}" "${target_dir}" "${selector}"
}

# Purpose: Emit canonical audit.jsonl records (optionally last N), strictly read-only.
# In: opt limit (positive int) | Out: JSONL stdout | Status: 0/1/2.
bash_k_store_history() {
  local limit="${1:-}" state_dir='' af=''
  _bash_k_store_require_tools || return 1
  [[ -z "${limit}" || "${limit}" =~ ^[1-9][0-9]*$ ]] || _bash_k_store_err "invalid history limit: ${limit}" 2 || return 2
  bash_k_store_state_dir 'state_dir' || return 1
  [[ -e "${state_dir}" || -L "${state_dir}" ]] || return 0
  _bash_k_store_check_owner_only "${state_dir}" 'dir' || return 1
  af="${state_dir}/audit.jsonl"
  _bash_k_store_check_owner_only "${af}" 'file' || return 1
  [[ -e "${af}" && -s "${af}" ]] || return 0
  if [[ -n "${limit}" ]]; then
    jq -sc --argjson 'n' "${limit}" '(.[-$n:] // .)[]' "${af}"
  else
    jq -sc '.[]' "${af}"
  fi
}

# Purpose: Read-only JSON listing of managed aliases, functions, or full registry.
# In: opt kind ('all'|'alias'|'function', default 'all') | Out: JSON stdout | Status: 0/1/2.
bash_k_store_list() {
  local kind="${1:-all}" state_dir='' reg_json='{"schema_version":1,"aliases":{},"functions":{}}'
  _bash_k_store_require_tools || return 1
  bash_k_store_state_dir 'state_dir' || return 1
  if [[ -e "${state_dir}" || -L "${state_dir}" ]]; then
    _bash_k_store_check_owner_only "${state_dir}" 'dir' || return 1
    reg_json="$(_bash_k_store_read_reg "${state_dir}/registry.json")" || return 1
  fi
  case "${kind}" in
    all) jq -c '.' <<<"${reg_json}" ;;
    alias) jq -c '.aliases' <<<"${reg_json}" ;;
    function) jq -c '.functions' <<<"${reg_json}" ;;
    *)
      _bash_k_store_err "invalid list kind: ${kind}" 2
      return 2
      ;;
  esac
}

# Purpose: Read-only JSON lookup for one managed alias or function.
# In: kind ('alias'|'function'), name | Out: JSON stdout | Status: 0/1/2.
bash_k_store_show() {
  local kind="${1:-}" name="${2:-}" col='functions' state_dir='' reg_json='' item=''
  _bash_k_store_require_tools || return 1
  bash_k_store_validate_name "${kind}" "${name}" || return "$?"
  [[ "${kind}" == 'alias' ]] && col='aliases'
  bash_k_store_state_dir 'state_dir' || return 1
  [[ -e "${state_dir}" || -L "${state_dir}" ]] || _bash_k_store_err "${kind} not found: ${name}" || return 1
  _bash_k_store_check_owner_only "${state_dir}" 'dir' || return 1
  reg_json="$(_bash_k_store_read_reg "${state_dir}/registry.json")" || return 1
  item="$(jq -c --arg 'c' "${col}" --arg 'n' "${name}" '.[$c][$n] // null' <<<"${reg_json}")" || return 1
  [[ "${item}" != 'null' ]] || _bash_k_store_err "${kind} not found: ${name}" || return 1
  printf '%s\n' "${item}"
}
