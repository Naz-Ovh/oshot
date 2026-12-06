# Oshot

Oshot is a screenshot and annotation tool for GNOME on Wayland. Press one
hotkey, the screen freezes, drag a region, annotate it, then copy or save it.

## Install

### Install script (any distro)

```sh
curl -fsSL https://raw.githubusercontent.com/Naz-Ovh/oshot/main/install.sh | bash
```

This downloads the latest release for Linux x86-64, verifies its SHA-256 checksum, installs the binary to `/usr/local/bin/oshot` (using `sudo`), and runs `oshot gnome setup` on GNOME Wayland. Options:

```sh
curl -fsSL https://raw.githubusercontent.com/Naz-Ovh/oshot/main/install.sh | bash -s -- --user            # no sudo, installs to ~/.local/bin/oshot
curl -fsSL https://raw.githubusercontent.com/Naz-Ovh/oshot/main/install.sh | bash -s -- --version v0.2.0  # a specific release
curl -fsSL https://raw.githubusercontent.com/Naz-Ovh/oshot/main/install.sh | bash -s -- --uninstall
```

### Packages

Download the package for your distro from the [latest release](https://github.com/Naz-Ovh/oshot/releases/latest), then install it:

| Distro | Install the downloaded file |
| --- | --- |
| Debian, Ubuntu, Mint, Pop!_OS | `sudo apt install ./oshot-*-amd64.deb` |
| Fedora, RHEL, openSUSE | `sudo dnf install ./oshot-*-amd64.rpm` (openSUSE: `sudo zypper install ./oshot-*-amd64.rpm`) |
| Arch, Manjaro, EndeavourOS | `sudo pacman -U ./oshot-*-amd64.pkg.tar.zst` |

Then install and enable the GNOME Shell extension as your desktop user, and log out and back in once:

```sh
oshot gnome setup
```

### From source

Needs the build requirements below.

```sh
just install          # builds a release binary into ~/.local/bin/oshot
oshot gnome setup     # installs and enables the GNOME extension
```

Log out and back in once after `gnome setup` so GNOME Shell loads the extension.
The default hotkey is **Shift+Super+S**.

To build `.tar.gz`, `.deb`, `.rpm`, and `.pkg.tar.zst` release artifacts locally into `dist/` (requires [nFPM](https://nfpm.goreleaser.com)):

```sh
just package
```

## Requirements

- Linux with Wayland and **GNOME Shell 51**.
- [Odin](https://odin-lang.org) `dev-2026-12` or newer to build.
- `just` and `odinfmt` (it ships with `ols`) to build and format.
- Node.js and npm, used to build the GNOME extension module.
- `nfpm` (optional) to build `.deb`, `.rpm`, and `.pkg.tar.zst` packages via `just package`.
- The system libraries every desktop ships: `libxkbcommon`, fontconfig,
  FreeType and HarfBuzz. They are loaded at run time.

## Usage

Press the hotkey to freeze the screen and open the editor over it.

| Key | Action |
| --- | --- |
| drag | draw the selection |
| drag inside | move the selection |
| drag a handle | resize the selection |
| `Enter` / `Ctrl+C` | copy the selection to the clipboard and close |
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

Remove oshot the way you installed it:

- **Install script:** `curl -fsSL https://raw.githubusercontent.com/Naz-Ovh/oshot/main/install.sh | bash -s -- --uninstall` (add `--user` if installed with `--user`).
- **Package manager:** run `oshot gnome remove` as your desktop user first, then remove the package (`sudo apt remove oshot`, `sudo dnf remove oshot`, or `sudo pacman -R oshot`).
- **From source:**

```sh
oshot gnome remove
rm ~/.local/bin/oshot
```

Settings stay in `~/.config/oshot` until you remove them (`rm -r ~/.config/oshot`).
Log out and back in so GNOME Shell drops the extension.

## If the extension breaks the session

Switch to a text console with `Ctrl+Alt+F3`, then disable the extension:

```sh
gnome-extensions disable oshot@oshot
```

Return to the session with `Ctrl+Alt+F2` (or `F1`, depending on the setup).
