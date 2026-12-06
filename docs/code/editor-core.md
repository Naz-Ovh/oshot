# Editor core

The editor logic lives in the portable `editor` package. The Linux backend only
translates Wayland events into `editor.Event` values, calls `editor.update`,
and presents the pixels `editor.render` draws. The core never calls the backend.

## Contract

```odin
init(&state, image, screens, ui_scale, allocator, bitmap_allocator)
update(&state, events) -> Update_Result{dirty, finish, cursor, timers, text_requests}
render(&state, target, origin, area)
```

- `init` prepares the state over the capture image and the monitor slices. It
  derives the border, handle and hit radius from `ui_scale`.
- `update` applies one batch of events. It returns the damaged `dirty` rect in
  capture pixels (empty when nothing changed), a `finish` action (Copy, Save or
  Cancel) that ends the session, the `cursor` to show, timer changes, and the
  text rasterization requests described below.
- Events are pointer moves, pointer buttons and wheel scrolls, key presses,
  text answers and UI timer expiries. `Pointer_Button` carries a
  `Mouse_Button` (Left, Right or Middle); its zero value is Left, so existing
  left-button events keep working. `Pointer_Scroll` carries whole wheel
  notches, positive meaning up.
- `Update_Result.timers` holds one `Timer_Change` per `Ui_Timer` (Hud and
  Tooltip): `Arm` with a millisecond timeout to set a one-shot timer, or
  `Cancel` to disarm it. The core is clock-free; the backend owns one timerfd
  per timer, applies the changes after each update, and sends `Timer_Fired`
  when a timer expires.
- `render` draws the editor view of `area` (capture pixels) into `target`, whose
  top-left sits at `origin` in capture pixels. It copies the capture first, dims
  everything outside the selection with up to four rectangle fills, strokes the
  selection border outside the selection, draws the eight handles, and then
  draws every overlay (transform box, toolbar, tooltip, symbols panel, size
  readout, pointer ring, color wheel, layers panel) into the target after the
  layer composite. Overlays never enter the layer and are never exported.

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
`Update_Result` (dirty area, cursor, finish, timers, text requests) and the
backend acts on it. This keeps the core pure and testable without a compositor,
and lets a new OS be added by writing one backend.

## Shapes, the layer and the mask

Annotations are `Shape` values in one append-only `State.shapes` list; a shape's
index is its stable `Shape_Id`, so deleting sets `alive = false` instead of
shrinking the list, and undo can bring it back. Pen and marker points live in one
flat `State.points` list that each shape refers to by `first` and `count`.
Resizing a pen or marker appends a new transformed point range and points the
shape at it; the old range stays, so undo works.

Draw order is explicit. `State.order` holds every shape id from bottom to top,
and new shapes are appended to it. `rebuild_layer`, export and hit-testing all
walk `order` (hit-testing in reverse). Deleted shapes stay in `order` with
`alive = false`. Each shape also carries `hidden`, a per-kind counter `seq`
used for layer names, and its `Style`.

`State.picked` is the set of picked shape ids, with no duplicates. Finishing a
shape picks it. Hiding or deleting a shape removes it from the set. Hidden
shapes are not drawn into the layer, not hit-tested and not exported.

Every alive, visible shape is also drawn into `State.layer`, a premultiplied
0xAARRGGBB image the size of the capture. `render` composites the layer over the
capture before drawing the UI. When a shape is finished it is drawn straight into the
layer; when shapes move, restyle, delete, undo or redo, `rebuild_layer` clears
and redraws only the union of the old and new bounds.

Anti-aliased shapes never touch the layer directly. Each primitive
(capsule, rectangle outline, ellipse outline, filled triangle) writes coverage
into `State.mask`, taking the maximum with what is already there. This stops the
overlapping segments of one stroke from doubling their alpha. One `blend_mask`
then blends the accumulated coverage with the shape's premultiplied color and
clears the mask. The mask and layer are allocated once for the session, so
drawing allocates nothing.

## Sizes

Each tool kind has its own logical size in `State.sizes`, indexed by
`Size_Kind`. A shape stores its size in capture pixels in `Style.width`, with
the meaning of its kind: outline or stroke width for the stroke kinds,
highlight width for Marker, font size for Text, diameter for Badge, glyph size
for Symbol, blur radius for Blur and block size for Pixelate.

Wheel and `[`/`]` steps move along `SIZE_LADDER` inside the kind's slice of the
ladder. Consecutive size steps on shapes merge into one undo step: the top
`Edit_Style` (or the top group's members) has its `after` style updated instead
of pushing a new edit. The merge ends when the size readout hides or another
edit is pushed.

## History

`State.undo_stack` and `State.redo_stack` hold compact `Edit` records: add,
delete, move, restyle, text, reorder, visibility and geometry. A new edit
clears the redo stack. A move is recorded once when the drag is released, not
on each motion event. Undo and redo apply the record and rebuild the layer over
the affected bounds, returning them as damage.

Multi-shape moves, deletes, restyles, restacks and resizes are recorded as
groups. An `Edit_Group` marker is pushed after its member edits. Undo applies
the members in reverse order and moves the whole group to the redo stack; redo
applies the members in their original order. Both return the union of the
members' dirty rects.

`Edit_Reorder` records a shape's old and new positions in `order`.
`Edit_Visibility` records a shape's `hidden` flag. `Edit_Geometry` records a
shape's kind value, offset and width before and after a transform, which is
what makes pen and marker resizes undoable through their point ranges.

## Text runs

The core never opens a font library. A text shape, badge, symbol, the typing
caret's prefix, the size label, the toolbar tooltip, the size readout, the
color wheel label and the layers panel rows each refer to a `Text_Run` by
`Text_Run_Id` (index into `State.runs`). A run stores its text as a range in the append-only
`State.text_bytes`, plus its size, color and a `version`. Editing a run appends
the new bytes and bumps the version; bytes are never deleted, so every undo
state has valid text until the session ends. Panel row runs are cached per
shape and re-requested only when their text, size or color changes.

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
layer as opaque pixels in order. A move, delete, undo, redo or restyle
recomputes the cache with `effect_recompute` before rebuilding the layer. While
an effect shape is being transformed, its cache is invalid and only its dashed
outline is drawn; the cache is recomputed on release. The
caches use `bitmap_allocator`; the shared blur scratch buffer grows only when a
larger region is seen and is freed in `destroy`.