# M4: Shapes, toolbar and undo

First read `.agents/prompts/COMMON.md` and follow it throughout. The design is
decided: build exactly what this prompt says.

## Goal

Add annotation to the editor: rectangle, ellipse, line, arrow, pen and marker,
with colors, stroke widths, a toolbar, moving and deleting shapes, and
undo/redo. Copy and save include the shapes. Drawing stays smooth at 4K.

Everything in this milestone is core code (`raster`, `editor`) except one
backend change in step 9.

## Contracts from M1–M3 you rely on

- `raster`: `Pixels`, `Rect`, `rect_*`, `copy_rect`, `fill_rect`, `dim_rect`,
  `stroke_rect`.
- `editor`: `State` (with `image`, `screens`, `ui_scale`, `selection`, `drag`,
  `pointer`, `cursor`, derived `border`, `handle_size`, `hit_radius`),
  `init`, `update(s, events) -> Update_Result` (`dirty`, `finish`, `cursor`),
  `render(s, target, origin, area)`, `export_png`, `save_png`,
  `surface_to_image`, `Event`, `Key_Press`, `Key`, `Finish`, `Cursor`,
  `Handle`.
- The Linux backend presents with per-buffer pending damage and calls
  `editor.init` once after reading the capture.

If any of these differ in the code, stop and report.

## Read

- `docs/ARCHITECTURE.md` section 5.
- `.agents/docs/ODIN_RULES.md` sections 1 and 8.
- opaste `src/render/shape.odin` (read-only): anti-aliased distance-based
  drawing you may use as a starting point.
- `docs/code/editor-core.md` and `docs/feature/editor.md` from M3.

## Files

Create:
- `src/raster/stroke.odin`, `src/raster/stroke_test.odin` — anti-aliased primitives
- `src/raster/blend.odin`, `src/raster/blend_test.odin` — premultiplied blending
- `src/editor/shapes.odin`, `src/editor/shapes_test.odin`
- `src/editor/history.odin`, `src/editor/history_test.odin`
- `src/editor/tools.odin`, `src/editor/tools_test.odin`
- `src/editor/toolbar.odin`, `src/editor/toolbar_test.odin`
- `src/editor/layer.odin`, `src/editor/layer_test.odin`

Change:
- `src/editor/types.odin`, `update.odin`, `render.odin`, `export.odin`,
  `selection.odin` and their tests.
- `src/platform/linux/input_linux.odin`, `edit_linux.odin` (step 9 only).
- `docs/code/editor-core.md`, `docs/feature/editor.md`.

Touch no other file.

## Steps

### 1. Blending (`src/raster/blend.odin`)

Layers use **premultiplied** 0xAARRGGBB. The capture is opaque.

```odin
// Returns color with every channel multiplied by its alpha.
premultiply :: proc "contextless" (color: u32) -> u32
// src over dst, both premultiplied; exact integer math with rounding.
over :: proc "contextless" (dst, src: u32) -> u32
// Blends premultiplied color at coverage (0..255) onto dst.
blend_coverage :: proc "contextless" (dst: u32, color: u32, coverage: u8) -> u32
// Composites a premultiplied layer onto dst over r (same coordinates in both).
composite_rect :: proc(dst: Pixels, layer: Pixels, r: Rect)
```

`composite_rect` skips pixels whose layer alpha is 0 without a branch per
channel. Tests: exact results for alpha 0, 255 and 128; `over` with
premultiplied inputs; `composite_rect` clipping.

### 2. Anti-aliased primitives (`src/raster/stroke.odin`)

Coverage comes from signed distance with a 1-pixel smooth edge
(`coverage = clamp(0.5 - distance, 0, 1)`). Every primitive writes
**coverage into a mask** (`[]u8` the size of the target, same stride), taking
the maximum with what is already there, inside its own bounding box only.
Then `blend_mask` blends the mask once. This keeps overlapping segments of one
stroke from doubling their alpha.

```odin
Mask :: struct {
	data:   []u8,
	width:  i32,
	height: i32,
	stride: i32,
}

// Returns the bounding box of the touched mask area grown by 1 for anti-aliasing.
mask_capsule  :: proc(m: Mask, a, b: [2]f32, radius: f32) -> Rect           // thick segment with round caps
mask_rect     :: proc(m: Mask, r: [4]f32, half_width: f32) -> Rect          // axis-aligned outline
mask_ellipse  :: proc(m: Mask, center, radii: [2]f32, half_width: f32) -> Rect // outline
mask_triangle :: proc(m: Mask, a, b, c: [2]f32) -> Rect                     // filled

// Blends color (premultiplied) by the mask over r into dst, then clears the mask in r.
blend_mask :: proc(dst: Pixels, m: Mask, r: Rect, color: u32)
```

- For the ellipse outline use the normalized distance approximation
  `d = (|p/r| - 1) * min(rx, ry)`, computed only for pixels in the bounding box;
  document the approximation in a one-line comment.
