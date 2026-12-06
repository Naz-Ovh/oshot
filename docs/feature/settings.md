# Settings

Oshot reads its settings from one file:

```text
~/.config/oshot/settings.ini
```

`XDG_CONFIG_HOME` is honoured. `oshot gnome setup` creates the file with the
defaults when it is missing and never overwrites it after that.

## Keys

| Key | Default | What it changes |
| --- | --- | --- |
| `hotkey` | `<Shift><Super>s` | the global shortcut that starts a screenshot, as a GTK accelerator |
| `save_dir` | empty | the folder `Ctrl+S` writes to; empty means `~/Pictures/Screenshots` |
| `color` | `#E53935` | the annotation color the editor starts with |
| `width` | `4` | the starting size of the stroke tools in logical pixels: 2, 4, 6, 10 or 16 |
| `tool` | `crop` | the tool selected when the editor opens |

The `tool` value is one of `crop`, `select`, `rectangle`, `ellipse`, `line`, `arrow`,
`pen`, `marker`, `text`, `badge`, `blur`, `pixelate`.

The `width` setting seeds only the stroke tools (Rectangle, Ellipse, Line,
Arrow and Pen). Text does not derive its size from it. The other tools
(marker, text, badge, symbol, blur and pixelate) start from their own default
sizes, and every size changes in the editor with the mouse wheel or `[`/`]`.

The editor starts with the `color` value in its toolbar style chip. Any valid
color is used as is.

## Command line

```sh
oshot settings                    # print the file path and every value
oshot settings set width 10       # change one setting
```

`oshot settings` prints `path: <path>` followed by one `key = value` line per
setting. `oshot settings set` loads the file, validates the value with the same
rules the editor uses, writes the whole file back, and prints
`oshot: <key> = <value>`. An unknown key or an invalid value exits with status 2
and names the rule.

Because `settings set` rewrites the file with `settings.format`, it keeps only
the five keys above, in the documented order, each with its one-line comment.
Unknown keys and your own comments are dropped. Edit the file by hand if you
want to keep them.

## Applying changes

The editor reads the file each time it opens, so `color`, `width`, `tool` and
`save_dir` take effect on the next screenshot.

The GNOME extension reads `hotkey` from the same file and watches it. Saving a
new hotkey applies it without logging out.
