# Architecture — Oshot

Oshot is a screenshot and annotation tool for GNOME on Wayland, written in Odin.
You press a key, the screen freezes at once, and you select an area, draw, write
and add symbols on it, then copy or save the result.

Oshot is a separate tool from opaste (`../clipboard-manager`). It copies code
from opaste where that helps, but it does not depend on opaste.

## 1. Goals

- **Instant freeze.** The frozen screen must appear within about one frame of
  the key press. This matters more than anything else.
- **Smooth drawing.** No visible lag while dragging shapes at 4K and 120 Hz.
- **Cross-platform from day one.** Linux first, Windows later. The core
  (annotations, tools, drawing, export) knows nothing about the OS.
- **No distro assumptions.** Works on any Linux distro running a Wayland
  session. Use only libraries every desktop distro ships, loaded at run time;
  never rely on distro packages, paths or package managers.
- **Wayland only on Linux.** No X11 code. GNOME first; other compositors later.
- **Zero idle cost on Linux.** No Oshot process runs between screenshots.
- **Hotkey is a setting.** No key is hard-coded.

## 2. The trick

A compositor never really freezes the screen. Oshot takes a still image and
shows it fullscreen above everything, so the screen looks frozen. On GNOME the
Shell itself shows that image first, because only the Shell can do it in one
frame. The Odin editor then takes over without the user seeing the swap.

## 3. Design: the Shell freezes, then hands off to Odin

```text
 hotkey (grabbed INSIDE the extension, so no process start)
      │
      ▼
┌──────────────────────── GNOME Shell (Oshot extension) ─────────────────────────┐
│ ① screenshot_stage_to_content(): the screen as a GPU texture                  │
│ ② show it as a frozen actor over all monitors + modal grab  ◀── USER SEES IT  │
│ ③ start `oshot edit` and write the capture to its stdin ───────┐              │
│ ⑥ every editor window drew its first frame → remove the actor   │              │
└─────────────────────────────────────────────────────────────────┼──────────────┘
                                                                   │ stdin pipe
                                                                   ▼
                                          ┌─────────────────────────────────────┐
                                          │ ④ oshot edit (Odin) reads the pixels │
                                          │ ⑤ one fullscreen window per monitor, │
                                          │   the SAME pixels, under the actor   │
                                          └─────────────────────────────────────┘
```

Stacking order during the handoff:

```text
   top     ┌──────────────────────────────┐  frozen actor (Shell)   ← removed at ⑥
           ├──────────────────────────────┤  oshot fullscreen windows (identical image)
           ├──────────────────────────────┤  normal app windows
   bottom  └──────────────────────────────┘
```

### Handoff rules

- The editor windows open with no animation. The extension skips the map
  effect for windows of the `oshot` process, as opaste does with
  `_shouldAnimateActor`.
- The frozen actor holds the modal grab until every editor window has drawn
  its first frame. Input that arrives before that is dropped; Esc cancels.
- Each editor window shows exactly the same pixels at exactly the same place,
  so the swap is invisible. One fullscreen window per monitor, each showing
  its slice of the capture.
- The mouse pointer is not part of the capture. The compositor keeps drawing
  the real pointer; the editor sets a crosshair shape.
- If the editor does not show all its windows within 3 seconds, the extension
  removes the frozen actor, ends the editor process and logs the failure, so
  the desktop can never stay locked.

## 4. Processes

There is no background Oshot process on Linux. Oshot does nothing between
screenshots, so nothing runs.

- **Extension** (TypeScript built to GJS, runs inside GNOME Shell): grabs the
  hotkey, captures, shows the frozen actor, starts `oshot edit`, writes the
  capture to its stdin, removes the actor at handoff. It never touches pixel
  data in JavaScript; it only passes GNOME's buffers along.
- **`oshot edit`**: reads the capture, opens the fullscreen windows, runs the
  editor, copies or saves. After a copy it keeps running only to serve the
  clipboard, and exits when another app takes the clipboard.
- **CLI**: `oshot gnome setup` and `oshot gnome remove` install, enable and
  remove the extension. `oshot version` prints the version.

### Capture stream (extension → `oshot edit` stdin)

All integers are little-endian.

| Field | Type | Meaning |
| --- | --- | --- |
| magic | 4 bytes | `OSHT` |
| version | u32 | `1` |
| width, height | u32, u32 | Capture size in pixels |
| stride | u32 | Bytes per row (≥ width × 4) |
| scale | f32 | Capture pixels per logical pixel |
| monitor_count | u32 | 1–16 |
| monitors | monitor_count × 20 bytes | Per monitor: x, y, width, height (i32, logical, stage coordinates), primary (u32, 0 or 1) |
| pixel_bytes | u32 | `(height − 1) × stride + width × 4` |
| pixels | pixel_bytes | RGBA, 8 bits per channel, rows top to bottom |

The pixels come from the `GdkPixbuf` that `Shell.Screenshot.composite_to_stream`
returns, so the last row has no padding.

