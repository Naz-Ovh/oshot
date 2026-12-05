package editor

import "../raster"
import "base:runtime"
import "core:unicode/utf8"

// Text_Run_Id is a stable index into State.runs.
Text_Run_Id :: distinct u32

// Text_Request asks the backend to rasterize a run; answered by a Text_Ready event.
Text_Request :: struct {
	run:     Text_Run_Id,
	version: u32,
	text:    string, // valid until the next update call
	size_px: f32, // capture pixels
	color:   u32, // straight 0xAARRGGBB
}

// Text_Ready is the backend's answer: a premultiplied bitmap owned by bitmap_allocator.
Text_Ready :: struct {
	run:      Text_Run_Id,
	version:  u32,
	bitmap:   raster.Pixels,
	baseline: i32, // pixels from the bitmap top to the first line's baseline
}

// Text_Run is one cached text run and its rasterized bitmap.
Text_Run :: struct {
	text_first, text_len: u32, // bytes in State.text_bytes
	size_px:              f32,
	color:                u32,
	version:              u32,
	requested:            bool, // request sent for the current version
	bitmap:               raster.Pixels, // empty until the answer arrives
	baseline:             i32,
}

// Text_Typing tracks an active text-editing session.
Text_Typing :: struct {
	active:                   bool,
	shape:                    Shape_Id,
	caret:                    int, // byte offset into the run's text
	before_first, before_len: u32, // the run's text at the session start
	caret_run:                Text_Run_Id, // run holding text before the caret, or NO_RUN
	is_new:                   bool, // the shape was created by this session
}

NO_RUN :: Text_Run_Id(0xFFFF_FFFF)

// Allocates the append-only run and text-byte storage.
@(require_results)
runs_init :: proc(s: ^State, allocator: runtime.Allocator) -> runtime.Allocator_Error {
	s.runs = make([dynamic]Text_Run, 0, 64, allocator) or_return
	s.text_bytes = make([dynamic]u8, 0, 4096, allocator) or_return
	return nil
}

// Frees every run bitmap and the run storage.
runs_destroy :: proc(s: ^State) {
	for &run in s.runs {
		if len(run.bitmap.data) > 0 {
			delete(run.bitmap.data, s.bitmap_allocator)
			run.bitmap = {}
		}
	}
}

// Appends text bytes and returns the first index and length (append-only).
append_text_bytes :: proc(s: ^State, text: string) -> (first: u32, length: u32) {
	first = u32(len(s.text_bytes))
	append(&s.text_bytes, ..transmute([]u8)text)
	return first, u32(len(text))
}

// Returns a run's text as a view into text_bytes.
run_text :: proc(s: ^State, run: Text_Run) -> string {
	return string(s.text_bytes[run.text_first:][:run.text_len])
}

// Creates a run for the given text and returns its id.
new_run :: proc(s: ^State, text: string, size_px: f32, color: u32) -> Text_Run_Id {
	first, length := append_text_bytes(s, text)
	run := Text_Run {
		text_first = first,
		text_len   = length,
		size_px    = size_px,
		color      = color,
		version    = 1,
	}
	append(&s.runs, run)
	return Text_Run_Id(u32(len(s.runs) - 1))
}

// Replaces a run's text with new bytes, bumping its version.
set_run_text :: proc(s: ^State, id: Text_Run_Id, text: string) {
	index := int(u32(id))
	if index >= len(s.runs) {
		return
	}
	run := &s.runs[index]
	first, length := append_text_bytes(s, text)
	run.text_first = first
	run.text_len = length
	run.version += 1
	run.requested = false
}

// Sets a run's size and color, bumping its version when they change.
set_run_style :: proc(s: ^State, id: Text_Run_Id, size_px: f32, color: u32) {
	index := int(u32(id))
	if index >= len(s.runs) {
		return
	}
	run := &s.runs[index]
	if run.size_px == size_px && run.color == color {
		return
	}
	run.size_px = size_px
	run.color = color
	run.version += 1
	run.requested = false
}

// Returns the text size for the current width setting.
text_size_for :: proc(s: ^State, width: f32) -> f32 {
	index := current_width_index(s, width)
	sizes := [5]f32{14, 18, 24, 32, 48}
	return sizes[index] * s.ui_scale
}

