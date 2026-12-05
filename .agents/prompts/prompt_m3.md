# M3: Editor core — select, copy, save

First read `.agents/prompts/COMMON.md` and follow it throughout. The design is
decided: build exactly what this prompt says.

## Goal

Turn the frozen windows into a real editor with the core/backend split from
`docs/ARCHITECTURE.md` section 6:

- The user drags a selection on any monitor; it can be moved and resized with
  8 handles and the arrow keys. Outside the selection the screen is dimmed.
- Enter copies the selection as PNG to the clipboard and closes the windows;
  the process stays alive only to serve the clipboard.
- Ctrl+S saves the selection as a PNG file and closes.
- Esc cancels.
- Drawing is smooth: only changed rectangles are redrawn, frames follow the
  compositor's frame callbacks, nothing is allocated per frame.

All editor logic lives in the portable `editor` package. The Linux backend
only translates events, presents pixels and serves the clipboard.

## Contracts from M1–M2 you rely on

- `raster.Pixels`, `raster.Rect`, `rect_*`, `sub_pixels`, `copy_rect` in
  `src/raster/pixels.odin`.
- `src/platform/linux/`: `Display`, `Screen` (two shm buffers per monitor in
  `buffer_pixels[2]`, `busy[2]`, `frame_callback`), `read_capture`,
  `Capture_Header` with `monitors[i].slice`, `edit()` with an epoll loop and a
  signalfd, `KEY_ESC` handling.
- `settings` package with `Settings`, `parse`, `load`, `format`, `destroy`.

If any of these differ in the code, stop and report.

## Read

- `docs/ARCHITECTURE.md` sections 5 and 6.
- `.agents/docs/ODIN_PATTERNS.md` patterns 11, 14–16.
- opaste, read-only:
  - `src/xkb/` (both files): you copy it.
  - `src/gui/selection_linux.odin`: clipboard serving with non-blocking
    writes; you adapt it.
  - `src/gui/input_linux.odin`: keyboard repeat and keymap handling.
  - How opaste ignores `SIGPIPE`: `rg -n "SIGPIPE" src`.
- `/usr/local/Odin/core/image/png/png_save.odin` and
  `/usr/local/Odin/core/image/common.odin` (`Image`).
- `/usr/local/Odin/core/time/timezone/tzdate.odin` and
  `/usr/local/Odin/core/time/datetime/`.

## Files

Create:
- `src/raster/draw.odin`, `src/raster/draw_test.odin`
- `src/editor/types.odin` — State, events, results
- `src/editor/layout.odin`, `src/editor/layout_test.odin`
- `src/editor/selection.odin`, `src/editor/selection_test.odin`
- `src/editor/update.odin`, `src/editor/update_test.odin`
- `src/editor/render.odin`, `src/editor/render_test.odin`
- `src/editor/export.odin`, `src/editor/export_test.odin`
- `src/editor/save.odin`, `src/editor/save_test.odin`
- `src/platform/linux/xkb/` — copy of opaste `src/xkb/` (both files)
- `src/platform/linux/input_linux.odin`
- `src/platform/linux/present_linux.odin`
- `src/platform/linux/clipboard_linux.odin`
- `docs/code/editor-core.md`, `docs/feature/editor.md`

Change:
- `src/settings/settings.odin`, its test and `docs/code/settings.md`: add
  `save_dir`.
- `src/platform/linux/edit_linux.odin`, `display_linux.odin`,
  `screen_linux.odin`, `protocol_linux.odin`.

Touch no other file.

## Steps

### 1. Settings: `save_dir`

Add `save_dir: string` to `Settings`. Default: empty, meaning "the platform
default". Valid: empty, or an absolute path (starts with `/`) of at most 4096
bytes without `\n` or NUL. Invalid → `Settings_Error.Bad_Save_Dir`. `format`
writes it after `hotkey`:

```text

# Folder for saved screenshots. Empty means ~/Pictures/Screenshots.
save_dir =
```

Add tests for the new key.

### 2. Raster drawing (`src/raster/draw.odin`)

All procedures clip to the target, take `raster.Pixels`, allocate nothing, and
loop over rows with one computed row slice per row.

```odin
// Fills r with color (no blending).
fill_rect :: proc(dst: Pixels, r: Rect, color: u32)
// Darkens r: each channel c becomes c * (255 - amount) / 255; alpha stays 0xFF.
dim_rect :: proc(dst: Pixels, r: Rect, amount: u8)
// Draws the outline of r, thickness pixels wide, inside r.
stroke_rect :: proc(dst: Pixels, r: Rect, thickness: i32, color: u32)
```

