# UI1: Editor UI redesign

First read `.agents/prompts/COMMON.md` and follow it throughout. The design is
decided: build exactly what this prompt says.

## Goal

Rebuild the editor's overlay UI to match the approved prototype in
`docs/design/editor-ui/`:

1. A compact toolbar (colors and widths leave it).
2. A right-click color wheel made of ring blocks.
3. Mouse-wheel sizing of the active tool with a size readout.
4. Badges that can point at something (Flameshot-style cone).
5. Multi-select with a transform box: move, resize, restack, hide, delete.
6. A layers side window, opened with Space.

## Read

- `AGENTS.md`, `docs/ARCHITECTURE.md`, `docs/feature/editor.md`,
  `docs/feature/settings.md`, `docs/code/editor-core.md`.
- The prototype, which is the visual and behavioral reference. Open
  `docs/design/editor-ui/index.html` in a browser if you can, and read its source:
  - `data.js`: every constant (ladder, tool sizes, palettes, wheel geometry,
    icons, timings). Its values are authoritative.
  - `widgets.js`: toolbar, tooltip, size readout, color wheel, layers panel.
  - `transform.js`: picking, transform box, marquee, restacking.
  - `app.js`: tools, badge cone, ring shade, keys, undo grouping.
  - `prototype.css`: colors, radii, spacing.
  
  Prototype-only parts: the yellow banner, the key help card, toasts, the
  fake desktop, and CSS `backdrop-filter` used to imitate blur/pixelate.
  Ignore them.
- All of `src/editor/`, `src/raster/`, and in `src/platform/linux/`:
  `events_linux.odin`, `input_linux.odin`, `edit_linux.odin`,
  `edit_finish_linux.odin`, `display_linux.odin` and `protocol_linux.odin`.

## What exists today (contracts you rely on)

If any of these differ in the code, stop and report.

- `editor.update(s, events) -> Update_Result{dirty, finish, cursor, text_requests}`
  and `editor.render(s, buffer, buffer_origin, area)`. The core is clock-free.
- `Event` union: `Pointer_Move`, `Pointer_Button{pos, pressed}` (left button
  only), `Key_Press`, `Text_Ready`.
- Shapes:
  - `State.shapes` is append-only; the index is the `Shape_Id`; `alive` marks
    deletes.
  - The draw order is the id order. `rebuild_layer`, `add_to_layer` and
    `export_png` walk `shapes` in order.
  - `Shape{kind: Shape_Kind, style: Style{color, width}, offset, alive}`.
  - Pen and marker points are a range in the flat `State.points`.
- One selected shape: `State.selected`. It is moved with
  `move_selected_shape`/`finish_shape_move`; `Edit_Move` records the move.
- History: `Edit` union `Edit_Add | Edit_Delete | Edit_Move | Edit_Style | Edit_Text`,
  with `push_edit`, `undo`, `redo` and `apply_edit`.
- Width:
  - `Style.width` is in capture pixels.
  - `WIDTHS = {2,4,6,10,16}` logical, chosen with `[`/`]`.
  - These map width to other sizes: `text_size_for`, `badge_radius`,
    `blur_radius`, `pixelate_block`.
- `PALETTE` (8 colors) and keys `1`–`8`. `badge_number_color` compares against
  `PALETTE`.
- `toolbar.odin`: the `Button` enum with `Color_0..7`, `Thinner` and
  `Thicker`; `toolbar_rect` places the toolbar below, above or inside the
  selection.
- `symbols.odin`: a 12-symbol panel above the toolbar. A symbol is placed as
  text.
- Linux backend:
  - The seat is bound at version `min(7, g.version)`.
  - `pointer_event` drops every button except `BTN_LEFT` and ignores axis
    events.
  - The epoll loop in `edit_linux.odin` uses `TAG_DISPLAY`, `TAG_SIGNAL` and
    `TAG_REPEAT` (a timerfd).