### Monitors and scale

The capture covers the whole stage. A monitor's slice in capture pixels is its
logical rectangle multiplied by `scale`. Each editor window gets a buffer of
exactly that slice size and a `wp_viewporter` destination of the monitor's
logical size, so the compositor scales it exactly as it scaled the frozen
actor. Monitors are matched to `wl_output`s by the logical position that
`zxdg_output_v1` reports.

## 5. Editor rendering

CPU rendering into `wl_shm` buffers, as in opaste:

- Screenshot layer: drawn once.
- Finished annotations: flattened into a cached layer.
- Shape being drawn: redraw only the damaged rectangle, report it with
  `wl_surface.damage_buffer`, pace with frame callbacks, use two buffers.
- Blur and pixelate are computed once when the shape is finished.
- Annotations are kept as a list of shapes (arrow, rectangle, ellipse, line,
  freehand, text, marker, blur, pixelate, numbered badge, emoji/symbol) for
  undo, redo and editing. They are flattened only on copy or save.
- Annotation coordinates are in image pixels; scaling happens only on screen.

Switch to EGL only if shm with damage tracking stutters at 4K.

## 6. Platform split

Oshot has two halves. The **core** is the brain and the painter: it decides
what happens and produces the pixels. Each **OS backend** is the eyes, hands
and screen: it reports what the user did and shows the pixels the core made.

The core is written once and shared by every OS. Each backend is written
separately for its OS, using that OS's built-in features. Nothing is bundled to
make one OS look like another.

### What the core contains

| Part | What it does |
| --- | --- |
| Shapes | Data for each annotation: arrow, rectangle, ellipse, line, freehand, text, marker, blur, pixelate, numbered badge, emoji/symbol |
| Tools | What each tool does with a click or drag |
| Selection | The crop rectangle, its 8 resize handles, moving it, the size label |
| Editing | Selecting, moving, restyling and deleting existing shapes |
| Undo / redo | The history of changes |
| Rasterizer | Turns shapes into pixels: anti-aliased lines, arrowheads, fills, blur and pixelate math, placing text bitmaps |
| Toolbar | Button layout, active tool, color and stroke width, drawn into the same pixels |
| Layout math | Image ↔ screen coordinates, HiDPI scaling, per-monitor slices, damaged areas |
| Shortcuts | Logical keys (`R`, `Ctrl+Z`, `Enter`) to actions |
| Export | Flattens screenshot and shapes, crops, encodes PNG (pure Odin) |
| Settings | Settings data and its file format: hotkey, colors, save folder, default tool |

All of this is plain math and data. Most of Oshot's code lives here.

### What each backend provides

Capture, the frozen fullscreen view, input (pointer and keyboard), the global
hotkey, showing pixels, the clipboard, and text rasterizing. On Linux the editor
child process is the Linux backend; on Windows the editor is one process.

```text
            ┌─────────────────────── core (any OS) ───────────────────────┐
            │ shapes · tools · selection · undo · rasterizer · toolbar     │
            │ layout math · shortcuts · export · settings                  │
            └──────────────────────────────▲──────────────────────────────┘
                                           │ backends call the core
                 ┌─────────────────────────┼─────────────────────────┐
                 │                         │                         │
       ┌───────────────────┐     ┌───────────────────┐     ┌───────────────────┐
       │ Linux · GNOME     │     │ Linux · wlroots,  │     │ Windows (later)   │
       │ extension freeze  │     │ KWin, Niri…       │     │                   │
       │ + Wayland window  │     │ image-copy-capture│     │ capture + topmost │
       │                   │     │ + layer-shell     │     │ window, no helper │
       └───────────────────┘     └───────────────────┘     └───────────────────┘
```

### Isolation rules

- **The core never calls OS APIs.** No `foreign` imports, no Wayland, Win32,
  D-Bus, DirectWrite or fontconfig, and no `_linux.odin` / `_windows.odin`
  files in core packages.
- **The core may use Odin's portable standard library** (`core:os` for the
  settings file and saving the PNG, `core:time`, `core:mem`, and so on), since
  it already works the same on every OS.
- **Platform code lives only in backend packages**, one per OS (for example
  `platform/linux` and `platform/windows`).
- **The core never imports a backend.** Backends import the core and drive it.
- **Backends never share or call each other's code**, even when they do
  similar things.
- A new OS is added by writing one new backend, with no change to the core.

### Keeping the boundary free

The split must cost nothing at run time. What costs time is crossing the
boundary too often and copying data, not the call itself.

1. **Choose the backend at compile time.** Use file suffixes (`_linux.odin`,
   `_windows.odin`) or `#+build` tags in the backend packages and the entry
   point. A Linux build contains no Windows code. Never select the platform
   through a struct of procedure pointers.