// Fills the request buffer with runs that need (re)rasterizing; returns a slice of it.
collect_requests :: proc(s: ^State) -> []Text_Request {
	count := 0
	s.request_scratch = {}
	for i in 0 ..< len(s.runs) {
		if count >= MAX_TEXT_REQUESTS {
			break
		}
		run := &s.runs[i]
		if run.requested {
			continue
		}
		run.requested = true
		s.request_scratch[count] = Text_Request {
			run     = Text_Run_Id(u32(i)),
			version = run.version,
			text    = run_text(s, run^),
			size_px = run.size_px,
			color   = run.color,
		}
		count += 1
	}
	return s.request_scratch[:count]
}

// Applies a backend answer, freeing an old bitmap and ignoring stale versions.
apply_text_ready :: proc(s: ^State, ready: Text_Ready) {
	index := int(u32(ready.run))
	if index >= len(s.runs) {
		if len(ready.bitmap.data) > 0 {
			delete(ready.bitmap.data, s.bitmap_allocator)
		}
		return
	}
	run := &s.runs[index]
	if ready.version != run.version {
		if len(ready.bitmap.data) > 0 {
			delete(ready.bitmap.data, s.bitmap_allocator)
		}
		return
	}
	if len(run.bitmap.data) > 0 {
		delete(run.bitmap.data, s.bitmap_allocator)
	}
	run.bitmap = ready.bitmap
	run.baseline = ready.baseline
}

// Returns the caret's byte offset clamped to a valid rune boundary in text.
clamp_caret :: proc(text: string, caret: int) -> int {
	if caret <= 0 {
		return 0
	}
	if caret >= len(text) {
		return len(text)
	}
	// Step back to a rune boundary.
	c := caret
	for c > 0 && !utf8.rune_start(text[c]) {
		c -= 1
	}
	return c
}

// Moves the caret left by one rune.
caret_left :: proc(text: string, caret_in: int) -> int {
	caret := clamp_caret(text, caret_in)
	if caret <= 0 {
		return 0
	}
	c := caret - 1
	for c > 0 && !utf8.rune_start(text[c]) {
		c -= 1
	}
	return c
}

// Moves the caret right by one rune.
caret_right :: proc(text: string, caret_in: int) -> int {
	caret := clamp_caret(text, caret_in)
	if caret >= len(text) {
		return len(text)
	}
	_, size := utf8.decode_rune_in_string(text[caret:])
	return caret + size
}

// Inserts a rune at the caret and returns the new text and caret.
insert_rune :: proc(text: string, caret_in: int, r: rune) -> (out: string, new_caret: int) {
	encoded, n := utf8.encode_rune(r)
	caret := clamp_caret(text, caret_in)
	before := text[:caret]
	after := text[caret:]
	return concat3(before, string(encoded[:n]), after), caret + n
}

// Deletes the rune before the caret; returns the new text and caret.
delete_back :: proc(text: string, caret_in: int) -> (out: string, new_caret: int) {
	caret := clamp_caret(text, caret_in)
	if caret == 0 {
		return text, 0
	}
	start := caret_left(text, caret)
	return concat3(text[:start], "", text[caret:]), start
}

// word_left returns the byte offset of the start of the word before the caret.
word_left :: proc(text: string, caret_in: int) -> int {
	caret := clamp_caret(text, caret_in)
	c := caret
	// Skip trailing whitespace.
	for c > 0 {
		r := rune_before(text, c)
		if !is_space(r) {
			break
		}
		c = caret_left(text, c)
	}
	// Skip the word itself.
	for c > 0 {
		r := rune_before(text, c)
		if is_space(r) {
			break
		}
		c = caret_left(text, c)
	}
	return c
}

// Deletes the word before the caret; returns the new text and caret.
delete_word_back :: proc(text: string, caret_in: int) -> (out: string, new_caret: int) {
	caret := clamp_caret(text, caret_in)
	start := word_left(text, caret)
	if start == caret {
		return text, caret
	}
	return concat3(text[:start], "", text[caret:]), start
}

// rune_before returns the rune ending at byte offset end.
@(private)
rune_before :: proc(text: string, end: int) -> rune {
	start := caret_left(text, end)
	r, _ := utf8.decode_rune_in_string(text[start:end])
	return r
}

// is_space reports whether r is whitespace or a line break.
@(private)
is_space :: proc(r: rune) -> bool {
	return r == ' ' || r == '\t' || r == '\n' || r == '\r'
}

// Deletes the rune after the caret; returns the new text and caret.
delete_forward :: proc(text: string, caret_in: int) -> (out: string, new_caret: int) {
	caret := clamp_caret(text, caret_in)
	if caret >= len(text) {
		return text, caret
	}
	end := caret_right(text, caret)
	return concat3(text[:caret], "", text[end:]), caret
}

