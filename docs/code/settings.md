# Settings

Oshot reads its settings from one text file:

```text
$XDG_CONFIG_HOME/oshot/settings.ini
```

When `XDG_CONFIG_HOME` is unset, the path is `~/.config/oshot/settings.ini`.
The file is written by `oshot gnome setup` when it is missing, and it is never
overwritten after that. Edit it by hand to change a setting.

The GNOME extension reads the same file for `hotkey`, using the same rules, so
a hotkey change works without logging out. The extension watches the file and
applies a new hotkey as soon as the file is saved.

## Format

The file is UTF-8 text with one `key = value` per line.

- Lines end with `\n`; a trailing `\r` is dropped, so CRLF files work.
- Spaces and tabs at both ends of a line are ignored.
- Empty lines and lines whose first character is `#` are comments and are
  skipped.
- The key and the value are split at the first `=`, then both are trimmed. A
  line with no `=` is an error.
- Keys are case-sensitive.
- Unknown keys are ignored, so a file written by a newer version still loads in
  an older one.
- When a key appears more than once, the last one wins.
- A missing key keeps its default.

## Keys

| Key | Type | Default | Valid when |
| --- | --- | --- | --- |
| `hotkey` | GTK accelerator string | `<Shift><Super>s` | 1–64 bytes, printable ASCII (0x21–0x7E), no spaces |
| `save_dir` | absolute path | empty (`~/Pictures/Screenshots`) | empty, or starts with `/`, at most 4096 bytes, no newline or NUL |
| `color` | `#RRGGBB` | `#E53935` | exactly 7 characters, `#` then six hex digits (either case) |
| `width` | integer | `4` | one of 2, 4, 6, 10, 16 |
| `tool` | tool name | `select` | `select`, `rectangle`, `ellipse`, `line`, `arrow`, `pen`, `marker`, `text`, `badge`, `blur`, `pixelate` |

`settings.parse` ignores unknown keys and rejects an invalid value with the
line number. `settings.set` validates one key/value and returns `Unknown_Key`
for a key outside the table. `settings.format` writes every key in the table
order with a comment above it and a blank line between keys.