- Raster: `fill_rect`, `stroke_rect`, `mask_capsule`, `mask_rect`,
  `mask_ellipse`, `mask_ellipse_filled`, `mask_triangle`, `blend_mask`,
  `mask_clear`. There is no rounded rectangle and no ring sector.

`feedback_m1-m7.md` at the repo root is an untracked audit. Do not edit it,
act on it, or commit it.

## Units

Every size in this prompt is in logical pixels. Multiply by `ui_scale` for
capture pixels, as the current code does with `ui_size`. Colors are
`0xAARRGGBB`.

## Targets

Do them in this order. Commit each one (COMMON.md §7). Every target ends with
`just fmt`, `just check` and `just test` passing.

### T1 — Input: right/middle buttons, scroll, UI timers

Core (`src/editor/types.odin`):

```odin
Mouse_Button :: enum u8 { Left, Right, Middle }
Pointer_Button :: struct { pos: Point, pressed: bool, button: Mouse_Button } // zero value stays Left
Pointer_Scroll :: struct { pos: Point, steps: i32 } // whole wheel notches, positive = up (bigger)
Ui_Timer :: enum u8 { Hud, Tooltip }
Timer_Fired :: struct { timer: Ui_Timer }
Timer_Action :: enum u8 { Keep, Arm, Cancel }
Timer_Change :: struct { action: Timer_Action, ms: u32 }
// Update_Result gains: timers: [Ui_Timer]Timer_Change
// Event union gains Pointer_Scroll and Timer_Fired.
```

- Existing left-button behavior must not change.
- In this target, the core ignores `Right`/`Middle`, `Pointer_Scroll` and
  `Timer_Fired`. Later targets use them.

Linux backend:

- **Buttons:** map `BTN_LEFT` (0x110), `BTN_RIGHT` (0x111) and `BTN_MIDDLE`
  (0x112). Drop other buttons.
- **Scroll:**
  - Bind `wl_seat` at `min(8, version)`.
  - Handle the `wl_pointer` axis events: `axis`, `frame`, `axis_source`,
    `axis_stop`, `axis_discrete` (v5–7) and `axis_value120` (v8+). Take every
    opcode and argument from `wayland.xml`. Never guess.
  - Vertical axis only. Wayland reports scrolling down as a positive value, so
    negate it.
  - Steps come from `axis_value120` (accumulate; one step per 120). Without it,
    use `axis_discrete`. With neither (finger or continuous sources),
    accumulate the `axis` value and emit one step per 10.0 units.
  - Keep the remainder across events. Emit at most one `Pointer_Scroll` per
    `frame`, with the summed steps.
- **Timers:**
  - Create one timerfd per `Ui_Timer`, added to epoll with new tags
    (`TAG_HUD`, `TAG_TOOLTIP`).
  - After each `update`, apply `result.timers`: `Arm` sets a one-shot
    timeout; `Cancel` disarms.
  - When a timer fd is ready, read its 8 bytes (an unread timerfd spins
    epoll) and push `Timer_Fired`.
  - Disarm and close both timers on every exit path, including the clipboard
    serving path in `edit_finish_linux.odin`.

Tests:

- Core: zero-value `Pointer_Button` is Left; unknown events change nothing.
- Backend: pure helpers that convert axis values to steps, unit-tested in
  `*_linux_test.odin` the way the existing backend tests are.

### T2 — Raster primitives

In `src/raster/`, with tests (edges: zero size, clipping at image borders,
radius bigger than half the rect):

- `mask_round_rect(m, r: [4]f32, radius: f32) -> Rect`: filled, anti-aliased,
  using a signed-distance rounded box.
- `mask_round_rect_stroke(m, r, radius, thickness) -> Rect`.
- `mask_ring_sector(m, center: [2]f32, r0, r1, a0, a1: f32) -> Rect`: filled
  annular sector, anti-aliased on all four edges. Angles are in radians,
  clockwise in screen space (y down), and may wrap past 2π.