// Concatenates three strings into the temp allocator.
@(private)
concat3 :: proc(a, b, c: string) -> string {
	total := len(a) + len(b) + len(c)
	out, _ := make([]u8, total, context.temp_allocator)
	if out == nil {
		return ""
	}
	copy(out, a)
	copy(out[len(a):], b)
	copy(out[len(a) + len(b):], c)
	return string(out)
}

// Formats a small non-negative integer (never allocating in the arena).
int_text :: proc(n: u32) -> string {
	buf: [10]u8
	pos := len(buf)
	v := n
	if v == 0 {
		buf[len(buf) - 1] = '0'
		pos = len(buf) - 1
	} else {
		for v > 0 {
			pos -= 1
			buf[pos] = u8('0' + v % 10)
			v /= 10
		}
	}
	out := make([]u8, len(buf) - pos, context.temp_allocator)
	if out == nil {
		return ""
	}
	copy(out, buf[pos:])
	return string(out)
}

// Returns the rasterized width of a run, or a fallback while it is pending.
run_width :: proc(s: ^State, id: Text_Run_Id) -> i32 {
	index := int(u32(id))
	if index >= len(s.runs) || len(s.runs[index].bitmap.data) == 0 {
		return 0
	}
	return s.runs[index].bitmap.width
}

// Returns the rasterized height of a run, or 0 while it is pending.
run_height :: proc(s: ^State, id: Text_Run_Id) -> i32 {
	index := int(u32(id))
	if index >= len(s.runs) || len(s.runs[index].bitmap.data) == 0 {
		return 0
	}
	return s.runs[index].bitmap.height
}

// Returns the bounds of a text run placed at pos (empty while the bitmap is pending).
text_shape_bounds :: proc(s: ^State, id: Text_Run_Id, pos: Point) -> raster.Rect {
	index := int(u32(id))
	if index >= len(s.runs) {
		return {}
	}
	run := &s.runs[index]
	if len(run.bitmap.data) == 0 {
		return raster.Rect{i32(pos[0]), i32(pos[1]), 1, 1}
	}
	return raster.Rect{i32(pos[0]), i32(pos[1]), run.bitmap.width, run.bitmap.height}
}

// Blits a run's cached bitmap into dst at (x, y), if it has one.
draw_run_bitmap :: proc(s: ^State, id: Text_Run_Id, dst: raster.Pixels, x, y: i32) {
	index := int(u32(id))
	if index >= len(s.runs) {
		return
	}
	run := &s.runs[index]
	if len(run.bitmap.data) == 0 {
		return
	}
	raster.blit_over(dst, x, y, run.bitmap)
}

// Draws a text shape's cached bitmap at its position.
draw_text_shape :: proc(
	s: ^State,
	k: Text_Shape,
	dst: raster.Pixels,
	offset: Point,
	clip: raster.Rect,
) {
	index := int(u32(k.run))
	if index >= len(s.runs) {
		return
	}
	run := &s.runs[index]
	if len(run.bitmap.data) == 0 {
		return
	}
	x := i32(k.pos[0] + offset[0])
	y := i32(k.pos[1] + offset[1])
	area := raster.rect_intersect(clip, raster.Rect{x, y, run.bitmap.width, run.bitmap.height})
	if !raster.rect_empty(area) {
		raster.blit_rect_over(
			dst,
			area.x,
			area.y,
			run.bitmap,
			raster.Rect{area.x - x, area.y - y, area.w, area.h},
		)
	}
}

// Returns the dirty rect covering every shape that uses a run (after its bitmap arrives).
text_ready_dirty :: proc(s: ^State, ready: Text_Ready) -> raster.Rect {
	dirty: raster.Rect
	for i in 0 ..< len(s.shapes) {
		shape := &s.shapes[i]
		if !shape.alive {
			continue
		}
		if run_of(shape) == ready.run {
			dirty = raster.rect_union(dirty, grow_ui(s, shape_bounds_value(s, shape)))
		}
	}
	// The typing caret and the size label are not shapes but use runs too.
	if s.typed.active && s.typed.caret_run == ready.run && s.typed.shape != NO_SHAPE {
		dirty = raster.rect_union(dirty, grow_ui(s, shape_bounds(s, s.typed.shape)))
	}
	if s.symbol_picker.open {
		for id in s.symbol_picker.runs {
			if id == ready.run {
				dirty = raster.rect_union(dirty, grow_ui(s, symbol_panel_rect(s)))
				break
			}
		}
	}
	if s.size_label == ready.run {
		dirty = raster.rect_union(dirty, grow_ui(s, size_label_rect(s)))
	}
	return dirty
}