`dim_rect` uses integer math with a precomputed 256-entry `u8` table built
once per call on the stack, not per pixel division. Tests: clipping on every
side, zero and negative sizes, thickness larger than the rect, exact pixel
values for `dim_rect` with amount 0, 128 and 255.

### 3. Editor types (`src/editor/types.odin`)

```odin
package editor

import "../raster"

MAX_SCREENS :: 16

// Pointer and drag positions are in capture pixels (f32 for sub-pixel input).
Point :: [2]f32

Pointer_Move   :: struct { pos: Point }
Pointer_Button :: struct { pos: Point, pressed: bool } // left button only
Key :: enum u8 { None, Escape, Enter, Left, Right, Up, Down, Char }
Key_Press :: struct {
	key:   Key,
	char:  rune,  // lower-case for Key.Char
	ctrl:  bool,
	shift: bool,
	alt:   bool,
}

Event :: union {
	Pointer_Move,
	Pointer_Button,
	Key_Press,
}

Finish :: enum u8 { None, Copy, Save, Cancel }

// Cursor names match the cursor-shape protocol; the backend maps them.
Cursor :: enum u8 { Crosshair, Move, Resize_NS, Resize_EW, Resize_NWSE, Resize_NESW }

Update_Result :: struct {
	dirty:  raster.Rect, // capture pixels; empty when nothing changed
	finish: Finish,
	cursor: Cursor,
}

Handle :: enum u8 { None, Inside, N, S, E, W, NE, NW, SE, SW }

Drag :: struct {
	active:    bool,
	handle:    Handle,        // None = creating a new selection
	start:     Point,
	start_sel: raster.Rect,
}

State :: struct {
	image:      raster.Pixels,           // the capture, read-only
	screens:    [MAX_SCREENS]raster.Rect, // monitor slices in capture pixels
	screen_count: int,
	ui_scale:   f32,                     // capture pixels per logical pixel
	selection:  raster.Rect,             // empty = none
	drag:       Drag,
	pointer:    Point,
	cursor:     Cursor,
}

// Prepares a state over image; screens are the monitor slices.
init :: proc(s: ^State, image: raster.Pixels, screens: []raster.Rect, ui_scale: f32)
```

UI sizes, derived once in `init` from `ui_scale` (round, minimum 1):
`border = 1 × ui_scale`, `handle_size = 8 × ui_scale`, `hit_radius = 10 × ui_scale`.
Store them in `State`.

### 4. Layout (`src/editor/layout.odin`)

```odin
// Maps a surface-local logical position on a screen to capture pixels.
surface_to_image :: proc "contextless" (slice: raster.Rect, logical_w, logical_h: i32, x, y: f32) -> Point
```

`image = slice.origin + (x, y) × (slice.size / logical size)`. Tests with
scale 1, 1.25 and 2, and with a second monitor offset to the right.

### 5. Selection logic (`src/editor/selection.odin`)

- `hit_test(s: ^State, p: Point) -> Handle`: handles first (corner and edge
  midpoints within `hit_radius`), then `Inside`, else `None`. No selection →
  `None`.
- `cursor_for(h: Handle) -> Cursor`.
- Dragging with handle `None` creates a selection from `drag.start` to the
  pointer, normalized (any direction works), clamped to the image.
- `Inside` moves the selection by the pointer delta, clamped so it stays
  fully inside the image.
- Edge and corner handles move only their edges; crossing the opposite edge
  flips it (normalize after each move). Clamp to the image.
- Release with a selection smaller than 2×2 pixels clears it.
- Arrow keys move the selection by 1 pixel, by 10 with Shift; clamped.
- With no selection, Enter or Ctrl+S use the whole screen under the pointer.

Every change computes the dirty rect as the union of the old and new
selection, each grown by `handle_size + border` on every side (the handles and
border draw outside the selection). Creating or clearing a selection dirties
the whole image (the dim changes everywhere).

Tests: creating in all four directions, moving and clamping at each image
edge, each handle including flipping, small release clearing, arrow keys,
and the dirty rects of each case.

### 6. Update (`src/editor/update.odin`)

```odin
// Applies a batch of events and reports what changed.
update :: proc(s: ^State, events: []Event) -> Update_Result
```

Key map: Escape → `Cancel`; Enter → `Copy`; Ctrl+S (`Char` with
`char == 's'` and `ctrl`) → `Save`; arrows as above. A finish ends the batch:
later events are ignored. The cursor follows `hit_test` while not dragging and
stays fixed during a drag. Tests drive `update` with event arrays.

