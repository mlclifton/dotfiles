# Dotfiles Manager

> **⚠️ AI-Generated Code Notice**
> This project was developed with the assistance of AI coding assistants. While efforts have been made to ensure quality and correctness, this code is provided **AS-IS without warranty of any kind**. Please review and test thoroughly before use.

A symlink-based dotfiles, machine-profile, and Omarchy plugin management toolkit for Omarchy (Arch-based) Linux.

## Repository Structure

```text
dotfiles/
├── configs/                 # Shared baseline configurations (applied to all machines)
│   ├── desktop/             # .desktop overrides, xdg-terminals.list, mimeapps, portals
│   ├── git/                 # ~/.config/git/config
│   ├── hypr/                # Hyprland Lua overrides
│   ├── mux/                 # Herdr & Zellij configs
│   ├── nvim/                # LazyVim / Neovim configuration
│   ├── omarchy/             # shell.json & theme-set.d hooks
│   ├── opencode/            # OpenCode config
│   ├── shell/               # .bashrc, .bash_profile
│   └── strata/              # Strata & udiskie configs
├── plugins/
│   └── omarchy-plugins.txt  # Third-party Omarchy shell plugin manifest
├── profiles/                # Optional per-machine overlays (layered on top of base)
│   ├── desktop/
│   └── laptop/
├── scripts/
│   ├── lib/common.sh        # Shared profile, config-layering, and manifest helpers
│   ├── dot-sync.sh          # Install symlinks, import files, sync git, trigger plugin sync
│   ├── diff-to-repo.sh      # Compare an Omarchy machine against this repo
│   └── install-plugins.sh   # Reconcile Omarchy shell plugins from the manifest
├── tests/
│   └── run_tests.sh         # Sandboxed integration test suite
└── NOTES.md                 # Running log of workarounds and when to remove them
```

## Core Commands

### 1. Compare this machine against the repo (`diff-to-repo.sh`)

```bash
# Quick summary of config drift, missing files, plugin diffs, and untracked Omarchy overrides
./scripts/diff-to-repo.sh

# Show full unified diffs and list every matched item
./scripts/diff-to-repo.sh --verbose

# Compare using a specific machine profile
./scripts/diff-to-repo.sh --profile laptop

# Limit config diff to a single directory
./scripts/diff-to-repo.sh ~/.config/hypr
```

Exit code is `0` when there is no config drift/missing files or plugin differences, and `1` otherwise.

### 2. Install dotfiles & plugins (`dot-sync.sh` / `install-plugins.sh`)

```bash
# Preview what would be symlinked
./scripts/dot-sync.sh --install --dry-run

# Install shared baseline + laptop profile overrides
./scripts/dot-sync.sh --install --profile laptop

# Install dotfiles AND reconcile Omarchy shell plugins
./scripts/dot-sync.sh --install --plugins --profile desktop

# Sync only Omarchy plugins (dry-run first)
./scripts/install-plugins.sh --dry-run --profile laptop

# Import new config files interactively (supports ~/.local/share/applications)
./scripts/dot-sync.sh --add
./scripts/dot-sync.sh --add --profile laptop ~/.config/hypr

# Pull/commit/push repo changes
./scripts/dot-sync.sh --sync
```

### 3. Machine Profiles (`--profile`)

Profiles layer on top of the shared `configs/` and `plugins/omarchy-plugins.txt` baseline:

- `profiles/<name>/configs/<category>/<relative_path>` overrides any matching `<relative_path>` in base `configs/`.
- `profiles/<name>/plugins/omarchy-plugins.txt` overrides states (`enabled` / `disabled`), adds profile-only plugins, or excludes a base plugin with `<plugin-id> skip`.
- Profile lookup order:
  1. Explicit `--profile <name>` (or `-p <name>`; pass `--profile none` for base-only)
  2. `$DOTFILES_PROFILE` environment variable
  3. `~/.config/dotfiles-profile` (single line containing the profile name, e.g. `laptop`)
  4. Base-only if none of the above is set

List available profiles with `./scripts/dot-sync.sh --list-profiles`.

### 4. Safety & Testing

- **Pre-flight snapshot:** Before replacing files, `dot-sync.sh --install` creates `~/.dotfiles_backup_<timestamp>.tar.gz`.
- **Conflict resolution:** Interactive `[K]eep Local`, `[O]verwrite` (creates `.bak`), or `[S]kip` with colorized `diff -u`.
- **Test suite:** Run `./tests/run_tests.sh` (all tests execute in isolated `/tmp` fake `$HOME` and fake repo directories).