// Returns the text run a shape uses, or NO_RUN.
run_of :: proc(shape: ^Shape) -> Text_Run_Id {
	switch k in shape.kind {
	case Text_Shape:
		return k.run
	case Badge_Shape:
		return k.run
	case Rect_Shape,
	     Ellipse_Shape,
	     Line_Shape,
	     Arrow_Shape,
	     Pen_Shape,
	     Marker_Shape,
	     Blur_Shape,
	     Pixelate_Shape:
	}
	return NO_RUN
}

// Returns the size label's rect (above the selection, or below when there is no room).
size_label_rect :: proc(s: ^State) -> raster.Rect {
	if raster.rect_empty(s.selection) || s.size_label == NO_RUN {
		return {}
	}
	run := &s.runs[int(u32(s.size_label))]
	if len(run.bitmap.data) == 0 {
		return {}
	}
	pad := i32(4 * s.ui_scale)
	w := run.bitmap.width + 2 * pad
	h := run.bitmap.height + 2 * pad
	gap := i32(6 * s.ui_scale)
	slice := screen_for(s, {f32(s.selection.x), f32(s.selection.y)})
	x := s.selection.x
	y := s.selection.y - gap - h
	if y < slice.y {
		y = s.selection.y + s.selection.h + gap
	}
	return raster.Rect{x, y, w, h}
}

// Draws the size label background and text.
draw_size_label :: proc(s: ^State, target: raster.Pixels, origin: [2]i32) {
	r := size_label_rect(s)
	if raster.rect_empty(r) {
		return
	}
	run := &s.runs[int(u32(s.size_label))]
	local := raster.Rect{r.x - origin[0], r.y - origin[1], r.w, r.h}
	raster.fill_rect(target, local, 0xE0202124)
	pad := i32(4 * s.ui_scale)
	raster.blit_over(target, local.x + pad, local.y + pad, run.bitmap)
}

// Updates the caret's prefix run: the text before the caret on its line.
update_caret_run :: proc(s: ^State) {
	if !s.typed.active {
		return
	}
	index := int(u32(s.typed.shape))
	if index >= len(s.shapes) {
		return
	}
	ts, is_text := s.shapes[index].kind.(Text_Shape)
	if !is_text {
		return
	}
	run := &s.runs[int(u32(ts.run))]
	text := run_text(s, run^)
	caret := clamp_caret(text, s.typed.caret)
	line_start := caret
	for line_start > 0 && text[line_start - 1] != '\n' {
		line_start -= 1
	}
	prefix := text[line_start:caret]
	if s.typed.caret_run == NO_RUN {
		s.typed.caret_run = new_run(s, prefix, run.size_px, run.color)
		return
	}
	set_run_text(s, s.typed.caret_run, prefix)
	set_run_style(s, s.typed.caret_run, run.size_px, run.color)
}

// Draws the typing caret for the active text shape.
draw_caret :: proc(s: ^State, target: raster.Pixels, origin: [2]i32) {
	if !s.typed.active || s.typed.caret_run == NO_RUN {
		return
	}
	index := int(u32(s.typed.shape))
	if index >= len(s.shapes) {
		return
	}
	ts, is_text := s.shapes[index].kind.(Text_Shape)
	if !is_text {
		return
	}
	run := &s.runs[int(u32(ts.run))]
	caret_run := &s.runs[int(u32(s.typed.caret_run))]
	text := run_text(s, run^)
	caret := clamp_caret(text, s.typed.caret)
	line := 0
	for i in 0 ..< caret {
		if text[i] == '\n' {
			line += 1
		}
	}
	line_height := i32(run.size_px)
	if len(run.bitmap.data) > 0 {
		total_lines := 1
		for c in text {
			if c == '\n' {
				total_lines += 1
			}
		}
		line_height = run.bitmap.height / i32(total_lines)
	}
	cx := i32(ts.pos[0] + s.shapes[index].offset[0]) + caret_run_width(caret_run)
	cy := i32(ts.pos[1] + s.shapes[index].offset[1]) + i32(line) * line_height
	bar_w := max(1, i32(2 * s.ui_scale))
	raster.fill_rect(
		target,
		raster.Rect{cx - origin[0], cy - origin[1], bar_w, line_height},
		s.shapes[index].style.color,
	)
}

// Returns the caret prefix run's bitmap width, or 0 while pending.
@(private)
caret_run_width :: proc(run: ^Text_Run) -> i32 {
	if len(run.bitmap.data) == 0 {
		return 0
	}
	return run.bitmap.width
}
