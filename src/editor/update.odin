package editor

import "../raster"

// Applies a batch of events and reports what changed.
update :: proc(s: ^State, events: []Event) -> (result: Update_Result) {
	finished := false
	for ev in events {
		if finished {
			break
		}
		switch e in ev {
		case Pointer_Move:
			result.dirty = raster.rect_union(result.dirty, pointer_move(s, e))
		case Pointer_Button:
			dirty, finish := pointer_button(s, e)
			result.dirty = raster.rect_union(result.dirty, dirty)
			if finish != .None {
				result.finish = finish
				finished = true
			}
		case Key_Press:
			dirty, finish := key_press(s, e)
			result.dirty = raster.rect_union(result.dirty, dirty)
			if finish != .None {
				result.finish = finish
				finished = true
			}
		}
	}
	result.cursor = compute_cursor(s)
	s.cursor = result.cursor
	return
}

// Returns the cursor to show for the current pointer and state.
@(private)
compute_cursor :: proc(s: ^State) -> Cursor {
	if s.drag.active {
		return s.cursor
	}
	if s.shape_dragging {
		return .Move
	}
	if !raster.rect_empty(toolbar_rect(s)) && toolbar_hit(s, s.pointer) != .None {
		return .Default
	}
	if s.tool != .Select {
		return .Crosshair
	}
	h := hit_test(s, s.pointer)
	if h == .None {
		if topmost_hit(s, s.pointer) != NO_SHAPE {
			return .Move
		}
		return .Crosshair
	}
	return cursor_for(h)
}

// Handles a pointer move; returns the dirty rect.
pointer_move :: proc(s: ^State, e: Pointer_Move) -> raster.Rect {
	previous_pointer := s.pointer
	s.pointer = e.pos
	if s.shape_dragging {
		return move_selected_shape(s, previous_pointer, e.pos)
	}
	if s.drawing.kind != .Select {
		if s.drawing.kind == .Pen || s.drawing.kind == .Marker {
			return append_point(s, e.pos)
		}
		previous := live_bounds(s)
		s.drawing.b = e.pos
		return raster.rect_union(previous, live_bounds(s))
	}
	if s.drag.active {
		return drag_update(s)
	}
	return {}
}

// Handles a left-button press or release; returns the dirty rect and any finish.
pointer_button :: proc(s: ^State, e: Pointer_Button) -> (dirty: raster.Rect, finish: Finish) {
	s.pointer = e.pos
	if e.pressed {
		return press(s, e.pos)
	}
	return release(s)
}

// Handles a press: toolbar, shape tools, select tool, or selection.
@(private)
press :: proc(s: ^State, p: Point) -> (dirty: raster.Rect, finish: Finish) {
	if s.drag.active || s.shape_dragging || s.drawing.kind != .Select {
		return {}, .None
	}
	button := toolbar_hit(s, p)
	if button != .None {
		return press_button(s, button)
	}
	if s.tool == .Select {
		hit := topmost_hit(s, p)
		if hit != NO_SHAPE {
			if s.selected != hit {
				dirty = raster.rect_union(
					grow_ui(s, shape_bounds(s, s.selected)),
					grow_ui(s, shape_bounds(s, hit)),
				)
				s.selected = hit
				s.style = s.shapes[int(u32(hit))].style
			}
			s.shape_dragging = true
			s.shape_drag_start = p
			return raster.rect_union(dirty, grow_ui(s, toolbar_rect(s))), .None
		}
	}
	if s.tool != .Select {
		dirty = grow_ui(s, toolbar_rect(s))
		start_shape(s, p)
		return dirty, .None
	}
	// Selection behavior (M3).
	handle := hit_test(s, p)
	if handle == .None && !raster.rect_empty(s.selection) {
		dirty = raster.pixels_bounds(s.image)
		s.selection = {}
	}
	s.drag = Drag {
		active    = true,
		handle    = handle,
		start     = p,
		start_sel = s.selection,
	}
	return dirty, .None
}