### 7. Render (`src/editor/render.odin`)

```odin
DIM_AMOUNT :: 100        // out of 255
BORDER_COLOR :: 0xFFFFFFFF
HANDLE_COLOR :: 0xFFFFFFFF
HANDLE_EDGE  :: 0xFF000000

// Draws the editor view of area (capture pixels) into target, whose top-left is at origin in capture pixels.
render :: proc(s: ^State, target: raster.Pixels, origin: [2]i32, area: raster.Rect)
```

Order inside `area ∩ target`: copy the capture (`copy_rect`), dim everything
outside the selection (up to four `dim_rect` calls, never per pixel), stroke the
selection border outside the selection, draw the 8 handles (filled square with
a 1-pixel black edge). No selection: dim the whole area. Tests compare exact
pixels of a small image for: no selection, a selection, and an `area` that
cuts through a handle.

### 8. Export and save (`src/editor/export.odin`, `save.odin`)

```odin
// Encodes the selection (or rect) of the capture as PNG bytes in allocator.
@(require_results)
export_png :: proc(s: ^State, rect: raster.Rect, allocator := context.allocator) -> (png_bytes: []byte, err: Error)
```

- Build an `image.Image{width, height, channels = 4, depth = 8}` whose
  `pixels` buffer is allocated with `allocator` and freed before returning.
  Convert 0xAARRGGBB to R, G, B, A bytes row by row.
- `png.save_to_buffer(&out, &img, level = .Level_1)` into a
  `[dynamic]byte` created with `allocator`; return `out[:]`. Level 1 keeps
  copying fast; measure and report the time for a 3840×2160 export in a test
  (print it with `testing` logging, do not assert a time).
- `Save_Error :: enum u8 { None, Name_Taken, Empty_Rect }` (`Empty_Rect` when
  `rect` is empty after clipping to the image).
- `Error :: union #shared_nil { png.Error, runtime.Allocator_Error, os.Error, Save_Error }`.

```odin
// Writes png_bytes to dir/Screenshot_YYYY-MM-DD_HH-MM-SS.png in local time, atomically, never overwriting.
@(require_results)
save_png :: proc(dir: string, png_bytes: []byte, now: time.Time) -> (path: string, err: Error)
```

- Local time via `timezone.region_load("local")` and `datetime_to_tz`; free the
  region. If the region cannot load, use UTC and add `Z` before `.png`.
- If the name exists, try `_2`, `_3` … up to `_99`, then `Save_Error.Name_Taken`.
- Create `dir` with `os.make_directory_all` if missing.
- Write atomically (pattern 11): temp file in `dir`, then rename.
- `path` is allocated with `context.temp_allocator`.

Tests: export of a 3×2 image gives a PNG that `png.load_from_bytes` reads back
with identical pixels; save into a temp directory twice in the same second
gives two files; the tracking allocator shows no leaks.

### 9. Linux input (`input_linux.odin`)

- Copy opaste `src/xkb/` into `src/platform/linux/xkb/` (package `xkb`).
- `wl_keyboard.keymap`: load the keymap with `xkb.set_keymap_fd` (it closes or
  maps the fd as opaste does; check), `modifiers` → `xkb.update_mods`, `key`
  pressed → keysym → `editor.Key_Press`:
  `Escape`, `Return` and `KP_Enter` → `Enter`, arrows, printable runes →
  `Char` (lower-cased), with `ctrl`/`shift`/`alt` from xkb modifiers. Copy
  opaste's key-repeat timer (timerfd in epoll) so held arrow keys repeat.
- Remove the M2 `KEY_ESC` evdev check; xkb handles Escape now.
- `wl_pointer.enter` / `motion` give surface-local logical positions: convert
  with `editor.surface_to_image(screen.monitor.slice, screen.monitor.w,
  screen.monitor.h, x, y)` using the screen the pointer is on (track
  `pointer_surface` from `enter`/`leave`). `wl_pointer.button` with
  `BTN_LEFT = 0x110` → `Pointer_Button`. Fixed-point `wl_fixed` values are
  `value / 256.0`.
- Collect events into a fixed `small_array` of 256 per loop iteration; when it
  is full, run `update` and continue.
- Keep the last input serial (key or button press) for the clipboard.
- After `update`, if `result.cursor` changed, set it through the
  cursor-shape device (map each `Cursor` to the protocol enum: crosshair 8,
  move 13, ns_resize 27, ew_resize 26, nwse_resize 29, nesw_resize 28 — check
  each value in `cursor-shape-v1.xml`).

### 10. Presenting frames (`present_linux.odin`)

