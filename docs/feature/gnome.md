# GNOME extension

The installed extension is a small GNOME Shell module that binds the hotkey and
hands the screen to the `oshot` editor. It holds no annotation logic.

## What it does

1. Grabs the hotkey (`hotkey` from the settings file) and, when pressed,
   captures the stage with `Shell.Screenshot`.
2. Shows the captured image as a frozen actor above the stage and stops input
   from reaching the windows under it. `Esc` during this state cancels.
3. Starts the `oshot edit` process, writes the capture (header plus image) to
   its standard input, and creates one fullscreen window per monitor.
4. Once the editor has drawn, removes the frozen actor and focuses the editor,
   then exits the session. The editor owns the screen from then on.

If the editor cannot start or exits early, the freeze is removed and the session
ends, so the desktop is usable again.

## The three-second rule

After the editor process starts, all of its windows must appear within three
seconds. If they do, the extension hands off even if a first frame has not
arrived yet. If they do not, the extension ends the session and removes the
freeze. This keeps a stuck editor from leaving the screen frozen.

## What it does not do

The extension does not draw annotations, keep a clipboard, or save files. The
editor process does all of that. The extension only freezes, captures, starts
the editor, and hands off.

## Logs

The extension logs to GNOME Shell's standard output, which the journal keeps.
Read the current boot's lines with:

```sh
journalctl --user -b --no-pager | grep 'oshot:'
```

Useful lines:

- `oshot: frozen in <n> ms` — the freeze was shown.
- `oshot: edit: shown in <n> ms` — the editor drew its windows (printed by the
  editor process).
- `oshot: handoff in <n> ms` — the freeze was removed and the editor focused.
- `oshot: session ended (<reason>) after <n> ms` — the session closed; the
  reason names what ended it (`cancelled`, `handoff-timeout`, `editor-exited`,
  `capture-stream-failed`, and similar).