Use the existing `edge_coverage`/`mask_put` patterns. No allocation.

### T3 — Per-tool sizes, size ladder, mouse-wheel sizing, size readout

Replace the width-index model.

- **Ladder:**
  `SIZE_LADDER :: [?]f32{1,2,3,4,5,6,7,8,10,12,14,16,18,20,22,24,28,32,36,40,48,56,64,72,80,96}`.
- **Size kinds:** each tool has its own size, plus `Symbol` (a symbol armed
  from the panel). Add a `Size_Kind` enum, or index by `Tool` plus a
  `Symbol` entry: your choice, but keep it flat. Store logical values in
  `State` (`sizes: [Size_Kind]f32`).

| Kind | Min | Max | Default | Meaning of the size |
| --- | --- | --- | --- | --- |
| Rectangle, Ellipse | 1 | 32 | 4 | outline width |
| Line, Arrow, Pen | 1 | 32 | 4 | stroke width |
| Marker | 8 | 64 | 20 | highlight width |
| Text | 10 | 96 | 18 | font size |
| Badge | 16 | 64 | 28 | circle diameter |
| Symbol | 16 | 96 | 32 | glyph size |
| Blur | 2 | 32 | 10 | blur radius |
| Pixelate | 4 | 40 | 12 | block size |

- **Stored size:** `Shape.style.width` stays the shape's size in capture
  pixels, with the meaning above.
- **Old mappings:**
  - Delete `text_size_for`, `badge_radius`, `blur_radius` and
    `pixelate_block`. Read the size directly.
  - Delete `WIDTHS`, `DEFAULT_WIDTH_INDEX`, `current_width_index` and
    `step_width`.
  - Arrow head length keeps its current formula, based on the stroke width.
- **Settings:** the settings `width` sets the starting size of Rectangle,
  Ellipse, Line, Arrow and Pen only. The settings file format does not change.
- **Stepping:** `size_step(value, steps, min, max) -> f32` moves `steps` rungs
  along the ladder slice `[min, max]`. A value between rungs snaps one rung in
  the step's direction on the first step. The result stays clamped. Port the
  prototype's `ladderStep` exactly.
- **What a wheel notch (`Pointer_Scroll`), `[` or `]` resizes, in this order:**
  1. The text being typed (its font size).
  2. The armed symbol's size.
  3. The picked shapes (T7; until then, the selected shape). Each steps on
     its own kind's slice. The first one's kind also updates that kind's
     tool size.
  4. Otherwise the active tool's size. Select with nothing picked does
     nothing.
- **Undo:**
  - Restyles go through `Edit_Style` (one group per tick until T7 adds
    groups).
  - Consecutive ticks while the readout is visible coalesce into one undo
    step. Update the top entry's `after` instead of pushing a new one.
  - Coalescing ends when the readout hides or any other edit is pushed.
- **Size readout ("HUD"):**
  - A pill, 32 high, radius 8, background `0xF7_18181B`, 1 px border
    `0x1A_FFFFFF`.
  - Contents, left to right, gap 8, padding 6 left and 10 right:
    1. The 16 px icon of the kind.
    2. A 24×24 preview:
       - Stroke kinds: a disc of `min(size, 22)` in the current color (45 %
         alpha for Marker).
       - Text and Symbol: "Aa" at `min(size, 22)` in the current color.
       - Blur and Pixelate: their icon.
    3. A muted label (`0xFF_A1A1AA`) with the meaning from the table, prefixed
       `"<n> shapes · "` when more than one shape is resized.
    4. The value `"<n> px"`, 12 px semibold white, right-aligned in 40.
    5. A 48×3 bar (track `0x29_FFFFFF`, fill white) showing the rung index
       within the slice.
    6. `"max"`/`"min"` (11 px, muted) when the step hit a limit.
  - Placement: the selection's top-right corner. It sits outside above,
    right-aligned, 8 px gap. When there is no room above, it goes inside
    top-right with an 8 px inset. If it would overlap the size label, it
    stacks one row away from it (see `placeHud` in `widgets.js`).
  - It hides `HUD_MS = 1200` ms after the last change, with no fade: arm
    `Ui_Timer.Hud` on each change and hide on `Timer_Fired{.Hud}`.
