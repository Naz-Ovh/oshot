package editor

import "../raster"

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
	raster.blend_rect(target, local, 0xE0202124)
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
		s.caret_run = s.typed.caret_run
		return
	}
	set_run_text(s, s.typed.caret_run, prefix)
	set_run_style(s, s.typed.caret_run, run.size_px, run.color)
}

// Returns the typing caret bounds in capture coordinates.
caret_rect :: proc(s: ^State) -> raster.Rect {
	if !s.typed.active || s.typed.caret_run == NO_RUN {
		return {}
	}
	index := int(u32(s.typed.shape))
	if index >= len(s.shapes) {
		return {}
	}
	ts, is_text := s.shapes[index].kind.(Text_Shape)
	if !is_text {
		return {}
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
	return raster.Rect{cx, cy, bar_w, line_height}
}

// Draws the typing caret for the active text shape.
draw_caret :: proc(s: ^State, target: raster.Pixels, origin: [2]i32) {
	r := caret_rect(s)
	if raster.rect_empty(r) {
		return
	}
	shape := &s.shapes[int(u32(s.typed.shape))]
	raster.blend_rect(
		target,
		raster.Rect{r.x - origin[0], r.y - origin[1], r.w, r.h},
		shape.style.color,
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
