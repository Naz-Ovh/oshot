# UI1 fixes — modifiers, blending, trails, size readout, icons, Crop tool

## Goal

Fix six problems found by testing UI1 on a real GNOME session. UI1 itself is
done (T1–T9 are committed). Every fix below names its cause, so no
investigation should be needed beyond confirming it.

## Read first

1. `AGENTS.md` and `docs/ARCHITECTURE.md`.
2. `.agents/prompts/COMMON.md` (commit rules and the §8 report format).
3. `.agents/prompts/prompt_ui1.md`, for context only.
4. `docs/design/editor-ui/data.js` (the `ICON` table). This is the
   reference for every toolbar icon.

Never edit `docs/design/editor-ui/` or `feedback_m1-m7.md`.

## F1 — Shift and Ctrl state from modifier events

**Symptom:** Shift-click does not toggle a shape in or out of the picks.
Shift does nothing during resize, end-point, tip and marquee drags. Ctrl
stays "held" after Ctrl+Z, so a layers-panel row click toggles the row
instead of picking only it.

**Cause:** `src/editor/update.odin` sets `s.shift_held` and `s.ctrl_held`
only from `Key_Press`. Pressing a modifier key on its own emits no event:

- `translate_key` in `src/platform/linux/input_linux.odin` returns false for
  keys with no text.
- `WL_KEYBOARD_EVENT_MODIFIERS` in `src/platform/linux/events_linux.odin`
  only updates xkb.

**Fix:**

1. Add a core event `Modifiers_Changed{shift, ctrl, alt: bool}` to the
   `Event` union in `src/editor/types.odin`, with a one-line comment. Keep
   every switch over `Event` exhaustive.
2. In the Linux backend:
   - On `WL_KEYBOARD_EVENT_MODIFIERS`, after `input_modifiers`, push
     `Modifiers_Changed` built from `xkb.modifiers(&inp.xkb)`, with the same
     mapping `translate_key` uses.
   - On `WL_KEYBOARD_EVENT_LEAVE`, push `Modifiers_Changed` with every field
     false.
   - Push it the same way key events are pushed; read how the handler
     returns events before changing it.
3. In the core, `Modifiers_Changed` sets `s.shift_held` and `s.ctrl_held`.
   Keep setting them from `Key_Press` too. If a transform, badge-tip or
   marquee drag is active, re-run that drag's update at `s.pointer`, so the
   aspect lock or 45° snap applies at once, and return its dirty rect.

**Tests.** Drive the state through events only; never assign `shift_held`
or `ctrl_held` in the new tests.

- Backend: a modifiers event with Shift depressed yields
  `Modifiers_Changed{shift = true}`, and keyboard leave yields all false.
- `Modifiers_Changed{shift = true}`, then a Select-tool click on a second
  shape, leaves both shapes picked.
- Ctrl+Z, then `Modifiers_Changed{}`, then a click on a layers-panel row,
  picks only that row.
- `Modifiers_Changed{shift = true}` during a corner resize keeps the aspect
  ratio.

## F2 — Translucent rect fills are written raw

**Symptom:** The toolbar separators are bright white bars instead of faint
lines. The size readout's bar track looks fully filled, so the bar never
shows the size.

**Cause:** `raster.fill_rect` (`src/raster/draw.odin`) copies the color
with no blending. Editor code passes translucent straight-alpha colors to
it, such as `TOOLBAR_SEP_COLOR = 0x1AFF_FFFF` and the readout track
`0x29FF_FFFF`. The target buffer is premultiplied (see
`raster.premultiply` and `raster.over` in `src/raster/blend.odin`), so a
raw `0x1AFF_FFFF` is an invalid premultiplied pixel and shows as bright
white.

**Fix:**

1. Add `blend_rect :: proc(dst: Pixels, r: Rect, color: u32)` to
   `src/raster/draw.odin`. It premultiplies `color` once and composites it
   over each pixel with `over`. When alpha is `0xFF` it does a plain fill;
   when alpha is 0 it does nothing. Add a one-line comment, and keep
   `fill_rect` as is.
2. Audit every `raster.fill_rect` call in `src/editor/` (about 20 calls in
   `toolbar_draw.odin`, `size_hud_draw.odin`, `text_ui.odin`,
   `layers_panel_draw.odin`, `layers_panel_chrome.odin`, `dashed.odin`,
   `effects.odin` and `render.odin`).
   - Every call whose color can have an alpha below `0xFF` must use
     `blend_rect`. Follow constants and parameters to their values; for
     `dashed.odin`, check the colors its callers pass.
   - Calls with a known opaque color stay on `fill_rect`.
3. Tests in `src/raster`:
   - `blend_rect` of `0x1AFF_FFFF` over opaque black gives the same pixel
     as `over(0xFF00_0000, premultiply(0x1AFF_FFFF))`.
   - Alpha `0xFF` overwrites.
   - Alpha 0 leaves the pixel unchanged.
   - The rect is clipped to the buffer.

