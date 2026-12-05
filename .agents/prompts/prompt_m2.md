# M2: Handoff from the frozen screen to the Odin editor

First read `.agents/prompts/COMMON.md` and follow it throughout. The design is
decided: build exactly what this prompt says.

## Goal

After the extension freezes the screen (M1), it starts `oshot edit` and writes
the capture to its stdin. `oshot edit` opens one fullscreen window per
monitor that shows exactly the same pixels, under the frozen actor. When every
window has drawn its first frame, the extension removes the frozen actor and
focuses the editor. The user sees no change at all. Esc closes the editor.

This milestone is about speed and an invisible swap. No drawing tools yet.

## Contracts from M1 you rely on

- `gnome/extension.ts` has the hotkey, `_freeze()`, `_endSession(reason)`, the
  session object `{actor, grab, timeout, started}` and logs prefixed `oshot: `.
- `src/main.odin` has `Command`, `parse_args`, `run`, usage text; Linux calls
  `run_platform(command)` in `src/main_linux.odin`.
- `src/platform/linux/` is `package platform_linux`; `gnome_setup` writes
  `oshot-path` into the extension directory.

If any of these differ in the code, stop and report.

## Read

- `docs/ARCHITECTURE.md` sections 3, 4 (with "Capture stream" and "Monitors and
  scale"), 5, 6 and 9.
- opaste, read-only, at `/mnt/Projects/project/personal/clipboard-manager`:
  - `src/wayland/` (all files and tests): you copy it.
  - `src/gui/window_linux.odin`, `lifecycle_linux.odin`, `buffers_linux.odin`,
    `dispatch_linux.odin`, `input_linux.odin`, `protocol_linux.odin`: the
    patterns for globals, roles, shm buffers, events and teardown.
  - `src/app/signalfd_linux.odin`.
  - `gnome/extension.ts`: `_enablePopupMotion` (the `InjectionManager`
    override of `_shouldAnimateActor`) and `_send` (async splice).

## Files

Create:
- `src/platform/linux/wayland/` — copy of opaste `src/wayland/` (all four files
  and both tests), unchanged except comments that say "opaste".
- `src/raster/pixels.odin`, `src/raster/pixels_test.odin`
- `src/raster/convert.odin`, `src/raster/convert_test.odin`
- `src/platform/linux/capture_linux.odin`, `src/platform/linux/capture_linux_test.odin`
- `src/platform/linux/protocol_linux.odin`
- `src/platform/linux/display_linux.odin`
- `src/platform/linux/screen_linux.odin`
- `src/platform/linux/edit_linux.odin`
- `src/platform/linux/signalfd_linux.odin`
- `docs/code/handoff.md`

Change:
- `src/main.odin`, `src/main_linux.odin`: add the `edit` command.
- `gnome/extension.ts`: start the editor, send the capture, hand off.

Touch no other file.

## Steps

### 1. Core: `raster` package (portable)

`src/raster/pixels.odin`, `package raster`:

```odin
// Pixels is a view of 32-bit 0xAARRGGBB pixels; stride is in pixels, not bytes.
Pixels :: struct {
	data:   []u32,
	width:  i32,
	height: i32,
	stride: i32,
}

// Rect is an integer rectangle; w <= 0 or h <= 0 means empty.
Rect :: struct {
	x, y, w, h: i32,
}

rect_empty     :: proc "contextless" (r: Rect) -> bool
rect_intersect :: proc "contextless" (a, b: Rect) -> Rect
rect_union     :: proc "contextless" (a, b: Rect) -> Rect   // empty + r = r
pixels_bounds  :: proc "contextless" (p: Pixels) -> Rect    // {0, 0, width, height}

// Returns the sub-view of p covered by r, clipped to p.
sub_pixels :: proc "contextless" (p: Pixels, r: Rect) -> Pixels

// Copies src_rect of src to (dst_x, dst_y) in dst, clipped to both; one mem.copy per row.
copy_rect :: proc(dst: Pixels, dst_x, dst_y: i32, src: Pixels, src_rect: Rect)
```

Use `i64` for every `y * stride + x` index calculation. `copy_rect` clips
first, then copies `w * 4` bytes per row with `mem.copy_non_overlapping`.

`src/raster/convert.odin`:

```odin
// Converts tightly packed or padded RGBA8 rows (as GdkPixbuf gives them) to 0xAARRGGBB in place.
// buf holds the rows as received; returns a Pixels view of width*height pixels with stride = width.
@(require_results)
rgba_rows_to_argb_in_place :: proc(buf: []u32, width, height, byte_stride: i32) -> (p: Pixels, ok: bool)
```

- `ok` is false when `width <= 0`, `height <= 0`, `byte_stride < width * 4`,
  `byte_stride % 4 != 0`, or `len(buf) * 4 < (height - 1) * byte_stride + width * 4`.
- Walk rows top to bottom and pixels left to right. Destination index
  `y * width + x` is never greater than the source index
  `y * (byte_stride / 4) + x`, so reading each source pixel before writing its
  destination is safe in place. Read the 4 bytes R, G, B, A of the source
  pixel and write `A << 24 | R << 16 | G << 8 | B`.
- Work on the bytes with `transmute([]u8)` of the slice; no allocation.

Tests (`*_test.odin`): rect helpers with empty, touching and overlapping
rects; `sub_pixels` and `copy_rect` clipping at every border and with
negative positions; conversion with stride equal to `width * 4`, with
padding, with a 1×1 image, with a too-short buffer, and a known pixel
`R=0x11 G=0x22 B=0x33 A=0xFF` → `0xFF112233`.

### 2. Capture stream reader (`capture_linux.odin`)

The format is in `docs/ARCHITECTURE.md`, "Capture stream". Implement:

```odin
MAX_MONITORS :: 16
MAX_SIDE :: 32768
MAX_PIXELS :: 268_435_455

Monitor :: struct {
	x, y, w, h: i32,   // logical, stage coordinates
	primary:    bool,
	slice:      raster.Rect, // in capture pixels, computed by decode
}

Capture_Header :: struct {
	width, height, byte_stride: i32,
	scale:                      f32,
	monitors:                   [MAX_MONITORS]Monitor,
	monitor_count:              int,
	pixel_bytes:                int,
}

Capture_Error :: enum u8 {
	None,
	Bad_Magic,
	Bad_Version,
	Bad_Size,
	Bad_Scale,
	Bad_Monitor,
	Bad_Length,
	Truncated,
}

// Decodes and validates the fixed part and the monitor table from bytes.
@(require_results)
decode_header :: proc(bytes: []u8) -> (h: Capture_Header, used: int, err: Capture_Error)

// Reads the header and pixels from fd and converts them; the buffer is allocated with allocator.
@(require_results)
read_capture :: proc(fd: linux.Fd, allocator: runtime.Allocator) -> (h: Capture_Header, image: raster.Pixels, err: Error)
```

Validation in `decode_header` (use `i64` math):
- magic `OSHT`, version 1;
- `1 <= width, height <= MAX_SIDE`, `width * height <= MAX_PIXELS`;
- `width * 4 <= byte_stride <= width * 4 + 256`, `byte_stride % 4 == 0`;
- `scale` is finite and `0.5 <= scale <= 8`;
- `1 <= monitor_count <= MAX_MONITORS`; each monitor has `w, h > 0`,
  `x, y >= 0`; at most one is primary;
- slice: `x0 = round(x * scale)`, `y0 = round(y * scale)`,
  `x1 = round((x + w) * scale)`, `y1 = round((y + h) * scale)`, then clamp
  `x1` to `width` and `y1` to `height`; the slice must be non-empty and at
  most 2 pixels short of the unclamped size on each side, otherwise
  `Bad_Monitor`;
- `pixel_bytes == (height - 1) * byte_stride + width * 4`, otherwise
  `Bad_Length`.

`read_capture`:
- Read the fixed part (28 bytes), then `monitor_count * 20` bytes, then the
  4-byte `pixel_bytes`, into a stack buffer of the maximum header size; call
  `decode_header` on it.
- Allocate `[]u32` of `(pixel_bytes + 3) / 4` elements with `allocator`; read
  exactly `pixel_bytes` bytes into it. `read_exact` loops over `linux.read`,
  retries on `EINTR`, and returns `Truncated` on a 0-byte read before the end.
- Call `raster.rgba_rows_to_argb_in_place`; on failure free the buffer and
  return `Bad_Length`.
- On any error, free what was allocated.

Tests (`capture_linux_test.odin`): `decode_header` with a valid one-monitor
header, two monitors side by side at scale 1.25, each validation failure,
and a header cut short. Build test headers byte by byte in the test.

### 3. Protocol constants (`protocol_linux.odin`)

Copy from opaste `src/gui/protocol_linux.odin` only what you use: `wl_callback`,
`wl_compositor`, `wl_region`, `wl_shm_pool`, `wl_shm`, `wl_buffer`,
`wl_surface`, `wl_seat`, `wl_pointer`, `wl_keyboard`, `xdg_wm_base`,
`xdg_surface`, `xdg_toplevel`, `wp_viewporter`, `wp_viewport`,
`wp_cursor_shape_manager_v1`, `wp_cursor_shape_device_v1`, `SHM_FORMAT_ARGB8888`.

Add, with the same comment style, after checking each value against the
protocol XML:

```text
wl_output                (bind version min(4, advertised))
  request release = 0 (since 3)
  events geometry = 0, mode = 1, done = 2, scale = 3, name = 4, description = 5
zxdg_output_manager_v1   (bind version min(3, advertised))
  requests destroy = 0, get_xdg_output = 1 (new_id, wl_output)
zxdg_output_v1
  request destroy = 0
  events logical_position = 0 (x, y), logical_size = 1 (w, h), done = 2, name = 3, description = 4
wp_cursor_shape_device_v1 shape crosshair = 8
KEY_ESC = 1   (Linux evdev code from linux/input-event-codes.h; wl_keyboard.key sends evdev codes)
```

### 4. Display and screens

`display_linux.odin` — one Wayland connection and its globals:

```odin
MAX_OUTPUTS :: 16

Output :: struct {
	name:       u32,      // registry global name
	wl_output:  u32,
	xdg_output: u32,
	x, y, w, h: i32,      // logical, from zxdg_output_v1
	have_pos:   bool,
	have_size:  bool,
}

Display :: struct {
	conn:                  wayland.Connection,
	registry:              u32,
	compositor:            u32,
	shm:                   u32,
	wm_base:               u32,
	seat:                  u32,
	viewporter:            u32,
	output_manager:        u32,
	cursor_manager:        u32,
	outputs:               [MAX_OUTPUTS]Output,
	output_count:          int,
	pointer, keyboard:     u32,
	cursor_device:         u32,
	seat_version:          u32,
}
```

- `display_open(d: ^Display, allocator) -> Error`: connect, get the registry,
  round-trip (`wayland.sync` + read until the callback is done, as opaste's
  `open` does), bind globals with the versions in opaste's `bind_global`
  (plus `wl_output` and `zxdg_output_manager_v1` as above). Every `wl_output`
  is kept, up to `MAX_OUTPUTS`. Then request `get_xdg_output` for each output
  and round-trip again so every output has its logical position and size.
- Missing `wl_compositor`, `wl_shm`, `xdg_wm_base`, `wp_viewporter` or
  `zxdg_output_manager_v1` is `Protocol_Missing`. Missing seat or cursor-shape
  manager is allowed (no input or no crosshair).
- `display_close(d)`: destroy every object you created (xdg outputs, outputs
  via `release` when version ≥ 3, cursor device, pointer and keyboard via
  `release` when seat version ≥ 3, seat, managers), flush, close the
  connection. Safe to call on a partly opened display.

`screen_linux.odin` — one fullscreen window per monitor:

```odin
Screen :: struct {
	monitor:          Monitor,      // from the capture header, with its slice
	output:           int,          // index into Display.outputs
	surface:          u32,
	xdg_surface:      u32,
	toplevel:         u32,
	viewport:         u32,
	frame_callback:   u32,
	configured:       bool,
	shown:            bool,
	// Two shm buffers of slice size, in one memfd pool, as in opaste buffers_linux.odin.
	pool:             u32,
	buffers:          [2]u32,
	busy:             [2]bool,
	memfd:            linux.Fd,
	memfd_open:       bool,
	mapping:          rawptr,
	mapping_bytes:    uint,
	buffer_pixels:    [2]raster.Pixels,
}
```

- Match monitors to outputs: a monitor matches the output whose logical
  `x, y, w, h` equal the monitor's exactly. Each output matches at most once.
  An unmatched monitor is an error (`No_Matching_Output`).
- `screen_open(d, s)`: create surface; `xdg_wm_base.get_xdg_surface`;
  `get_toplevel`; `set_title("Oshot")`; `set_app_id("oshot")`;
  `set_fullscreen(output.wl_output)`; `wp_viewporter.get_viewport`; an opaque
  region covering the slice size (create region, add, `set_opaque_region`,
  destroy region); commit with no buffer. Create the two buffers (slice width ×
  slice height, stride = width × 4, `ARGB8888`) with one memfd of twice the
  size, exactly like opaste `create_buffers`, and keep `buffer_pixels[i]` as
  views into the mapping.
- On `xdg_surface.configure`: `ack_configure(serial)`, set `configured`, and
  if not yet shown, present the first frame: `raster.copy_rect` the monitor's
  slice of the capture into buffer 0, `wp_viewport.set_destination(monitor.w,
  monitor.h)`, attach buffer 0, `damage_buffer(0, 0, w, h)`, request a frame
  callback, commit, mark buffer 0 busy and the screen shown.
- `xdg_toplevel.configure` sizes are logical; ignore them (the viewport sets
  the logical size). `xdg_toplevel.close` ends the editor.
- `wl_buffer.release` clears `busy`.
- `screen_close(s)`: destroy the frame callback is not needed (callbacks have
  no destroy request); destroy viewport, toplevel, xdg_surface, buffers, pool,
  surface; `munmap`; close the memfd. Safe on a partly opened screen.

### 5. `oshot edit` (`edit_linux.odin`)

```odin
// Runs the editor on a capture read from stdin; returns the process exit code.
edit :: proc() -> int
```

1. `started := time.tick_now()`.
2. Create a growing `vmem.Arena` for the session; all session memory
   (capture buffer, screens) comes from it. `defer vmem.arena_destroy`.
3. `read_capture(0, arena_allocator)`. On error print
   `oshot: edit: bad capture (<error>)` to stderr and return 3.
4. Block `SIGTERM` and `SIGINT` with `sigprocmask` and open a `signalfd` for
   them (copy opaste's helper into `signalfd_linux.odin`).
5. `display_open`, then match and `screen_open` every monitor. On error print
   `oshot: edit: <error>` and return 4. Every opened resource is closed on
   every return path (`defer` right after each open).
6. Event loop with `epoll` on the Wayland fd and the signalfd, timeout `-1`,
   `EINTR` retried (pattern 6). Flush the connection before each wait.
   Handle: registry events after start-up (ignore new globals),
   `xdg_wm_base.ping` → `pong`, configure events, buffer release, frame
   callback done, seat capabilities (get pointer and keyboard when present),
   `wl_pointer.enter` → set the crosshair through the cursor-shape device with
   the enter serial, `wl_keyboard.key` with `KEY_ESC` pressed → exit, the
   `keymap` event's fd must be closed (no xkb in M2), toplevel close → exit,
   a protocol error on `wl_display` → print it and return 5, signalfd readable
   → exit.
7. When every screen is shown for the first time, print
   `oshot: edit: shown in <ms> ms` (from `started`) to stderr once.
8. Exit returns 0 after closing screens and the display, in that order.

`src/main.odin`: add `Edit` to `Command`, `edit` to `parse_args`, and this
usage line: `  edit           open the editor on a capture from stdin (started by the GNOME extension)`.
`src/main_linux.odin`: `.Edit` returns `platform.edit()`.

### 6. Extension: start the editor and hand off

Add at module level:

```ts
Gio._promisify(Shell.Screenshot, "composite_to_stream");
// The editor must show all its windows within this time, or the freeze ends.
const HANDOFF_TIMEOUT_MS = 3_000;
```

Remove `FREEZE_TIMEOUT_MS` and its timeout from M1; the handoff timeout
replaces it.

**Editor path.** In `enable()`, read `this.path + "/oshot-path"` with
`load_contents_async` and keep the trimmed text. If it is missing, log
`oshot: oshot-path missing, run 'oshot gnome setup'` once; the hotkey then
only freezes and Esc ends it.

**No open animation.** Copy opaste's `InjectionManager` override of
`Main.wm._shouldAnimateActor` with one rule: return `false` for actors whose
window has `get_client_type() === Meta.WindowClientType.WAYLAND` and
`get_wm_class() === "oshot"`; otherwise call the original. Do not override
`ease`. Clear the injection in `disable()`.

**In `_freeze()`, right after the actor is shown and the grab is pushed:**

1. Read the monitors: `Main.layoutManager.monitors` (fields `x`, `y`,
   `width`, `height`) and `Main.layoutManager.primaryIndex`.
2. Connect the `map` handler of step 3 first, then start the editor:
   ```ts
   const launcher = new Gio.SubprocessLauncher({ flags: Gio.SubprocessFlags.STDIN_PIPE });
   launcher.setenv("WAYLAND_DISPLAY", GLib.getenv("WAYLAND_DISPLAY") ?? "wayland-0", true);
   const proc = launcher.spawnv([this._oshotPath, "edit"]);
   const pid = Number(proc.get_identifier());
   ```
   `proc.wait_async(session.cancel, cb)`: if the session is still waiting for
   the handoff when the process exits, end the session with reason
   `editor-exited` and log the exit status (`get_exit_status()` when
   `get_if_exited()`).
3. The `map` handler (connected before the editor starts): `global.window_manager` signal `map` (`(_wm, windowActor) => ...`):
   when `windowActor.get_meta_window()?.get_pid() === pid`, add the window to
   the session and connect that actor's `first-frame` signal. When the number
   of windows that reached `first-frame` equals the number of monitors, hand
   off.
4. Build the capture stream:
   ```ts
   const texture = content.get_texture();
   const png = Gio.MemoryOutputStream.new_resizable();
   const pixbuf = await Shell.Screenshot.composite_to_stream(
     texture, 0, 0, -1, -1, scale, null, 0, 0, 1, png);
   png.close(null);
   ```
   `scale` is the second value of `screenshot_stage_to_content()`; keep it from
   M1's call. Check `pixbuf.get_n_channels() === 4`,
   `pixbuf.get_bits_per_sample() === 8` and `pixbuf.get_has_alpha()`;
   otherwise end the session with reason `bad-pixbuf`.
   `const pixels = pixbuf.read_pixel_bytes();`
   Header with a `DataView` over a new `ArrayBuffer`, little-endian, in the
   exact field order of the "Capture stream" table: magic bytes `O S H T`,
   version 1, `get_width()`, `get_height()`, `get_rowstride()`, `scale` as
   `setFloat32`, monitor count, each monitor's `x, y, width, height` as
   `setInt32` and primary as `setUint32`, then `pixels.get_size()`.
5. Write it: `Gio.MemoryInputStream.new_from_bytes(new GLib.Bytes(header))`,
   `add_bytes(pixels)`, then `proc.get_stdin_pipe().splice_async(input,
   CLOSE_SOURCE | CLOSE_TARGET, GLib.PRIORITY_DEFAULT, session.cancel, cb)`
   and `splice_finish` in the callback. A failure ends the session with reason
   `write-failed`.
6. Start the handoff timeout (`HANDOFF_TIMEOUT_MS`). When it fires: if every
   monitor's window is mapped, hand off anyway and log
   `oshot: handoff without first-frame`; otherwise end the session with reason
   `handoff-timeout`.

**Hand off (`_handoff()`):** remove the timeout, disconnect the `map` handler
and the `first-frame` handlers, `Main.popModal(grab)`, `actor.destroy()`, then
activate the window on the monitor under the pointer:
`const monitor = global.display.get_current_monitor()`, pick the session
window with `get_monitor() === monitor` (else the first), and call
`window.activate(global.get_current_time())`. Log
`oshot: handoff in <ms> ms` from `started`. Clear the session, but keep
`proc.wait_async` running only to reap the process.

**End session** now also: cancels `session.cancel` (stops the splice and the
wait), disconnects the session's signal handlers, and sends `SIGTERM` to the
editor (`proc.send_signal(15)`) when it was started and the handoff did not
happen.

`docs/code/handoff.md`: the sequence from hotkey to handoff, the stream
format pointer to ARCHITECTURE, the timeout rule, and the logs to read.

## Avoid

- Do not copy pixels in JavaScript or build one big combined buffer: chain the
  header and the pixbuf bytes in one `MemoryInputStream`.
- Do not wait for the PNG stream to be used; it is closed and dropped. It
  exists only because `composite_to_stream` needs a stream.
- Do not pick monitors by index order: match by logical position and size.
- Do not use `wl_surface.set_buffer_scale` and the viewport together. Use only
  the viewport.
- Do not allocate a new buffer per frame. The two buffers live as long as the
  screen.
- Do not swap the copy direction in `rgba_rows_to_argb_in_place`, and do not
  allocate a second image buffer.
- Do not use `KEY_ESC` as a keysym. It is an evdev keycode; xkb comes in M3.
- Do not leave the keymap fd from `wl_keyboard.keymap` open.
- Do not call `popModal` twice. `_endSession` and `_handoff` are both
  idempotent and share one cleanup path.
- Do not kill the editor with `force_exit` (SIGKILL); use SIGTERM so it frees
  its resources.

## Check

- `just fmt`, `just check`, `just test`: all pass.
- Manual (needs a log-out and log-in after `just install && oshot gnome setup`):
  1. Press the hotkey: the screen freezes as in M1, then the editor takes over
     with no visible change: no flash, no shift, no blur, no animation. The
     top bar stays frozen too.
  2. The mouse pointer becomes a crosshair over every monitor.
  3. Esc closes the editor and the normal desktop is back.
  4. Logs show `oshot: frozen in`, `oshot: edit: shown in` and
     `oshot: handoff in`. Report all three numbers.
  5. With two monitors (or a fractional scale such as 125 %), repeat 1–3.
     Report what you tested.
  6. `ps` shows no `oshot` process after Esc.
- A debug build (`just build`, then set `oshot-path` to `build/oshot` by
  running `./build/oshot gnome setup`) prints no leak lines on exit.
