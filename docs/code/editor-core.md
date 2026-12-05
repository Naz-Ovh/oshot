# Editor core

The editor logic lives in the portable `editor` package. The Linux backend only
translates Wayland events into `editor.Event` values, calls `editor.update`,
and presents the pixels `editor.render` draws. The core never calls the backend.

## Contract

```odin
init(&state, image, screens, ui_scale)
update(&state, events) -> Update_Result{dirty, finish, cursor}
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
