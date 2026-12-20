# Changelog

Cumulative change history for the `dot-bashrc` repository (standalone `.bashrc.d` v4 interactive GNU Bash runtime and decoupled `bash-k` management CLI for single-user Linux workstations, designed on Debian 13 and Debian-based distributions with minor distribution-specific tweaks), maintained for operators, developers, and maintainers.

- **Included components and release line:** `bashrc.d/` Data Plane, `bash-k/` Control Plane (`bash-k/bin/bash_k`, `bash-k/lib/bash/bash_k_{store,render}.sh`, `bash-k/man/bash-k.1`), `profile/` POSIX login baseline (pending post-`1.0.0`), `README.md`, and `LICENSE`.
- **History boundary:** Covers all tracked repository history from the initial baseline skeleton (`2026-12-19`) forward.
- **Versioning policy:** `MAJOR.MINOR.PATCH` Git release tags starting at `1.0.0`, organized by Keep a Changelog 1.1.0 categories (`Added`, `Changed`, `Deprecated`, `Removed`, `Fixed`, `Security`).

## Unreleased

### Added

- Portable Wayland/X11 clipboard helpers (`clip [-n|--trim]`, `pc`, and `cliprun [-n|--trim] [--] <command>`) in `bashrc.d/modules/system.sh` dispatching automatically to `wl-copy`, `xclip`, or `xsel` with fail-closed `127` degradation and isolated `bats` coverage in `tests/runtime.bats`.
- Complete hardened POSIX `sh` (`dash`-compatible) base login profile (`profile/profile`) for Linux workstations and hosts (designed on Debian 13 and Debian-based distributions) implementing silent non-interactive execution, `umask 077`, validated `XDG` Base Directory exports, sanitized deduplicated existence-gated `PATH`, non-clobbering locale/editor/pager defaults, trust-checked `$HOME/.profile.d/*.sh` drop-in loading, clean namespace teardown, and guarded interactive GNU Bash handoff.
- Host-local POSIX login extension template (`profile/profile.d/host_local.sh.example`), `.gitignore` rule for local `profile/profile.d/*.sh`, and manual installation, backup/rollback, and static verification instructions in `README.md`.

### Changed

- Consolidated the `bash-k` CLI executable (`bash-k/bin/bash_k`), libraries (`bash-k/lib/bash/bash_k_{store,render}.sh`), and section-1 manual (`bash-k/man/bash-k.1`) from root `bin/`, `lib/`, and `man/` into a dedicated `bash-k/` component directory, establishing a symmetric decoupled monorepo layout (`bashrc.d/`, `bash-k/`, `profile/`, flat `tests/`) ready for future repository extraction. This is a breaking change for repository-relative paths compared to `1.0.0`, with zero impact on installed host paths (`$HOME/.local/bin/bash-k`, `$HOME/.local/share/bash-k/lib/`, `$HOME/.local/share/man/man1/bash-k.1`).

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

- **Authoritative sources:** Repository Git commit history and tag `v1.0.0`; [README.md](README.md); [bash-k/man/bash-k.1](bash-k/man/bash-k.1).
- **Verification and release boundary:** Repository release `1.0.0` passed static Bash syntax and lint verification (`bash --noprofile --norc -n`, `shellcheck`), `groff -ww -T utf8 -man` (`0` warnings), Markdown lint checks, and the static security/portability audit (`0` secret or hardcoded-path matches). This changelog records repository history only and does not assert live host installation or cutover, which remains a separate manual operator copy step.
