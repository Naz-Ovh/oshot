# Handoff

The GNOME extension freezes the screen first, then starts `oshot edit` and hands
the frozen view over without the user seeing a change. This page describes that
sequence and the logs to read when it goes wrong.

## Sequence

1. The hotkey fires inside GNOME Shell.
2. The extension captures the stage as a GPU texture with
   `Shell.Screenshot.screenshot_stage_to_content()` and shows it as one
   `St.Widget` actor bound to the whole stage, with a modal grab. This is the
   frozen screen the user sees.
3. The extension reads `Main.layoutManager.monitors` and connects a `map`
   handler on `global.window_manager`.
4. It starts `oshot edit` from the path in `oshot-path`, with a stdin pipe, and
   records the process id.
5. It composites the texture to a `GdkPixbuf` with
   `Shell.Screenshot.composite_to_stream()`, builds the capture header, and
   writes the header followed by the pixels to the editor's stdin.
6. The editor reads the capture, opens one fullscreen window per monitor showing
   the same pixels, and draws the first frame on each.
7. Each editor window maps and reaches its `first-frame` signal. When every
   monitor's window has drawn, the extension removes the frozen actor, pops the
   modal grab, and activates the window under the pointer.
8. The editor stays in front. Esc closes it.

The capture that crosses the pipe is described in
[`docs/ARCHITECTURE.md`](../ARCHITECTURE.md), "Capture stream". The editor
matches each monitor's logical rectangle to a Wayland output by exact position
and size, and shows the monitor's slice scaled by `wp_viewport`.

## Timeout rule

The editor must draw all its windows within 3 seconds of the capture being sent.
If the timeout fires and every monitor's window is already mapped, the extension
hands off anyway and logs `oshot: handoff without first-frame`. If windows are
still missing, it ends the freeze and kills the editor. Ending a freeze always
releases the modal grab, so the desktop can never stay locked.

## Logs

Read the GNOME Shell log (for example `journalctl --user -b -o cat
/usr/bin/gnome-shell`) for these lines, all prefixed `oshot: `:

- `oshot: frozen in <ms> ms` — time from the hotkey to the frozen actor.
- `oshot: edit: shown in <ms> ms` — time from `oshot edit` start to every editor
  window's first frame (printed by the editor on stderr).
- `oshot: handoff in <ms> ms` — time from the hotkey to removing the frozen
  actor.
- `oshot: session ended (<reason>) after <ms> ms` — the freeze ended; the reason
  is `cancelled`, `handoff-timeout`, `editor-exited`, `write-failed`,
  `bad-pixbuf`, `capture-stream-failed`, `freeze-failed` or `disabled`.
