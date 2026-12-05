# Desktop Profile

Place desktop-only overrides here:

- `configs/<category>/<relative_path>` — overrides matching files in the repo root `configs/`
- `plugins/omarchy-plugins.txt` — overrides or extends `plugins/omarchy-plugins.txt`

Example usage:

```bash
./scripts/dot-sync.sh --install --plugins --profile desktop
./scripts/diff-to-repo.sh --profile desktop
```

To make this the default profile on a machine (so you don't need `--profile desktop` every time):

```bash
echo desktop > ~/.config/dotfiles-profile
```
