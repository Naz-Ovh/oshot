package editor

import "../raster"
import "core:math"

// Applies a batch of events and reports what changed.
update :: proc(s: ^State, events: []Event) -> (result: Update_Result) {
	old_selection := s.selection
	old_label := size_label_rect(s)
	old_toolbar := toolbar_rect(s)
	old_symbols := symbol_panel_rect(s)
	old_selected := s.selected
	old_selected_box := grow_ui(s, shape_bounds(s, s.selected))
	old_caret := caret_rect(s)
	old_hud := size_hud_rect(s)
	old_ring := pointer_ring_rect(s)
	old_tooltip := tooltip_rect(s)
	old_wheel := wheel_dirty_rect(s)
	s.hud.changed = false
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
			s.shift_held = e.shift
			dirty, finish := key_press(s, e)
			result.dirty = raster.rect_union(result.dirty, dirty)
			if finish != .None {
				result.finish = finish
				finished = true
			}
		case Text_Ready:
			old_dirty := text_ready_dirty(s, e)
			apply_text_ready(s, e)
			// A new bitmap must be redrawn into the layer before the next present.
			d := raster.rect_union(old_dirty, text_ready_dirty(s, e))
			if !raster.rect_empty(d) {
				rebuild_layer(s, d)
			}
			result.dirty = raster.rect_union(result.dirty, d)
		case Pointer_Scroll:
			result.dirty = raster.rect_union(result.dirty, pointer_scroll(s, e))
		case Timer_Fired:
			#partial switch e.timer {
			case .Hud:
				result.dirty = raster.rect_union(result.dirty, hud_hide(s))
			case .Tooltip:
				result.dirty = raster.rect_union(result.dirty, tooltip_fired(s))
			}
		}
	}
	result.cursor = compute_cursor(s)
	s.cursor = result.cursor
	if old_selection != s.selection {
		result.dirty = raster.rect_union(result.dirty, grow_ui(s, old_label))
		update_size_label(s, &result.dirty)
	}
	ui_pairs := [3][2]raster.Rect {
		{old_toolbar, toolbar_rect(s)},
		{old_symbols, symbol_panel_rect(s)},
		{old_caret, caret_rect(s)},
	}
	for pair in ui_pairs {
		if pair[0] != pair[1] {
			result.dirty = raster.rect_union(
				result.dirty,
				raster.rect_union(grow_ui(s, pair[0]), grow_ui(s, pair[1])),
			)
		}
	}
	new_selected_box := grow_ui(s, shape_bounds(s, s.selected))
	if s.selected != old_selected || new_selected_box != old_selected_box {
		result.dirty = raster.rect_union(
			result.dirty,
			raster.rect_union(old_selected_box, new_selected_box),
		)
	}
	// Dirty a HUD or ring that moved, appeared or disappeared.
	if old_hud != size_hud_rect(s) {
		result.dirty = raster.rect_union(
			result.dirty,
			raster.rect_union(grow_ui(s, old_hud), grow_ui(s, size_hud_rect(s))),
		)
	}
	if old_ring != pointer_ring_rect(s) {
		result.dirty = raster.rect_union(
			result.dirty,
			raster.rect_union(old_ring, pointer_ring_rect(s)),
		)
	}
	// Arm or cancel the HUD timer when the readout changed or hid.
	if s.hud.changed {
		result.timers[.Hud] = Timer_Change {
			action = .Arm,
			ms     = HUD_MS,
		}
	} else if !s.hud.visible && !raster.rect_empty(old_hud) {
		result.timers[.Hud] = Timer_Change {
			action = .Cancel,
		}
	}
	// Dirty a tooltip that moved, appeared or disappeared, and drive its timer.
	if old_tooltip != tooltip_rect(s) {
		result.dirty = raster.rect_union(
			result.dirty,
			raster.rect_union(grow_ui(s, old_tooltip), grow_ui(s, tooltip_rect(s))),
		)
	}
	tooltip_change, tooltip_dirty := tooltip_timer_request(s)
	result.timers[.Tooltip] = tooltip_change
	result.dirty = raster.rect_union(result.dirty, tooltip_dirty)
	// Dirty a color wheel that moved, appeared or disappeared.
	if old_wheel != wheel_dirty_rect(s) {
		result.dirty = raster.rect_union(
			result.dirty,
			raster.rect_union(old_wheel, wheel_dirty_rect(s)),
		)
	}
	result.text_requests = collect_requests(s)
	return
}

