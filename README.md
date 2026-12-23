# dot-bashrc

```text
   ____             __
  / __/_ _____ ___ / /___ _____ _/|
 _\ \/ // (_-</ -_) __/ // / _ > _<
/___/\_, /___/\__/\__/\_,_/ .__//
    /___/                /_/

> Systems development company.
```

[SYSETUP.COM](https://sysetup.com) · [Architecture](#architecture) · [Installation](#installation) · [Usage](#core-modules-and-usage) · [Configuration](#configuration-and-extension-contracts) · [Verification](#development-and-verification) · [Changelog](CHANGELOG.md) · [Documentation](#documentation-contacts-and-license)

Standalone modular GNU Bash interactive runtime (`bashrc.d/`) and optional hardened POSIX `sh` login baseline (`profile/`) for single-user Linux workstations, designed and verified on Debian 13 (`trixie`) and Debian-based distributions (portable across Linux distributions with minor distribution-specific tweaks).

- **Lifecycle status:** `active` (release `1.0.0` formalized `2026-12-20`; post-`1.0.0` core decoupling pending next release; live host deployment remains manual operator copy). Development of the optional `bash-k` CLI is paused; the CLI and prior test suites remain preserved intact under `bash-k/` and `tests/` on Git branch `paused/bash-k` and in their initial layout on release tag `v1.0.0`.
- **Intended readers:** Single-user Linux operators and software engineers running interactive GNU Bash `5.2+`.
- **Scope boundary:** Governs strictly the generic GNU Bash `5.2+` interactive core runtime (`bashrc.d/`) and optional POSIX `sh` login baseline (`profile/`) via manual copy deployment. Explicitly excludes personal shortcut stacks, third-party tool bundles, Zsh/Fish, multi-user profiles, TUI frameworks, prompt animations, secret vaults, and automatic edits to `$HOME/.bashrc` or `$HOME/.profile`.

## Contents

- [Capabilities and design highlights](#capabilities-and-design-highlights)
- [Architecture](#architecture)
- [Repository layout](#repository-layout)
- [Installation](#installation)
- [Core modules and usage](#core-modules-and-usage)
- [Configuration and extension contracts](#configuration-and-extension-contracts)
- [Development and verification](#development-and-verification)
- [Documentation, contacts, and license](#documentation-contacts-and-license)

## Capabilities and design highlights

- **Decoupled nuclear runtime core:** Ships strictly `6` core Bash logistics modules (`shellopts`, `history`, `completion`, `theme`, `prompt`, `system`) and `3` passive runtime libraries (`safe_source.sh`, `config.sh`, `cache.sh`), free of personal shortcuts and hardcoded third-party tool hooks.
- **Non-executing configuration parsing:** `bashrc.d/lib/config.sh` parses `config.conf` strictly as `UTF-8`/`LF` `KEY=value` data via `read -r` against an 8-key allowlist (`EDITOR`, `BANNER`, `BANNER_LOGO`, `BANNER_MESSAGE`, `BANNER_FONT`, `THEME`, `PROMPT_STYLE`, `MODULES_ENABLED`), rejecting BOM, CR, NUL bytes, unknown keys, duplicate keys, and shell expansion.
- **Runtime file-trust enforcement:** `bashrc.d/lib/safe_source.sh` verifies regular non-symlink status, root containment, owner match (`-O`), and non-group/world-writable permissions (`mode & 022 == 0`) with single-fork batch `stat` mode preloading before sourcing runtime scripts, palettes, prompt styles, or cached hooks.
- **Orthogonal theme and prompt interfaces:** `modules/theme.sh` parses `custom.d/color_palettes/<name>.conf` as non-executing `KEY=SGR` data and publishes `THEME_PS1_*` and `THEME_ANSI_*` variables; `modules/prompt.sh` dynamically loads `custom.d/prompt_styles/<name>.sh` (`prompt_style_render`) with zero hardcoded ANSI color codes.
- **Generic init-hook cache utility:** `bashrc.d/lib/cache.sh` exposes `cache_ensure_hook` so user-owned scripts in `custom.d/` can cache syntax-checked (`bash -n`) mode-`0600` tool initialization scripts under `$XDG_CACHE_HOME/bashrc.d/` keyed by binary path, mtime, and size without coupling core to any third-party tool.
- **Idempotent reload and hardened POSIX login baseline:** `loader.sh` exits silently on non-interactive shells, preserves caller shell state, supports repeated re-sourcing, and pairs with `reload [--force]` (`jobs -p` check plus `exec bash` / `exec bash -l`); optional `profile/profile` delivers a silent `dash`-compatible login profile with `umask 077`, validated `XDG_*` variables, sanitized `PATH`, and trust-checked `$HOME/.profile.d/*.sh` drop-ins.

## Architecture

`bashrc.d/` separates passive runtime libraries (`lib/`), active nuclear core modules (`modules/`), and the manual user extension surface (`custom.d/`). All user-owned aliases, functions, third-party tool integrations, color palettes, prompt styles, and optional banners live strictly under `custom.d/` and stay isolated from tracked core files.

```mermaid
flowchart LR
    Operator["Operator / Terminal"] --> Bashrc["~/.bashrc Opt-In Hook"]
    Bashrc --> Loader["~/.bashrc.d/loader.sh"]
    Loader --> Lib["lib/{safe_source,config,cache}.sh"]
    Loader --> Conf["config.conf (8-key KEY=value)"]
    Loader --> Core["modules/*.sh (6 nuclear modules)"]
    Loader --> Custom["custom.d/*.sh (user-owned scripts)"]
    Core --> Palettes["custom.d/color_palettes/*.conf"]
    Core --> Prompts["custom.d/prompt_styles/*.sh"]
    Custom --> Cache["~/.cache/bashrc.d/*.sh (optional cache)"]
```

- **Execution order:** `loader.sh` verifies root, `lib/`, and `lib/safe_source.sh` ownership and modes before sourcing `safe_source.sh`, preloads octal modes in one `stat` invocation, sources `lib/config.sh` and `lib/cache.sh`, loads optional `config.conf` (falling back atomically to defaults on malformed input), sources core modules in exact `MODULES_ENABLED` order, then sources trusted regular `custom.d/*.sh` files in lexical order and unsets all loader temporaries.
- **Security and trust boundaries:** `config.conf` and `color_palettes/*.conf` are parsed strictly as non-executing data (`0` `source` or `eval`). `safe_source.sh` rejects symlinks, non-regular files, foreign owners, paths escaping the `.bashrc.d` root, and group/world-writable modes (`mode & 022 != 0`). Live user configurations, custom scripts, palettes, prompt styles, host-local helpers, and secrets remain strictly outside tracked repository files.

## Repository layout

| Path | Role | Runtime copy destination |
| --- | --- | --- |
| `bashrc.d/loader.sh` | Single interactive entrypoint sourced by `$HOME/.bashrc` | `$HOME/.bashrc.d/loader.sh` (`0600`) |
| `bashrc.d/config.conf.example` | Declarative 8-key `KEY=value` configuration template | `$HOME/.bashrc.d/config.conf` (`0600`) |
| `bashrc.d/lib/` | Passive runtime libraries: `safe_source.sh`, `config.sh`, `cache.sh` | `$HOME/.bashrc.d/lib/*.sh` (`0600`) |
| `bashrc.d/modules/` | `6` nuclear core modules (`shellopts`, `history`, `completion`, `theme`, `prompt`, `system`) | `$HOME/.bashrc.d/modules/*.sh` (`0600`) |
| `bashrc.d/custom.d/aliases.sh.example` | Neutral template for user-defined interactive aliases | `$HOME/.bashrc.d/custom.d/aliases.sh` (`0600`, optional) |
| `bashrc.d/custom.d/functions.sh.example` | Neutral template for user-defined interactive functions (`c`, `mkcd`, `up`) | `$HOME/.bashrc.d/custom.d/functions.sh` (`0600`, optional) |
| `bashrc.d/custom.d/banner.sh.example` | Optional startup banner template configured strictly from `config.conf` (`BANNER*`) and optional `THEME_ANSI_*` | `$HOME/.bashrc.d/custom.d/banner.sh` (`0600`, optional) |
| `bashrc.d/custom.d/host_local.sh.example` | Neutral template for untracked host-specific interactive helpers | `$HOME/.bashrc.d/custom.d/host_local.sh` (`0600`, optional) |
| `bashrc.d/custom.d/color_palettes/default.conf.example` | Neutral semantic `KEY=SGR` color palette template | `$HOME/.bashrc.d/custom.d/color_palettes/<name>.conf` (`0600`, optional) |
| `bashrc.d/custom.d/prompt_styles/twoline.sh.example` | Neutral two-line prompt style template consuming `THEME_PS1_*` only | `$HOME/.bashrc.d/custom.d/prompt_styles/<name>.sh` (`0600`, optional) |
| `profile/profile` | Hardened POSIX `sh` base login profile (`dash`-compatible) | `$HOME/.profile` (`0600`, optional) |
| `profile/profile.d/host_local.sh.example` | Neutral POSIX `sh` template for untracked host-specific login settings | `$HOME/.profile.d/host_local.sh` (`0600`, optional) |

Paused `bash-k` management CLI code and prior test suites are excluded from `main` and preserved under `bash-k/` and `tests/` on Git branch `paused/bash-k` (and in their `1.0.0` layout on release tag `v1.0.0`).

## Installation

> [!IMPORTANT]
> Installation is strictly manual file copy. No installer script modifies `$HOME/.bashrc`, `$HOME/.profile`, or host packages automatically.

### Prerequisites

- **Supported host:** Linux with GNU Bash `5.2+` and standard GNU coreutils (`stat`, `mktemp`, `chmod`, `mv`, `rm`, `dircolors`, `tty`). Designed and verified on Debian 13 (`trixie`) and Debian-based distributions; works across other Linux distributions with minor tweaks (for example, checking distribution `bash-completion` paths). Non-Bash shells are out of scope.
- **Optional system packages:** System `bash-completion` (`/usr/share/bash-completion/bash_completion` or `/etc/bash_completion`) for `modules/completion.sh`, `tput` (`ncurses-bin`) for color capability detection in `modules/theme.sh`, `figlet` when enabling `custom.d/banner.sh.example` with ASCII art, and `dash` when verifying `profile/profile`.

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

1. Copy the standalone `.bashrc.d` core runtime and neutral templates with owner-only modes (`0700` directories, `0600` files) and initialize `config.conf` if absent:

```bash
install -d -m 0700 -- "${HOME}/.bashrc.d" "${HOME}/.bashrc.d/lib" \
  "${HOME}/.bashrc.d/modules" "${HOME}/.bashrc.d/custom.d" \
  "${HOME}/.bashrc.d/custom.d/color_palettes" \
  "${HOME}/.bashrc.d/custom.d/prompt_styles"
install -m 0600 -- bashrc.d/loader.sh bashrc.d/config.conf.example "${HOME}/.bashrc.d/"
install -m 0600 -- bashrc.d/lib/*.sh "${HOME}/.bashrc.d/lib/"
install -m 0600 -- bashrc.d/modules/*.sh "${HOME}/.bashrc.d/modules/"
install -m 0600 -- bashrc.d/custom.d/*.example "${HOME}/.bashrc.d/custom.d/"
install -m 0600 -- bashrc.d/custom.d/color_palettes/default.conf.example \
  "${HOME}/.bashrc.d/custom.d/color_palettes/"
install -m 0600 -- bashrc.d/custom.d/prompt_styles/twoline.sh.example \
  "${HOME}/.bashrc.d/custom.d/prompt_styles/"
if [[ ! -e "${HOME}/.bashrc.d/config.conf" ]]; then
  install -m 0600 -- bashrc.d/config.conf.example "${HOME}/.bashrc.d/config.conf"
fi
```

1. Optionally copy the hardened POSIX `sh` base `$HOME/.profile` (designed on Debian 13 and Debian-based Linux systems). It stays silent for graphical and `SFTP`/`SCP` logins, guards against recursive re-entrancy, enforces `umask 077`, exports validated `XDG_*` directories and non-clobbering locale/editor/pager defaults (without fabricating `XDG_RUNTIME_DIR` or forcing `LC_ALL`), builds a sanitized deduplicated `PATH` free of `.` and relative segments, loads trust-checked `$HOME/.profile.d/*.sh` drop-ins, unsets internal `_prof_*` helpers, and hands off interactive GNU Bash login shells to `$HOME/.bashrc`. First check read-only for shadowing `$HOME/.bash_profile` or `$HOME/.bash_login` files and back up any prior `$HOME/.profile`:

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

### Integrating a separate private customs repository

Keep personal aliases, functions, third-party tool hooks, color palettes, prompt styles, and live `config.conf` in a separate private Git repository (for example, a sibling directory alongside `dot-bashrc.d`) so core updates never conflict with personal configuration. Deploy customizations strictly via manual file copy (`install -m 0600`), never symlinks, because `safe_source.sh` rejects symlinks fail-closed.

Copy only the files and subdirectories present in your private customs repository:

```bash
customs_dir="<path-to-private-customs-repo>"
install -m 0600 -- "${customs_dir}/config.conf" "${HOME}/.bashrc.d/config.conf"
install -m 0600 -- "${customs_dir}/custom.d"/*.sh "${HOME}/.bashrc.d/custom.d/"
install -m 0600 -- "${customs_dir}/custom.d/color_palettes"/*.conf \
  "${HOME}/.bashrc.d/custom.d/color_palettes/"
install -m 0600 -- "${customs_dir}/custom.d/prompt_styles"/*.sh \
  "${HOME}/.bashrc.d/custom.d/prompt_styles/"
```

Keep machine-specific helpers (`custom.d/host_local.sh` and `profile.d/host_local.sh`) untracked and local to each workstation.

### Shell hook and verification

Add the single opt-in hook below to `$HOME/.bashrc`:

```bash
if [[ -f "${HOME}/.bashrc.d/loader.sh" ]]; then
  . "${HOME}/.bashrc.d/loader.sh"
fi
```

Open a new interactive terminal and run these smoke checks:

```bash
bash -c 'echo ok'
reload --help
```

Expected results:

- `bash -c 'echo ok'` emits strictly `ok` with zero loader noise or stderr.
- `reload --help` prints `Usage: reload [--force]` (exit `0`), and `reload` replaces the active interactive shell cleanly when zero background jobs are running.

### Rollback

Verify `<timestamp>` points to an existing backup directory before restoring, then open a new terminal:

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

To revert an optional `$HOME/.profile` installation, restore `${HOME}/.profile-backup-<timestamp>/profile` to `${HOME}/.profile` with mode `0600`.

## Core modules and usage

`bashrc.d/modules/` contains strictly `6` nuclear interactive Bash logistics modules loaded in exact `MODULES_ENABLED` order:

| Module | Responsibility and behavior |
| --- | --- |
| `shellopts` | Enables `checkwinsize`, exports `EDITOR` from `config.conf` (fallback `nano`), initializes `LS_COLORS` via `dircolors -b` without `eval` when unset (honoring `$HOME/.dircolors`), and exports `GPG_TTY` on interactive TTYs |
| `history` | Enables `histappend`, sets `HISTCONTROL='ignoreboth'`, `HISTSIZE=10000`, `HISTFILESIZE=20000`, `HISTTIMEFORMAT='%F %T '`, and synchronizes history via `history -a` and `history -n` |
| `completion` | Loads `/usr/share/bash-completion/bash_completion` or `/etc/bash_completion` idempotently through `safe_source_check_system` while preserving caller `IFS` and skipping POSIX mode |
| `theme` | Loads `custom.d/color_palettes/<THEME>.conf` as non-executing data and publishes `THEME_PS1_*`, `THEME_ANSI_*`, `theme_apply`, `theme_get`, and `theme_supports_color` |
| `prompt` | Renders `PS1` for `distro` (no-op), built-in `default`, or trusted `custom.d/prompt_styles/<PROMPT_STYLE>.sh` (`prompt_style_render`) consuming `THEME_PS1_*` only |
| `system` | Defines `reload [--force]` (blocks with exit `1` when active `jobs -p` exist unless `-f`/`--force` is supplied; replaces the shell via `exec bash` or `exec bash -l`) |

## Configuration and extension contracts

### Declarative config.conf reference

`config.conf` accepts strictly `8` declarative keys using literal `KEY=value` lines (`UTF-8`, `LF` only, no BOM/CR/NUL, no quotes around values, no inline comments). Unknown keys, duplicate keys, or invalid values fail closed and preserve defaults atomically:

| Key | Allowed values | Default | Purpose |
| --- | --- | --- | --- |
| `EDITOR` | `^[A-Za-z0-9._/-]+$` | `nano` | Exported interactive editor |
| `BANNER` | `true` or `false` | `false` | Enable startup banner rendered by `custom.d/banner.sh` |
| `BANNER_LOGO` | `<= 64` chars, zero control characters | `bash` | Headline text passed to `figlet` or plain-text fallback |
| `BANNER_MESSAGE` | `<= 120` chars, zero control characters (empty disables) | empty | Optional subtitle line rendered below the banner |
| `BANNER_FONT` | `^[A-Za-z0-9._-]+$` (excluding `..`) | `smslant` | `figlet` font identifier |
| `THEME` | `0` or `^[a-z0-9][a-z0-9_]*$` (`<= 64` chars) | `mono` | Active color palette (`0` disables ANSI colors) |
| `PROMPT_STYLE` | `distro`, `default`, or `^[a-z0-9][a-z0-9_]*$` (`<= 64` chars) | `default` | Active `PS1` layout module |
| `MODULES_ENABLED` | Comma-separated unique subset of `{shellopts,history,completion,theme,prompt,system}` | `shellopts,history,completion,theme,prompt,system` | Exact core module load set and order |

### Theme palette contract

`bashrc.d/modules/theme.sh` decouples color palettes from prompts and other interactive scripts:

- **Palette path and trust checks:** Place custom palettes at `$HOME/.bashrc.d/custom.d/color_palettes/<name>.conf` (mode `0600`, regular non-symlink file owned by the active user inside the `.bashrc.d` root, validated by `safe_source_check`) and set `THEME=<name>` in `config.conf`.
- **Non-executing grammar:** `UTF-8`/`LF` only (rejects BOM, CR, and NUL), blank lines and whole-line `#` comments allowed, `KEY=value` lines strictly from `{PRIMARY, SECONDARY, ACCENT, MUTED, CONTEXT, ERROR}` with zero duplicate keys and SGR values matching `^[0-9;]*$` (an empty value disables that slot). Parsed strictly via `read -r` with zero `source` or `eval`.
- **Published variables and API:**
    - `THEME_PS1_{PRIMARY,SECONDARY,ACCENT,MUTED,CONTEXT,ERROR,RESET}`: Pre-wrapped `\[\033[<sgr>m\]` / `\[\033[0m\]` escapes for `PS1` (or `''` when disabled).
    - `THEME_ANSI_{PRIMARY,SECONDARY,ACCENT,MUTED,CONTEXT,ERROR,RESET}`: Raw `\033[<sgr>m` / `\033[0m` escapes for `printf` output such as banners (or `''` when disabled).
    - `theme_apply`, `theme_get <slot> [out_var]`, and `theme_supports_color`.
- **Resolution and fallback:** Setting `THEME=0`, empty or `dumb` `TERM`, or an unsupported color terminal clears all `THEME_PS1_*` and `THEME_ANSI_*` variables to `''`. A missing `mono.conf` silently applies the built-in neutral `mono` palette (`PRIMARY=1;37`, `SECONDARY=0;37`, `ACCENT=2;37`, `MUTED=0;37`, `CONTEXT=0;37`, `ERROR=1;37`); any missing non-`mono` palette or any untrusted or invalid existing palette file (including `mono.conf`) emits a concise stderr warning and falls back to built-in `mono`.
- **Template:** See [bashrc.d/custom.d/color_palettes/default.conf.example](bashrc.d/custom.d/color_palettes/default.conf.example).

### Prompt style contract

`bashrc.d/modules/prompt.sh` decouples `PS1` layout from color selection (`PROMPT_STYLE` chooses layout only; `THEME` chooses color palette):

- **Style path and contract:** Place custom prompt styles at `$HOME/.bashrc.d/custom.d/prompt_styles/<name>.sh` (mode `0600`, regular non-symlink owned file validated by `safe_source_check`) and set `PROMPT_STYLE=<name>` in `config.conf`. Each style file MUST define `prompt_style_render()`, set `PS1` using strictly `THEME_PS1_*` variables (zero hardcoded ANSI color codes), and perform zero side effects on source.
- **Resolution precedence:**
    1. `PROMPT_STYLE=distro`: Returns `0` without modifying the OS default `PS1`.
    1. `PROMPT_STYLE=default`: Renders the minimal built-in neutral `PS1` consuming `THEME_PS1_*`.
    1. `PROMPT_STYLE=<name>`: Unsets any prior `prompt_style_render`, validates and sources `custom.d/prompt_styles/<name>.sh`, and invokes `prompt_style_render`. On missing, untrusted, or failing styles, emits one concise stderr warning and falls back safely to `default`.
- **Template:** See [bashrc.d/custom.d/prompt_styles/twoline.sh.example](bashrc.d/custom.d/prompt_styles/twoline.sh.example).

### Custom modules, startup banner, and hook caching

- **Manual `custom.d/*.sh` loading:** After loading `MODULES_ENABLED`, `loader.sh` validates and sources regular non-symlink `$HOME/.bashrc.d/custom.d/*.sh` files in lexical order. Tracked neutral templates cover aliases ([aliases.sh.example](bashrc.d/custom.d/aliases.sh.example)), functions ([functions.sh.example](bashrc.d/custom.d/functions.sh.example)), host-local helpers ([host_local.sh.example](bashrc.d/custom.d/host_local.sh.example)), and the optional startup banner ([banner.sh.example](bashrc.d/custom.d/banner.sh.example)).
- **Startup banner template:** Copy [bashrc.d/custom.d/banner.sh.example](bashrc.d/custom.d/banner.sh.example) to `$HOME/.bashrc.d/custom.d/banner.sh` (`0600`) and configure `BANNER=true`, `BANNER_LOGO`, `BANNER_MESSAGE`, and `BANNER_FONT` exclusively in `$HOME/.bashrc.d/config.conf`. The script holds zero local banner settings, reads strictly via `config_get`, renders via optional `figlet` with plain-text `printf` fallback, and optionally consumes `THEME_ANSI_PRIMARY`, `THEME_ANSI_SECONDARY`, and `THEME_ANSI_RESET` when set by `modules/theme.sh`.
- **Generic init-hook cache (`lib/cache.sh`):** User scripts in `custom.d/*.sh` can call `cache_ensure_hook <name> <bin_path> <out_file_var> <gen_cmd...>` to cache mode-`0600` syntax-checked (`bash -n`) tool init scripts under `$XDG_CACHE_HOME/bashrc.d/` (fallback `$HOME/.cache/bashrc.d/`), invalidated automatically when binary path, mtime, or size changes. `loader.sh` preloads modes for `"${_bashrc_d_cache}"/*.sh` generically without hardcoding third-party tool names.
- **Host-local and secret hygiene:** `.gitignore` (and optional local `.git/info/exclude`) excludes live `bashrc.d/config.conf`, `bashrc.d/custom.d/*.sh`, `bashrc.d/custom.d/color_palettes/*.conf`, `bashrc.d/custom.d/prompt_styles/*.sh`, and `profile/profile.d/*.sh`. Never hardcode passwords, tokens, private keys, or authenticated URIs inside shell files; load sensitive inputs from protected environment variables or external secret managers at runtime.

### Key environment variables

| Variable | Consumer | Default | Purpose |
| --- | --- | --- | --- |
| `XDG_CACHE_HOME` | `loader.sh`, `lib/cache.sh` | `$HOME/.cache` | Base directory for regenerable `bashrc.d/*.sh` user init-hook cache |
| `EDITOR` | `modules/shellopts.sh` | `EDITOR` in `config.conf`, else `nano` | Exported interactive editor |
| `TERM` | `modules/theme.sh` | Inherited terminal value | Gates color capability via `tput setaf 1` (`dumb` or empty disables colors) |
| `LS_COLORS` | `modules/shellopts.sh` | Initialized via `dircolors -b` when unset | Directory listing colors (honors `$HOME/.dircolors` without `eval`) |
| `GPG_TTY` | `modules/shellopts.sh` | Active `tty` device when stdin is a TTY | Interactive GnuPG pinentry terminal binding |

## Development and verification

Run static syntax, lint, and documentation checks from the root of the `dot-bashrc` repository without mutating live `$HOME` files:

```bash
# Static Bash syntax verification across core runtime and example templates
for f in bashrc.d/loader.sh bashrc.d/lib/*.sh bashrc.d/modules/*.sh \
  bashrc.d/custom.d/*.sh.example bashrc.d/custom.d/prompt_styles/*.sh.example; do
  bash --noprofile --norc -n "${f}"
done

# Strict ShellCheck verification across core runtime
shellcheck -s bash --severity=style \
  bashrc.d/loader.sh bashrc.d/lib/*.sh bashrc.d/modules/*.sh

# Host Bash L1 verifier (on workstations with host code-quality tools installed)
bash "${HOME}/.agents/tools/bash/check.sh" \
  --shellcheckrc "${HOME}/.config/code-quality/bash/shellcheckrc" -- \
  bashrc.d/loader.sh bashrc.d/lib/*.sh bashrc.d/modules/*.sh

# POSIX sh syntax and lint verification for base .profile and template
dash -n profile/profile
dash -n profile/profile.d/host_local.sh.example
bash --noprofile --norc -n profile/profile
bash --noprofile --norc -n profile/profile.d/host_local.sh.example
shellcheck -s sh --severity=style profile/profile profile/profile.d/host_local.sh.example

# Markdown L1 verification (on workstations with host doc-creator installed)
node "${HOME}/.agents/doc-creator/scripts/doc-creator.node.mjs" \
  --check-markdown --profile readme README.md
node "${HOME}/.agents/doc-creator/scripts/doc-creator.node.mjs" \
  --check-markdown CHANGELOG.md
```

Run runtime smoke checks inside an isolated temporary `HOME` and `XDG_CACHE_HOME` directory (verifying `bash -c 'echo ok'`, interactive loading, `reload --help`, palette/prompt resolution, and fail-closed rejection of symlinked or group/world-writable files) and remove temporary directories afterward.

## Documentation, contacts, and license

- **Release history:** [CHANGELOG.md](CHANGELOG.md)
- **Paused tooling archive:** Git branch `paused/bash-k` (preserves `bash-k/` CLI sources, manual page, and `tests/`) and release tag `v1.0.0` (preserves the initial `1.0.0` layout at `bin/`, `lib/bash/`, `man/`, and `tests/`)
- **Configuration and extension templates:** [bashrc.d/config.conf.example](bashrc.d/config.conf.example), [bashrc.d/custom.d/aliases.sh.example](bashrc.d/custom.d/aliases.sh.example), [bashrc.d/custom.d/functions.sh.example](bashrc.d/custom.d/functions.sh.example), [bashrc.d/custom.d/banner.sh.example](bashrc.d/custom.d/banner.sh.example), [bashrc.d/custom.d/host_local.sh.example](bashrc.d/custom.d/host_local.sh.example), [bashrc.d/custom.d/color_palettes/default.conf.example](bashrc.d/custom.d/color_palettes/default.conf.example), [bashrc.d/custom.d/prompt_styles/twoline.sh.example](bashrc.d/custom.d/prompt_styles/twoline.sh.example), [profile/profile](profile/profile), and [profile/profile.d/host_local.sh.example](profile/profile.d/host_local.sh.example)
- **Maintainer and contact:** `Carlos HRG` (`Software Developer`, `SYSETUP.COM`). Report defects or enhancement proposals via the repository issue tracker on GitHub, and report security concerns privately to the maintainer.
- **License:** `MIT` — see [LICENSE](LICENSE) for full copyright and permission terms (`Copyright (c) 2026 Carlos HRG (SYSETUP.COM)`).
