package editor

import "../raster"

// Handles a pointer move; returns the dirty rect.
pointer_move :: proc(s: ^State, e: Pointer_Move) -> raster.Rect {
	if s.wheel.open {
		return wheel_pointer_move(s, e.pos)
	}
	s.pointer = e.pos
	dirty := hover_update(s, e.pos)
	if s.panel_slider || s.panel_drag.active {
		return raster.rect_union(dirty, panel_move(s, e.pos))
	}
	if s.transform.active {
		return raster.rect_union(dirty, transform_update(s, e.pos, s.shift_held))
	}
	if s.badge_dragging {
		return raster.rect_union(dirty, badge_move(s, e.pos, s.shift_held))
	}
	if s.shape_dragging {
		return raster.rect_union(dirty, move_picked(s, e.pos))
	}
	if s.marquee.active {
		return raster.rect_union(dirty, marquee_update(s, e.pos))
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
	if s.panel_open && point_in(panel_rect(s), e.pos) {
		return raster.rect_union(dirty, panel_hover_update(s, e.pos))
	}
	if s.panel_open && s.hover_shape != NO_SHAPE {
		return raster.rect_union(dirty, panel_hover_update(s, e.pos))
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
	if s.drag.active ||
	   s.shape_dragging ||
	   s.badge_dragging ||
	   s.transform.active ||
	   s.drawing.kind != .Select {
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
		dirty = raster.rect_union(dirty, grow_ui(s, symbol_panel_rect(s)))
		s.symbol_picker.open = false
	}
	button := toolbar_hit(s, p)
	if button != .None {
		d, f := press_button(s, button)
		return raster.rect_union(dirty, d), f
	}
	// The layers panel takes all pointer input inside its rect.
	if s.panel_open && point_in(panel_rect(s), p) {
		return raster.rect_union(dirty, panel_press(s, p)), .None
	}
	// 1. Transform handle.
	th := transform_hit(s, p)
	if th != .None {
		transform_begin(s, th)
		return raster.rect_union(dirty, grow_ui(s, transform_dirty_rect(s))), .None
	}
	// 2. Selection handle (the eight resize handles, not the interior).
	handle := hit_test(s, p)
	if handle != .None && handle != .Inside {
		s.drag = Drag {
			active    = true,
			handle    = handle,
			start     = p,
			start_sel = s.selection,
		}
		return dirty, .None
	}
	// 3. Selection border band (not a handle): move the capture selection.
	if on_selection_border(s, p) {
		s.drag = Drag {
			active    = true,
			handle    = .Inside,
			start     = p,
			start_sel = s.selection,
		}
		return dirty, .None
	}
	// 4. Outside the selection starts a new selection. With no selection yet, the
	// Select tool starts one and the other tools draw (no area to be outside of).
	if !raster.rect_empty(s.selection) && !point_in(s.selection, p) {
		dirty = raster.rect_union(dirty, dirty_change(s, s.selection, {}))
		s.drag = Drag {
			active    = true,
			handle    = .None,
			start     = p,
			start_sel = s.selection,
		}
		return dirty, .None
	}
	if raster.rect_empty(s.selection) && (s.tool == .Select || s.tool == .Crop) {
		s.drag = Drag {
			active    = true,
			handle    = .None,
			start     = p,
			start_sel = s.selection,
		}
		return dirty, .None
	}
	// 5. Armed symbol.
	if s.symbol_index >= 0 {
		d, f := place_symbol(s, p)
		s.symbol_index = -1
		return raster.rect_union(dirty, d), f
	}
	// 6. The active tool.
	if s.tool == .Crop {
		s.drag = Drag {
			active    = true,
			handle    = .Inside,
			start     = p,
			start_sel = s.selection,
		}
		return dirty, .None
	}
	if s.tool == .Select {
		return press_select(s, p), .None
	}
	if s.tool == .Text {
		d, f := press_text(s, p)
		return raster.rect_union(dirty, d), f
	}
	if s.tool == .Badge {
		d, f := press_badge(s, p)
		return raster.rect_union(dirty, d), f
	}
	// A drawing tool clears the picks and starts a shape.
	if len(s.picked) > 0 {
		dirty = raster.rect_union(dirty, clear_picks_dirty(s))
	}
	dirty = raster.rect_union(dirty, grow_ui(s, toolbar_rect(s)))
	start_shape(s, p)
	return dirty, .None
}

// press_select picks shapes, starts a move, or starts a marquee (Select tool).
@(private)
press_select :: proc(s: ^State, p: Point) -> raster.Rect {
	dirty: raster.Rect
	hit := topmost_pickable(s, p)
	if hit != NO_SHAPE {
		if s.shift_held {
			toggle_pick(s, hit)
			dirty = raster.rect_union(dirty, transform_dirty_rect(s))
			return dirty
		}
		if !is_picked(s, hit) {
			dirty = raster.rect_union(dirty, transform_dirty_rect(s))
			pick_one(s, hit)
			s.color = s.shapes[int(u32(hit))].style.color
		}
		begin_move(s, p)
		return raster.rect_union(dirty, transform_dirty_rect(s))
	}
	// Empty space: clear picks unless Shift, then start a marquee.
	dirty = raster.rect_union(dirty, transform_dirty_rect(s))
	if !s.shift_held {
		pick_clear(s)
	}
	marquee_begin(s, p, s.shift_held)
	return dirty
}

// begin_move captures the picked shapes' offsets for a Select-tool move.
@(private)
begin_move :: proc(s: ^State, p: Point) {
	s.shape_dragging = true
	s.shape_drag_start = p
	clear(&s.move_ids)
	clear(&s.move_offsets)
	for id in s.picked {
		shape := shape_mut(s, id)
		if shape == nil || !shape.alive {
			continue
		}
		append(&s.move_ids, id)
		append(&s.move_offsets, shape.offset)
	}
}

// clear_picks_dirty returns the dirty rect for clearing all picks.
@(private)
clear_picks_dirty :: proc(s: ^State) -> raster.Rect {
	dirty := transform_dirty_rect(s)
	pick_clear(s)
	return dirty
}


// Handles a release: finish a badge, transform, shape, move, marquee or selection drag.
@(private)
release :: proc(s: ^State) -> (dirty: raster.Rect, finish: Finish) {
	if s.panel_slider || s.panel_drag.active {
		return panel_release(s), .None
	}
	if s.transform.active {
		return transform_finish(s), .None
	}
	if s.badge_dragging {
		return badge_finish(s), .None
	}
	if s.shape_dragging {
		return finish_picked_move(s), .None
	}
	if s.marquee.active {
		return marquee_end(s), .None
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

// Moves the picked shapes by the pointer delta during a move drag.
@(private)
move_picked :: proc(s: ^State, to: Point) -> raster.Rect {
	if !s.shape_dragging {
		return {}
	}
	dx := to[0] - s.shape_drag_start[0]
	dy := to[1] - s.shape_drag_start[1]
	dirty: raster.Rect
	for id, i in s.move_ids {
		shape := shape_mut(s, id)
		if shape == nil || !shape.alive {
			continue
		}
		before := shape_bounds(s, id)
		shape.offset = s.move_offsets[i] + Point{dx, dy}
		invalidate_effect_cache(shape)
		after := shape_bounds(s, id)
		dirty = raster.rect_union(dirty, raster.rect_union(before, after))
	}
	if raster.rect_empty(dirty) {
		return {}
	}
	rebuild_layer(s, dirty)
	return grow_ui(s, dirty)
}

// Marks an effect cache invalid so only its outline shows while moving.
@(private)
invalidate_effect_cache :: proc(shape: ^Shape) {
	switch k in shape.kind {
	case Blur_Shape:
		b := k
		b.cache_valid = false
		shape.kind = b
	case Pixelate_Shape:
		p := k
		p.cache_valid = false
		shape.kind = p
	case Rect_Shape,
	     Ellipse_Shape,
	     Line_Shape,
	     Arrow_Shape,
	     Pen_Shape,
	     Marker_Shape,
	     Text_Shape,
	     Badge_Shape:
	}
}

// Ends a picked-shape move, recording one Edit_Move per shape as a group.
@(private)
finish_picked_move :: proc(s: ^State) -> raster.Rect {
	s.shape_dragging = false
	dx := s.pointer[0] - s.shape_drag_start[0]
	dy := s.pointer[1] - s.shape_drag_start[1]
	dirty: raster.Rect
	members := 0
	if dx != 0 || dy != 0 {
		for id, i in s.move_ids {
			shape := shape_mut(s, id)
			if shape == nil || !shape.alive {
				continue
			}
			before := shape_bounds(s, id)
			shape.offset = s.move_offsets[i] + Point{dx, dy}
			push_edit_direct(s, Edit_Move{id = id, delta = {dx, dy}})
			members += 1
			effect_recompute(s, id)
			dirty = raster.rect_union(dirty, raster.rect_union(before, shape_bounds(s, id)))
		}
		if members > 1 {
			append(&s.undo_stack, Edit_Group{count = u32(members)})
		}
	}
	if members == 0 {
		// The pointer returned to its start: offsets are restored, but effect
		// caches were invalidated during the drag, so recompute them.
		for id in s.move_ids {
			effect_recompute(s, id)
			if shape := shape_mut(s, id); shape != nil && is_effect(shape) {
				dirty = raster.rect_union(dirty, shape_bounds(s, id))
			}
		}
	}
	clear(&s.move_ids)
	clear(&s.move_offsets)
	if !raster.rect_empty(dirty) {
		rebuild_layer(s, dirty)
		dirty = grow_ui(s, dirty)
	}
	return dirty
}
