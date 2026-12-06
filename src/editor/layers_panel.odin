package editor

import "../raster"
import "core:math"

// Layers panel layout constants, in logical pixels.
PANEL_W :: 280
PANEL_HEAD_H :: 44
PANEL_FOOT_H :: 44
PANEL_ROW_H :: 32
PANEL_SUB_H :: 32
PANEL_TOOL_PAD_X :: 14
PANEL_TOOL_PAD_TOP :: 12
PANEL_TOOL_PAD_BOT :: 12
PANEL_TOOL_NAME_H :: 20
PANEL_TOOL_ROW_H :: 22
PANEL_TOOL_GAP :: 10
PANEL_TOOL_LABEL_W :: 64
PANEL_TOOL_VAL_W :: 48
PANEL_LIST_PAD_X :: 6
PANEL_LIST_PAD_Y :: 4
PANEL_FOOT_BTN :: 28
PANEL_CLOSE_BTN :: 24

// panel_hover_update tracks row and footer hover; returns the dirty rect.
panel_hover_update :: proc(s: ^State, p: Point) -> raster.Rect {
	dirty: raster.Rect
	next := panel_row_at(s, p)
	if next != s.hover_shape {
		if s.hover_shape != NO_SHAPE {
			dirty = raster.rect_union(dirty, hover_outline_rect(s))
			dirty = raster.rect_union(dirty, panel_row_rect_for_id(s, s.hover_shape))
		}
		s.hover_shape = next
		if next != NO_SHAPE {
			dirty = raster.rect_union(dirty, hover_outline_rect(s))
			dirty = raster.rect_union(dirty, panel_row_rect_for_id(s, next))
		}
	}
	foot := panel_footer_at(s, p)
	if foot != s.panel_foot_hover {
		if s.panel_foot_hover != .None {
			dirty = raster.rect_union(dirty, panel_footer_button_rect(s, s.panel_foot_hover))
		}
		s.panel_foot_hover = foot
		if foot != .None {
			dirty = raster.rect_union(dirty, panel_footer_button_rect(s, foot))
		}
	}
	return dirty
}

// panel_slide applies the size slider at pointer x.
panel_slide :: proc(s: ^State, x: f32) -> raster.Rect {
	target, ok := size_target(s)
	if !ok {
		return {}
	}
	track := panel_track_rect(s)
	if raster.rect_empty(track) || track.w <= 0 {
		return {}
	}
	frac := clamp((x - f32(track.x)) / f32(track.w), 0, 1)
	lo := SIZE_MIN[target.kind]
	hi := SIZE_MAX[target.kind]
	rungs: [len(SIZE_LADDER)]f32
	n := ladder_rungs(rungs[:], lo, hi)
	if n == 0 {
		return {}
	}
	want_index := int(math.round(frac * f32(n - 1)))
	snapped := size_step(target.size, 0, lo, hi)
	current_index := 0
	for r, i in rungs[:n] {
		if r == snapped {
			current_index = i
		}
	}
	steps := i32(want_index - current_index)
	if steps == 0 {
		return {}
	}
	return step_size(s, steps)
}

// panel_toggle_hidden flips a shape's visibility as one undo step.
panel_toggle_hidden :: proc(s: ^State, id: Shape_Id) -> raster.Rect {
	shape := shape_mut(s, id)
	if shape == nil || !shape.alive {
		return {}
	}
	bounds := shape_bounds(s, id)
	shape.hidden = !shape.hidden
	push_edit(s, Edit_Visibility{id = id, hidden = shape.hidden})
	if shape.hidden {
		remove_pick(s, id)
	}
	rebuild_layer(s, bounds)
	return raster.rect_union(grow_ui(s, bounds), grow_ui(s, panel_rect(s)))
}

// panel_delete_shape deletes one shape as one undo step.
panel_delete_shape :: proc(s: ^State, id: Shape_Id) -> raster.Rect {
	shape := shape_mut(s, id)
	if shape == nil || !shape.alive {
		return {}
	}
	bounds := shape_bounds(s, id)
	shape.alive = false
	push_edit(s, Edit_Delete{id = id})
	remove_pick(s, id)
	if s.hover_shape == id {
		s.hover_shape = NO_SHAPE
	}
	rebuild_layer(s, bounds)
	return raster.rect_union(grow_ui(s, bounds), grow_ui(s, panel_rect(s)))
}

