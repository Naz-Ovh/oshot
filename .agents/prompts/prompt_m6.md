# M6: Blur and pixelate

First read `.agents/prompts/COMMON.md` and follow it throughout. The design is
decided: build exactly what this prompt says.

## Goal

Two tools that hide private parts of a screenshot: blur and pixelate. The
effect is computed once from the capture when a region is finished or moved,
cached as a bitmap, and drawn from the cache every frame. Copy and save
include it, and nothing of the original content can be recovered from the
exported pixels inside the region.

## Contracts from M1–M5 you rely on

- `editor`: append-only `shapes` with `Shape_Id`, `Shape_Kind` union,
  `draw_shape`, `shape_bounds`, `shape_hit`, `rebuild_layer`, history `Edit`
  (`Edit_Add`, `Edit_Delete`, `Edit_Move`, `Edit_Style`), tools and keys,
  toolbar buttons, `bitmap_allocator` in `State`.
- `raster`: `Pixels`, `Rect`, `copy_rect`, `stroke_rect`, blending.

If any of these differ in the code, stop and report.

## Files

Create:
- `src/raster/effects.odin`, `src/raster/effects_test.odin`
- `src/editor/effects.odin`, `src/editor/effects_test.odin`

Change:
- `src/editor/shapes.odin`, `tools.odin`, `toolbar.odin`, `history.odin`,
  `layer.odin`, `render.odin`, their tests.
- `docs/code/editor-core.md`, `docs/feature/editor.md`.

Touch no other file.

## Steps

### 1. Raster effects (`src/raster/effects.odin`)

```odin
// Writes a box-blurred copy of src's rect r into dst (r's size), sampling src outside r up to radius and clamping at src's edges.
blur_rect :: proc(dst: Pixels, src: Pixels, r: Rect, radius: i32, scratch: []u32)

// Writes a pixelated copy of src's rect r into dst: each block x block cell, aligned to r's top-left, becomes its average.
pixelate_rect :: proc(dst: Pixels, src: Pixels, r: Rect, block: i32)
```

- Blur: three passes of a separable box blur (horizontal then vertical each
  pass), which approximates a Gaussian. Each pass is O(1) per pixel with a
  running sum: add the entering pixel, subtract the leaving one. Never loop
  over the radius per pixel.
- Work on a region grown by `3 × radius` on each side (clamped to `src`), so
  the result has no hard edge artifacts, then copy out the inner `r`.
- `scratch` is provided by the caller and must hold two grown regions; return
  without drawing when it is too small. Assert nothing; check and return.
- Average per channel with `u32` sums; round to nearest; alpha stays 0xFF.
- Pixelate: one pass to sum each cell, one to fill; edge cells are averaged
  over the pixels they really cover.
- Tests: a uniform image stays uniform for both effects; a single bright
  pixel spreads under blur and sums to the same total within rounding; a
  checkerboard of 2×2 cells pixelated with block 2 gives the cell averages;
  regions at the image corner clamp correctly; too-small scratch draws
  nothing.

### 2. Effect shapes (`src/editor/effects.odin`)

```odin
Blur_Shape     :: struct { a, b: Point, cache: raster.Pixels, cache_valid: bool }
Pixelate_Shape :: struct { a, b: Point, cache: raster.Pixels, cache_valid: bool }
```

- Add both to `Shape_Kind`; tools `Blur` (key `u`) and `Pixelate` (key `x`),
  with toolbar icons (blur: three short horizontal lines of different
  lengths; pixelate: a 3×3 grid of small squares) placed after Marker.
- Strength from the width setting: blur radius `max(6, 2 × width)` capture
  pixels; pixelate block `max(8, 3 × width)` capture pixels.
- While dragging (creating or moving), draw only a dashed outline of the
  region; compute nothing.
- On release: allocate the cache with `bitmap_allocator` (freeing the old
  one), compute the effect from **the capture** (`State.image`), not from the
  layer, at the region's current position (including `offset`), set
  `cache_valid`, and rebuild the layer over the region.
- `draw_shape` for an effect copies its cache into the layer as opaque pixels.
  Shapes drawn earlier than the effect are covered by it; later ones are on
  top (index order).
- Restyling an effect changes its strength and recomputes the cache.
- Undo/redo of add, move, delete and restyle recompute the cache when the
  shape becomes alive or its position or strength changes.
- The blur scratch buffer is allocated once, on the first blur, with
  `bitmap_allocator`, sized for the largest region seen so far (grow only when
  needed), and freed in `destroy`.
- Regions smaller than 4×4 capture pixels are not added.

### 3. Docs

Update `docs/code/editor-core.md` (effect caches and when they are computed)
and `docs/feature/editor.md` (both tools, keys, and that effects use the
original screenshot underneath).

## Avoid

- Do not blur per frame or during a drag.
- Do not use a per-pixel loop over the radius.
- Do not blur the layer: shapes under an effect must not bleed into it.
- Do not allocate the cache in the session arena: moves replace it, and the
  arena cannot free single blocks.
- Do not leak caches on undo, delete, restyle or `destroy`.

## Check

- `just fmt`, `just check`, `just test`: all pass.
- Manual:
  1. Blur a block of text: unreadable, smooth edges. Pixelate another: blocks.
  2. Move both: the effect follows and shows the content at the new place.
  3. Change the width with a region selected: the strength changes.
  4. Undo and redo everything.
  5. Blur a full 4K screen region: report the time it takes after release.
  6. Copy and paste: the effects are in the image.
  7. A debug build reports no leaks.
