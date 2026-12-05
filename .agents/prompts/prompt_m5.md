# M5: Text, numbered badges, symbols and the size label

First read `.agents/prompts/COMMON.md` and follow it throughout. The design is
decided: build exactly what this prompt says.

## Goal

Add text to the editor without the core touching any OS text library:

- A text tool: click, type, edit, move, restyle, undo.
- A numbered badge tool: each click places the next number in a filled circle.
- A symbols panel: click a symbol (✓ ✗ ★ ⚠ ❤ ➜ ❓ ❗ 👍 👎 🔥 💡), then click
  on the image to place it.
- A size label (`1280 × 720`) above the selection while selecting.

Text is rasterized by the backend with the system text engine, one whole run
at a time, and cached by the core (ARCHITECTURE section 6, rule 5).

## Contracts from M1–M4 you rely on

- `editor`: `State` with `shapes` (append-only, `Shape_Id` index), `points`,
  `layer`, `mask`, `tool`, `style`, `selected`; `Shape`, `Shape_Kind`, `Tool`,
  `Style`; `draw_shape`, `shape_bounds`, `shape_hit`, `rebuild_layer`;
  history `Edit` with `undo`/`redo`; toolbar with `toolbar_hit`;
  `update(s, events) -> Update_Result`.
- `raster`: `Pixels`, `Rect`, `blend.odin` (`over`, `premultiply`,
  `composite_rect`), `stroke.odin` (mask primitives).
- Linux backend: `edit_linux.odin` event loop, `input_linux.odin` with xkb.

If any of these differ in the code, stop and report.

## Read

- opaste, read-only: `src/text/` (all three files) and `src/render/blit.odin`.
  The engine loads fontconfig, FreeType and HarfBuzz lazily, shapes runs and
  rasterizes grayscale and color-emoji glyphs.
- `docs/code/editor-core.md`.

## Files

Create:
- `src/editor/text.odin`, `src/editor/text_test.odin`
- `src/editor/badge.odin`, `src/editor/badge_test.odin`
- `src/editor/symbols.odin`, `src/editor/symbols_test.odin`
- `src/platform/linux/text/` — adapted copy of opaste `src/text/`
- `src/platform/linux/text_runs_linux.odin`

Change:
- `src/editor/types.odin`, `shapes.odin`, `tools.odin`, `toolbar.odin`,
  `history.odin`, `render.odin`, `update.odin`, `selection.odin`, tests.
- `src/platform/linux/input_linux.odin`, `edit_linux.odin`.
- `docs/code/editor-core.md`, `docs/feature/editor.md`.

Touch no other file.

## Steps

### 1. Text requests and answers (core types)

```odin
Text_Run_Id :: distinct u32 // index into State.runs

// Asks the backend to rasterize a run; answered by a Text_Ready event.
Text_Request :: struct {
	run:     Text_Run_Id,
	version: u32,
	text:    string,  // valid until the next update call
	size_px: f32,     // capture pixels
	color:   u32,     // straight 0xAARRGGBB
}

// The backend's answer: a premultiplied bitmap owned by bitmap_allocator from then on.
Text_Ready :: struct {
	run:      Text_Run_Id,
	version:  u32,
	bitmap:   raster.Pixels,
	baseline: i32, // pixels from the bitmap top to the first line's baseline
}

Text_Run :: struct {
	text_first, text_len: u32, // bytes in State.text_bytes
	size_px:  f32,
	color:    u32,
	version:  u32,
	bitmap:   raster.Pixels, // empty until the answer arrives
	baseline: i32,
}
```

- `Event` gains `Text_Ready`.
- `Update_Result` gains `text_requests: []Text_Request`, a slice into a fixed
  `[32]Text_Request` array in `State`. If more than 32 are needed in one
  update, the rest are sent on the next update (keep a pending flag per run).
- `State` gains `runs: [dynamic]Text_Run`, `text_bytes: [dynamic]u8` (session
  arena, append-only like `points`) and `bitmap_allocator: runtime.Allocator`
  (the process heap, passed to `init`). A new answer frees the run's previous
  bitmap with `bitmap_allocator`. Answers with an old `version` are freed and
  ignored. `destroy(s)` frees every bitmap.
- Text runs are used by: text shapes, badges, symbols, the size label and
  nothing else.

### 2. Backend text engine (`src/platform/linux/text/`, `text_runs_linux.odin`)

- Copy opaste `src/text/` into `src/platform/linux/text/` (package `text`).
  Replace its use of opaste's `render.Canvas` with drawing into a
  `raster.Pixels` bitmap: grayscale glyphs blend the run color by coverage,
  color glyphs (emoji) are copied premultiplied. Keep its lazy loading,
  font fallback and emoji handling unchanged.
