# Oshot build plan

Each milestone is one worker prompt: `prompt_m<N>.md`. Every prompt starts by
reading `COMMON.md` (shared rules and the report format). Run them in order;
each one builds on the code the previous ones left.

| # | Milestone | Result you can see |
| --- | --- | --- |
| M1 | Foundation and instant freeze | Hotkey freezes the screen instantly; Esc ends it |
| M2 | Handoff to the Odin editor | The freeze turns into Oshot's fullscreen windows with no visible swap |
| M3 | Editor core: select, copy, save | Drag a selection, Enter copies it, Ctrl+S saves a PNG |
| M4 | Shapes, toolbar, undo | Rectangle, ellipse, line, arrow, pen, marker; colors; undo/redo |
| M5 | Text and symbols | Text tool, numbered badges, symbols, selection size label |
| M6 | Blur and pixelate | Hide private parts of a screenshot |
| M7 | Settings and finish | All settings, live hotkey change, docs, release build |
| M8 | Other Linux compositors | Sway, Hyprland, KWin, Niri without the extension |
| M9 | Windows backend | The same editor on Windows |
| UI1 | Editor UI redesign | Compact toolbar, color wheel, wheel sizing, badge pointers, multi-select, layers window |

## Before M1

- `git init` in this folder, and commit the docs that exist now.
- Have the tools opaste uses: Odin `dev-2026-12+` at `/usr/local/Odin`,
  `just`, Node.js with npm, `lefthook`, `odinfmt`.

## Testing the extension

GNOME Shell on Wayland loads extension code only at login. After every change
to the extension: run `just install` (from M1 on), then `oshot gnome setup`,
then log out and back in. Watch extension logs with:

```bash
journalctl --user -f -o cat /usr/bin/gnome-shell | grep oshot
```

If the extension breaks the session, switch to a text console (Ctrl+Alt+F3),
log in and run `gnome-extensions disable oshot@oshot`.

## After each milestone

The worker commits each finished target itself (see `COMMON.md` section 7).

1. Read the worker report. Check `Status`, `Commits`, `Checks` and
   `Differences`.
2. Run `just check` and `just test` yourself, and do the manual check.
3. If something is off, give the report back to the worker with what to fix;
   the fix comes as new commits.

M4 to M9 prompts rely on the contracts M1 to M3 create. If a worker reports
that the code differs from its prompt, fix the prompt or the code before going
on.
