# Changelog

Cumulative change history for the `dot-bashrc` repository (standalone modular GNU Bash interactive runtime `bashrc.d/` and optional hardened POSIX `sh` login baseline `profile/` for single-user Linux workstations, designed on Debian 13 and Debian-based distributions with minor distribution-specific tweaks; `bash-k` CLI development is paused and preserved on branch `paused/bash-k` and tag `v1.0.0`), maintained for operators, developers, and maintainers.

- **Included components and release line:** `bashrc.d/` interactive runtime core (loader, passive libraries, 6 nuclear modules, neutral `custom.d/` templates), `profile/` POSIX login baseline (pending post-`1.0.0`), `README.md`, `CHANGELOG.md`, and `LICENSE`. The `bash-k` CLI and `tests/` suites shipped in `1.0.0` are paused and removed from `main` (preserved under `bash-k/` and `tests/` on branch `paused/bash-k` and in their `1.0.0` layout on tag `v1.0.0`).
- **History boundary:** Covers all tracked repository history from the initial baseline skeleton (`2026-12-19`) forward.
- **Versioning policy:** `MAJOR.MINOR.PATCH` Git release tags starting at `1.0.0`, organized by Keep a Changelog 1.1.0 categories (`Added`, `Changed`, `Deprecated`, `Removed`, `Fixed`, `Security`).

## Unreleased

### Added

- Complete hardened POSIX `sh` (`dash`-compatible) base login profile (`profile/profile`) for Linux workstations and hosts (designed on Debian 13 and Debian-based distributions) implementing silent non-interactive execution, `umask 077`, validated `XDG` Base Directory exports, sanitized deduplicated existence-gated `PATH`, non-clobbering locale/editor/pager defaults, trust-checked `$HOME/.profile.d/*.sh` drop-in loading, clean namespace teardown, and guarded interactive GNU Bash handoff.
- Host-local POSIX login extension template (`profile/profile.d/host_local.sh.example`) and manual installation, backup/rollback, and static verification instructions in `README.md`.
- Nuclear `bashrc.d/modules/completion.sh` module loading system `bash-completion` (`/usr/share/bash-completion/bash_completion` or `/etc/bash_completion`) idempotently via `safe_source_check_system` while preserving caller `IFS` and skipping POSIX mode.
- Decoupled core extension interfaces in `bashrc.d/modules/theme.sh` (non-executing `custom.d/color_palettes/<name>.conf` parser publishing `THEME_PS1_*` and `THEME_ANSI_*` variables, `theme_get`, and `theme_supports_color`) and `bashrc.d/modules/prompt.sh` (dynamic `custom.d/prompt_styles/<name>.sh` loader invoking `prompt_style_render` with zero hardcoded color codes).
- Five neutral tracked customization templates under `bashrc.d/custom.d/`: `aliases.sh.example`, `functions.sh.example`, `banner.sh.example` (configured exclusively via `config.conf` `BANNER*` keys with optional `THEME_ANSI_*` integration), `color_palettes/default.conf.example`, and `prompt_styles/twoline.sh.example`.
- `.gitignore` exclusion rules covering local `bashrc.d/custom.d/color_palettes/*.conf`, `bashrc.d/custom.d/prompt_styles/*.sh`, and `profile/profile.d/*.sh`.

### Changed

- Decoupled `bashrc.d/loader.sh` to preload modes generically for `"${_bashrc_d_cache}"/*.sh`, `custom.d/color_palettes/*.conf`, and `custom.d/prompt_styles/*.sh`, sourcing strictly the 6 nuclear core modules and user-owned `custom.d/*.sh` files while retaining `bashrc.d/lib/cache.sh` as a generic init-hook cache utility.
- Updated `bashrc.d/lib/config.sh` and `bashrc.d/config.conf.example` to retain strictly 8 declarative configuration keys (`EDITOR`, `BANNER`, `BANNER_LOGO`, `BANNER_MESSAGE`, `BANNER_FONT`, `THEME`, `PROMPT_STYLE`, `MODULES_ENABLED`), updating defaults to `PROMPT_STYLE=default` and `MODULES_ENABLED=shellopts,history,completion,theme,prompt,system`, tightening `BANNER_FONT` to reject `..`, and validating dynamic lowercase identifier basenames (`^[a-z0-9][a-z0-9_]*$`, up to 64 characters) for `THEME` and `PROMPT_STYLE`. This is a breaking change relative to `1.0.0` `config.conf` files containing `PROMPT_STYLE=twoline_color` or removed module names.
- Moved non-`eval` `dircolors -b` `LS_COLORS` initialization into `bashrc.d/modules/shellopts.sh` and narrowed `bashrc.d/modules/system.sh` strictly to `reload [--force]`.
- Rewrote `README.md` to document the decoupled `bashrc.d/` core runtime, theme and prompt extension contracts, `config.conf`-driven `custom.d/banner.sh.example` template, manual copy integration with a separate private customs repository, host static verification commands, and paused `bash-k` archive pointers.

