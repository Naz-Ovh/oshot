# Editor core

The editor logic lives in the portable `editor` package. The Linux backend only
translates Wayland events into `editor.Event` values, calls `editor.update`,
and presents the pixels `editor.render` draws. The core never calls the backend.

## Contract

```odin
init(&state, image, screens, ui_scale, allocator, bitmap_allocator)
update(&state, events) -> Update_Result{dirty, finish, cursor, text_requests}
render(&state, target, origin, area)
```

- `init` prepares the state over the capture image and the monitor slices. It
  derives the border, handle and hit radius from `ui_scale`.
- `update` applies one batch of events. It returns the damaged `dirty` rect in
  capture pixels (empty when nothing changed), a `finish` action (Copy, Save or
  Cancel) that ends the session, and the `cursor` to show.
- `render` draws the editor view of `area` (capture pixels) into `target`, whose
  top-left sits at `origin` in capture pixels. It copies the capture first, dims
  everything outside the selection with up to four rectangle fills, strokes the
  selection border outside the selection, and draws the eight handles.

## Coordinate spaces

- **Capture pixels** are the coordinate space of the capture image and of every
  `editor` struct. The selection, the pointer and the shapes are all in this
  space.
- **Surface logical** is what the compositor reports from `wl_pointer` on a
  screen. `surface_to_image` converts it: the slice origin plus the logical
  position scaled by `slice.size / logical size`, so a fractional scale maps
  exactly.
- The backend converts on input; the core never knows logical coordinates.

## Presenting frames: two buffers, pending damage

Each screen has two shared-memory buffers. Each buffer has a `pending` damage
rect in slice-local capture pixels. The scheme keeps both buffers identical
without redrawing the whole screen:

1. After `update`, intersect the `dirty` rect with each screen's slice and union
   it into `pending[0]` and `pending[1]`. Both buffers must receive the change,
   because either may be shown next.
2. A screen draws only when it has no frame callback outstanding and has a
   non-busy buffer with non-empty damage. It renders that damage with
   `editor.render`, attaches the buffer, reports `damage_buffer` in buffer
   coordinates, requests a frame callback, commits, marks the buffer busy and
   clears that buffer's `pending`.
3. When the compositor releases a buffer, it becomes available again; its
   pending damage was kept up to date, so the next draw is correct.

No allocation happens per frame or per event: the state, the buffers and the
shapes live for the whole session.

## Why the core never calls the backend

The core is shared by every OS backend. It reports what it wants through
`Update_Result` (dirty area, cursor, finish) and the backend acts on it. This
keeps the core pure and testable without a compositor, and lets a new OS be
added by writing one backend.

## Shapes, the layer and the mask

Annotations are `Shape` values in one append-only `State.shapes` list; a shape's
index is its stable `Shape_Id`, so deleting sets `alive = false` instead of
shrinking the list, and undo can bring it back. Pen and marker points live in one
flat `State.points` list that each shape refers to by `first` and `count`.

Every alive shape is also drawn into `State.layer`, a premultiplied 0xAARRGGBB
image the size of the capture. `render` composites the layer over the capture
before drawing the UI. When a shape is finished it is drawn straight into the
layer; when shapes move, restyle, delete, undo or redo, `rebuild_layer` clears
and redraws only the union of the old and new bounds.

Anti-aliased shapes never touch the layer directly. Each primitive
(capsule, rectangle outline, ellipse outline, filled triangle) writes coverage
into `State.mask`, taking the maximum with what is already there. This stops the
overlapping segments of one stroke from doubling their alpha. One `blend_mask`
then blends the accumulated coverage with the shape's premultiplied color and
clears the mask. The mask and layer are allocated once for the session, so
drawing allocates nothing.

## History

`State.undo_stack` and `State.redo_stack` hold compact `Edit` records: add,
delete, move, restyle and text. A new edit clears the redo stack. A move is
recorded once when the drag is released, not on each motion event. Undo and redo
apply the record and rebuild the layer over the affected bounds, returning them
as damage.

## Text runs

The core never opens a font library. A text shape, badge, symbol, the typing
caret's prefix and the size label each refer to a `Text_Run` by `Text_Run_Id`
(index into `State.runs`). A run stores its text as a range in the append-only
`State.text_bytes`, plus its size, color and a `version`. Editing a run appends
the new bytes and bumps the version; bytes are never deleted, so every undo
state has valid text until the session ends.

`update` leaves at most 32 needs-rasterizing runs in `state.request_scratch` and
returns them as `Update_Result.text_requests`. Each request carries the run, its
version, the text (valid until the next `update` call), the size in capture
pixels and the straight color. The backend answers with a `Text_Ready` event
holding a premultiplied bitmap and the first line's baseline. `apply_text_ready`
frees the run's previous bitmap with `bitmap_allocator`, ignores a stale
version, stores the new bitmap and rebuilds the layer over the run's shapes.
Bitmaps and effect caches come from `bitmap_allocator` (the process heap); the
run and text-byte lists come from the session allocator.

A run is not re-requested until its text, size or color changes. `destroy` frees
every run bitmap.

## Effect caches

Blur and pixelate shapes hold a `cache` bitmap and a `cache_valid` flag. The
cache is computed once from the capture (`State.image`), not from the layer, when
the region is finished or moved and when its strength (width) changes, so shapes
under the effect never bleed into it. `draw_shape` copies the cache into the
layer as opaque pixels in shape order. A move, delete, undo, redo or restyle
recomputes the cache with `effect_recompute` before rebuilding the layer. The
caches use `bitmap_allocator`; the shared blur scratch buffer grows only when a
larger region is seen and is freed in `destroy`.