// Handles a release: finish a shape, commit a move, or finish a selection drag.
@(private)
release :: proc(s: ^State) -> (dirty: raster.Rect, finish: Finish) {
	if s.shape_dragging {
		return finish_shape_move(s), .None
	}
	if s.drawing.kind != .Select {
		return raster.rect_union(s.handoff_previous, finish_shape(s)), .None
	}
	if s.drag.active {
		if s.drag.handle == .None && s.selection.w < 2 && s.selection.h < 2 {
			dirty = raster.rect_union(dirty, dirty_change(s, s.selection, {}))
			s.selection = {}
		}
		s.drag = {}
		dirty = raster.rect_union(dirty, grow_ui(s, toolbar_rect(s)))
	}
	return dirty, .None
}

// Ends a shape move, recording the move in history.
@(private)
finish_shape_move :: proc(s: ^State) -> raster.Rect {
	s.shape_dragging = false
	if s.selected == NO_SHAPE {
		return {}
	}
	dx := s.pointer[0] - s.shape_drag_start[0]
	dy := s.pointer[1] - s.shape_drag_start[1]
	if dx == 0 && dy == 0 {
		return {}
	}
	shape := shape_mut(s, s.selected)
	if shape == nil {
		return {}
	}
	shape.offset[0] += dx
	shape.offset[1] += dy
	push_edit(s, Edit_Move{id = s.selected, delta = {dx, dy}})
	dirty := grow_ui(s, shape_bounds(s, s.selected))
	rebuild_layer(s, dirty)
	return dirty
}

// Moves the selected shape by the pointer delta during a move drag.
@(private)
move_selected_shape :: proc(s: ^State, from, to: Point) -> raster.Rect {
	if s.selected == NO_SHAPE {
		return {}
	}
	shape := shape_mut(s, s.selected)
	if shape == nil {
		return {}
	}
	before := shape_bounds(s, s.selected)
	shape.offset[0] += to[0] - from[0]
	shape.offset[1] += to[1] - from[1]
	after := shape_bounds(s, s.selected)
	dirty := raster.rect_union(before, after)
	rebuild_layer(s, dirty)
	return dirty
}

// Handles a key press; returns the dirty rect and any finish.
key_press :: proc(s: ^State, e: Key_Press) -> (dirty: raster.Rect, finish: Finish) {
	switch e.key {
	case .Escape:
		return {}, .Cancel
	case .Enter:
		return {}, .Copy
	case .Left:
		return move_selection(s, -arrow_step(e), 0), .None
	case .Right:
		return move_selection(s, arrow_step(e), 0), .None
	case .Up:
		return move_selection(s, 0, -arrow_step(e)), .None
	case .Down:
		return move_selection(s, 0, arrow_step(e)), .None
	case .Delete, .Backspace:
		return delete_selected(s), .None
	case .Char:
		if e.ctrl && e.char == 's' {
			return {}, .Save
		}
		return char_key(s, e), .None
	case .None:
	}
	return {}, .None
}

// Handles tool, color, width and undo/redo shortcuts.
@(private)
char_key :: proc(s: ^State, e: Key_Press) -> raster.Rect {
	if e.ctrl {
		switch e.char {
		case 'z':
			if e.shift {
				return redo(s)
			}
			return undo(s)
		case 'y':
			return redo(s)
		}
		return {}
	}
	switch e.char {
	case 'v':
		return set_tool(s, .Select)
	case 'r':
		return set_tool(s, .Rectangle)
	case 'e':
		return set_tool(s, .Ellipse)
	case 'l':
		return set_tool(s, .Line)
	case 'a':
		return set_tool(s, .Arrow)
	case 'p':
		return set_tool(s, .Pen)
	case 'm':
		return set_tool(s, .Marker)
	case '[':
		return step_width(s, -1)
	case ']':
		return step_width(s, 1)
	case '1' ..= '8':
		return select_color(s, int(e.char - '1'))
	}
	return {}
}

// Returns how far an arrow key moves the selection.
arrow_step :: proc "contextless" (e: Key_Press) -> i32 {
	return 10 if e.shift else 1
}
