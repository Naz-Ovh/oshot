package editor

import "../raster"

// Reports whether a tool draws a shape by dragging.
is_drawing_tool :: proc "contextless" (tool: Tool) -> bool {
	switch tool {
	case .Rectangle, .Ellipse, .Line, .Arrow, .Pen, .Marker, .Blur, .Pixelate:
		return true
	case .Select, .Text, .Badge:
		return false
	}
	return false
}

// Handles a press with the text tool: edit an existing text shape, or start a new one.
press_text :: proc(s: ^State, p: Point) -> (dirty: raster.Rect, finish: Finish) {
	hit := topmost_hit(s, p)
	// Clicking the shape already being typed keeps the session and its undo baseline.
	if s.typed.active && hit == s.typed.shape {
		return {}, .None
	}
	// A click on an existing text shape edits it.
	if hit != NO_SHAPE {
		if _, is_text := s.shapes[int(u32(hit))].kind.(Text_Shape); is_text {
			begin_typing(s, hit)
			return grow_ui(s, shape_bounds(s, hit)), .None
		}
	}
	return new_text_at(s, p), .None
}

// Starts a new text shape at p and begins typing.
@(private)
new_text_at :: proc(s: ^State, p: Point) -> raster.Rect {
	size := text_size_for(s, s.style.width)
	run := new_run(s, "", size, s.style.color)
	shape := Shape {
		kind = Text_Shape{run = run, pos = p},
		style = Style{color = s.style.color, width = s.style.width},
		alive = true,
	}
	append(&s.shapes, shape)
	id := Shape_Id(u32(len(s.shapes) - 1))
	s.selected = id
	begin_typing(s, id)
	s.typed.is_new = true
	return grow_ui(s, shape_bounds(s, id))
}

// Begins a typing session on a text shape.
begin_typing :: proc(s: ^State, id: Shape_Id) {
	index := int(u32(id))
	if index >= len(s.shapes) {
		return
	}
	text_shape, is_text := s.shapes[index].kind.(Text_Shape)
	if !is_text {
		return
	}
	run := s.runs[int(u32(text_shape.run))]
	s.typed = Text_Typing {
		active       = true,
		shape        = id,
		caret        = int(run.text_len),
		before_first = run.text_first,
		before_len   = run.text_len,
		caret_run    = s.caret_run,
	}
	update_caret_run(s)
}

// Ends the typing session, recording history.
end_typing :: proc(s: ^State) -> raster.Rect {
	if !s.typed.active {
		return {}
	}
	bounds := shape_bounds(s, s.typed.shape)
	if s.typed.active {
		margin := i32(48 * s.ui_scale)
		bounds = raster.Rect {
			bounds.x - margin,
			bounds.y - margin,
			bounds.w + 2 * margin,
			bounds.h + 2 * margin,
		}
	}
	s.typed.active = false
	index := int(u32(s.typed.shape))
	if index < len(s.shapes) {
		if ts, is_text := s.shapes[index].kind.(Text_Shape); is_text {
			run := &s.runs[int(u32(ts.run))]
			is_empty := run.text_len == 0
			if s.typed.is_new {
				if is_empty {
					// Nothing was typed: drop the empty shape entirely.
					s.shapes[index].alive = false
					if s.selected == s.typed.shape {
						s.selected = NO_SHAPE
					}
				} else {
					push_edit(s, Edit_Add{id = s.typed.shape})
				}
			} else if run.text_first != s.typed.before_first ||
			   run.text_len != s.typed.before_len {
				push_edit(
					s,
					Edit_Text {
						id = s.typed.shape,
						before_first = s.typed.before_first,
						before_len = s.typed.before_len,
						after_first = run.text_first,
						after_len = run.text_len,
					},
				)
			}
			rebuild_layer(s, bounds)
			return grow_ui(s, bounds)
		}
	}
	return {}
}

// Applies a typed rune to the active text shape.
type_rune :: proc(s: ^State, r: rune) -> raster.Rect {
	if !s.typed.active {
		return {}
	}
	index := int(u32(s.typed.shape))
	if index >= len(s.shapes) {
		return {}
	}
	ts := s.shapes[index].kind.(Text_Shape)
	run := &s.runs[int(u32(ts.run))]
	old := run_text(s, run^)
	new_text, new_caret := insert_rune(old, s.typed.caret, r)
	s.typed.caret = new_caret
	before := shape_bounds(s, s.typed.shape)
	set_run_text(s, ts.run, new_text)
	after := shape_bounds(s, s.typed.shape)
	rebuild_layer(s, raster.rect_union(before, after))
	update_caret_run(s)
	return grow_ui(s, raster.rect_union(before, after))
}

