# Laptop Profile

Place laptop-only overrides here (for example touchpad gestures in `configs/hypr/.config/hypr/input.lua`, battery-enabled `shell.json`, or power/idle tweaks):

- `configs/<category>/<relative_path>` — overrides matching files in the repo root `configs/`
- `plugins/omarchy-plugins.txt` — overrides or extends `plugins/omarchy-plugins.txt` (use `<plugin-id> skip` to omit a desktop-only plugin)

Example usage:

```bash
./scripts/dot-sync.sh --install --plugins --profile laptop
./scripts/diff-to-repo.sh --profile laptop
```

To make this the default profile on a machine (so you don't need `--profile laptop` every time):

```bash
echo laptop > ~/.config/dotfiles-profile
```
