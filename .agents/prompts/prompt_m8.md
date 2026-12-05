# M8: Other Linux compositors

First read `.agents/prompts/COMMON.md` and follow it throughout. The design is
decided: build exactly what this prompt says.

## Goal

Run Oshot on Wayland compositors that offer screen capture and layer-shell to
normal clients (Sway, Hyprland, Niri, COSMIC and other wlroots-based ones),
without any extension. The user binds `oshot capture` to a key in their
compositor's config. The same editor runs on top.

## Contracts from M1–M7 you rely on

- `src/platform/linux/`: `Display` (globals, outputs with `zxdg_output_v1`
  logical rects), `Screen` (surface, two shm buffers, present path),
  `edit()` reading a capture from stdin, input, clipboard, text engine.
- `editor.init(s, image, screens, ui_scale, allocator, bitmap_allocator)` and
  the rest of the core.

If any of these differ in the code, stop and report.

## How it works

```text
key (compositor binding) → oshot capture
  1. connect, bind globals, read outputs
  2. capture every output into shm (raw pixels, no PNG)
  3. build one capture image + monitor slices (same shape as the GNOME stream)
  4. open one layer-shell overlay per output showing its slice → looks frozen
  5. run the same editor loop as `oshot edit`
```

## Files

Create:
- `src/platform/linux/capture_wl_linux.odin` — output capture
- `src/platform/linux/overlay_linux.odin` — layer-shell surfaces
- `docs/feature/other-compositors.md`

Change:
- `src/platform/linux/protocol_linux.odin`, `display_linux.odin`,
  `screen_linux.odin`, `edit_linux.odin`
- `src/main.odin`, `src/main_linux.odin` (the `capture` command and usage)
- `docs/ARCHITECTURE.md` section 6 table only if the code differs from it.

Touch no other file.

## Steps

1. **Command.** `oshot capture`: if `XDG_CURRENT_DESKTOP` contains `GNOME`,
   print `oshot: on GNOME the extension captures; press the hotkey instead`
   and exit 2.
2. **Capture protocols**, checked in this order, from their XML on
   gitlab.freedesktop.org (staging `ext-image-capture-source-v1`,
   `ext-image-copy-capture-v1`) and wlr-protocols
   (`wlr-screencopy-unstable-v1`):
   - `ext_output_image_capture_source_manager_v1` +
     `ext_image_copy_capture_manager_v1`: create a source per output, a
     session, wait for `buffer_size` and `shm_format` and `done`, create a
     frame, attach an shm buffer of a supported 32-bit format, `capture`,
     wait for `ready` (or `failed`).
   - Otherwise `zwlr_screencopy_manager_v1` version 3: `capture_output` with
     overlay_cursor 0, wait for `buffer` (format, size, stride), `copy` into
     an shm buffer, wait for `ready` (or `failed`).
   - Neither present: print `oshot: this compositor offers no screen capture
     to apps` and exit 3.
   - Capture all outputs concurrently (start every frame, then wait for all).
   - Handle `y_invert` (screencopy flags) and the transform of each output by
     reading the frame flags; flip rows when inverted.
   - Accept `ARGB8888` and `XRGB8888` (force alpha to 0xFF for X formats);
     any other format is an error naming the format code.
3. **Capture image.** Scale = the largest output scale (from
   `wl_output.scale` or the ratio of buffer size to logical size). The image
   covers the union of the outputs' logical rects × scale. Copy each output's
   pixels to its slice; when an output's own scale is lower, upscale it with
   bilinear filtering into its slice. Free every capture shm buffer
   immediately after copying.
4. **Overlay.** Bind `zwlr_layer_shell_v1` (version ≤ 4). Per output: a layer
   surface on that output, layer `overlay`, anchored to all four edges,
   exclusive zone `-1`, keyboard interactivity `exclusive`, namespace
   `oshot`. Present exactly like `Screen` does, with the viewport destination
   set from the layer surface's configure size. Missing layer-shell → exit 3
   with `oshot: this compositor has no layer-shell`.
5. **Editor.** Reuse the `edit` loop: factor the part after "capture is read"
   into one procedure that both `edit` and `capture` call, with the screens
   created by either the toplevel path or the layer-shell path. Do not
   duplicate the loop.
6. **Docs.** `docs/feature/other-compositors.md`: supported compositors and
   protocols, how to bind the key in Sway (`bindsym $mod+Shift+s exec oshot
   capture`), Hyprland and Niri, and that KWin is not supported because it
   offers neither protocol to apps.

## Avoid

- Do not use the GNOME path's PNG or stdin stream here: capture straight into
  shm.
- Do not include the cursor in the capture.
- Do not keep capture buffers after the image is built.
- Do not duplicate the editor loop or the present code.
- Do not hard-code output order; use logical positions.

## Check

- `just fmt`, `just check`, `just test` (add tests for the image assembly
  with mixed scales and an inverted output).
- Manual on Sway or Hyprland (nested is fine, for example `sway` inside a
  window): bind the key, capture, draw, copy, paste. Report the compositor,
  version and protocol used. If you have none available, say so; do not
  claim a manual test you did not run.