### Removed

- Removed the `bash-k` compiled drop-in directory along with its loader and `.gitignore` hooks, and retired the coupled `twoline_color` prompt style.
- Removed 8 non-nuclear personal and third-party modules (`banner.sh`, `files.sh`, `nav.sh`, `search.sh`, `git.sh`, `pkg.sh`, `net.sh`, `tools.sh`), personal shortcuts from `bashrc.d/modules/system.sh`, and hardcoded third-party cache and completion paths from `bashrc.d/loader.sh` for externalization into user-owned `custom.d/` files.
- Paused `bash-k` CLI development and removed `bash-k/` and `tests/` from `main` (preserved intact under `bash-k/` and `tests/` on Git branch `paused/bash-k`, and in their `1.0.0` layout on release tag `v1.0.0`).

## 1.0.0 - 2026-12-20

### Added

- Standalone `.bashrc.d` v4 interactive GNU Bash runtime (`bashrc.d/loader.sh`, `bashrc.d/lib/{safe_source,config,cache}.sh`, 13 core modules under `bashrc.d/modules/`, `bashrc.d/config.conf.example`, and `bashrc.d/custom.d/host_local.sh.example`) operating independently of `bash-k`, `jq`, and `flock`.
- Decoupled transactional `bash-k` L3 management CLI (`bin/bash_k`), `flock`/`jq` state store (`lib/bash/bash_k_store.sh`), deterministic syntax-gated compiler and config renderer (`lib/bash/bash_k_render.sh`), and section-1 manual (`man/bash-k.1`) supporting `alias`, `fn`, `banner`, `theme`, `prompt`, `mod`, `rebuild`, `history`, `rollback`, `status`, `list`, and `doctor`.
- Isolated `bats` development test suites (`tests/test_helper.bash`, `tests/runtime.bats`, `tests/store_compiler.bats`, `tests/cli_e2e.bats`), repository `README.md`, `.gitignore`, and `MIT` `LICENSE`.

### Changed

- Standardized core directory size listing shortcut on lowercase `lsize` in `bashrc.d/modules/files.sh` so 100% of tracked Bash sources comply with strict lowercase function naming (`lS` remains available at runtime through `bash-k alias add`).
- Implemented idempotent re-sourcing in `bashrc.d/loader.sh` paired with the guarded `reload [--force]` function (`jobs -p` check followed by `exec bash` or `exec bash -l`).

### Security

- Enforced strict non-executing `UTF-8`/`LF` `KEY=value` parsing (`bashrc.d/lib/config.sh`), runtime file-trust checks (`bashrc.d/lib/safe_source.sh`), `umask 077` atomic `flock`/`jq --arg` commits gated by `bash --noprofile --norc -n`, `--` option terminators, HTTPS-only `myip --run`, and zero hardcoded secrets or user home paths.
- Eliminated Bash 5.2 indirect `[[ -v ... ]]` associative-array subscript expansion in `safe_source.sh`, `config.sh`, and `bash_k_render.sh`, and extended `loader.sh` bootstrap permission verification (`mode & 022 == 0`) to `.bashrc.d` and `.bashrc.d/lib` before sourcing `safe_source.sh`.

## Sources and coverage limits

- **Authoritative sources:** Repository Git commit history, release tag `v1.0.0`, preservation branch `paused/bash-k`, and [README.md](README.md).
- **Verification and release boundary:** Repository release `1.0.0` passed static Bash syntax and lint verification (`bash --noprofile --norc -n`, `shellcheck`), `groff -ww -T utf8 -man` (`0` warnings), Markdown lint checks, and the static security/portability audit (`0` secret or hardcoded-path matches). Pending `Unreleased` changes remain unpublished until the next tagged release and are gated before release by host static syntax, lint, and Markdown checks plus isolated smoke verification. This changelog records repository history only and does not assert live host installation or cutover, which remains a separate manual operator copy step.
