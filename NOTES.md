# Machine Setup Notes & Workarounds

A running log of small fixes, overrides, and when they can be removed.

## Active Workarounds

### Ghostty ignores `--working-directory` from Strata ("Open in Terminal")
- **File:** `configs/desktop/.local/share/applications/com.mitchellh.ghostty.desktop`
- **Symptom:** Choosing **Open in Terminal** in Strata (or anything calling `xdg-terminal-exec --dir=<path>`) opened Ghostty in the last focused terminal's directory instead of the selected folder.
- **Cause:** Upstream `/usr/share/applications/com.mitchellh.ghostty.desktop` sets `Exec=ghostty --gtk-single-instance=true`, which overrides Ghostty's default `gtk-single-instance = detect` and drops `--working-directory=` when a Ghostty instance is already running (Ghostty `#12728` / `#13507`).
- **Fix:** Per-user desktop entry override with `Exec=ghostty` so `gtk-single-instance = detect` spawns a dedicated instance whenever CLI flags like `--working-directory=` are passed.
- **When to remove:** Test deleting `~/.local/share/applications/com.mitchellh.ghostty.desktop` once upstream Ghostty fixes `--working-directory` forwarding in single-instance mode (or stops forcing `--gtk-single-instance=true` in its `.desktop` file).

## Machine-Specific Notes

- **Git credential helper (`configs/git/.config/git/config`):** Currently points to a versioned `mise` `gh` path (`gh/2.98.0`). On a new machine or after upgrading `gh`, re-run `gh auth setup-git`.
- **Strata LUKS unlock (`configs/strata/.config/udiskie/config.yml`):** Managed by `strata --install-udiskie-unlock` (expects Strata at `/home/mike/.local/bin/strata`).
- **Local (non-git) Omarchy plugin (`typecraft.oma-cast`):** Installed locally alongside `~/.local/bin/oma-cast` and `~/.config/hypr/oma-cast.lua`; not installed automatically via `omarchy plugin add`.
- **Hardware-specific and Omarchy-managed symlink files intentionally excluded from base `configs/`:**
  - `~/.config/nvim/lua/plugins/theme.lua` (managed symlink to `~/.local/state/omarchy/current/theme/neovim.lua` for live theme switching)
  - `~/.config/omarchy/hooks/theme-set.d/omarchy-zellij-theme` (symlink to `~/Junk/omarchy-zellij-theme/theme-set`, which expects sibling `theme-notify` script)
  - `~/.config/hypr/hyprmoncfg-monitors.lua` (monitor geometry managed by `hyprmoncfg`)
  - `~/.config/hypr/omacontrol.lua` and `~/.config/hypr/hyprdrive/*` (managed by OmaControl / Hyprdrive plugins)
  - Place per-machine monitor or touchpad overrides under `profiles/<profile>/configs/` instead.