## F3 — The brush ring leaves a trail

**Symptom:** After a wheel size change, moving the pointer, without
drawing, leaves broken arc fragments along its path. The screenshot shows
this with the Marker tool. The fragments are the edges of the brush-size
ring.

**Cause:**

- `draw_pointer_ring` (`src/editor/size_hud_draw.odin`) strokes two circles
  whose outer edge, including anti-aliasing, reaches past
  `pointer_ring_rect`. The dark stroke is `2 * scale` wide, centered on
  `radius - 0.5`.
- `update` in `src/editor/update.odin` dirties only
  `old_ring ∪ new_ring`, with no margin.
- `pointer_ring_rect` truncates with `i32(...)` while the circle is
  centered on the float pointer.

**Fix:**

- Make `pointer_ring_rect` the full painted extent of the ring, including
  both strokes and one pixel of anti-aliasing. Round its edges outward
  (floor the min, ceil the max).
- Make `draw_pointer_ring` derive its center and radii from the same
  numbers, so nothing is painted outside that rect.
- Dirty the ring with the same margin policy the other overlays use. See
  `overlay_margin` in `render.odin` and `grow_ui`; pick one and use it for
  both the old and the new rect.
- Check the other moving overlays for the same mistake: the transform box
  and handles, the marquee, the hover outline, and the size readout. Each
  one's dirty rect must cover everything its draw proc paints.

**Test.** Add a damage test helper if none exists. It renders a full frame
in state A, applies an update, redraws only the returned dirty rect, and
compares that with a full render of state B. They must match pixel for
pixel. Use it for:

- The ring moving by (7, 3) and by (0.5, 0.5).
- The ring disappearing when the readout timer fires.
- The transform box moving.

## F4 — The size readout does not repaint its preview or bar

**Symptom:** The number in the top-right readout updates on every wheel
step, but the preview dot and the bar stay as they were.

**Cause:** `update` dirties the readout only when `size_hud_rect` changes.
A new value keeps the same rect, so only the text runs repaint when their
`Text_Ready` arrives. The preview (`draw_hud_preview`) and the bar
(`draw_hud_bar`) are never redrawn.

**Fix:**

1. When `s.hud.changed` is true after the batch, dirty
   `grow_ui(s, size_hud_rect(s))` in full.
2. Make the preview show the size on every step:
   - For stroke kinds (Rect, Ellipse, Line, Arrow, Pen, Marker) and Badge,
     the dot diameter is `4 + 18 * size_slice_fraction(value, min, max)`
     logical px.
   - This way each wheel step visibly changes the dot across the whole
     range. The ring at the pointer shows the true size.
   - Text and Symbol keep the "Aa" preview. Blur and Pixelate keep the
     icon.
3. Draw the Marker preview dot at alpha `0xB3`, not `0x73`. At `0x73` it is
   barely visible on the dark pill.
4. With F2 done, the bar track is faint and the white fill shows the
   position. Confirm this; there is no other bar change.

**Tests:**

- After a wheel step, the dirty rect contains the full readout rect.
- The preview dot diameter differs between two adjacent rungs of every
  stroke kind.

## F5 — Toolbar icons differ from the prototype

Every icon must match `ICON` in `docs/design/editor-ui/data.js`:

- Same 20×20 coordinates and a 1.6 stroke.
- Round caps and joins.
- Elements with `opacity` drawn at that opacity.

These mismatches are confirmed:

1. **Ellipse:** drawn as a circle (`ico_ring` r 6.75). It must be an
   ellipse with rx 6.75 and ry 5.5, centered at (10, 10). Add an
   `ico_ellipse_ring` helper built on the raster ellipse stroke mask
   (`mask_ellipse`, with `blend_mask`), not on capsule segments.
2. **Undo and Redo:** `UNDO_POINTS` and `REDO_POINTS` stop after the fourth
   point, so the hook is cut off. Use the full paths:
   - Undo: `4,8 → 12,8 → 13.8,8.6 → 15.2,10 → 15.8,11.8 → 15.2,13.6 → 13.8,15 → 12,15.6 → 9,15.6`
   - Redo: `16,8 → 8,8 → 6.2,8.6 → 4.8,10 → 4.2,11.8 → 4.8,13.6 → 6.2,15 → 8,15.6 → 11,15.6`
3. **Separators:** fixed by F2. Confirm they render as 1×20 lines at 10 %
   white.

Then compare every remaining icon, point by point, with `data.js`: select,
rect, line, arrow, pen, marker, text, badge, symbols, blur, pixelate,
layers, copy, save, close, eye, eyeoff, trash, front, forward, backward,
back.

- Fix any coordinate, missing segment or wrong opacity.
- Translucent parts must use a real alpha through the blending path, not a
  bit-mask of the color. `color & 0x99FF_FFFF` is only correct when the
  base alpha is `0xFF`. Write a small helper that scales alpha, and use it
  everywhere.
- List every icon you changed in the report.

