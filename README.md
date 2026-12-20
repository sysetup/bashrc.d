# dot-bashrc

```text
   ____             __
  / __/_ _____ ___ / /___ _____ _/|
 _\ \/ // (_-</ -_) __/ // / _ > _<
/___/\_, /___/\__/\__/\_,_/ .__//
    /___/                /_/

> Systems development company.
```

[SYSETUP.COM](https://sysetup.com) · [Architecture](#architecture) · [Installation](#installation) · [Usage](#quickstart-and-usage) · [Configuration](#configuration-and-cli-interfaces) · [Verification](#development-and-verification) · [Changelog](CHANGELOG.md) · [Documentation](#documentation-contacts-and-license)

Modular GNU Bash configuration runtime (`.bashrc.d` v4) and decoupled transactional management CLI (`bash-k`) for single-user Linux workstations, designed and tested on Debian 13 (`trixie`) and Debian-based distributions (portable across Linux distributions with minor distribution-specific tweaks).

- **Lifecycle status:** `active` (release `1.0.0` formalized `2026-12-20`; live host deployment remains manual operator copy).
- **Intended readers:** Single-user Linux operators and software engineers running interactive GNU Bash `5.2+`.
- **Scope boundary:** Governs native GNU Bash `5.2+` on Linux via manual copy deployment (designed on Debian 13 and Debian-based distributions, with minor tweaks between distributions such as package-manager shortcuts and distro binary names). Explicitly excludes Zsh/Fish, multi-user profiles, TUI frameworks, prompt animations, secret vaults, and automatic edits to `$HOME/.bashrc`.

## Contents

- [Capabilities and design highlights](#capabilities-and-design-highlights)
- [Architecture](#architecture)
- [Repository layout](#repository-layout)
- [Installation](#installation)
- [Quickstart and usage](#quickstart-and-usage)
- [Configuration and CLI interfaces](#configuration-and-cli-interfaces)
- [Development and verification](#development-and-verification)
- [Documentation, contacts, and license](#documentation-contacts-and-license)

## Capabilities and design highlights

- **Strict two-plane decoupling:** `.bashrc.d` v4 operates at full capability without `bash-k`, `jq`, or `flock`. Installing or removing `bash-k` never breaks interactive shells or previously compiled operational files.
- **Non-executing configuration parsing:** `bashrc.d/lib/config.sh` parses `config.conf` strictly as `UTF-8`/`LF` `KEY=value` data via `read -r` with key and value allowlists, rejecting BOM, CR, NUL bytes, unknown keys, duplicate keys, and shell expansion.
- **Runtime file-trust enforcement:** `bashrc.d/lib/safe_source.sh` verifies regular non-symlink status, root containment, owner match (`-O`), and non-group/world-writable permissions (`mode & 022 == 0`) before sourcing core, managed, custom, or cached files.
- **Transactional atomic compilation:** `bash-k` acquires an exclusive `flock`, updates `registry.json` with `jq --arg`, compiles `managed.d/{aliases,functions}.sh` deterministically from scratch, gates output with `bash --noprofile --norc -n`, commits via atomic `mv` (`0600`), and appends an immutable record to `audit.jsonl`.
- **Fast cached and lazy tool hooks:** `zoxide` and `direnv` initialization hooks cache under `$XDG_CACHE_HOME/bashrc.d/` keyed by binary path, mtime, and size; heavy tools (`nvm`, `thefuck`) lazy-load on first call; all optional CLI integrations degrade silently when absent.
- **Idempotent reload and clean state:** `loader.sh` exits immediately on non-interactive shells, preserves caller options (`set`, `shopt`, `PWD`, `IFS`, `$?`), supports repeated re-sourcing, and pairs with `reload` (background-job check plus `exec bash`).

## Architecture

`.bashrc.d` v4 (Data Plane) and `bash-k` (Control Plane) interact exclusively through a shared filesystem contract. `bash-k` owns `$HOME/.local/state/bash-k/` and `$HOME/.bashrc.d/managed.d/`; it atomically updates `config.conf` and never touches `$HOME/.bashrc`, `modules/`, or `custom.d/`.

```mermaid
flowchart LR
    Operator["Operator / Terminal"] --> Bashrc["~/.bashrc Opt-In Hook"]
    Operator --> Cli["Control Plane: bash-k"]
    Bashrc --> Loader["Data Plane: ~/.bashrc.d/loader.sh"]
    Loader --> Conf["config.conf (KEY=value)"]
    Loader --> Core["modules/*.sh (immutable core)"]
    Loader --> Managed["managed.d/*.sh (compiled)"]
    Loader --> Custom["custom.d/*.sh (user-owned)"]
    Loader --> Cache["~/.cache/bashrc.d/ (hook cache)"]
    Cli --> Lock["flock state.lock"]
    Lock --> State["~/.local/state/bash-k/ (registry.json + audit.jsonl)"]
    State --> Gate["Fail-Closed Gate (bash -n + parser)"]
    Gate --> Managed
    Gate --> Conf
```

- **State and audit contract:** `bash-k` stores managed aliases and functions in `$HOME/.local/state/bash-k/registry.json` (`schema_version: 1`) and appends canonical single-line JSON events (`id`, `ts`, `op`, `kind`, `name`, `before`, `after`, `registry_sha256`) to `audit.jsonl` under an exclusive `flock` (`state.lock`, `umask 077`). Because each entry captures pre- and post-change payloads, `bash-k rebuild` regenerates `managed.d/{aliases,functions}.sh` deterministically and `bash-k rollback <id|last>` restores prior state via a new audited commit without truncating history.
- **Security and trust boundaries:** `.bashrc.d` treats `config.conf` strictly as non-executable data, verifies regular-file status, ownership, and non-group/world-writable modes before sourcing runtime or cached scripts, guards interactive helpers with `--` option terminators, and keeps host-local extensions (`custom.d/host_local.sh`, `.profile.d/host_local.sh`) and secrets strictly outside tracked repository files.

## Repository layout

| Path | Role | Runtime copy destination |
| --- | --- | --- |
| `bashrc.d/loader.sh` | Single interactive entrypoint sourced by `$HOME/.bashrc` | `$HOME/.bashrc.d/loader.sh` (`0600`) |
| `bashrc.d/config.conf.example` | Declarative `KEY=value` configuration template | `$HOME/.bashrc.d/config.conf` (`0600`) |
| `bashrc.d/lib/` | `safe_source.sh`, `config.sh`, and `cache.sh` runtime libraries | `$HOME/.bashrc.d/lib/*.sh` (`0600`) |
| `bashrc.d/modules/` | 13 core modules (`shellopts` through `tools`) loaded by `MODULES_ENABLED` | `$HOME/.bashrc.d/modules/*.sh` (`0600`) |
| `bashrc.d/managed.d/` | Empty placeholder in Git; populated exclusively by `bash-k` | `$HOME/.bashrc.d/managed.d/` (`0700`) |
| `bashrc.d/custom.d/host_local.sh.example` | Reference template for untracked host-specific helpers | `$HOME/.bashrc.d/custom.d/host_local.sh` (`0600`, optional) |
| `profile/profile` | Hardened POSIX `sh` base login profile for Linux hosts (designed on Debian 13 and Debian-based systems) | `$HOME/.profile` (`0600`, optional) |
| `profile/profile.d/host_local.sh.example` | Reference POSIX `sh` template for untracked host-specific login settings | `$HOME/.profile.d/host_local.sh` (`0600`, optional) |
| `bash-k/bin/bash_k` | Native Bash L3 `bash-k` CLI executable | `$HOME/.local/bin/bash-k` (`0700`, optional) |
| `bash-k/lib/bash/` | `bash_k_store.sh` (`flock`/`jq` state) and `bash_k_render.sh` (compiler/gate) | `$HOME/.local/share/bash-k/lib/` (`0600`, optional) |
| `bash-k/man/bash-k.1` | Section-1 manual page (`groff -ww -T utf8 -man` clean) | `$HOME/.local/share/man/man1/bash-k.1` (`0600`, optional) |
| `tests/` | `bats` test suites (`runtime.bats`, `store_compiler.bats`, `cli_e2e.bats`) | Development only (not copied to host) |

## Installation

> [!IMPORTANT]
> Installation is strictly manual file copy. No installer script modifies `$HOME/.bashrc`, `$HOME/.profile`, or host packages automatically.

### Prerequisites

- **Supported host:** Linux with GNU Bash `5.2+`. Designed and verified on Debian 13 (`trixie`) and Debian-based distributions; works across other Linux distributions with minor distribution-specific tweaks (for example, disabling or adapting `modules/pkg.sh` on non-APT distributions and checking distro paths for `fzf` or `bash-completion`). Non-Bash shells are out of scope.
- **Data Plane (`.bashrc.d` v4):** GNU Bash `5.2+` and standard GNU coreutils (`stat`, `mktemp`, `chmod`, `mv`, `rm`, `grep`, `find`). Zero dependency on `jq`, `flock`, or `bash-k`.
- **Control Plane (`bash-k`, optional):** `jq`, `flock` (`util-linux`), `sha256sum`, `stat`, `mktemp`, `mv`, `date`, and an editor binary matching `EDITOR` for interactive `fn add`/`fn edit`.

### Optional CLI packages

All third-party CLI integrations are guarded by `command -v` and remain optional. The reference command below installs the optional CLI utility set on Debian 13 and Debian-based distributions (adapt package names to your distribution's package manager on non-APT Linux systems).

- **Purpose:** Install optional modern CLI utilities integrated by `.bashrc.d` modules.
- **Side effects:** Updates `apt` package indices, installs system packages under `/usr/bin`, and updates `dpkg` state. Run manually as the workstation operator.

```bash
sudo apt update && sudo apt install -y \
  zoxide eza git-delta tealdeer duf btop trash-cli \
  fdupes hyperfine procs sd gping thefuck
```

For clipboard helpers (`clip`, `pc`, `cliprun`), install `wl-clipboard` on Wayland sessions or `xclip`/`xsel` on X11 sessions.

Optional post-install setup for `git-delta` (`0 ms` shell overhead via `$HOME/.gitconfig`) and `tealdeer` cache refresh:

```ini
[core]
    pager = delta

[interactive]
    diffFilter = delta --color-only

[delta]
    navigate = true
```

```bash
tldr --update
```

### Pre-cutover backup

Before replacing an existing configuration, inspect live `$HOME/.bashrc` and `$HOME/.bashrc.d` read-only for any embedded credentials or tokens, then create a timestamped owner-only backup:

```bash
# 1. Read-only check for embedded credentials or tokens
grep -rnE 'password|token|secret|api_key' -- "${HOME}/.bashrc" "${HOME}/.bashrc.d" 2>/dev/null || true

# 2. Create timestamped owner-only backup
ts="$(date +%Y%m%d-%H%M%S)"
install -d -m 0700 -- "${HOME}/.bashrc-backup-${ts}"
if [[ -f "${HOME}/.bashrc" ]]; then
  install -m 0600 -- "${HOME}/.bashrc" "${HOME}/.bashrc-backup-${ts}/bashrc"
fi
if [[ -d "${HOME}/.bashrc.d" ]]; then
  cp -a -- "${HOME}/.bashrc.d" "${HOME}/.bashrc-backup-${ts}/bashrc.d"
  chmod -R go-rwx -- "${HOME}/.bashrc-backup-${ts}/bashrc.d"
fi
```

### Manual copy installation

Run these commands from the root of the `dot-bashrc` repository.

1. Copy the standalone `.bashrc.d` v4 Data Plane with owner-only modes (`0700` directories, `0600` files) and initialize `config.conf` if absent:

```bash
install -d -m 0700 -- "${HOME}/.bashrc.d" "${HOME}/.bashrc.d/lib" \
  "${HOME}/.bashrc.d/modules" "${HOME}/.bashrc.d/managed.d" \
  "${HOME}/.bashrc.d/custom.d"
install -m 0600 -- bashrc.d/loader.sh bashrc.d/config.conf.example "${HOME}/.bashrc.d/"
install -m 0600 -- bashrc.d/lib/*.sh "${HOME}/.bashrc.d/lib/"
install -m 0600 -- bashrc.d/modules/*.sh "${HOME}/.bashrc.d/modules/"
install -m 0600 -- bashrc.d/custom.d/host_local.sh.example "${HOME}/.bashrc.d/custom.d/"
if [[ ! -e "${HOME}/.bashrc.d/config.conf" ]]; then
  install -m 0600 -- bashrc.d/config.conf.example "${HOME}/.bashrc.d/config.conf"
fi
```

1. Optionally install the decoupled `bash-k` Control Plane executable, libraries, and section-1 manual (ensure `$HOME/.local/bin` is in `PATH`):

```bash
mkdir -p -- "${HOME}/.local/bin" "${HOME}/.local/share/man/man1"
install -d -m 0700 -- "${HOME}/.local/share/bash-k" "${HOME}/.local/share/bash-k/lib"
install -m 0700 -- bash-k/bin/bash_k "${HOME}/.local/bin/bash-k"
install -m 0600 -- bash-k/lib/bash/bash_k_render.sh bash-k/lib/bash/bash_k_store.sh \
  "${HOME}/.local/share/bash-k/lib/"
install -m 0600 -- bash-k/man/bash-k.1 "${HOME}/.local/share/man/man1/bash-k.1"
```

1. Optionally install the hardened POSIX `sh` base `$HOME/.profile` (designed on Debian 13 and Debian-based Linux systems). It stays silent for graphical and `SFTP`/`SCP` logins, guards against recursive re-entrancy, enforces `umask 077`, exports validated `XDG_*` directories and non-clobbering locale/editor/pager defaults (without fabricating `XDG_RUNTIME_DIR` or forcing `LC_ALL`), builds a sanitized deduplicated `PATH` free of `.` and relative segments, loads trust-checked `$HOME/.profile.d/*.sh` drop-ins, unsets internal `_prof_*` helpers, and hands off interactive GNU Bash login shells to `$HOME/.bashrc`. First check read-only for shadowing `$HOME/.bash_profile` or `$HOME/.bash_login` files and back up any prior `$HOME/.profile`:

```bash
# 1. Check for shadowing login files and back up any existing ~/.profile
ls -la -- "${HOME}/.profile" "${HOME}/.bash_profile" "${HOME}/.bash_login" 2>/dev/null || true
if [[ -f "${HOME}/.profile" ]]; then
  ts="$(date +%Y%m%d-%H%M%S)"
  install -d -m 0700 -- "${HOME}/.profile-backup-${ts}"
  install -m 0600 -- "${HOME}/.profile" "${HOME}/.profile-backup-${ts}/profile"
fi

# 2. Copy base profile and optional host-local drop-in template (owner-only modes)
install -m 0600 -- profile/profile "${HOME}/.profile"
install -d -m 0700 -- "${HOME}/.profile.d"
install -m 0600 -- profile/profile.d/host_local.sh.example \
  "${HOME}/.profile.d/host_local.sh.example"
```

### Shell hook and verification

Add the single opt-in hook below to `$HOME/.bashrc`:

```bash
if [[ -f "${HOME}/.bashrc.d/loader.sh" ]]; then
  . "${HOME}/.bashrc.d/loader.sh"
fi
```

Open a new interactive terminal and run these checks:

```bash
bash -c 'echo ok'
bash-k doctor
man bash-k
```

Expected results:

- `bash -c 'echo ok'` emits strictly `ok` with zero banner or loader noise.
- `bash-k doctor` exits `0` with `0 failures` (if `bash-k` is installed).
- `reload` replaces the interactive shell cleanly when zero background jobs are active.

### Detaching bash-k and rollback

- **Detach Control Plane only:** Remove `$HOME/.local/bin/bash-k`, `$HOME/.local/share/bash-k`, and `$HOME/.local/share/man/man1/bash-k.1` (plus `$HOME/.local/state/bash-k` if audit history is no longer needed). Existing `.bashrc.d`, `config.conf`, `custom.d/`, and already-compiled `managed.d/*.sh` files keep working unchanged.
- **Full rollback to prior shell setup:** Verify `<timestamp>` points to an existing backup directory before restoring, then open a new terminal:

```bash
backup_dir="${HOME}/.bashrc-backup-<timestamp>"
if [[ -d "${backup_dir}" ]]; then
  if [[ -f "${backup_dir}/bashrc" ]]; then
    cp -a -- "${backup_dir}/bashrc" "${HOME}/.bashrc"
  fi &&
    rm -rf -- "${HOME}/.bashrc.d" &&
    if [[ -d "${backup_dir}/bashrc.d" ]]; then
      cp -a -- "${backup_dir}/bashrc.d" "${HOME}/.bashrc.d"
    fi
fi
```

- **Rollback optional `$HOME/.profile`:** Restore `${HOME}/.profile-backup-<timestamp>/profile` to `${HOME}/.profile` (`0600`) when reverting to a previously backed-up login profile.

## Quickstart and usage

### Interactive runtime shortcuts

All core shortcuts are thin lowercase Bash functions guarded against option injection (`--`) where paths or patterns are accepted:

| Module | Shortcuts and behavior |
| --- | --- |
| `system` | `c` (`clear`), `h` (`history`), `p` (`pwd`), `clip [-n\|--trim]` (copy stdin to Wayland/X11 clipboard via `wl-copy`, `xclip`, or `xsel`), `pc` (print and copy `pwd` without trailing newline), `cliprun [-n\|--trim] [--] <cmd>` (run command, print stdout, and copy on exit `0`), `reload [--force]` (blocks on active `jobs -p`, else `exec bash` / `exec bash -l`) |
| `files` | `ls`, `ll`, `la`, `l`, `lt`, `lsize`, `lr`, `l1`, `tree`, `tree2`, `tree3` (`eza` with GNU `ls`/`tree` fallback); `lmax`, `lsafe` (always GNU `ls`); `trash` (`trash-put` or `gio trash`); `bat` (`batcat` normalization); `dfh` (`duf`, conditional) |
| `nav` | Cached `zoxide init bash` exposing `z` and `zi` when `zoxide` is installed |
| `search` | `f`, `gt`, `gtl`, `rg`, `rgc`, `rgall`, `hg`, `fd` (`fdfind` normalization), plus `fzf` bindings (Debian-based paths by default) and `frg`, `fkill`, `fman` when `fzf` is installed |
| `git` | `gs`, `gl`, `gb`, `gco`, `gr`, `gd`, `ga`, `gaa`, `gc`, `gac`, and conditional `lg` (`lazygit`) |
| `pkg` | `u --run` (`sudo apt update && sudo apt full-upgrade`), `as` (`apt-cache search`), `ai` (`apt install`); disable `pkg` in `MODULES_ENABLED` or adapt on non-APT distributions |
| `net` | `myip --run` (HTTPS-only public IP check, overrideable via `MYIP_URL`), `st --run` (`speedtest --secure` or `speedtest-cli --secure`) |
| `tools` | System `bash-completion`, cached `direnv hook bash`, lazy `nvm` and `fuck` (`thefuck`) stubs, and `tldr` (`tealdeer` normalization) |

Tracked core modules use lowercase `lsize` (`lS` can be added at runtime through `bash-k alias add` if preferred).

### Managing items with bash-k

Run `bash-k` with zero arguments for a safe overview or pass `--help` on any command.

```bash
bash-k
bash-k alias add --tool eza --desc "Long list" ll "eza -l --group-directories-first"
bash-k alias disable ll
printf 'mkdir -p -- "$1" && cd -- "$1"\n' | bash-k fn add --desc "Create and enter dir" mkcd
bash-k banner set devbox
bash-k banner msg "Linux workstation"
bash-k banner on
bash-k theme set ocean
bash-k prompt set twoline_color
bash-k mod disable banner
bash-k list
bash-k status
bash-k history --limit 10
bash-k rollback last
bash-k rebuild
bash-k doctor
```

For full subcommand grammar, validation regexes, and option rules, consult [bash-k/man/bash-k.1](bash-k/man/bash-k.1) (`man bash-k`).

## Configuration and CLI interfaces

### Declarative config.conf reference

`config.conf` uses literal `KEY=value` lines (UTF-8, LF only, no quotes around values, no inline comments):

| Key | Allowed values | Default | Purpose |
| --- | --- | --- | --- |
| `EDITOR` | `^[A-Za-z0-9._/-]+$` | `nano` | Exported interactive editor and fallback for `bash-k fn` |
| `BANNER` | `true` \| `false` | `false` | Enable or disable startup `figlet` banner |
| `BANNER_LOGO` | Single-line printable UTF-8 (`<= 64` chars) | `bash` | Main word rendered by `figlet` |
| `BANNER_MESSAGE` | Single-line printable UTF-8 (`<= 120` chars) | `` (empty) | Optional subtitle beneath banner |
| `BANNER_FONT` | `^[A-Za-z0-9._-]+$` | `smslant` | `figlet -f` font name |
| `PROMPT_STYLE` | `twoline_color` \| `twoline` \| `distro` | `twoline_color` | Active `PS1` renderer (`\[...\]`-wrapped SGR codes) |
| `THEME` | `mono` \| `green` \| `ocean` \| `0` | `mono` | ANSI palette (`0` disables ANSI colors) |
| `MODULES_ENABLED` | Comma-separated allowlist of the 13 core modules | `shellopts,history,theme,banner,prompt,system,files,nav,search,git,pkg,net,tools` | Exact module load set and order |

### Environment variables and exit codes

| Variable | Consumer | Default | Purpose |
| --- | --- | --- | --- |
| `BASH_K_DIR` | `bash-k` | `$HOME/.bashrc.d` | Target `.bashrc.d` override (absolute path; overridden by `--dir <path>`) |
| `XDG_STATE_HOME` | `bash-k` | `$HOME/.local/state` | Base path for `bash-k/{registry.json,audit.jsonl,state.lock}` |
| `XDG_CACHE_HOME` | `loader.sh`, `bash-k doctor` | `$HOME/.cache` | Base path for regenerable `bashrc.d/*.sh` tool init hooks |
| `XDG_DATA_HOME` | `bash-k` | `$HOME/.local/share` | Fallback search root for `bash-k/lib/bash_k_{render,store}.sh` |
| `BASH_K_STORE_LOCK_TIMEOUT` | `bash-k` | `10` | Exclusive `flock` acquisition timeout in seconds (positive integer) |
| `EDITOR` | `bash-k fn` | `EDITOR` in `config.conf`, else `nano` | Interactive function body editor |
| `TMPDIR` | `bash-k fn` | `/tmp` | Real non-symlink absolute directory for mode-`0600` editor scratch files |
| `MYIP_URL` | `modules/net.sh` | `https://checkip.amazonaws.com` | Optional `https://` endpoint override for `myip --run` |

`bash-k` exit status contract: `0` success (including zero-arg screen, help, idempotent no-op, and `doctor` with zero failures), `1` operational error (missing dependency, unsafe permission/symlink, collision, lock timeout, failed `bash -n` gate, or `doctor` failure), `2` usage or input validation error.

### Host-local helper customization

Keep machine-specific helpers strictly outside tracked repository files by copying [bashrc.d/custom.d/host_local.sh.example](bashrc.d/custom.d/host_local.sh.example) to `$HOME/.bashrc.d/custom.d/host_local.sh` (`0600`):

```bash
install -m 0600 -- bashrc.d/custom.d/host_local.sh.example \
  "${HOME}/.bashrc.d/custom.d/host_local.sh"
```

- Place machine-specific service, tunnel, network, or directory helpers inside `$HOME/.bashrc.d/custom.d/host_local.sh` without hardcoding passwords, tokens, keys, or authenticated URIs (read sensitive inputs from protected environment variables or external secret managers at runtime).
- `bash-k list` inspects `custom.d/*.sh` read-only as `[manual]` items without sourcing them; `bash-k` never edits `custom.d/`.
- Secret-management vaults and standalone CLI wrappers remain strictly outside `.bashrc.d` and `bash-k` (manage executable wrappers independently under `$HOME/.local/bin/`).

## Development and verification

All automated tests run strictly inside isolated temporary directories with overridden `HOME`, `XDG_*`, and `BASH_K_DIR`, and remove temporary files on teardown.

```bash
# Static Bash syntax and lint verification across all tracked Bash sources
for f in bashrc.d/loader.sh bashrc.d/lib/*.sh bashrc.d/modules/*.sh \
  bashrc.d/custom.d/host_local.sh.example bash-k/bin/bash_k bash-k/lib/bash/*.sh \
  tests/test_helper.bash; do
  bash --noprofile --norc -n "${f}"
done
shellcheck -s bash --severity=style \
  bashrc.d/loader.sh bashrc.d/lib/*.sh bashrc.d/modules/*.sh \
  bash-k/bin/bash_k bash-k/lib/bash/*.sh

# Behavioral, fault-injection, and attach/detach E2E test suites
bats tests/runtime.bats tests/store_compiler.bats tests/cli_e2e.bats

# Syntax and POSIX lint verification for base .profile and template
dash -n profile/profile
dash -n profile/profile.d/host_local.sh.example
bash --noprofile --norc -n profile/profile
bash --noprofile --norc -n profile/profile.d/host_local.sh.example
shellcheck -s sh --severity=style profile/profile profile/profile.d/host_local.sh.example

# Section-1 manual page render verification (zero stderr warnings)
groff -ww -T utf8 -man bash-k/man/bash-k.1 >/dev/null
```

## Documentation, contacts, and license

- **Release history:** [CHANGELOG.md](CHANGELOG.md)
- **CLI manual:** [bash-k/man/bash-k.1](bash-k/man/bash-k.1)
- **Configuration templates:** [bashrc.d/config.conf.example](bashrc.d/config.conf.example), [bashrc.d/custom.d/host_local.sh.example](bashrc.d/custom.d/host_local.sh.example), [profile/profile](profile/profile), and [profile/profile.d/host_local.sh.example](profile/profile.d/host_local.sh.example)
- **Maintainer and contact:** `Carlos HRG` (`Software Developer`, `SYSETUP.COM`). Report defects or enhancement proposals via the repository issue tracker on GitHub, and report security concerns privately to the maintainer.
- **License:** `MIT` — see [LICENSE](LICENSE) for full copyright and permission terms (`Copyright (c) 2026 Carlos HRG (SYSETUP.COM)`).
