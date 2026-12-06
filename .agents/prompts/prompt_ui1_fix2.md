# UI1 fixes, round 2 — one source of truth for sizes, cheap live strokes

## Goal

Fix two problems found by testing on a real GNOME session. Both causes are
confirmed below; no investigation is needed beyond reading the named code.

## Read first

1. `AGENTS.md` and `docs/ARCHITECTURE.md`.
2. `.agents/prompts/COMMON.md` (commit rules and the §8 report format).
3. `.agents/prompts/prompt_ui1.md`, T3 (sizes) for context.

Never edit `docs/design/editor-ui/` or `feedback_m1-m7.md`.

## Step 0 — Commit the pending formatting

The working tree holds `odinfmt` output that was never committed, in 7
files under `src/`.

1. Run `git status`. If only formatting changes are present under `src/`,
   commit them as `style(editor): apply odinfmt`.
2. Leave `.agents/prompts/prompt_ui1_fix.md` and this file uncommitted.

## G1 — The live stroke and the finished shape use different widths

**Symptoms:**

- With Marker at 22 px, the stroke is thin while drawing and becomes fat
  on release.
- Switching from Pen at 22 px to Marker shows the Pen width while drawing,
  until the first wheel step.
- In general, a new tool does not take its own size until the wheel is
  used.

**Cause:** there are two sources of truth for width.

- `State.sizes[Size_Kind]` holds each tool's size. `commit_shape`
  (`src/editor/tools.odin`) uses it, so the finished shape is right.
- `State.style.width` is one shared width. These read it:
  - `live_shape` (`src/editor/render.odin`, `style = s.style`), so the live
    stroke and its live bounds use it.
  - `tool_size_px` falls back to it.
  - `apply_color` passes it to `restyle_picked`. As a result, changing the
    color of the picked shapes also overwrites each shape's width with this
    one value, which is a second bug.
- It is written only by:
  - `step_size` (`src/editor/sizes_step.odin`) — the last stepped kind,
    not the active tool;
  - picking a shape (`s.style = shape.style` in `update_pointer.odin` and
    `layers_panel.odin`);
  - `apply_style`;
  - settings.
- `set_tool` never updates it.

**Fix: remove the shared width.**

1. Replace `State.style: Style` with `State.color: u32`, the current
   color. Every reader of `s.style.color` reads `s.color`. Update the
   comment.
2. Every new or live shape takes its width from `s.sizes` through one proc:
   - Keep `tool_size_px(s, tool)`.
   - For a tool with no size kind (Select, Crop), it returns 0. Its callers
     never draw with that value.
   - `live_shape` builds its style as
     `Style{color = s.color, width = tool_size_px(s, s.drawing.kind)}`.
   - `commit_shape`, the badge, text and symbol creation all use the same
     path.
3. A wheel step during a drag changes `s.sizes[kind]`. The live stroke
   follows at once, and the finished shape gets the same width. Return the
   live bounds before and after as dirty.
4. Changing the color of picked shapes changes **only the color**. Each
   shape keeps its own width; record `Edit_Style` with only the color
   changed.
   - Recolor several shapes as one group, as today.
   - Rework `restyle_picked` and `apply_style` to take a color. Delete any
     path that copies a whole `Style` onto other shapes.
5. Picking a shape (canvas or layers panel) sets `s.color` from the shape.
   It does not touch any size.
6. Settings: `width` keeps seeding the stroke kinds' `sizes`, as it does
   now. Remove the line that sets the shared width.

**Tests:**

- Marker at 22: press, then move. The live shape's width equals the
  committed shape's width, which equals `22 * ui_scale`. Also check the
  live bounds against the committed bounds.
- Pen stepped to 22, then switch to Marker (default 20) and press and move.
  The live width is `20 * ui_scale`, with no wheel step in between.
- A wheel step during a Marker drag changes the live width and the
  committed width alike.
