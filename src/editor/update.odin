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
	if !s.drag.active {
		result.cursor = cursor_for(hit_test(s, s.pointer))
	} else {
		result.cursor = s.cursor
	}
	s.cursor = result.cursor
	return
}

// Handles a pointer move; returns the dirty rect.
pointer_move :: proc(s: ^State, e: Pointer_Move) -> raster.Rect {
	s.pointer = e.pos
	if s.drag.active {
		return drag_update(s)
	}
	return {}
}

// Handles a left-button press or release; returns the dirty rect and any finish.
pointer_button :: proc(s: ^State, e: Pointer_Button) -> (dirty: raster.Rect, finish: Finish) {
	s.pointer = e.pos
	if e.pressed {
		if s.drag.active {
			return {}, .None
		}
		handle := hit_test(s, e.pos)
		if handle == .None && !raster.rect_empty(s.selection) {
			// A press outside the selection starts a new one and drops the old.
			dirty = raster.pixels_bounds(s.image)
			s.selection = {}
		}
		s.drag = Drag {
			active    = true,
			handle    = handle,
			start     = e.pos,
			start_sel = s.selection,
		}
		return dirty, .None
	}
	// Release.
	if s.drag.active {
		if s.drag.handle == .None && s.selection.w < 2 && s.selection.h < 2 {
			dirty = raster.rect_union(dirty, dirty_change(s, s.selection, {}))
			s.selection = {}
		}
		s.drag = {}
	}
	return dirty, .None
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
		return {}, .None
	case .Char:
		if e.ctrl && e.char == 's' {
			return {}, .Save
		}
	case .None:
	}
	return {}, .None
}

// Returns how far an arrow key moves the selection.
arrow_step :: proc "contextless" (e: Key_Press) -> i32 {
	return 10 if e.shift else 1
}