2. **The backend owns the loop and calls the core.** The core never calls back.
   When the core needs something from the OS (today: text), it returns a
   request in its update result, and the backend answers on the next call.

   ```text
   backend loop:
     wait for OS events (epoll / message loop)
     translate them into core events (one array)
     result = core.update(&state, events, pixels)
     show only result.dirty on screen
     serve result.requests (for example: rasterize a text run)
   ```

3. **Cross the boundary with big pieces of work.** One `update` per batch of
   events, one screen update per frame, only the changed rectangle redrawn.
   Never call across the boundary per pixel, per line or per glyph.
4. **Never copy pixels.** The backend gives the core a slice over the OS's own
   screen buffer (`wl_shm` memory, a Windows DIB section), and the core draws
   straight into it. The captured screenshot is decoded once into its own
   buffer and never copied again.
5. **Text runs are drawn once and kept.** When a text shape changes, the core
   asks for that whole run; the backend draws it into a small bitmap with the
   OS text engine; the core keeps the bitmap and reuses it every frame until
   the text changes again.

### Built-in features per OS

| Need | Linux (Wayland) | Windows (later) |
| --- | --- | --- |
| Capture | GNOME extension (`Shell.Screenshot`); `ext-image-copy-capture-v1` elsewhere | Windows.Graphics.Capture or DXGI Desktop Duplication |
| Frozen view | Shell actor, then fullscreen `xdg_toplevel` | Topmost borderless window |
| Hotkey | Extension keybinding | `RegisterHotKey` |
| Input | Wayland seat + xkbcommon | Win32 messages |
| Present pixels | `wl_shm` buffers | GDI / DIB section or Direct2D |
| Text | fontconfig + HarfBuzz + FreeType (system) | DirectWrite |
| Clipboard | `wl_data_device`, child serves it | Win32 clipboard |
| PNG encode | In the core (pure Odin) | In the core (pure Odin) |

Windows is the easy case for the freeze: an app may open a topmost window and
register a global hotkey itself, so it needs no helper like the GNOME
extension.

Text is the part where the two backends differ the most. Each backend draws a
whole text run into a bitmap with its own system library, as in rule 5 above.

## 7. Code to copy from opaste

```text
 opaste                              oshot
 ├─ src/wayland/  (wire protocol) ──▶ src/platform/linux/wayland/  (as is)
 ├─ src/gui/      (window, input, ──▶ src/platform/linux/  (patterns and protocol
 │               buffers, selection)        constants; Oshot has one window per monitor)
 ├─ src/xkb/                      ──▶ src/platform/linux/xkb/
 ├─ src/text/     (fc+hb+ft)      ──▶ src/platform/linux/text/
 ├─ src/render/                   ──▶ src/raster/  (starting point only)
 ├─ src/app/gnome_linux.odin,     ──▶ src/platform/linux/  (extension install)
 │  gsettings_linux.odin
 ├─ gnome/        (build setup)   ──▶ gnome/
 ├─ justfile, lefthook.yml,       ──▶ repo root
 │  odinfmt.json, ols.json
 └─ ipc/, daemon, store/,        ──✗ not needed
    data_control, shortcut
```

## 8. Why the Shell shows the freeze

On GNOME, only GNOME Shell can show a captured screen within one frame:

- Apps cannot read the screen. The screenshot portal works, but it goes
  through D-Bus and a file on disk and asks the user for permission.
- Encoding a PNG in the Shell and decoding it in Odin takes too long at 4K to
  happen before anything appears on screen.
- Mutter has no layer-shell, so an app cannot place an overlay above
  everything on its own.

The Shell therefore shows the frozen image straight from a GPU texture, and the
slow steps happen behind it. Annotation still runs in Odin, outside the
compositor, so a bug in the editor cannot freeze the desktop.

On compositors with `ext-image-copy-capture-v1` and `zwlr-layer-shell-v1`, the
Odin backend captures raw pixels and shows the overlay itself, with no helper.

## 9. GNOME Shell APIs used

Checked against the GNOME Shell 51 source:

- `new Shell.Screenshot().screenshot_stage_to_content()` (promisified) returns
  `[content, scale, cursorContent, cursorPoint, cursorScale]`.
  `content.get_texture()` gives the texture.
- `Shell.Screenshot.composite_to_stream(texture, x, y, w, h, scale, cursorTexture,
  cursorX, cursorY, cursorScale, stream)` (promisified) returns a `GdkPixbuf`.
- Hotkey: `global.display.grab_accelerator(accel, flags)`,
  `Meta.external_binding_name_for_action(action)`,
  `Main.wm.allowKeybinding(name, modes)`, the `accelerator-activated` signal on
  `global.display`, and `global.display.ungrab_accelerator(action)`.
- Freeze: an `St.Widget` with the content, bound to `global.stage` with a
  `Clutter.BindConstraint`, grabbed with `Main.pushModal` / `Main.popModal`.
- Handoff: `global.display` `window-created`, `Meta.Window.get_pid()`,
  `Meta.WindowActor` `first-frame`.