// Handles backspace/delete and caret movement while typing.
type_edit :: proc(s: ^State, key: Key, shift: bool) -> raster.Rect {
	if !s.typed.active {
		return {}
	}
	index := int(u32(s.typed.shape))
	if index >= len(s.shapes) {
		return {}
	}
	ts := s.shapes[index].kind.(Text_Shape)
	run := &s.runs[int(u32(ts.run))]
	old := run_text(s, run^)
	before := shape_bounds(s, s.typed.shape)
	new_text := old
	switch key {
	case .Backspace:
		new_text, s.typed.caret = delete_back(old, s.typed.caret)
	case .Delete:
		new_text, s.typed.caret = delete_forward(old, s.typed.caret)
	case .Left:
		s.typed.caret = caret_left(old, s.typed.caret)
		update_caret_run(s)
		return grow_ui(s, shape_bounds(s, s.typed.shape))
	case .Right:
		s.typed.caret = caret_right(old, s.typed.caret)
		update_caret_run(s)
		return grow_ui(s, shape_bounds(s, s.typed.shape))
	case .Enter:
		if shift {
			new_text, s.typed.caret = insert_rune(old, s.typed.caret, '\n')
		}
	case .Escape, .Up, .Down, .Char, .None:
	}
	if new_text != old {
		set_run_text(s, ts.run, new_text)
	}
	after := shape_bounds(s, s.typed.shape)
	rebuild_layer(s, raster.rect_union(before, after))
	update_caret_run(s)
	return grow_ui(s, raster.rect_union(before, after))
}

// Deletes the word before the caret in the active text shape.
type_delete_word :: proc(s: ^State) -> raster.Rect {
	if !s.typed.active {
		return {}
	}
	index := int(u32(s.typed.shape))
	if index >= len(s.shapes) {
		return {}
	}
	ts := s.shapes[index].kind.(Text_Shape)
	run := &s.runs[int(u32(ts.run))]
	old := run_text(s, run^)
	before := shape_bounds(s, s.typed.shape)
	new_text, new_caret := delete_word_back(old, s.typed.caret)
	s.typed.caret = new_caret
	if new_text != old {
		set_run_text(s, ts.run, new_text)
	}
	after := shape_bounds(s, s.typed.shape)
	rebuild_layer(s, raster.rect_union(before, after))
	update_caret_run(s)
	return grow_ui(s, raster.rect_union(before, after))
}

// Places a numbered badge at p.
press_badge :: proc(s: ^State, p: Point) -> (dirty: raster.Rect, finish: Finish) {
	number := next_badge_number(s)
	size := badge_radius(s, s.style.width) * 1.2
	color := badge_number_color(s.style.color)
	run := new_run(s, int_text(number), size, color)
	shape := Shape {
		kind = Badge_Shape{run = run, center = p, number = number},
		style = Style{color = s.style.color, width = s.style.width},
		alive = true,
	}
	append(&s.shapes, shape)
	id := Shape_Id(u32(len(s.shapes) - 1))
	add_to_layer(s, id)
	push_edit(s, Edit_Add{id = id})
	return grow_ui(s, shape_bounds(s, id)), .None
}

// Places the chosen symbol as a text shape at p.
place_symbol :: proc(s: ^State, p: Point) -> (dirty: raster.Rect, finish: Finish) {
	if s.symbol_index < 0 || s.symbol_index >= 12 {
		return {}, .None
	}
	size := text_size_for(s, s.style.width) * 1.5
	symbols := SYMBOLS
	run := new_run(s, symbols[s.symbol_index], size, s.style.color)
	shape := Shape {
		kind = Text_Shape{run = run, pos = p},
		style = Style{color = s.style.color, width = s.style.width},
		alive = true,
	}
	append(&s.shapes, shape)
	id := Shape_Id(u32(len(s.shapes) - 1))
	add_to_layer(s, id)
	push_edit(s, Edit_Add{id = id})
	return grow_ui(s, shape_bounds(s, id)), .None
}
