package editor

import "../raster"

// Handles a key press; returns the dirty rect and any finish.
key_press :: proc(s: ^State, e: Key_Press) -> (dirty: raster.Rect, finish: Finish) {
	// Typing mode captures most keys; Enter, Esc or Ctrl+Enter end it.
	if s.typed.active {
		switch e.key {
		case .Escape:
			return end_typing(s), .None
		case .Enter:
			// Shift+Enter starts a new line; Enter or Ctrl+Enter ends typing.
			if e.shift {
				return type_edit(s, .Enter, true), .None
			}
			return end_typing(s), .None
		case .Backspace:
			// Ctrl+Backspace deletes the word before the caret.
			if e.ctrl {
				return type_delete_word(s), .None
			}
			return type_edit(s, e.key, e.shift), .None
		case .Delete, .Left, .Right:
			return type_edit(s, e.key, e.shift), .None
		case .Char:
			if e.ctrl {
				// Keep the editor-wide shortcuts while typing.
				if e.char == 'c' {
					return end_typing(s), .Copy
				}
				if e.char == 's' {
					return end_typing(s), .Save
				}
				if e.char == 'z' || e.char == 'y' {
					d := end_typing(s)
					return raster.rect_union(d, char_key(s, e)), .None
				}
				return {}, .None
			}
			r := e.text
			if r == 0 {
				r = e.char
			}
			if r >= 0x20 {
				return type_rune(s, r), .None
			}
			return {}, .None
		case .Up, .Down, .None:
		}
		return {}, .None
	}
	switch e.key {
	case .Escape:
		if s.wheel.open {
			return wheel_close(s), .None
		}
		if s.symbol_picker.open {
			return toggle_symbols(s), .None
		}
		if s.symbol_index >= 0 {
			s.symbol_index = -1
			return {}, .None
		}
		if len(s.picked) > 0 {
			return clear_picks_dirty(s), .None
		}
		if s.panel_open {
			return toggle_panel(s), .None
		}
		return {}, .Cancel
	case .Enter:
		return {}, .Copy
	case .Left:
		return nudge(s, -arrow_step(e), 0), .None
	case .Right:
		return nudge(s, arrow_step(e), 0), .None
	case .Up:
		return nudge(s, 0, -arrow_step(e)), .None
	case .Down:
		return nudge(s, 0, arrow_step(e)), .None
	case .Delete, .Backspace:
		return delete_selected(s), .None
	case .Char:
		if e.ctrl && e.char == 'c' {
			return {}, .Copy
		}
		if e.ctrl && e.char == 's' {
			return {}, .Save
		}
		return char_key(s, e), .None
	case .None:
	}
	return {}, .None
}

// nudge moves the picked shapes (or the capture selection) by dx, dy.
nudge :: proc(s: ^State, dx, dy: i32) -> raster.Rect {
	if len(s.picked) > 0 {
		return move_picked_nudge(s, f32(dx), f32(dy))
	}
	return move_selection(s, dx, dy)
}

// move_picked_nudge moves picked shapes by a fixed delta as one undo step.
@(private)
move_picked_nudge :: proc(s: ^State, dx, dy: f32) -> raster.Rect {
	dirty: raster.Rect
	members := 0
	for id in s.picked {
		shape := shape_mut(s, id)
		if shape == nil || !shape.alive {
			continue
		}
		before := shape_bounds(s, id)
		shape.offset[0] += dx
		shape.offset[1] += dy
		push_edit_direct(s, Edit_Move{id = id, delta = {dx, dy}})
		members += 1
		effect_recompute(s, id)
		dirty = raster.rect_union(dirty, raster.rect_union(before, shape_bounds(s, id)))
	}
	if members == 0 {
		return {}
	}
	if members > 1 {
		append(&s.undo_stack, Edit_Group{count = u32(members)})
	}
	rebuild_layer(s, dirty)
	return grow_ui(s, dirty)
}

// Handles tool, color, width and undo/redo shortcuts.
@(private)
char_key :: proc(s: ^State, e: Key_Press) -> raster.Rect {
	if e.alt {
		return {}
	}
	if e.ctrl {
		switch e.char {
		case 'z':
			if e.shift {
				return redo(s)
			}
			return undo(s)
		case 'y':
			return redo(s)
		case 'a':
			return pick_all_visible(s)
		case ']':
			return reorder_picked(s, .Front if e.shift else .Forward)
		case '[':
			return reorder_picked(s, .Back if e.shift else .Backward)
		case '}':
			return reorder_picked(s, .Front)
		case '{':
			return reorder_picked(s, .Back)
		}
		return {}
	}
	switch e.char {
	case 'c':
		return set_tool(s, .Crop)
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
	case 't':
		return set_tool(s, .Text)
	case 'b':
		return set_tool(s, .Badge)
	case 'u':
		return set_tool(s, .Blur)
	case 'x':
		return set_tool(s, .Pixelate)
	case '[':
		return step_size(s, -1)
	case ']':
		return step_size(s, 1)
	case 's':
		return toggle_symbols(s)
	case ' ':
		return toggle_panel(s)
	case '1' ..= '8':
		return select_color(s, int(e.char - '1'))
	}
	return {}
}

// Returns how far an arrow key moves the selection.
arrow_step :: proc "contextless" (e: Key_Press) -> i32 {
	return 10 if e.shift else 1
}
