# CLAUDE.md

This file provides guidance to coding agents working in this repository.

## Project Overview

Symlink-based dotfiles, machine-profile, and Omarchy shell plugin manager for Omarchy (Arch Linux). Pure Bash 4+ (`set -euo pipefail`) with dependencies on `fzf`, `git`, `tar`, and (on Omarchy) `omarchy`.

## Commands

```bash
# Compare this machine against the repo (configs, plugins, untracked Omarchy overrides)
./scripts/diff-to-repo.sh [--profile <name>] [--verbose] [--no-plugins] [--no-untracked] [PATH]

# Install configs (base + optional profile overlay)
./scripts/dot-sync.sh --install [--profile <name>] [--dry-run] [-y] [PATH]

# Install configs and reconcile Omarchy shell plugins
./scripts/dot-sync.sh --install --plugins [--profile <name>]

# Import new config files interactively into base or a profile (uses fzf)
./scripts/dot-sync.sh --add [--profile <name>] [PATH]

# Reconcile Omarchy shell plugins directly
./scripts/install-plugins.sh [--profile <name>] [--dry-run]

# Pull/stage/commit/push repo changes
./scripts/dot-sync.sh --sync

# Run the sandboxed integration test suite
./tests/run_tests.sh
```

## Architecture

- **Base mapping:** `configs/<category>/<relative_path>` → `$HOME/<relative_path>`.
- **Profile overlay:** `profiles/<profile>/configs/<category>/<relative_path>` overrides any matching `<relative_path>` from base `configs/`.
- **Plugin manifest:** `plugins/omarchy-plugins.txt` (`<id> <enabled|disabled> <git-url|local>`), optionally overlaid by `profiles/<profile>/plugins/omarchy-plugins.txt` (supports `enabled`, `disabled`, or `skip`).
- **Shared library:** `scripts/lib/common.sh` holds logging, profile resolution (`--profile` > `$DOTFILES_PROFILE` > `~/.config/dotfiles-profile`), layered config collection, and layered plugin manifest parsing.
- **Workarounds log:** `NOTES.md` tracks why specific overrides exist and when they can be removed.

## Coding Conventions

- Bash 4+ with `set -euo pipefail`
- `snake_case` for functions and variables, `UPPER_CASE` for constants/globals
- Safety: pre-flight tar snapshot before modifying `$HOME`, `.bak` backups on overwrite, `--dry-run` support on mutating operations
- Always run `./tests/run_tests.sh` before committing changes
