# Oshot

Oshot is a screenshot and annotation tool for GNOME on Wayland. Press one
hotkey, the screen freezes, drag a region, annotate it, then copy or save it.

## Requirements

- Linux with Wayland and **GNOME Shell 51**.
- [Odin](https://odin-lang.org) `dev-2026-12` or newer to build.
- `just` and `odinfmt` (it ships with `ols`) to build and format.
- Node.js and npm, used to build the GNOME extension module.
- The system libraries every desktop ships: `libxkbcommon`, fontconfig,
  FreeType and HarfBuzz. They are loaded at run time.

## Build and install

```sh
just install          # builds a release binary into ~/.local/bin/oshot
oshot gnome setup     # installs and enables the GNOME extension
```

Log out and back in once after `gnome setup` so GNOME Shell loads the extension.
The default hotkey is **Shift+Super+S**.

## Usage

Press the hotkey to freeze the screen and open the editor over it.

| Key | Action |
| --- | --- |
| drag | draw the selection |
| drag inside | move the selection |
| drag a handle | resize the selection |
| `Enter` | copy the selection to the clipboard and close |
| `Ctrl+S` | save the selection as a PNG and close |
| `Esc` | cancel and close |
| arrows | move the selection by 1 pixel |
| `Shift` + arrows | move the selection by 10 pixels |
| `V` | select and move shapes |
| `R` | rectangle |
| `E` | ellipse |
| `L` | line |
| `A` | arrow |
| `P` | pen (freehand) |
| `M` | marker (translucent highlight) |
| `T` | text |
| `B` | numbered badge |
| `U` | blur |
| `X` | pixelate |
| `[` / `]` | thinner / thicker stroke |
| `1`–`8` | palette colors |
| `Delete` / `Backspace` | delete the selected shape |
| `Ctrl+Z` | undo |
| `Ctrl+Shift+Z` or `Ctrl+Y` | redo |

While typing text: `Shift+Enter` starts a new line, `Enter` or `Ctrl+Enter`
ends typing, `Ctrl+Backspace` deletes the previous word.

## Settings

Settings live in `~/.config/oshot/settings.ini`. Change them by hand or with
`oshot settings set <key> <value>`. See
[`docs/feature/settings.md`](docs/feature/settings.md) for every key, its
default and the CLI.

## Uninstall

```sh
oshot gnome remove
rm ~/.local/bin/oshot
rm -r ~/.config/oshot
```

Log out and back in so GNOME Shell drops the extension.

## If the extension breaks the session

Switch to a text console with `Ctrl+Alt+F3`, then disable the extension:

```sh
gnome-extensions disable oshot@oshot
```

Return to the session with `Ctrl+Alt+F2` (or `F1`, depending on the setup).