- Iterate only over the clipped bounding box; compute the row slice once per
  row; no allocation.
- Tests: a horizontal capsule has full coverage on its axis and zero two
  pixels outside; degenerate capsules (a == b) draw a dot; primitives fully
  outside the mask touch nothing; `blend_mask` clears exactly `r`.

### 3. Shapes (`src/editor/shapes.odin`)

```odin
Tool :: enum u8 { Select, Rectangle, Ellipse, Line, Arrow, Pen, Marker }

Style :: struct {
	color: u32,  // straight 0xAARRGGBB as the user picked it
	width: f32,  // capture pixels
}

Rect_Shape    :: struct { a, b: Point }
Ellipse_Shape :: struct { a, b: Point }          // bounding box corners
Line_Shape    :: struct { a, b: Point }
Arrow_Shape   :: struct { a, b: Point }          // head at b
Pen_Shape     :: struct { first, count: u32 }    // range in State.points
Marker_Shape  :: struct { first, count: u32 }

Shape_Kind :: union { Rect_Shape, Ellipse_Shape, Line_Shape, Arrow_Shape, Pen_Shape, Marker_Shape }

Shape :: struct {
	kind:   Shape_Kind,
	style:  Style,
	offset: Point,   // applied by moves; points stay as drawn
	alive:  bool,    // false after delete; undo sets it back
}

Shape_Id :: distinct u32 // index into State.shapes
```

- Shapes are **append-only** in `State.shapes: [dynamic]Shape`; their index
  never changes, so `Shape_Id` is a stable handle. Deleting sets
  `alive = false`. Drawing order is index order.
- Pen and marker points are appended to one flat `State.points: [dynamic]Point`.
- `shape_bounds(s, id) -> raster.Rect`: integer bounds including stroke width,
  arrowhead and 1 pixel of anti-aliasing.
- `shape_hit(s, id, p) -> bool`: distance from `p` to the stroke is at most
  `max(width / 2, hit_radius)`; for rectangles and ellipses only the outline
  counts.
- `draw_shape(s, id, dst: raster.Pixels, origin: [2]i32, clip: raster.Rect)`:
  draws into a premultiplied layer through the mask.
  - Rectangle and ellipse: outline of `width`.
  - Line: capsule.
  - Arrow: capsule from `a` to the base of the head, plus a filled triangle.
    Head length `max(4 × width, 12 × ui_scale)`, head half-width = half the
    head length. A shaft shorter than the head draws only the head.
  - Pen: one capsule per segment into the same mask, then one `blend_mask`.
  - Marker: like pen, width × 4, color alpha forced to `0x66`.

`State` gains, allocated with the allocator passed to `init` (the session
arena):

```odin
shapes:    [dynamic]Shape, // reserve 256
points:    [dynamic]Point, // reserve 8192
mask:      raster.Mask,    // image-sized, zeroed
layer:     raster.Pixels,  // image-sized, premultiplied, zeroed
tool:      Tool,
style:     Style,          // current color and width
selected:  Shape_Id,       // or NO_SHAPE
```

`init` gets an `allocator: runtime.Allocator` parameter and returns an
`Allocator_Error`. Update the backend call.

### 4. The annotation layer (`src/editor/layer.odin`)

The layer holds every alive shape, already drawn.

```odin
// Redraws the layer inside r: clears it, then draws every alive shape whose bounds touch r, in order.
rebuild_layer :: proc(s: ^State, r: raster.Rect)
```

- When a shape is finished, draw just that shape into the layer.
- When shapes move, are deleted, restyled, undone or redone: `rebuild_layer`
  over the union of the old and new bounds.
- `render` now: copy capture → `composite_rect(layer)` → draw the shape being
  dragged (not yet in the layer) directly → dim, selection, handles →
  toolbar. All within `area`.

### 5. Tools and drawing (`src/editor/tools.odin`)

- A drawing tool + left drag creates a live shape; release adds it to
  `shapes` (and `points`), draws it into the layer, records history, and
  selects nothing. A drag shorter than 2 pixels adds nothing.
- Shift while dragging: line and arrow snap to multiples of 45°; rectangle and
  ellipse become a square and a circle.
- Pen and marker add a point on each move that is at least 1 pixel from the
  last point.
- The dirty rect during a drag is the union of the live shape's previous and
  current bounds; never the whole image.
- **Select tool**: a press on an alive shape (topmost first, so iterate from
  the end) selects it and drags move it (changing `offset`); a press elsewhere
  keeps the M3 selection behavior. The selected shape shows a 1-pixel dashed
  bounding box (alternate 4 pixels on, 4 off) drawn in `render`.
  Delete or Backspace deletes the selected shape.
- Picking a color or width while a shape is selected restyles that shape
  (recorded in history) and also becomes the current style.