- **Pointer ring:**
  - Shown while the readout is visible, the target is the active tool (no
    shapes), the kind is a stroke kind (Rectangle, Ellipse, Line, Arrow, Pen,
    Marker), and the pointer is inside the selection.
  - A circle outline of diameter `size + 2` around the pointer: 1 px white
    with 1 px `0x99_000000` on both sides.
  - Dirty the old ring rect together with the new one on pointer moves.

Tests:

- Ladder stepping: reversible across slice edges, off-ladder snapping, clamping.
- Each kind's default and clamping.
- Coalescing: 3 ticks then one undo restores the original.
- The readout timer arms and hides on `Timer_Fired`.
- Readout placement fallbacks.
- Settings `width` only seeds stroke kinds.

### T4 — Toolbar redesign

- **Buttons, in groups left to right:**
  - Select
  - Rectangle, Ellipse, Line, Arrow, Pen, Marker
  - Text, Badge, Symbols
  - Blur, Pixelate
  - Style chip
  - Undo, Redo, Layers
  - Copy, Save, Close

  That is 19 buttons. The `Button` enum loses `Color_*`, `Thinner` and
  `Thicker`, and gains `Style`, `Layers` and `Close`. `Close` finishes with
  `.Cancel`.
- **Geometry:**
  - Container: padding 6, radius 12, background `0xF7_18181B`, 1 px border
    `0x1A_FFFFFF`.
  - Buttons: 32×32, radius 8, 2 apart within a group.
  - Between groups: 17 in total (2 + 6 + a 1×20 separator line `0x1A_FFFFFF`
    + 6 + 2).
  - Total width: `2 + 12 + 19·32 + 12·2 + 6·17 = 748`. Height: 46.
- **Placement:** keep `toolbar_rect`'s rules (below, above, inside bottom;
  clamped to the monitor slice). The toolbar is never placed under an open
  layers panel; its left edge is at least the panel's right edge + 8.
- **Icons:** 20×20 boxes centered in the button, stroke 1.6, drawn from the
  prototype's `ICON` table in `data.js`.
  - Build them only from capsules (lines and polylines), triangles, filled and
    stroked ellipses, and rects.
  - Curves are already polylines there. Small corner radii (rx ≤ 1.5) may be
    square.
  - Replace the old icon code; keep icon drawing in its own file.
- **States:**
  - Icon color: `0xFF_D4D4D8`.
  - Hover: background `0x14_FFFFFF`, icon white.
  - Active (current tool; Symbols while its panel is open or a symbol is
    armed; Layers while the panel is open): background `0x29_FFFFFF`, icon
    white.
  - Disabled (Undo or Redo with an empty stack): icon at 35 % alpha.
  - Track the hovered button from `Pointer_Move`; only the changed cells are
    dirty.
- **Style chip:** a disc in the current color, diameter
  `clamp(round(6 + size·0.5), 8, 20)`, where `size` is the current wheel
  target's size (4 when there is none). It has a 1.5 px ring `0x66_FFFFFF`.
  Pressing it opens the color wheel (T5) centered on the chip.
- **Tooltip:**
  - Shown 500 ms after the pointer settles on a button (`Ui_Timer.Tooltip`).
  - Content: the label plus a key chip, e.g. "Rectangle [R]",
    "Layers [Space]". Labels and keys are in `data.js` (`TOOLS`, `BUTTONS`).
  - 8 px above the button, or below when there is no room. Background
    `0xE6_000000`, radius 6, padding 4/8, 12 px text.
  - Hidden on leave, press, or any drag.
