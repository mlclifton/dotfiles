# Dotfiles Manager

> **⚠️ AI-Generated Code Notice**
> This project was developed with the assistance of AI coding assistants. While efforts have been made to ensure quality and correctness, this code is provided **AS-IS without warranty of any kind**. Please review and test thoroughly before use.

A single-CLI (`./mydotsetup`) dotfiles, machine-profile, and Omarchy plugin manager for Omarchy (Arch-based) Linux.

## Repository Structure

```text
dotfiles/
├── mydotsetup               # Unified CLI (install, diff, plugins, add, sync, profiles)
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
├── tests/
│   └── run_tests.sh         # Sandboxed integration test suite
└── NOTES.md                 # Running log of workarounds and when to remove them
```

*(Tip: symlink `ln -s ~/dotfiles/mydotsetup ~/.local/bin/mydotsetup` to run `mydotsetup` from any directory.)*

## Commands

### `mydotsetup diff` — Compare this machine against the repo

```bash
# Quick summary of config drift, missing files, plugin diffs, and untracked Omarchy overrides
./mydotsetup diff

# Show full unified diffs and list every matched item
./mydotsetup diff --verbose

# Compare using a specific machine profile
./mydotsetup diff --profile laptop

# Limit config diff to a single directory
./mydotsetup diff ~/.config/hypr
```

Exits `0` when there is no config drift/missing files or plugin differences, and `1` otherwise.

### `mydotsetup install` — Symlink dotfiles (and optionally sync plugins)

```bash
# Preview what would be symlinked
./mydotsetup install --dry-run

# Install shared baseline + laptop profile overrides
./mydotsetup install --profile laptop

# Install dotfiles AND reconcile Omarchy shell plugins
./mydotsetup install --plugins --profile desktop

# Restrict installation to a single directory
./mydotsetup install ~/.config/hypr
```

### `mydotsetup plugins` — Reconcile Omarchy shell plugins

```bash
# Preview plugin installs and enabled/disabled state changes
./mydotsetup plugins --dry-run

# Apply base + profile plugin manifest
./mydotsetup plugins --profile laptop
```

### `mydotsetup add` — Import local configs interactively

```bash
# Pick files with fzf (supports ~/.local/share/applications)
./mydotsetup add

# Import directly into a machine profile
./mydotsetup add --profile laptop ~/.config/hypr
```

### `mydotsetup sync` & `mydotsetup profiles`

```bash
# Pull, stage (configs, profiles, plugins, NOTES.md), commit, and push
./mydotsetup sync

# List available profiles and active default
./mydotsetup profiles

# Help for any command
./mydotsetup help diff
```

## Machine Profiles (`--profile`)

Profiles layer on top of the shared `configs/` and `plugins/omarchy-plugins.txt` baseline:

- `profiles/<name>/configs/<category>/<relative_path>` overrides any matching `<relative_path>` in base `configs/`.
- `profiles/<name>/plugins/omarchy-plugins.txt` overrides states (`enabled` / `disabled`), adds profile-only plugins, or excludes a base plugin with `<plugin-id> skip`.
- Profile lookup order:
  1. Explicit `-p` / `--profile <name>` (pass `--profile none` for base-only)
  2. `$DOTFILES_PROFILE` environment variable
  3. `~/.config/dotfiles-profile` (single line containing the profile name, e.g. `laptop`)
  4. Base-only if none of the above is set

## Safety & Testing

- **Pre-flight snapshot:** Before replacing files, `./mydotsetup install` creates `~/.dotfiles_backup_<timestamp>.tar.gz`.
- **Conflict resolution:** Interactive `[K]eep Local`, `[O]verwrite` (creates `.bak`), or `[S]kip` with colorized `diff -u`.
- **Test suite:** Run `./tests/run_tests.sh` (all tests execute in isolated `/tmp` fake `$HOME` and fake repo directories).