- `text_runs_linux.odin`:
  ```odin
  // Rasterizes one request into a new premultiplied bitmap allocated with allocator.
  rasterize_run :: proc(e: ^text.Engine, req: editor.Text_Request, allocator: runtime.Allocator) -> (ready: editor.Text_Ready, err: Error)
  ```
  - Lines split on `\n`; each line is shaped and drawn separately; line
    height from the engine's `metrics`. The bitmap is as wide as the widest
    line plus 2 pixels and as tall as the lines; an empty text gives a 1×line
    height bitmap.
  - The engine is loaded on the first request and unloaded when the editor
    closes (before serving the clipboard).
- In the event loop, after each `update`, rasterize every request and feed
  the answers back as `Text_Ready` events in the next `update` call of the
  same loop iteration.

### 3. Text tool (`src/editor/text.odin`)

- `Tool.Text`, key `t`. `Text_Shape :: struct { run: Text_Run_Id, pos: Point }`
  added to `Shape_Kind` (`pos` is the top-left).
- Click with the text tool on empty space starts a new text shape at the click
  and enters typing mode. Click on an existing text shape (any tool except a
  drawing tool) edits it.
- Typing mode: printable characters insert at the caret; Backspace and Delete
  remove one character (a whole UTF-8 rune, not one byte); Left and Right move
  the caret by one rune; Shift+Enter inserts `\n`; Enter or Esc or a click
  elsewhere ends typing. Esc in typing mode does not cancel the editor.
  Typing appends a new copy of the text to `text_bytes` and bumps the run
  version (append-only; old bytes stay unused until the session ends).
- `Key_Press` gains `text: rune` holding the character with its real case
  (the backend fills it from xkb's UTF-8 output). `char` stays lower-case for
  shortcuts.
- The caret is a bar 2 × ui_scale wide in the run color. At the end of the
  text its x is the bitmap width. Anywhere else, the shape owns a second run
  holding only the text before the caret on the caret's line, and the caret x
  is that run's bitmap width. Request the second run only while the caret is
  not at the end.
- Text size: the width setting chooses the size: widths 2, 4, 6, 10, 16 map to
  text sizes 14, 18, 24, 32, 48 logical pixels × `ui_scale`.
- While a run has no bitmap yet, nothing is drawn for it (the answer comes in
  the same loop iteration).
- History: adding, editing (one `Edit_Text { id, before_first, before_len,
  after_first, after_len }` per typing session), moving, restyling and
  deleting a text shape are undoable.

### 4. Numbered badges (`src/editor/badge.odin`)

- `Tool.Badge`, key `b`. `Badge_Shape :: struct { run: Text_Run_Id, center: Point, number: u32 }`.
- Each click places a filled circle in the current color with the next number
  (1, 2, 3, …; the next number is one more than the highest alive badge) in
  white, or black when the color is yellow or white.
- Circle radius: 14 logical pixels × `ui_scale` for widths up to 4, 18 for 6,
  22 for 10 and 16.
- Undo removes the badge; the next number follows the alive badges.

### 5. Symbols (`src/editor/symbols.odin`)

- `SYMBOLS :: [12]string{"✓", "✗", "★", "⚠", "❤", "➜", "❓", "❗", "👍", "👎", "🔥", "💡"}`.
- A toolbar button `Symbols` opens a panel of 12 buttons (2 rows of 6) above
  the toolbar; clicking one selects it and closes the panel; the next click on
  the image places it as a text shape with that symbol at 1.5× the text size.
  Esc closes the panel without cancelling the editor.
- Symbol buttons are drawn from text runs requested once when the panel first
  opens and kept for the session.

### 6. Size label

While a selection exists, a label `W × H` (capture pixels converted to logical
pixels and rounded, with ` × `) sits 6 logical pixels above the selection's
top-left, on a dark `0xE0202124` background with 4 logical pixels of padding,
in white 12-logical-pixel text. Below the selection when there is no room
above. One run, re-requested only when the text changes.

### 7. Docs

Update `docs/code/editor-core.md` (text requests, versions, bitmap ownership)
and `docs/feature/editor.md` (text, badges, symbols, keys).

## Avoid

- Do not call any text library from `editor` or `raster`.
- Do not rasterize per frame: only when a run's text, size or color changes.
- Do not delete bytes from `text_bytes`; append and move the offsets.
- Do not leak bitmaps: an old version, a replaced bitmap and every bitmap at
  `destroy` are freed with `bitmap_allocator`.
- Do not move the caret by bytes; UTF-8 runes only (`core:unicode/utf8`).
- Do not keep the text engine loaded while serving the clipboard.
- Do not log typed text.

## Check

- `just fmt`, `just check`, `just test`: all pass.
- Manual:
  1. Text: type `Hello ⚡ 你好`, Shift+Enter, a second line; edit in the
     middle; move it; change color and size; undo and redo.
  2. Badges 1, 2, 3; undo 3; the next is 3 again.
  3. Place three symbols including a color emoji; it shows in color.
  4. The size label follows the selection and switches below at the top
     edge.
  5. Copy and paste: text, badges and symbols are in the image; the caret,
     panel and label are not.
  6. A debug build reports no leaks.