// pointer_scroll resizes the active size by the wheel's steps, ignored while the wheel is open.
@(private)
pointer_scroll :: proc(s: ^State, e: Pointer_Scroll) -> raster.Rect {
	if s.wheel.open {
		return {}
	}
	s.pointer = e.pos
	return step_size(s, e.steps)
}

// Keeps the size label run in sync with the selection size.
@(private)
update_size_label :: proc(s: ^State, dirty: ^raster.Rect) {
	if raster.rect_empty(s.selection) {
		return
	}
	w := i32(math.round(f64(f32(s.selection.w) / s.ui_scale)))
	h := i32(math.round(f64(f32(s.selection.h) / s.ui_scale)))
	text := concat3(int_text(u32(w)), " × ", int_text(u32(h)))
	if s.size_label == NO_RUN {
		s.size_label = new_run(s, text, 12 * s.ui_scale, 0xFFFF_FFFF)
		return
	}
	run := &s.runs[int(u32(s.size_label))]
	if run_text(s, run^) != text {
		set_run_text(s, s.size_label, text)
	}
	dirty^ = raster.rect_union(dirty^, grow_ui(s, size_label_rect(s)))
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
	if topmost_hit(s, s.pointer) != NO_SHAPE {
		return .Move
	}
	h := hit_test(s, s.pointer)
	if h == .None {
		return .Crosshair
	}
	return cursor_for(h)
}

// Handles a pointer move; returns the dirty rect.
pointer_move :: proc(s: ^State, e: Pointer_Move) -> raster.Rect {
	if s.wheel.open {
		return wheel_pointer_move(s, e.pos)
	}
	s.pointer = e.pos
	dirty := hover_update(s, e.pos)
	if s.badge_dragging {
		return raster.rect_union(dirty, badge_move(s, e.pos, s.shift_held))
	}
	if s.shape_dragging {
		return raster.rect_union(dirty, move_selected_shape(s, e.pos))
	}
	if s.drawing.kind != .Select {
		if s.drawing.kind == .Pen || s.drawing.kind == .Marker {
			return raster.rect_union(dirty, append_point(s, e.pos))
		}
		previous := live_bounds(s)
		s.drawing.b = e.pos
		return raster.rect_union(dirty, raster.rect_union(previous, live_bounds(s)))
	}
	if s.drag.active {
		return raster.rect_union(dirty, drag_update(s))
	}
	return dirty
}

// hover_update tracks the hovered toolbar button; returns the dirty rect of the change.
@(private)
hover_update :: proc(s: ^State, p: Point) -> raster.Rect {
	next := toolbar_hit(s, p)
	if next == s.hover {
		return {}
	}
	previous := s.hover
	s.hover = next
	dirty: raster.Rect
	if previous != .None {
		dirty = raster.rect_union(dirty, toolbar_button_rect(s, previous))
	}
	if next != .None {
		dirty = raster.rect_union(dirty, toolbar_button_rect(s, next))
	}
	// The tooltip hides whenever the pointer moves to a different button or leaves.
	dirty = raster.rect_union(dirty, tooltip_move(s, next))
	return dirty
}

// Handles a pointer button press or release; returns the dirty rect and any finish.
pointer_button :: proc(s: ^State, e: Pointer_Button) -> (dirty: raster.Rect, finish: Finish) {
	s.pointer = e.pos
	if s.wheel.open {
		return wheel_button(s, e), .None
	}
	if e.button == .Right {
		// With the wheel closed, a right press opens it; the matching release is handled above.
		if e.pressed {
			return wheel_open_state(s, e.pos), .None
		}
		return {}, .None
	}
	if e.button != .Left {
		return {}, .None
	}
	if e.pressed {
		return press(s, e.pos)
	}
	return release(s)
}

// wheel_button handles a left or right button while the wheel is open.
@(private)
wheel_button :: proc(s: ^State, e: Pointer_Button) -> raster.Rect {
	switch e.button {
	case .Right:
		s.wheel.right_down = false
		s.wheel.hover_ok = false
		// Releasing a drag over a block picks it; a press-and-release without moving leaves it open.
		if s.wheel.moved {
			dirty := wheel_pick(s, e.pos)
			return raster.rect_union(dirty, wheel_close(s))
		}
		return {}
	case .Left:
		if e.pressed {
			dirty := wheel_pick(s, e.pos)
			return raster.rect_union(dirty, wheel_close(s))
		}
		return {}
	case .Middle:
		return {}
	}
	return {}
}