- Pick a Rect of width 4 and a Marker of width 20, then change the color.
  Both get the new color and keep widths 4 and 20. One undo restores both
  colors.
- Picking a shape changes `s.color`, and every `s.sizes` entry stays
  unchanged.

## G2 — Live pen and marker strokes repaint their whole bounds every move

**Symptom:** pen and marker drawing are not smooth, and get worse as the
stroke grows.

**Cause:**

- `append_point` (`src/editor/tools.odin`) returns
  `previous live bounds ∪ new live bounds` as dirty, which is the bounding
  box of the **whole** stroke.
- `render` then re-copies the capture, re-blits the layer and
  re-rasterizes every segment over that box, on every pointer move.
- A measured scribble at 1920×1080 dirties about 700 000 px per move, at
  about 5.5 ms per frame on a fast CPU. At a UI scale of 2 the area is 4×
  larger.

**Fix:** a stroke only grows, so only the new segment's pixels change.

1. `append_point` returns the bounds of the newly added segment only:
   - the capsule from the previous point to the new point, with the
     stroke's live radius;
   - grown by 2 px for anti-aliasing;
   - with the shape offset applied, exactly as `draw_polyline` maps
     points.
2. This is correct for the translucent Marker too, because `render` clips
   to the dirty rect, and `draw_polyline` builds one union mask before a
   single blend. Confirm both by reading the code. If either is not true,
   stop and report instead of changing the approach.
3. `draw_polyline` must not do per-pixel work for segments outside the
   clip. Each `mask_capsule` must clip to the mask before looping. Check
   `src/raster/stroke.odin`; if a segment fully outside the clip still
   costs per-pixel work, make it return early.
4. Keep the existing full-bounds dirty for:
   - the first point;
   - finishing, cancelling or dropping the stroke (`handoff_previous`);
   - a live width change from a wheel step (G1 step 3).

**Tests:**

- Over a 200-point scripted Marker drag, every move's dirty rect is at
  most the segment's capsule bounds plus 2 px on each side. Assert the
  exact rect for one move.
- Damage-equals-full test (reuse `expect_damage_matches_full` in
  `render_test.odin`):
  - a Pen stroke and a translucent Marker stroke that crosses itself;
  - a shape offset that is not zero;
  - after 50 moves, the incrementally rendered frame equals a full render,
    pixel for pixel.

## Order, checks and commits

Do Step 0, then G1, then G2:

| Step | Commit message |
| --- | --- |
| Step 0 | `style(editor): apply odinfmt` |
| G1 | `fix(editor): take every new shape's width from the tool size` |
| G2 | `perf(editor): repaint only the new segment of a live stroke` |

Rules for every step:

- Before each step, run `git log --oneline -10` and skip any step that
  already has a commit.
- After each step, run `just fmt`, `just check` and `just test`; all must
  pass. If `odinfmt` is missing, say so in the report.
- Follow `AGENTS.md`:
  - No per-frame allocation, and damage rects only.
  - Exhaustive switches.
  - Files of 300–500 lines (800 at most).
  - Docs describe and never decide.
- Update `docs/code/editor-core.md` where it describes `State.style`, sizes
  or live drawing.
- Never guess Odin `core:`/`vendor:` signatures; check
  `/usr/local/Odin/core/` and `/usr/local/Odin/vendor/`.
- Do not add dependencies. Never weaken vet flags or skip or delete tests.

## Manual check (for the user)

1. With Marker at 22, draw: the stroke is fat while drawing, and stays the
   same on release.
2. With Pen at 22, switch to Marker and draw at once: it uses Marker's own
   size.
3. Pick a thin rect and a fat marker stroke, then change the color: both
   widths stay the same.
4. Draw a long scribble: it stays smooth from start to end.

## Report

Reply with only the COMMON.md §8 worker report, for milestone `UI1-fix2`,
inside one fenced ```text block. It must state:

- the commit hash of each step;
- the results of `just fmt`, `just check` and `just test`;
- any deviation from this prompt, and why.