Keys (lower-case `Char`, no Ctrl): `v` Select, `r` Rectangle, `e` Ellipse,
`l` Line, `a` Arrow, `p` Pen, `m` Marker, `[` thinner, `]` thicker,
`1`–`8` palette colors. Ctrl+Z undo, Ctrl+Shift+Z and Ctrl+Y redo. Add
`Key.Delete` and `Key.Backspace` to `Key` and map them in the backend.

Palette, in order: `0xFFE53935` red (default), `0xFFFB8C00` orange,
`0xFFFDD835` yellow, `0xFF43A047` green, `0xFF1E88E5` blue, `0xFF8E24AA`
purple, `0xFF000000` black, `0xFFFFFFFF` white.
Widths in logical pixels: 2, 4 (default), 6, 10, 16; multiply by `ui_scale`.

### 6. History (`src/editor/history.odin`)

```odin
Edit :: union {
	Edit_Add,     // { id }
	Edit_Delete,  // { id }
	Edit_Move,    // { id, delta: Point }
	Edit_Style,   // { id, before, after: Style }
}
```

- `undo` and `redo` stacks are `[dynamic]Edit` in the session arena.
- A new edit clears the redo stack.
- Undo of `Add` sets `alive = false`; redo sets it back. Undo of `Delete`
  sets `alive = true`. `Move` subtracts or adds `delta`. `Style` swaps.
- A move is recorded once per drag (on release), not per motion event.
- Every undo or redo rebuilds the layer over the affected bounds and returns
  them as dirty.
- Tests: add, move, restyle, delete, then undo all four and redo all four,
  checking `alive`, `offset`, `style` and the dirty rects.

### 7. Toolbar (`src/editor/toolbar.odin`)

- Visible when a selection exists and no drag is active.
- Buttons, left to right: the 7 tools, a gap, the 8 colors, a gap, thinner,
  thicker, a gap, undo, redo, a gap, copy, save. Button size 32 logical
  pixels, gap 8, padding 6, all × `ui_scale`.
- Position: centered under the selection, 8 logical pixels below it. If it
  does not fit below inside the selection's screen, put it above; if neither
  fits, put it inside the selection's bottom edge. Clamp to the screen.
- Background: a dark rectangular panel `0xF0202124`; the active tool and
  the current color get a 2-pixel white outline.
- Icons are vector drawings with the stroke primitives in white, inside the
  button with padding: select (a dashed square), rectangle, ellipse, line,
  arrow, pen (a short wave of 3 segments), marker (a thick translucent bar),
  thinner and thicker (a short line in width 2 and 6), undo and redo (a
  polyline arrow pointing left and right), copy (two overlapping squares),
  save (a down arrow over a short line). Colors are filled squares.
- `toolbar_hit(s, p) -> (button: Button, ok: bool)`; a press on the toolbar
  never starts a drag. Copy and save buttons return the same `Finish` as
  Enter and Ctrl+S.
- The toolbar rect is part of the dirty rect whenever it appears, moves,
  disappears or changes its highlight.
- The pointer over the toolbar shows the default arrow: add `Cursor.Default`
  (cursor-shape value 1) and map it in the backend.

### 8. Export with shapes (`export.odin`)

`export_png` composites the layer over the capture for the exported rect into
the RGBA buffer (un-premultiply is not needed because the result is opaque).
UI elements (dim, border, handles, toolbar, selection box of a shape) are never
exported. Test: a red line in the layer appears in the PNG; the toolbar does
not.

### 9. Backend changes

- Pass the session arena allocator to `editor.init`; handle its error.
- Map xkb `Delete` and `BackSpace` keysyms to the new keys.
- Map `Cursor.Default` to cursor-shape value 1.

### 10. Docs

Update `docs/code/editor-core.md` (layer, mask, append-only shapes, history)
and `docs/feature/editor.md` (tools, keys, palette, toolbar).

## Avoid

- Do not blend each segment of a stroke separately: use the mask, then one
  blend.
- Do not rebuild the whole layer on every change; only the affected rect.
- Do not allocate per pointer event beyond appending to `points` (amortized
  in the reserved capacity).
- Do not store pointers to `shapes` elements; use `Shape_Id`.
- Do not remove shapes from the array; set `alive`.
- Do not draw the toolbar or UI into the layer.
- Do not compute `sqrt` per pixel when the squared distance is enough to
  reject the pixel; compute the distance only for pixels near the edge.
- Do not put any of this in the backend.

## Check

- `just fmt`, `just check`, `just test`: all pass.
- Manual:
  1. Select an area: the toolbar appears under it.
  2. Draw each shape with the mouse and with each key; Shift constrains.
  3. Change color and width from the toolbar and with keys.
  4. Select a shape with the Select tool, move it, delete it.
  5. Undo and redo everything step by step.
  6. Draw fast with the pen at 4K: no lag.
  7. Enter and paste: the shapes are there, the toolbar is not.
  8. A debug build reports no leaks.