// panel_press handles a press inside the panel; returns the dirty rect.
panel_press :: proc(s: ^State, p: Point) -> raster.Rect {
	dirty := panel_hover_update(s, p)
	if point_in(panel_close_rect(s), p) {
		return raster.rect_union(dirty, toggle_panel(s))
	}
	if point_in(panel_track_rect(s), p) {
		s.panel_slider = true
		return raster.rect_union(
			dirty,
			raster.rect_union(grow_ui(s, panel_tool_rect(s)), panel_slide(s, p[0])),
		)
	}
	if point_in(panel_swatch_rect(s), p) {
		sw := panel_swatch_rect(s)
		center := Point{f32(sw.x) + f32(sw.w) / 2, f32(sw.y + sw.h) + 116 * s.ui_scale}
		return raster.rect_union(dirty, wheel_open_state(s, center))
	}
	if act := panel_footer_at(s, p); act != .None {
		if panel_footer_disabled(s, act) {
			return dirty
		}
		switch act {
		case .Front:
			dirty = raster.rect_union(dirty, reorder_picked(s, .Front))
		case .Forward:
			dirty = raster.rect_union(dirty, reorder_picked(s, .Forward))
		case .Backward:
			dirty = raster.rect_union(dirty, reorder_picked(s, .Backward))
		case .Back:
			dirty = raster.rect_union(dirty, reorder_picked(s, .Back))
		case .Delete:
			dirty = raster.rect_union(dirty, delete_selected(s))
		case .None:
		}
		return raster.rect_union(dirty, grow_ui(s, panel_rect(s)))
	}
	id := panel_row_at(s, p)
	if id == NO_SHAPE {
		return dirty
	}
	row := panel_row_rect_for_id(s, id)
	eye, _, _, _, _, del := panel_row_parts(row, s.ui_scale)
	if point_in(eye, p) {
		return raster.rect_union(dirty, panel_toggle_hidden(s, id))
	}
	if point_in(del, p) {
		return raster.rect_union(dirty, panel_delete_shape(s, id))
	}
	s.panel_drag = Panel_Drag {
		active  = true,
		id      = id,
		start_y = p[1],
		gap     = panel_display_index(s, id),
		add     = s.shift_held || s.ctrl_held,
	}
	return dirty
}

// panel_move handles pointer motion owned by the panel.
panel_move :: proc(s: ^State, p: Point) -> raster.Rect {
	if s.panel_slider {
		return raster.rect_union(grow_ui(s, panel_tool_rect(s)), panel_slide(s, p[0]))
	}
	if s.panel_drag.active {
		if !s.panel_drag.dragging {
			if abs(p[1] - s.panel_drag.start_y) < 4 * s.ui_scale {
				return {}
			}
			s.panel_drag.dragging = true
		}
		s.panel_drag.gap = panel_gap_at(s, p)
		return panel_list_rect(s)
	}
	return panel_hover_update(s, p)
}

// panel_release handles a pointer release owned by the panel.
panel_release :: proc(s: ^State) -> raster.Rect {
	if s.panel_slider {
		s.panel_slider = false
		return grow_ui(s, panel_tool_rect(s))
	}
	if !s.panel_drag.active {
		return {}
	}
	d := s.panel_drag
	s.panel_drag = {}
	if !d.dragging {
		if d.add {
			toggle_pick(s, d.id)
		} else {
			pick_one(s, d.id)
			if shape := shape_mut(s, d.id); shape != nil {
				s.color = shape.style.color
			}
		}
		return grow_ui(s, panel_rect(s))
	}
	return panel_reorder_to_gap(s, d.id, d.gap)
}

// panel_reorder_to_gap moves one shape to a display gap as one Edit_Reorder.
panel_reorder_to_gap :: proc(s: ^State, id: Shape_Id, gap: int) -> raster.Rect {
	from_display := panel_display_index(s, id)
	if from_display < 0 {
		return grow_ui(s, panel_rect(s))
	}
	to_display := gap - 1 if gap > from_display else gap
	pick_one(s, id)
	if to_display == from_display {
		return grow_ui(s, panel_rect(s))
	}
	// Display list without the dragged shape, top first.
	after := make([dynamic]Shape_Id, 0, len(s.order), context.temp_allocator)
	defer delete(after)
	for i := len(s.order) - 1; i >= 0; i -= 1 {
		cur := s.order[i]
		if cur == id {
			continue
		}
		if shape := shape_mut(s, cur); shape != nil && shape.alive {
			append(&after, cur)
		}
	}
	from_full := order_index(s, id)
	to_full := 0
	if len(after) > 0 {
		anchor := after[to_display] if to_display < len(after) else after[len(after) - 1]
		index_without := 0
		for oid in s.order {
			if oid == id {
				continue
			}
			if oid == anchor {
				break
			}
			index_without += 1
		}
		to_full = index_without + 1 if to_display < len(after) else index_without
	}
	if to_full == from_full {
		return grow_ui(s, panel_rect(s))
	}
	move_in_order(s, from_full, to_full)
	push_edit(s, Edit_Reorder{id = id, from = u32(from_full), to = u32(to_full)})
	dirty := raster.pixels_bounds(s.layer)
	rebuild_layer(s, dirty)
	return raster.rect_union(dirty, grow_ui(s, panel_rect(s)))
}

// panel_text_ready_dirty returns the dirty rect for a panel text answer.
panel_text_ready_dirty :: proc(s: ^State, run_id: Text_Run_Id) -> raster.Rect {
	if !s.panel_open {
		return {}
	}
	if run_id == s.panel_head_run || run_id == s.panel_count_run {
		return grow_ui(s, panel_header_rect(s))
	}
	if run_id == s.panel_title_run ||
	   run_id == s.panel_label_run ||
	   run_id == s.panel_value_run ||
	   run_id == s.panel_hex_run ||
	   run_id == s.panel_color_run ||
	   run_id == s.panel_sub_run ||
	   run_id == s.panel_sub_muted_run {
		return grow_ui(s, panel_tool_rect(s))
	}
	if run_id == s.panel_empty1_run || run_id == s.panel_empty2_run {
		return grow_ui(s, panel_list_rect(s))
	}
	for id, i in s.panel_name_runs {
		if (run_id == id) {
			return grow_ui(s, panel_row_rect_for_id(s, Shape_Id(u32(i))))
		}
	}
	for id, i in s.panel_size_runs {
		if (run_id == id) {
			return grow_ui(s, panel_row_rect_for_id(s, Shape_Id(u32(i))))
		}
	}
	return {}
}