- **Size label:** restyle it to match: a pill with radius 6, background
  `0xF7_18181B`, 12 px text, padding 3/7. Its placement does not change.
- **Keys:** keep every existing key except `[`/`]`, which now step the size
  (T3). Add `S`, which toggles the symbols panel. Restyle the symbols panel
  with the same panel colors.

Tests: toolbar width at scales 1 and 2; hit-testing of the first, a middle and
the last button; Close cancels; the chip opens the wheel; the tooltip timer
arms and cancels.

### T5 — Color wheel

- **Palettes:** `WHEEL_OUTER` and `WHEEL_INNER` from `data.js`, 14 slots
  each. `PALETTE` keeps the keys `1`–`8` colors.
  - Outer slots 6 and 7 together are the custom color block.
  - Inner slots 6 and 7 are White and Black.
- **Geometry:** see `WG` in `data.js`. Center hole radius 36; inner ring
  36–72; outer ring 72–110.
  - Slot `i` spans the angles `[-90° + i·360/14, -90° + (i+1)·360/14]`,
    clockwise from 12 o'clock.
  - The backdrop is a disc of radius 115, color `0xFF_18181B`, with a 1 px
    `0x1A_FFFFFF` edge.
  - Blocks are `mask_ring_sector`s with a 2 px gap between them in the
    backdrop color.
- **Custom block:**
  - Outer slots 6–7 form one block, filled with a horizontal rainbow across
    the block's bounding box. Stops: `#FF3B30` at 0, `#FFCC00` at 0.2,
    `#34C759` at 0.4, `#00C7FF` at 0.6, `#5856D6` at 0.8, `#FF2D92` at 1.
  - A white "+" (12 long, 2 thick) is drawn over a 4-thick `0x73_000000`
    shadow at the block's center.
  - Picking it changes nothing; the label reads "Custom color · later". The
    custom picker itself is not part of this task.
- **States:**
  - Hovered block: drawn last, its outer radius +4, with a 2 px white
    outline.
  - Block of the current color: a dot of radius 3.5 at the block's center,
    `0xFF_18181B` on light colors (luminance > 0.5), white otherwise.
  - Center preview: a disc of radius 26 in the hovered color (else the
    current color), with a 1 px `0x80_FFFFFF` ring.
  - Label pill: 6 px below the disc, or above when there is no room. It reads
    `"Name · #HEX"`; a color that is not on the wheel shows
    `"Custom · #HEX"`.
- **Hit test:** distance `d` from the center:
  - `d < 36`: the center.
  - `d > 114`: nothing.
  - Otherwise the ring is inner if `d < 72`, else outer, and the slot is
    `floor(((atan2° + 90) mod 360) / (360/14))`.
- **Interaction:**
  - A right press anywhere opens the wheel centered on the pointer, clamped
    so the disc plus 8 stays on the monitor slice. A right press while it is
    open closes it.
  - If the pointer moves more than 6 with the right button held, releasing
    over a block picks it; releasing anywhere else closes with no change.
  - A right press and release without moving leaves the wheel open: a left
    click on a block picks it and closes, a left click elsewhere closes, and
    Esc closes.
  - While the wheel is open, the canvas, toolbar and panel get no input, and
    scroll is ignored.
- **Picking:** sets the current color and restyles the picked shapes (one
  undo step) or the text being typed.

Tests: the hit test at the center of every slot in both rings, the custom
block, the hole, outside; drag-release picking; click mode; Esc; clamping at
monitor edges; restyle undo.

### T6 — Badge pointer and ring

- **Shape:** `Badge_Shape` gains `tip: Point` and `has_tip: bool`. A badge's
  size is its diameter (T3).