**Test:** render the Ellipse icon into a 20×20 buffer. The pixel at
(10, 4.5) is painted (top edge, ry 5.5), and the pixel at (3.25, 10) is
painted (left edge, rx 6.75). The pixel at (10, 3.25) is not painted.

## F6 — Crop tool

**Symptom:** The old crop mode is gone. Before UI1, the Select tool was the
crop tool: its icon was a dashed rectangle, and dragging inside the capture
selection moved it. UI1 turned Select into a shape pointer, so dragging
inside the selection starts a marquee, and the crop can only move by its
6 px border band.

**Fix:** add a separate **Crop** tool. Select stays the shape pointer.

- **Model:**
  - Add `.Crop` to `Tool`, keeping every switch exhaustive.
  - The settings name is `"crop"`: add it to `TOOL_NAMES`, `valid_tool`
    and `tool_from_name`.
  - `DEFAULT_TOOL` becomes `"crop"`, because a new capture starts by
    choosing the area.
- **Key:** `C` (plain, without Ctrl) selects Crop. Ctrl+C stays copy.
  While typing, `C` types a letter as usual.
- **Toolbar:**
  - Crop is the first button. The first group becomes `[crop select]`; the
    other groups are unchanged.
  - The toolbar grows to 20 buttons. Update `BUTTON_SEPARATORS_BEFORE`, the
    group-end table, the button enum, tooltips ("Crop · C") and the width
    and layout tests.
  - Derive the new width from the layout constants; do not hard-code it.
- **Icon** (20-box, 1.6 stroke, round caps), two L-shaped paths:
  - `6,2.5 → 6,14 → 17.5,14`
  - `2.5,6 → 14,6 → 14,17.5`
- **Behavior while Crop is active:**
  - Pressing a selection handle resizes the selection.
  - Pressing inside the selection moves the whole selection.
  - Pressing outside it, or anywhere when there is no selection, starts a
    new selection.
  - Shapes are never hit, hovered or picked, and the transform UI is not
    drawn.
  - Switching to Crop clears the picks, dirtying the old transform UI.
  - The wheel does nothing with Crop active: it has no size, like Select
    with nothing picked.
  - Arrow keys move the selection (1 px, or 10 px with Shift).
  - Right-click still opens the color wheel.
- **Behavior with the other tools is unchanged:** the border band still
  moves the selection, and pressing outside still starts a new one.
- **Docs:**
  - Add Crop to the toolbar, key and size tables in
    `docs/feature/editor.md`.
  - Add `"crop"` to the tool list in `docs/feature/settings.md`.

**Tests:**

- With Crop active:
  - A press and drag inside the selection moves it by the drag delta.
  - A drag on a handle resizes.
  - A drag outside makes a new selection.
  - A press on a shape does not pick it.
- `C` selects Crop; Ctrl+C still copies; `C` while typing inserts a "c".
- `tool = "crop"` parses, and an unknown name still falls back as before.
- The toolbar has 20 buttons, Crop is first, and the separators are in the
  right places.

## Order, checks and commits

Do F1 through F6 in order, with one commit per fix:

| Fix | Commit message |
| --- | --- |
| F1 | `fix(editor): track Shift and Ctrl from modifier events` |
| F2 | `fix(raster): blend translucent rect fills` |
| F3 | `fix(editor): keep the brush ring inside its damage rect` |
| F4 | `fix(editor): repaint the size readout on every change` |
| F5 | `fix(editor): match toolbar icons to the prototype` |
| F6 | `feat(editor): add the Crop tool` |

Rules for every fix:

- Before each fix, run `git log --oneline -10` and skip any fix that
  already has a commit.
- After each fix, run `just fmt`, `just check` and `just test`; all must
  pass.
- Follow `AGENTS.md`:
  - No per-frame allocation, and damage rects only.
  - Exhaustive switches, and no `foreign` code or OS APIs in core packages.
  - Files of 300–500 lines (800 at most).
  - Docs describe and never decide.
- Never guess Odin `core:`/`vendor:` signatures; check
  `/usr/local/Odin/core/` and `/usr/local/Odin/vendor/`.
- Do not add dependencies. Never weaken vet flags or skip or delete tests.
- If you run low on budget, commit the fix that is complete and passing,
  then report.

## Manual check (for the user; note it as not run if no session exists)

1. Scroll the wheel with Marker active, then move the pointer around: no
   trail is left.
2. Scroll up and down: the readout dot and bar change on every step.
3. The separators are faint, Ellipse is oval, and Undo and Redo have hooks.
4. Shift-click two shapes: both are picked. Shift-drag a corner: the ratio
   is kept.
5. Press `C`, then drag inside the capture: it moves. Drag outside: a new
   area is chosen.

## Report

Reply with only the COMMON.md §8 worker report, for milestone
`UI1-fix`, inside one fenced ```text block. It must state:

- each fix's commit hash;
- every icon changed under F5;
- the results of `just check` and `just test`;
- any deviation from this prompt, and why.
