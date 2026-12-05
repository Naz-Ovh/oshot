# M7: Settings, CLI and finish

First read `.agents/prompts/COMMON.md` and follow it throughout. The design is
decided: build exactly what this prompt says.

## Goal

Make Oshot complete for daily use on GNOME: every setting in the file, a CLI
to read and change settings, the editor starting with the user's defaults, a
README, complete docs, and a final quality pass on memory, speed and edge
cases.

## Contracts from M1–M6 you rely on

- `settings` package: `Settings` (`hotkey`, `save_dir`), `parse`, `load`,
  `format`, `defaults`, `destroy`; `docs/code/settings.md`.
- The extension reloads the hotkey when the settings file changes.
- `editor` `State.style` (`color`, `width`) and `State.tool`; palette and
  widths in `tools.odin`.
- `src/main.odin` `Command`, usage; `src/platform/linux/paths_linux.odin`
  `settings_path`.

If any of these differ in the code, stop and report.

## Files

Create:
- `README.md`
- `docs/feature/settings.md`, `docs/feature/gnome.md`
- `docs/code/README.md` (index of `docs/code/*.md`, one line each)
- `docs/feature/README.md` (index of `docs/feature/*.md`)

Change:
- `src/settings/settings.odin`, `settings_test.odin`, `docs/code/settings.md`
- `src/main.odin`, `src/main_linux.odin`
- `src/platform/linux/edit_linux.odin`, `gnome_linux.odin`
- `src/editor/types.odin` or `tools.odin` (initial style from settings)

Touch no other file, except fixes found in step 5 (list each in the report).

## Steps

### 1. All settings keys

| Key | Type | Default | Valid when |
| --- | --- | --- | --- |
| `hotkey` | GTK accelerator | `<Shift><Super>s` | as in M1 |
| `save_dir` | absolute path or empty | empty (`~/Pictures/Screenshots`) | as in M3 |
| `color` | `#RRGGBB` | `#E53935` | exactly 7 characters, hex digits in either case |
| `width` | integer | `4` | one of 2, 4, 6, 10, 16 |
| `tool` | tool name | `select` | `select`, `rectangle`, `ellipse`, `line`, `arrow`, `pen`, `marker`, `text`, `badge`, `blur`, `pixelate` |

`format` writes every key with a one-line comment, in this order, with a
blank line between keys. Tests cover every key's valid and invalid values.

### 2. CLI

New commands in `src/main.odin` (portable parsing) and the usage text:

```text
  settings                    print the settings file path and every value
  settings set <key> <value>  change one setting
```

- `settings` prints `path: <path>` then `key = value` lines, using
  `settings.load`.
- `settings set` loads the file, validates the new value with the same rules
  as `parse` (add `settings.set :: proc(s: ^Settings, key, value: string,
  allocator) -> Error` in the core), writes the whole file back with `format`
  atomically (temp file + rename in the same folder), and prints
  `oshot: <key> = <value>`. Unknown key → exit 2 with the list of keys. An
  invalid value → exit 2 with the rule from the table.
- Rewriting with `format` drops unknown keys and the user's own comments. Say
  so in `docs/feature/settings.md`.

### 3. Editor defaults

`oshot edit` sets the initial `style.color`, `style.width` (× `ui_scale`) and
`tool` from the settings. The palette keys still work; a settings color that
is not in the palette is used as is and no palette button is highlighted.

### 4. Docs

- `README.md`: what Oshot is (one paragraph), requirements (GNOME 51 on
  Wayland), build and install (`just install`, `oshot gnome setup`, log out
  and in), usage with every key in one table, settings (pointer to
  `docs/feature/settings.md`), uninstall (`oshot gnome remove`, delete the
  binary and `~/.config/oshot`), and how to recover if the extension breaks
  the session (Ctrl+Alt+F3, `gnome-extensions disable oshot@oshot`).
- `docs/feature/settings.md`: every key, its default and what it changes;
  the CLI; that the hotkey applies without logging out.
- `docs/feature/gnome.md`: what the extension does and does not do, the
  freeze and handoff as the user experiences them, the 3-second safety rule,
  and how to read the logs.
- Index files for `docs/code/` and `docs/feature/`.

### 5. Quality pass

Do each item and report the result:

1. Run a debug build through: Cancel, Copy (then copy something else), Save,
   every tool, undo/redo of every edit kind, text with emoji. No leak lines.
2. Measure with logs on a 4K screen: `frozen in`, `shown in`, `handoff in`,
   PNG export time of the whole screen, blur time of the whole screen.
3. Start a capture while another `oshot edit` is still serving the
   clipboard: both work; the old one exits when the new copy takes the
   clipboard.
4. Press the hotkey twice fast: one session only.
5. Disable the extension while frozen (`gnome-extensions disable oshot@oshot`
   from a terminal with a delay, for example `sleep 3; ...`): the freeze
   disappears and the editor process exits.
6. Corrupt the settings file: the editor and the extension use defaults and
   log the problem once.
7. Search the code for `TODO`, `FIXME`, leftover debug prints, unused
   procedures and files over 500 lines; fix or report each.

## Avoid

- Do not write settings from the editor; only the CLI writes the file.
- Do not add settings that are not in the table.
- Do not describe decisions or history in docs; describe how things work.

## Check

- `just fmt`, `just check`, `just test`: all pass.
- `oshot settings`, `oshot settings set width 10`,
  `oshot settings set width 7` (rejected), `oshot settings set hotkey
  "<Ctrl><Alt>p"` (the new hotkey works without logging out).
- The quality-pass results in the report.