- **Drawing it:**
  - Pressing places the next number centered at the pointer.
  - Dragging sets the tip to the pointer once the pointer is more than
    `radius + 4` from the center; Shift snaps to 45°.
  - Releasing finishes it as one `Edit_Add`.
- **The cone:** a triangle from the tip to the circle's two tangent points:
  `φ = atan2(tip − c)`, `θ = acos(r / |tip − c|)`,
  `t₁,₂ = c + r·(cos(φ ± θ), sin(φ ± θ))`.
- **Draw order:** cone, then circle, then ring, then number.
- **Ring:** `max(1.5, 0.07·size)` thick, inside the circle's edge, in the
  badge color with its HSL lightness moved by 0.18: darker when lightness ≥
  0.6, lighter otherwise (port `ringShade` from `app.js`).
- **Number color:** black when the fill's luminance is > 0.5, else white.
  This replaces the `PALETTE` comparison.
- **Bounds and hit:** bounds cover the circle and the tip. A hit is inside the
  circle (+ the hit radius), or within `size/4` of the segment from the
  center to the tip.

Tests: tangent points; the tip threshold; bounds; hit on the cone; ring shade
for red, light red, white, black and yellow (expected values are in the UI1
report section below); undo and redo of a badge with a tip.

### T7 — Draw order, hiding, multi-select, transform box

Model:

- `State.order: [dynamic]Shape_Id`, from bottom to top. New shapes are
  appended.
  - `rebuild_layer`, `add_to_layer` ordering, `export_png` and hit-testing
    (in reverse) all use `order`.
  - Deleted shapes stay in `order` with `alive = false`.
- `Shape.hidden: bool`. A hidden shape is not drawn, not hit, not exported,
  and is removed from the picked set when hidden.
- `Shape.seq: u16`, a per-kind counter set at creation, used for layer names.
- Replace `State.selected` with `State.picked: [dynamic]Shape_Id`. Allocate
  with the init allocator, and append only on user actions, never per frame.
- New edits:
  - `Edit_Reorder{id, from, to: u32}`: positions in `order`.
  - `Edit_Visibility{id, hidden}`.
  - `Edit_Geometry{id, before, after: Shape_Kind, before_offset, after_offset: Point, before_width, after_width: f32}`.
  - `Edit_Group{count: u32}`: a marker pushed after `count` member edits.
    `undo`/`redo` apply a group's members as one step (undo in reverse
    order) and return the union of their dirty rects.
- Multi-shape moves, deletes, restyles, restacks and resizes are groups.
- Pen and marker geometry changes append a new transformed point range to
  `State.points` and point the shape at it. The old range stays, so undo
  works (append-only, like `text_bytes`).

Behavior (match `transform.js`):

- After any shape is finished (drawn, badge released, symbol placed, or text
  ended with non-empty text), `picked` is that shape.
- **Transform UI:** shown while `picked` is not empty and nothing is being
  typed or drawn. Accent color is `0xFF_60A5FA`.
  - With more than one shape picked: a 1 px accent outline at 60 % around
    each one.
  - A union box: 1 px accent over a 3 px `0x73_000000` stroke.
  - 8 square handles, 8×8, white with a 1.5 px accent border.
  - A single Line or Arrow shows two round end-point handles (radius 5)
    instead.
  - A single badge with a tip also gets a round tip handle.
  - The handle hit size is 8.
- **Press priority on the canvas:**
  1. Transform handle.
  2. Selection handle.
  3. The selection's border band (6 wide, not on a handle), which moves the
     capture selection.
  4. Outside the selection, which starts a new selection.
  5. Armed symbol.
  6. The active tool.
- **Select tool:**
  - Pressing a shape picks it (Shift toggles it in or out), and dragging
    moves every picked shape.
  - Pressing empty space starts a marquee. The marquee is drawn with fill
    `0x14_60A5FA` and a dashed accent outline. It picks every visible shape
    whose bounds touch it; Shift keeps the earlier picks.
