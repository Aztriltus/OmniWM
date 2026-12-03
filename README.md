# ZmniWM

ZmniWM is a window tiler for macOS built for one screen at a time. Windows sit side by side on a horizontal strip that scrolls, and the app decides widths, rows, gaps and gestures so there is almost nothing to configure.

It is a personal hard fork of [OmniWM](https://github.com/OmniNull/OmniWM) by OmniNull, cut down to a scrolling-column tiler. Upstream's updater, workspaces and scripting are gone and nothing is merged back. Licensed under GPL-2.0 (see `LICENSE`), as upstream is.

## Requirements

- macOS 26 on Apple Silicon
- Accessibility and Input Monitoring permission, to move windows and read shortcuts
- Screen Recording permission, for Overview only

## Build and install

```bash
nice -n 19 swift build --arch arm64 -j 4
```

```bash
nice -n 19 ./Scripts/omniwm-dev.sh install
```

The second command installs the dev copy as `~/Applications/ZmniWM Dev.app`. Set `OMNIWM_SIGNING_IDENTITY` to an Apple Development certificate so macOS keeps the Accessibility grant across rebuilds, and quit any running OmniWM first.

## Shortcuts

Every shortcut is the modifier combination plus one key. The default is Control+Command and can be changed in Settings.

| Keys | Action |
| --- | --- |
| Mod + Shift + ← / → | Move the column left / right |
| Mod + Shift + ↑ / ↓ | Move the window up / down |
| Mod + = | Wider |
| Mod + - | Narrower |
| Mod + Return | Full width on / off |
| Mod + F | Fullscreen on / off |
| Mod + T | Tabs on / off for the column |
| Mod + G | Float or tile the window |
| Mod + O | Overview |
| Mod + Z | Undo layout change |
| Mod + Shift + Z | Redo layout change |

Three-finger sideways swipes scroll the strip; three-finger swipe up opens Overview and swipe down closes it.

## Settings

1. Start at login
2. Shortcut modifier
3. How each kind of screen divides (halves, thirds, quarters)
4. Opening width for each kind of screen (Laptop, Desktop, Large)
5. Apps that always float

The settings file is `settings.json` in `~/.config/zmniwm` (`~/.config/zmniwm-dev` for the dev copy), or under `$XDG_CONFIG_HOME` if that is set.
