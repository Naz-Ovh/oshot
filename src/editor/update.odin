package editor

import "../raster"
import "core:math"

// Applies a batch of events and reports what changed.
update :: proc(s: ^State, events: []Event) -> (result: Update_Result) {
	old_selection := s.selection
	old_label := size_label_rect(s)
	old_toolbar := toolbar_rect(s)
	old_symbols := symbol_panel_rect(s)
	old_selected_box := transform_dirty_rect(s)
	old_caret := caret_rect(s)
	old_hud := size_hud_rect(s)
	old_ring := pointer_ring_rect(s)
	old_tooltip := tooltip_rect(s)
	old_wheel := wheel_dirty_rect(s)
	old_panel := panel_rect(s)
	old_hover_outline := hover_outline_rect(s)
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
			s.ctrl_held = e.ctrl
			dirty, finish := key_press(s, e)
			result.dirty = raster.rect_union(result.dirty, dirty)
			if finish != .None {
				result.finish = finish
				finished = true
			}
		case Modifiers_Changed:
			s.shift_held = e.shift
			s.ctrl_held = e.ctrl
			if s.transform.active {
				result.dirty = raster.rect_union(
					result.dirty,
					transform_update(s, s.pointer, s.shift_held),
				)
			} else if s.badge_dragging {
				result.dirty = raster.rect_union(
					result.dirty,
					badge_move(s, s.pointer, s.shift_held),
				)
			} else if s.marquee.active {
				result.dirty = raster.rect_union(result.dirty, marquee_update(s, s.pointer))
			}
		case Text_Ready:
			old_dirty := text_ready_dirty(s, e)
			apply_text_ready(s, e)
			// A new bitmap must be redrawn into the layer before the next present.
			d := raster.rect_union(old_dirty, text_ready_dirty(s, e))
			d = raster.rect_union(d, panel_text_ready_dirty(s, e.run))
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
	// Dirty a transform UI or marquee that moved, appeared or disappeared.
	if old_selected_box != transform_dirty_rect(s) {
		result.dirty = raster.rect_union(
			result.dirty,
			raster.rect_union(old_selected_box, transform_dirty_rect(s)),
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
			raster.rect_union(grow_ui(s, old_ring), grow_ui(s, pointer_ring_rect(s))),
		)
	}
	// Arm or cancel the HUD timer when the readout changed or hid.
	if s.hud.changed {
		result.dirty = raster.rect_union(result.dirty, grow_ui(s, size_hud_rect(s)))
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
	// Dirty a layers panel or hover outline that moved, appeared or disappeared.
	if old_panel != panel_rect(s) {
		result.dirty = raster.rect_union(
			result.dirty,
			raster.rect_union(grow_ui(s, old_panel), grow_ui(s, panel_rect(s))),
		)
	}
	if old_hover_outline != hover_outline_rect(s) {
		result.dirty = raster.rect_union(
			result.dirty,
			raster.rect_union(old_hover_outline, hover_outline_rect(s)),
		)
	}
	// Dirty a color wheel that moved, appeared or disappeared.
	if old_wheel != wheel_dirty_rect(s) {
		result.dirty = raster.rect_union(
			result.dirty,
			raster.rect_union(old_wheel, wheel_dirty_rect(s)),
		)
	}
	sync_panel_texts(s)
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
	if s.panel_open && point_in(panel_list_rect(s), e.pos) {
		return panel_scroll_by(s, e.steps)
	}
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
	if s.drag.active || s.shape_dragging || s.transform.active || s.marquee.active {
		return s.cursor
	}
	if !raster.rect_empty(toolbar_rect(s)) && toolbar_hit(s, s.pointer) != .None {
		return .Default
	}
	if s.tool == .Crop {
		handle := hit_test(s, s.pointer)
		if handle == .None {
			return .Crosshair
		}
		return cursor_for(handle)
	}
	if s.tool != .Select {
		return .Crosshair
	}
	h := transform_hit(s, s.pointer)
	if h != .None {
		return cursor_for_transform(h)
	}
	if topmost_pickable(s, s.pointer) != NO_SHAPE {
		return .Move
	}
	handle := hit_test(s, s.pointer)
	if handle == .None {
		return .Crosshair
	}
	return cursor_for(handle)
}

// cursor_for_transform maps a transform handle to a resize or move cursor.
@(private)
cursor_for_transform :: proc "contextless" (h: Transform_Handle) -> Cursor {
	switch h {
	case .N, .S:
		return .Resize_NS
	case .E, .W:
		return .Resize_EW
	case .NW, .SE:
		return .Resize_NWSE
	case .NE, .SW:
		return .Resize_NESW
	case .A, .B, .Tip:
		return .Move
	case .None:
	}
	return .Move
}