- **Drawing tools:** pressing anywhere that is not a handle clears the picks
  and draws.
- **Resize math:**
  - Map the picked shapes' geometry box (points without stroke padding) to
    the new box.
  - Handles sit on the visible box (geometry plus padding), and the padding
    stays constant, so the opposite edge does not move.
  - Minimum size 2. Shift on a corner keeps the aspect ratio. Side handles
    scale one axis. An axis of zero extent is never scaled.
  - Text, Badge and Symbol scale their size by `√(sx·sy)` (corners) or by
    `sx`/`sy` (sides), clamped to their range. Stroke widths, blur and
    pixelate sizes do not scale.
  - Blur and pixelate show their dashed outline while transforming and
    recompute their cache on release.
- **Keys:**
  - `Ctrl+A` picks every visible shape.
  - `Esc` clears the picks, after closing the wheel and the symbols panel.
  - `Delete`/`Backspace` delete the picked shapes.
  - Arrow keys move the picked shapes by 1, or 10 with Shift. With nothing
    picked they keep moving the selection.
  - `Ctrl+]`/`Ctrl+[` move forward/backward; with Shift, to front/back.
    Accept `}`/`{` as the shifted keys.
- **Restacking:**
  - Front and back keep the picked shapes' relative order.
  - Forward scans from the top, swapping each picked shape with the unpicked
    shape directly above it. Backward does the same from the bottom.
  - A restack that changes nothing pushes no edit.

Tests:

- Order-based rebuild and export.
- Hidden shapes are excluded from drawing, hit-testing and export.
- Each restack mode, including the no-op case.
- A group undo and redo restores every member exactly.
- Marquee picking.
- Shift-toggle.
- Resize anchoring: the opposite corner is unchanged.
- Shift aspect ratio.
- A pen resize keeps the old range for undo.
- End-point drags and tip drags.
- Delete and undo of three picked shapes.
- `Ctrl+A`.

### T8 — Layers side window

- **Opening and closing:**
  - `Space` toggles it, except while typing, when it types a space.
  - The Layers toolbar button, the header × and `Esc` (after the wheel,
    symbols panel and picks) close it.
- **Placement:** docked to the left edge of the monitor slice that holds the
  selection's top-left (the pointer's slice when there is no selection).
  - Full slice height, width 280.
  - Opaque `0xFF_18181B`, with a 1 px `0x1A_FFFFFF` right border.
  - It takes all pointer input inside its rect; the canvas sees none of it.
- **Sections, top to bottom (see `prototype.css` and `renderPanel`):**
  1. **Header**, 44 high: "Layers" (14 semibold), the shape count (muted),
     and a close button (24, radius 6).
  2. **Tool section**, padding 12/14:
     - The kind icon and a title: the tool name, "<Kind> (picked)",
       "<n> picked shapes", or "Select".
     - The meaning label, a 4 px slider track (fill white, 12 px knob), and
       `"<n> px"`. Dragging the slider snaps to the nearest rung and uses the
       same edits and coalescing as the wheel.
     - "Color", a 22-high swatch (radius 6), and the hex value. Pressing the
       swatch opens the wheel.
     - With nothing to size, only the color line shows.
  3. **Subheader:** "Layers  top first · drag to reorder".
  4. **List:** the topmost shape first. Rows are 32 high, radius 6. Each row
     has:
     - An eye button (24).
     - The kind icon (16).
     - The name, ellipsized.
     - A 10 px color dot.
     - The size, in logical px, muted.
     - A delete button, shown on hover or when the row is picked.

     Row states:
     - Picked rows: background `0x2E_60A5FA` and a 2 px accent bar on the
       left.
     - Hidden rows: content at 40 %.
     - Hovering a row draws a dashed accent outline around its shape on the
       canvas.
     - Empty list: "No annotations yet." / "Draw something, then reorder it
       here."
  5. **Footer**, 44 high: to front, forward, backward and to back (28 each),
     a spacer, then delete. Each is disabled with nothing picked or when it
     would change nothing.
