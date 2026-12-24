# dot-bashrc

```text
   ____             __
  / __/_ _____ ___ / /___ _____ _/|
 _\ \/ // (_-</ -_) __/ // / _ > _<
/___/\_, /___/\__/\__/\_,_/ .__//
    /___/                /_/

> Systems development company.
```

[SYSETUP.COM](https://sysetup.com) · [Architecture](#architecture) · [Installation](#installation) · [Usage](#core-modules-and-usage) · [Configuration](#configuration-and-extension-contracts) · [Changelog](CHANGELOG.md) · [Documentation](#documentation-contacts-and-license)

Standalone modular GNU Bash interactive runtime (`bashrc.d/`) and optional hardened POSIX `sh` login baseline (`profile/`) for single-user Linux workstations, designed and verified on Debian 13 (`trixie`) and Debian-based distributions (portable across Linux with minor distro-specific tweaks).

- **Lifecycle status:** `active` (release `1.0.0`, `2026-12-20`; post-`1.0.0` core decoupling pending next release). Optional `bash-k` CLI development is paused; sources and prior test suites remain preserved on Git branch `paused/bash-k` and release tag `v1.0.0`.
- **Intended readers:** Single-user Linux operators and software engineers running interactive GNU Bash `5.2+`.
- **Scope boundary:** Covers strictly the generic GNU Bash `5.2+` core runtime (`bashrc.d/`) and optional POSIX `sh` login baseline (`profile/`) deployed via manual file copy. Excludes personal shortcuts, third-party tool bundles, Zsh/Fish, multi-user profiles, TUI frameworks, prompt animations, secret vaults, and automated edits to `$HOME/.bashrc` or `$HOME/.profile`.

## Contents

- [Capabilities and design highlights](#capabilities-and-design-highlights)
- [Architecture](#architecture)
- [Repository layout](#repository-layout)
- [Installation](#installation)
- [Core modules and usage](#core-modules-and-usage)
- [Configuration and extension contracts](#configuration-and-extension-contracts)
- [Documentation, contacts, and license](#documentation-contacts-and-license)

## Capabilities and design highlights

- **Decoupled nuclear core:** Ships `6` core Bash modules (`shellopts`, `history`, `completion`, `theme`, `prompt`, `system`) and `3` passive libraries (`safe_source.sh`, `config.sh`, `cache.sh`), with zero personal shortcuts or hardcoded third-party hooks.
- **Non-executing config parsing:** `bashrc.d/lib/config.sh` parses `config.conf` strictly as `UTF-8`/`LF` `KEY=value` data via `read -r` against an 8-key allowlist, rejecting BOM, CR, NUL bytes, unknown or duplicate keys, and shell expansion.
- **Fail-closed file trust:** `bashrc.d/lib/safe_source.sh` verifies regular non-symlink status, root containment, owner match (`-O`), and `mode & 022 == 0` with single-fork batch `stat` preloading before sourcing scripts, palettes, prompt styles, or cached hooks.
- **Orthogonal theme and prompt contracts:** `modules/theme.sh` parses `custom.d/color_palettes/<name>.conf` into `THEME_PS1_*` and `THEME_ANSI_*`; `modules/prompt.sh` loads `custom.d/prompt_styles/<name>.sh` (`prompt_style_render`) with zero hardcoded ANSI codes.
- **Generic init-hook cache:** `bashrc.d/lib/cache.sh` exposes `cache_ensure_hook` so user scripts in `custom.d/` can cache `bash -n`-verified mode-`0600` tool hooks under `$XDG_CACHE_HOME/bashrc.d/`, keyed by binary path, mtime, and size.
- **Idempotent reload and POSIX login baseline:** `loader.sh` stays silent on non-interactive shells, preserves caller state across re-sourcing, and pairs with `reload [--force]`; optional `profile/profile` provides a silent `dash`-compatible login baseline (`umask 077`, validated `XDG_*`, sanitized `PATH`, and trust-checked `$HOME/.profile.d/*.sh`).

## Architecture

`bashrc.d/` separates passive runtime libraries (`lib/`), active nuclear modules (`modules/`), and user extensions (`custom.d/`). All user aliases, functions, third-party hooks, color palettes, prompt styles, and banners remain outside tracked core files.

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

- **Execution order:** `loader.sh` verifies root, `lib/`, and `lib/safe_source.sh` ownership and modes, preloads octal modes in one `stat` call, loads `lib/config.sh`, `lib/cache.sh`, and optional `config.conf` (falling back atomically to built-in defaults on malformed input), sources core modules in `MODULES_ENABLED` order, then sources trusted regular `custom.d/*.sh` files in lexical order and unsets loader temporaries.
- **Trust boundaries:** `config.conf` and `color_palettes/*.conf` are parsed strictly as data (`0` `source`/`eval`). `safe_source.sh` rejects symlinks, non-regular files, foreign owners, paths escaping `.bashrc.d`, and group/world-writable modes (`mode & 022 != 0`).

## Repository layout

`*.example` files stay strictly in the repository as reference templates; do not copy them to `$HOME/.bashrc.d` or `$HOME/.profile.d` during base installation. Adapt them manually only when creating the corresponding active file.

| Path | Role | Runtime destination |
| --- | --- | --- |
| `bashrc.d/loader.sh` | Interactive entrypoint sourced by `$HOME/.bashrc` | `$HOME/.bashrc.d/loader.sh` (`0600`) |
| `bashrc.d/lib/` | Passive libraries: `safe_source.sh`, `config.sh`, `cache.sh` | `$HOME/.bashrc.d/lib/*.sh` (`0600`) |
| `bashrc.d/modules/` | `6` nuclear modules (`shellopts`, `history`, `completion`, `theme`, `prompt`, `system`) | `$HOME/.bashrc.d/modules/*.sh` (`0600`) |
| `bashrc.d/config.conf.example` | 8-key declarative config template (repo-only reference) | Adapt as `$HOME/.bashrc.d/config.conf` (`0600`, optional) |
| `bashrc.d/custom.d/*.example` | Reference templates: `aliases.sh`, `functions.sh`, `banner.sh`, `host_local.sh`, `color_palettes/default.conf`, `prompt_styles/twoline.sh` (repo-only) | Adapt without `.example` under `$HOME/.bashrc.d/custom.d/` (`0600`, optional) |
| `profile/profile` | Hardened POSIX `sh` login profile (`dash`-compatible) | `$HOME/.profile` (`0600`, optional) |
| `profile/profile.d/host_local.sh.example` | POSIX `sh` host-local login template (repo-only reference) | Adapt as `$HOME/.profile.d/host_local.sh` (`0600`, optional) |

## Installation

> [!IMPORTANT]
> Installation is manual file copy only. No script modifies `$HOME/.bashrc`, `$HOME/.profile`, or host packages automatically. Template files (`*.example`) remain in the repository and are ignored by the loader.

### Prerequisites

- **Supported host:** Linux with GNU Bash `5.2+`, GNU coreutils, and `rsync` (designed and verified on Debian 13 `trixie`; portable across Linux with minor distro tweaks). Non-Bash shells are out of scope.
- **Optional packages:** `bash-completion` (`modules/completion.sh`), `tput` / `ncurses-bin` (`modules/theme.sh`), `figlet` (ASCII art in `banner.sh`), and `dash` (`profile/profile` checks).

### Backup

Inspect existing `$HOME/.bashrc` and `$HOME/.bashrc.d` for embedded credentials before migrating, then create a single owner-only timestamped backup of any existing shell files:

```bash
(umask 077 && rsync -a --ignore-missing-args --chmod=go-rwx -- \
  "${HOME}/.bashrc" "${HOME}/.bashrc.d" "${HOME}/.profile" \
  "${HOME}/.bashrc-backup-$(date +%Y%m%d-%H%M%S)/")
```

### Install core and enable hook

1. From the `dot-bashrc` repository root, copy the runtime core with owner-only modes (`0700` directories, `0600` files), excluding `*.example` templates and preserving any existing `config.conf` or `custom.d/` files:

```bash
rsync -rp --chmod=D0700,F0600 --exclude='*.example' -- bashrc.d/ "${HOME}/.bashrc.d/"
```

1. Add the opt-in hook to `$HOME/.bashrc`:

```bash
if [[ -f "${HOME}/.bashrc.d/loader.sh" ]]; then
  . "${HOME}/.bashrc.d/loader.sh"
fi
```

1. Open a new interactive terminal and run the smoke check:

```bash
bash -c 'echo ok'
reload --help
```

Expected results: `bash -c 'echo ok'` outputs strictly `ok` with zero stderr, and `reload --help` prints `Usage: reload [--force]` (exit `0`). Built-in defaults apply automatically without `config.conf`.

### Optional: login profile and private customs

**Hardened POSIX `$HOME/.profile`:** Ensure `$HOME/.bash_profile` and `$HOME/.bash_login` do not shadow `$HOME/.profile`, then install (place optional host-local POSIX drop-ins in `$HOME/.profile.d/*.sh` with mode `0700`/`0600`, adapting [profile/profile.d/host_local.sh.example](profile/profile.d/host_local.sh.example)):

```bash
install -m 0600 -- profile/profile "${HOME}/.profile"
```

**Separate private customs repository:** Keep personal `config.conf`, `custom.d/*.sh`, palettes, and prompt styles in a separate private repository and deploy strictly by copy (never symlinks, which `safe_source.sh` rejects fail-closed). Keep workstation-specific `custom.d/host_local.sh` and `profile.d/host_local.sh` untracked and local to each host:

```bash
rsync -rp --chmod=D0700,F0600 --exclude='*.example' --ignore-missing-args -- \
  "<path-to-customs-repo>/config.conf" "<path-to-customs-repo>/custom.d" \
  "${HOME}/.bashrc.d/"
```

### Rollback

Replace `<timestamp>` with an existing backup directory timestamp, restore, and open a new terminal (remove `${HOME}/.profile` manually if it did not exist prior to backup):

```bash
b="${HOME}/.bashrc-backup-<timestamp>"
[[ -d "${b}" ]] &&
  rm -rf -- "${HOME}/.bashrc.d" &&
  rsync -a --ignore-missing-args -- "${b}/.bashrc" "${b}/.bashrc.d" "${b}/.profile" "${HOME}/"
```

## Core modules and usage

`bashrc.d/modules/` provides `6` nuclear interactive modules loaded in `MODULES_ENABLED` order:

| Module | Responsibility and behavior |
| --- | --- |
| `shellopts` | Enables `checkwinsize`, exports `EDITOR` (fallback `nano`), initializes `LS_COLORS` via `dircolors -b` without `eval` when unset (honoring `$HOME/.dircolors`), and exports `GPG_TTY` on TTYs |
| `history` | Enables `histappend`, sets `HISTCONTROL='ignoreboth'`, `HISTSIZE=10000`, `HISTFILESIZE=20000`, `HISTTIMEFORMAT='%F %T '`, and syncs history via `history -a` / `history -n` |
| `completion` | Loads `/usr/share/bash-completion/bash_completion` or `/etc/bash_completion` via `safe_source_check_system` while preserving `IFS` and skipping POSIX mode |
| `theme` | Parses `custom.d/color_palettes/<THEME>.conf` as data and publishes `THEME_PS1_*`, `THEME_ANSI_*`, `theme_apply`, `theme_get`, and `theme_supports_color` |
| `prompt` | Renders `PS1` for `distro` (no-op), built-in `default`, or trusted `custom.d/prompt_styles/<PROMPT_STYLE>.sh` (`prompt_style_render`) consuming `THEME_PS1_*` only |
| `system` | Defines `reload [--force]` (blocks with exit `1` when `jobs -p` is non-empty unless `-f`/`--force` is passed; replaces shell via `exec bash` or `exec bash -l`) |

## Configuration and extension contracts

### Declarative config.conf reference

`config.conf` is optional; built-in defaults apply when absent. To override defaults, copy `bashrc.d/config.conf.example` to `${HOME}/.bashrc.d/config.conf` (`0600`). It accepts strictly `8` literal `KEY=value` keys (`UTF-8`/`LF` only, no BOM/CR/NUL, no value quotes, no inline comments); invalid or duplicate entries fail closed and retain defaults atomically:

| Key | Allowed values | Default | Purpose |
| --- | --- | --- | --- |
| `EDITOR` | `^[A-Za-z0-9._/-]+$` | `nano` | Exported interactive editor |
| `MODULES_ENABLED` | Unique CSV subset of `{shellopts,history,completion,theme,prompt,system}` | `shellopts,history,completion,theme,prompt,system` | Core module load set and order |
| `THEME` | `0` or `^[a-z0-9][a-z0-9_]*$` (`<= 64` chars) | `mono` | Active palette (`0` disables ANSI colors) |
| `PROMPT_STYLE` | `distro`, `default`, or `^[a-z0-9][a-z0-9_]*$` (`<= 64` chars) | `default` | Active `PS1` layout |
| `BANNER` | `true` or `false` | `false` | Enable startup banner (`custom.d/banner.sh`) |
| `BANNER_LOGO` | `<= 64` chars, zero control chars | `bash` | Headline text (`figlet` or plain fallback) |
| `BANNER_MESSAGE` | `<= 120` chars, zero control chars (empty disables) | empty | Optional subtitle below banner |
| `BANNER_FONT` | `^[A-Za-z0-9._-]+$` (excluding `..`) | `smslant` | `figlet` font name |

### Theme palette contract

- **Path and grammar:** Place palettes at `$HOME/.bashrc.d/custom.d/color_palettes/<name>.conf` (mode `0600`, validated by `safe_source_check`) and set `THEME=<name>`. Accepts `UTF-8`/`LF` `KEY=value` lines strictly from `{PRIMARY, SECONDARY, ACCENT, MUTED, CONTEXT, ERROR}` with SGR values matching `^[0-9;]*$` (empty disables a slot), parsed via `read -r` with zero `source`/`eval`.
- **Published variables and API:** `THEME_PS1_{PRIMARY,SECONDARY,ACCENT,MUTED,CONTEXT,ERROR,RESET}` (wrapped `\[...\]` for `PS1`), `THEME_ANSI_{PRIMARY,SECONDARY,ACCENT,MUTED,CONTEXT,ERROR,RESET}` (raw ANSI escapes for `printf`), `theme_apply`, `theme_get <slot> [out_var]`, and `theme_supports_color`.
- **Fallback:** `THEME=0`, empty/`dumb` `TERM`, or no color support clears all theme variables to `''`. Missing `mono.conf` silently uses built-in `mono` (`PRIMARY=1;37`, `SECONDARY=0;37`, `ACCENT=2;37`, `MUTED=0;37`, `CONTEXT=0;37`, `ERROR=1;37`); invalid or missing custom palettes warn on stderr and fall back to `mono`. Reference: [default.conf.example](bashrc.d/custom.d/color_palettes/default.conf.example).

### Prompt style contract

- **Path and contract:** Place styles at `$HOME/.bashrc.d/custom.d/prompt_styles/<name>.sh` (mode `0600`, validated by `safe_source_check`) and set `PROMPT_STYLE=<name>`. Each file MUST define `prompt_style_render()`, build `PS1` using strictly `THEME_PS1_*` variables (zero hardcoded ANSI codes), and cause zero side effects on source.
- **Resolution order:** `distro` (preserves OS `PS1`) -> `default` (minimal built-in `PS1`) -> `<name>` (unsets prior `prompt_style_render`, sources style, invokes it; warns on stderr and falls back to `default` on error). Reference: [twoline.sh.example](bashrc.d/custom.d/prompt_styles/twoline.sh.example).

### Custom modules, banner, and hook caching

- **`custom.d/*.sh` loading:** After core modules, `loader.sh` sources trusted regular `$HOME/.bashrc.d/custom.d/*.sh` files in lexical order. In-repo templates: [aliases.sh.example](bashrc.d/custom.d/aliases.sh.example), [functions.sh.example](bashrc.d/custom.d/functions.sh.example), [host_local.sh.example](bashrc.d/custom.d/host_local.sh.example), and [banner.sh.example](bashrc.d/custom.d/banner.sh.example).
- **Startup banner:** Adapt `banner.sh.example` to `$HOME/.bashrc.d/custom.d/banner.sh` (`0600`) and configure `BANNER*` keys exclusively in `config.conf`; renders via `figlet` with plain-text fallback and optional `THEME_ANSI_*` colors.
- **Init-hook cache (`lib/cache.sh`):** Custom scripts can call `cache_ensure_hook <name> <bin_path> <out_file_var> <gen_cmd...>` to cache `bash -n`-checked mode-`0600` hooks under `$XDG_CACHE_HOME/bashrc.d/` (fallback `$HOME/.cache/bashrc.d/`), auto-invalidated on binary path, mtime, or size change.
- **Secret hygiene:** `.gitignore` excludes local `config.conf`, `custom.d/*.sh`, `color_palettes/*.conf`, `prompt_styles/*.sh`, and `profile.d/*.sh`. Never store passwords, tokens, keys, or authenticated URIs in shell files.

### Key environment variables

| Variable | Consumer | Default | Purpose |
| --- | --- | --- | --- |
| `XDG_CACHE_HOME` | `loader.sh`, `lib/cache.sh` | `$HOME/.cache` | Base directory for regenerable `bashrc.d/*.sh` hook cache |
| `EDITOR` | `modules/shellopts.sh` | `EDITOR` in `config.conf`, else `nano` | Exported interactive editor |
| `TERM` | `modules/theme.sh` | Inherited terminal value | Gates color support via `tput setaf 1` (`dumb`/empty disables colors) |
| `LS_COLORS` | `modules/shellopts.sh` | `dircolors -b` when unset | Directory listing colors (honors `$HOME/.dircolors` without `eval`) |
| `GPG_TTY` | `modules/shellopts.sh` | Active `tty` when stdin is a TTY | Interactive GnuPG pinentry terminal binding |

## Documentation, contacts, and license

- **Changelog:** [CHANGELOG.md](CHANGELOG.md)
- **Archived tooling:** Paused `bash-k` CLI and prior `tests/` remain on Git branch `paused/bash-k` and release tag `v1.0.0`.
- **Maintainer and contacts:** `Carlos HRG` (`Software Developer`, `SYSETUP.COM`). Report defects or proposals via the GitHub issue tracker; report security issues privately to the maintainer.
- **License:** `MIT` — see [LICENSE](LICENSE) (`Copyright (c) 2026 Carlos HRG (SYSETUP.COM)`).