Per screen keep `pending: [2]raster.Rect` — damage each buffer still needs.

- After each `update` with a non-empty `dirty`: for every screen, intersect
  `dirty` with the screen's slice; if non-empty, union it into both
  `pending[0]` and `pending[1]`, and request a draw.
- Draw a screen only when it has no frame callback outstanding and a
  non-busy buffer `i` exists. Then: `editor.render(state,
  buffer_pixels[i], {slice.x, slice.y}, pending[i] in capture pixels)`,
  attach buffer `i`, `damage_buffer` with `pending[i]` moved into buffer
  coordinates, request a frame callback, commit, mark busy, clear `pending[i]`.
- The frame callback `done` clears the outstanding flag and draws again if
  `pending` of a free buffer is non-empty.
- Never redraw the whole screen unless the dirty rect covers it.

### 11. Finishing (`edit_linux.odin`, `clipboard_linux.odin`)

- **Cancel:** close screens, display, exit 0 (as M2).
- **Copy:**
  1. `rect` = selection, or the screen slice under the pointer when there is
     none.
  2. `export_png` with the process heap allocator (`context.allocator`), not
     the session arena.
  3. Bind `wl_data_device_manager` (version 3) in `display_open` if present;
     get the data device for the seat; create a data source; offer
     `image/png`; `set_selection(source, last_serial)`. Do this while the
     windows still have focus.
  4. Close all screens, then destroy the session arena: the capture and every
     editor buffer are freed now.
  5. Serve: `wl_data_source.send` → start a non-blocking write of the PNG
     bytes to the fd, registered in epoll, as opaste `start_outgoing` /
     `write_outgoing` do (up to 8 transfers at once). `cancelled` → stop.
     Destroy data offers the data device announces, as opaste does.
  6. Exit 0 when the source is cancelled, or on SIGTERM/SIGINT. Free the PNG
     bytes before exit.
  Ignore `SIGPIPE` the same way opaste does, so a reader that closes early
  gives `EPIPE` instead of killing the process.
- **Save:** `rect` as for Copy; `export_png`; resolve the folder (`save_dir`
  from settings, or `$HOME/Pictures/Screenshots` when empty); `save_png`;
  print `oshot: saved <n> bytes` to stderr; close and exit 0. On error print
  `oshot: save failed: <error>`, keep the editor open and do nothing else.
- Load settings at the start of `edit` from `settings_path`; on error print
  `oshot: settings: line <n>: <error>` and use the defaults.

### 12. Docs

- `docs/code/editor-core.md`: the `State`/`update`/`render` contract, the
  coordinate spaces (capture pixels vs surface logical), the two-buffer
  pending-damage scheme, and why the core never calls the backend.
- `docs/feature/editor.md`: what the user can do in the editor and every key
  (Esc, Enter, Ctrl+S, arrows, Shift+arrows), where saved files go, and that
  the clipboard copy stays available until something else is copied.

## Avoid

- Do not call `render` with the whole screen on each event; pass the pending
  damage.
- Do not draw into a buffer the compositor still holds (`busy`).
- Do not forget the second buffer's damage: a rect drawn into buffer 0 must
  also be redrawn in buffer 1 the next time buffer 1 is used.
- Do not put `_linux` files or OS calls in `editor` or `raster`.
- Do not allocate in `update` or `render`. Fixed arrays and the state only.
- Do not call `set_selection` after the windows are destroyed: the compositor
  ignores selections from clients without focus.
- Do not keep the capture in memory while serving the clipboard.
- Do not log file paths or image content. Sizes and timings are fine.
- Do not compare floats for equality in hit tests; use the radius.
- Do not let `dim_rect` and `stroke_rect` touch pixels outside the target.

## Check

- `just fmt`, `just check`, `just test`: all pass.
- Manual, after `just install`, `oshot gnome setup`, log out and in:
  1. Hotkey, drag a selection in each direction: dim outside, white border,
     8 handles, smooth at full speed. Cursor changes over handles.
  2. Move and resize with the mouse and the arrow keys; the selection stops at
     the screen edges.
  3. Enter, then paste into an image editor or a chat app: the exact area,
     sharp, right colors. The editor windows are gone; `ps` shows `oshot`
     still running; copy something else and `oshot` exits.
  4. Ctrl+S saves into `~/Pictures/Screenshots/` with the local time in the
     name. Twice within one second gives `_2`.
  5. Esc cancels; no `oshot` process remains.
  6. Two monitors: a selection can be made on either monitor.
  7. A debug build prints no leaks after Copy, Save and Cancel.