- **Row interaction:**
  - Click picks one row; Shift- or Ctrl-click toggles a row.
  - Dragging 4 or more starts a reorder: a 2 px accent drop line shows
    between rows. Releasing moves the shape there with one `Edit_Reorder` and
    picks it.
  - The eye toggles hidden (`Edit_Visibility`).
  - Scroll over the list moves it by 32 per step, clamped. Scroll anywhere
    else changes the size.
- **Names:**
  - `"<Kind label> <seq>"`.
  - `Text “<first 18 chars, newlines as spaces, … when cut>”`, or "Text" if
    empty.
  - `"Badge <number>"`.
  - `"Symbol <glyph>"`.

  Names, counts, sizes and hex values are text runs requested through the
  existing `Text_Request` flow. Cache them per row; re-request only when the
  text changes. No allocation per frame.
- **Damage:** a row's hover or pick state dirties only that row. Scrolling
  dirties the list rect. Opening or closing dirties the panel rect and the
  toolbar's old and new rects.

Tests:

- Panel placement on two monitors.
- Hit-testing of rows, eye, delete and footer buttons.
- Drag reorder computes the right `from`/`to`.
- Scroll clamping.
- Space types a space while typing.
- Disabled states.
- Name formatting, including a long text and an empty one.

### T9 — Docs

Update `docs/feature/editor.md`:

- The toolbar groups.
- The color wheel.
- Mouse-wheel sizing and the size table.
- Badges with pointers.
- Multi-select and transforms.
- The layers window.
- The full key table.

Update `docs/code/editor-core.md`: the new events and timers, `order`,
`hidden`, `picked`, the new edits and groups, and the size kinds.

Update `docs/feature/settings.md`: `width` now seeds the stroke tools only.
Text no longer derives from it.

Docs describe; they record no decisions or history. Do not edit the prototype
files.

## Rules for this task

- **Overlays:**
  - Every overlay (toolbar, tooltip, readout, ring, wheel, panel, transform
    UI, marquee) is drawn into the target during `render`, after the layer
    composite.
  - Never draw overlays into the layer, and never export them.
  - Each overlay has a rect function. Showing, hiding or moving it dirties the
    old and new rects.
- **Allocation:** none per frame and none in pixel loops. Precompute label
  text runs once and cache them: the 28 wheel names and the hex label
  (re-request on change).
- **File size:** keep files at 300–500 lines. `toolbar.odin` is already 491,
  so split it.

  Suggested files:
  - `toolbar.odin` (layout, hit, press) and `toolbar_icons.odin`.
  - `color_wheel.odin` and `color_wheel_draw.odin`.
  - `size_hud.odin` and `sizes.odin`.
  - `transform.odin`, `picking.odin` and `order.odin`.
  - `layers_panel.odin` and `layers_panel_draw.odin`.
- **Switches:** every switch on `Shape_Kind`, `Edit`, `Button`, `Event` and
  `Size_Kind` stays exhaustive.
- **Settings:** do not change the settings file format or the GNOME extension.

## Manual check

If you can run the editor (`just run` or the installed hotkey on GNOME
Wayland), check every target's behavior against the prototype and describe
what you saw. If you cannot, write "manual: not run" and why.

## Ring shade values for tests

| Badge color | Ring color |
| --- | --- |
| #E53935 | #EF8986 |
| #B71C1C | #E44B4B |
| #E57373 | #D52828 |
| #1E88E5 | #70B4EF |
| #FDD835 | #D4AD02 |
| #FFFFFF | #D1D1D1 |
| #000000 | #2E2E2E |

Allow ±1 per channel for rounding.

## Report

Use the report format in COMMON.md §8, with `<milestone>` = `UI1`. Under
`Differences from the prompt`, list every place where the code made you
deviate.
