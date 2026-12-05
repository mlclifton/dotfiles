# Desktop Profile

Place desktop-only overrides here:

- `configs/<category>/<relative_path>` — overrides matching files in the repo root `configs/`
- `plugins/omarchy-plugins.txt` — overrides or extends `plugins/omarchy-plugins.txt`

Example usage:

```bash
./mydotsetup install --plugins --profile desktop
./mydotsetup diff --profile desktop
```

To make this the default profile on a machine (so you don't need `--profile desktop` every time):

```bash
echo desktop > ~/.config/dotfiles-profile
```