// Handles a press: symbols panel, toolbar, shape tools, select tool, or selection.
@(private)
press :: proc(s: ^State, p: Point) -> (dirty: raster.Rect, finish: Finish) {
	if s.drag.active || s.shape_dragging || s.badge_dragging || s.drawing.kind != .Select {
		return {}, .None
	}
	// A click elsewhere ends the current typing session.
	if s.typed.active {
		hit := topmost_hit(s, p)
		if hit != s.typed.shape {
			dirty = raster.rect_union(dirty, end_typing(s))
		}
	}
	// Symbols panel takes priority while open.
	if s.symbol_picker.open {
		idx := symbol_hit(s, p)
		if idx >= 0 {
			s.symbol_index = idx
			panel := symbol_panel_rect(s)
			s.symbol_picker.open = false
			s.tool = .Select
			return raster.rect_union(dirty, grow_ui(s, panel)), .None
		}
		// A press outside the panel closes it.
		dirty = raster.rect_union(dirty, grow_ui(s, symbol_panel_rect(s)))
		s.symbol_picker.open = false
	}
	button := toolbar_hit(s, p)
	if button != .None {
		d, f := press_button(s, button)
		return raster.rect_union(dirty, d), f
	}
	// Text tool: click places a new text shape (or edits an existing one).
	if s.tool == .Text {
		d, f := press_text(s, p)
		return raster.rect_union(dirty, d), f
	}
	// Badge tool: click places the next numbered badge.
	if s.tool == .Badge {
		d, f := press_badge(s, p)
		return raster.rect_union(dirty, d), f
	}
	// A chosen symbol places as a text shape on the next click.
	if s.symbol_index >= 0 {
		d, f := place_symbol(s, p)
		s.symbol_index = -1
		return raster.rect_union(dirty, d), f
	}
	if s.tool == .Select {
		hit := topmost_hit(s, p)
		if hit != NO_SHAPE {
			if s.selected != hit {
				dirty = raster.rect_union(
					dirty,
					raster.rect_union(
						grow_ui(s, shape_bounds(s, s.selected)),
						grow_ui(s, shape_bounds(s, hit)),
					),
				)
				s.selected = hit
				s.style = s.shapes[int(u32(hit))].style
			}
			s.shape_dragging = true
			s.shape_drag_start = p
			s.shape_drag_start_offset = s.shapes[int(u32(hit))].offset
			return raster.rect_union(dirty, grow_ui(s, toolbar_rect(s))), .None
		}
	}
	if s.tool != .Select {
		dirty = raster.rect_union(dirty, grow_ui(s, toolbar_rect(s)))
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

// Handles a release: finish a badge, shape, move or selection drag.
@(private)
release :: proc(s: ^State) -> (dirty: raster.Rect, finish: Finish) {
	if s.badge_dragging {
		return badge_finish(s), .None
	}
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
	shape := shape_mut(s, s.selected)
	if shape == nil {
		return {}
	}
	before := shape_bounds(s, s.selected)
	shape.offset = s.shape_drag_start_offset + Point{dx, dy}
	if dx != 0 || dy != 0 {
		push_edit(s, Edit_Move{id = s.selected, delta = {dx, dy}})
	}
	// Effects recompute their cache at the new position.
	effect_recompute(s, s.selected)
	dirty := grow_ui(s, raster.rect_union(before, shape_bounds(s, s.selected)))
	rebuild_layer(s, dirty)
	return dirty
}

// Moves the selected shape by the pointer delta during a move drag.
@(private)
move_selected_shape :: proc(s: ^State, to: Point) -> raster.Rect {
	if s.selected == NO_SHAPE {
		return {}
	}
	shape := shape_mut(s, s.selected)
	if shape == nil {
		return {}
	}
	before := shape_bounds(s, s.selected)
	shape.offset = s.shape_drag_start_offset + (to - s.shape_drag_start)
	// Effects show only an outline while moving; the cache is recomputed on release.
	switch k in shape.kind {
	case Blur_Shape:
		blur := k
		blur.cache_valid = false
		shape.kind = blur
	case Pixelate_Shape:
		px := k
		px.cache_valid = false
		shape.kind = px
	case Rect_Shape,
	     Ellipse_Shape,
	     Line_Shape,
	     Arrow_Shape,
	     Pen_Shape,
	     Marker_Shape,
	     Text_Shape,
	     Badge_Shape:
	}
	after := shape_bounds(s, s.selected)
	dirty := raster.rect_union(before, after)
	rebuild_layer(s, dirty)
	return grow_ui(s, dirty)
}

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
	case '1' ..= '8':
		return select_color(s, int(e.char - '1'))
	}
	return {}
}

// Returns how far an arrow key moves the selection.
arrow_step :: proc "contextless" (e: Key_Press) -> i32 {
	return 10 if e.shift else 1
}
