# CLAUDE.md

This file provides guidance to coding agents working in this repository.

## Project Overview

Single-CLI (`./mydotsetup`) dotfiles, machine-profile, and Omarchy shell plugin manager for Omarchy (Arch Linux). Pure Bash 4+ (`set -euo pipefail`) with dependencies on `fzf`, `git`, `tar`, and (on Omarchy) `omarchy`.

## Commands

```bash
# Compare this machine against the repo (configs, plugins, untracked Omarchy overrides)
./mydotsetup diff [--profile <name>] [-v|--verbose] [--no-plugins] [--no-untracked] [PATH]

# Install configs (base + optional profile overlay)
./mydotsetup install [--profile <name>] [--plugins] [--dry-run] [-y] [PATH]

# Reconcile Omarchy shell plugins directly
./mydotsetup plugins [--profile <name>] [--dry-run]

# Import new config files interactively into base or a profile (uses fzf)
./mydotsetup add [--profile <name>] [PATH]

# Pull/stage/commit/push repo changes
./mydotsetup sync [--dry-run]

# List available profiles
./mydotsetup profiles

# Run the sandboxed integration test suite
./tests/run_tests.sh
```

## Architecture

- **Single entrypoint:** `./mydotsetup` (resolves symlinks via `readlink -f`, so symlinking into `~/.local/bin/mydotsetup` works from anywhere).
- **Base mapping:** `configs/<category>/<relative_path>` → `$HOME/<relative_path>`.
- **Profile overlay:** `profiles/<profile>/configs/<category>/<relative_path>` overrides any matching `<relative_path>` from base `configs/`.
- **Plugin manifest:** `plugins/omarchy-plugins.txt` (`<id> <enabled|disabled> <git-url|local>`), optionally overlaid by `profiles/<profile>/plugins/omarchy-plugins.txt` (supports `enabled`, `disabled`, or `skip`).
- **Profile precedence:** `--profile <name>` (`none` for base-only) > `$DOTFILES_PROFILE` > `~/.config/dotfiles-profile`.
- **Workarounds log:** `NOTES.md` tracks why specific overrides exist and when they can be removed.

## Coding Conventions

- Bash 4+ with `set -euo pipefail`
- `snake_case` for functions and variables, `UPPER_CASE` for constants/globals
- Safety: pre-flight tar snapshot before modifying `$HOME`, `.bak` backups on overwrite, `--dry-run` support on mutating operations
- Always run `./tests/run_tests.sh` before committing changes
