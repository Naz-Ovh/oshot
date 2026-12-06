package editor

import "../raster"

// panel_slice returns the monitor slice the panel docks to.
panel_slice :: proc(s: ^State) -> raster.Rect {
	if !raster.rect_empty(s.selection) {
		return screen_for(s, {f32(s.selection.x), f32(s.selection.y)})
	}
	return screen_for(s, s.pointer)
}

// panel_rect returns the panel rectangle, or empty when closed.
panel_rect :: proc(s: ^State) -> raster.Rect {
	if !s.panel_open {
		return {}
	}
	slice := panel_slice(s)
	if raster.rect_empty(slice) {
		return {}
	}
	w := min(ui_size(PANEL_W, s.ui_scale), slice.w)
	return raster.Rect{slice.x, slice.y, w, slice.h}
}

// panel_header_rect returns the header band.
panel_header_rect :: proc(s: ^State) -> raster.Rect {
	r := panel_rect(s)
	if raster.rect_empty(r) {
		return {}
	}
	return raster.Rect{r.x, r.y, r.w, ui_size(PANEL_HEAD_H, s.ui_scale)}
}

// panel_close_rect returns the header close button.
panel_close_rect :: proc(s: ^State) -> raster.Rect {
	h := panel_header_rect(s)
	if raster.rect_empty(h) {
		return {}
	}
	btn := ui_size(PANEL_CLOSE_BTN, s.ui_scale)
	return raster.Rect{h.x + h.w - ui_size(8, s.ui_scale) - btn, h.y + (h.h - btn) / 2, btn, btn}
}

// panel_tool_height returns the tool section height for the current size target.
panel_tool_height :: proc(s: ^State) -> i32 {
	_, has_size := panel_size_target(s)
	logical :=
		PANEL_TOOL_PAD_TOP +
		PANEL_TOOL_NAME_H +
		PANEL_TOOL_GAP +
		PANEL_TOOL_ROW_H +
		PANEL_TOOL_PAD_BOT
	if has_size {
		logical += PANEL_TOOL_GAP + PANEL_TOOL_ROW_H
	}
	return ui_size(f32(logical), s.ui_scale)
}

// panel_size_target reports whether the tool section shows a size row.
panel_size_target :: proc(s: ^State) -> (Size_Target, bool) {
	return size_target(s)
}

// panel_tool_rect returns the tool section band.
panel_tool_rect :: proc(s: ^State) -> raster.Rect {
	h := panel_header_rect(s)
	if raster.rect_empty(h) {
		return {}
	}
	r := panel_rect(s)
	return raster.Rect{r.x, h.y + h.h, r.w, panel_tool_height(s)}
}

// panel_tool_name_rect returns the tool title row.
panel_tool_name_rect :: proc(s: ^State) -> raster.Rect {
	tool := panel_tool_rect(s)
	if raster.rect_empty(tool) {
		return {}
	}
	pad := ui_size(PANEL_TOOL_PAD_X, s.ui_scale)
	return raster.Rect {
		tool.x + pad,
		tool.y + ui_size(PANEL_TOOL_PAD_TOP, s.ui_scale),
		tool.w - 2 * pad,
		ui_size(PANEL_TOOL_NAME_H, s.ui_scale),
	}
}

// panel_tool_row_rect returns the size row (index 0) or the color row (index 1).
panel_tool_row_rect :: proc(s: ^State, index: int) -> raster.Rect {
	name := panel_tool_name_rect(s)
	if raster.rect_empty(name) {
		return {}
	}
	h := ui_size(PANEL_TOOL_ROW_H, s.ui_scale)
	gap := ui_size(PANEL_TOOL_GAP, s.ui_scale)
	_, has_size := panel_size_target(s)
	if index == 0 && has_size {
		return raster.Rect{name.x, name.y + name.h + gap, name.w, h}
	}
	y := name.y + name.h + gap
	if has_size {
		y += h + gap
	}
	return raster.Rect{name.x, y, name.w, h}
}

// panel_tool_columns returns the label, middle and value column rects of a tool row.
panel_tool_columns :: proc(row: raster.Rect, s: ^State) -> (label, middle, value: raster.Rect) {
	label_w := ui_size(PANEL_TOOL_LABEL_W, s.ui_scale)
	val_w := ui_size(PANEL_TOOL_VAL_W, s.ui_scale)
	gap := ui_size(PANEL_TOOL_GAP, s.ui_scale)
	label = raster.Rect{row.x, row.y, label_w, row.h}
	value = raster.Rect{row.x + row.w - val_w, row.y, val_w, row.h}
	middle = raster.Rect {
		row.x + label_w + gap,
		row.y,
		value.x - gap - (row.x + label_w + gap),
		row.h,
	}
	return label, middle, value
}

// panel_track_rect returns the size slider track hit rect, or empty with no size target.
panel_track_rect :: proc(s: ^State) -> raster.Rect {
	_, has_size := panel_size_target(s)
	if !has_size {
		return {}
	}
	_, middle, _ := panel_tool_columns(panel_tool_row_rect(s, 0), s)
	return middle
}

// panel_swatch_rect returns the color swatch rect.
panel_swatch_rect :: proc(s: ^State) -> raster.Rect {
	_, middle, _ := panel_tool_columns(panel_tool_row_rect(s, 1), s)
	return middle
}

// panel_sub_rect returns the list subheader band.
panel_sub_rect :: proc(s: ^State) -> raster.Rect {
	tool := panel_tool_rect(s)
	if raster.rect_empty(tool) {
		return {}
	}
	r := panel_rect(s)
	return raster.Rect{r.x, tool.y + tool.h, r.w, ui_size(PANEL_SUB_H, s.ui_scale)}
}

// panel_footer_rect returns the footer band.
panel_footer_rect :: proc(s: ^State) -> raster.Rect {
	r := panel_rect(s)
	if raster.rect_empty(r) {
		return {}
	}
	h := ui_size(PANEL_FOOT_H, s.ui_scale)
	return raster.Rect{r.x, r.y + r.h - h, r.w, h}
}

// panel_list_rect returns the scrolling list band.
panel_list_rect :: proc(s: ^State) -> raster.Rect {
	sub := panel_sub_rect(s)
	foot := panel_footer_rect(s)
	if raster.rect_empty(sub) || raster.rect_empty(foot) {
		return {}
	}
	h := foot.y - (sub.y + sub.h)
	if h < 0 {
		h = 0
	}
	return raster.Rect{sub.x, sub.y + sub.h, sub.w, h}
}

// panel_alive_count returns how many shapes the list shows.
panel_alive_count :: proc(s: ^State) -> int {
	n := 0
	for id in s.order {
		if shape := shape_mut(s, id); shape != nil && shape.alive {
			n += 1
		}
	}
	return n
}

// panel_id_at_display returns the shape at a top-first display index.
panel_id_at_display :: proc(s: ^State, index: int) -> (Shape_Id, bool) {
	if index < 0 {
		return NO_SHAPE, false
	}
	n := 0
	for i := len(s.order) - 1; i >= 0; i -= 1 {
		id := s.order[i]
		if shape := shape_mut(s, id); shape != nil && shape.alive {
			if n == index {
				return id, true
			}
			n += 1
		}
	}
	return NO_SHAPE, false
}

// panel_display_index returns a shape's top-first display index, or -1.
panel_display_index :: proc(s: ^State, id: Shape_Id) -> int {
	n := 0
	for i := len(s.order) - 1; i >= 0; i -= 1 {
		cur := s.order[i]
		if shape := shape_mut(s, cur); shape != nil && shape.alive {
			if cur == id {
				return n
			}
			n += 1
		}
	}
	return -1
}

// panel_row_rect_at returns the rect of the row at a display index.
panel_row_rect_at :: proc(s: ^State, index: int) -> raster.Rect {
	list := panel_list_rect(s)
	if raster.rect_empty(list) {
		return {}
	}
	h := ui_size(PANEL_ROW_H, s.ui_scale)
	top := list.y + ui_size(PANEL_LIST_PAD_Y, s.ui_scale) - s.panel_scroll
	pad := ui_size(PANEL_LIST_PAD_X, s.ui_scale)
	return raster.Rect{list.x + pad, top + i32(index) * h, list.w - 2 * pad, h}
}

// panel_row_rect_for_id returns the rect of a shape's row, or empty.
panel_row_rect_for_id :: proc(s: ^State, id: Shape_Id) -> raster.Rect {
	index := panel_display_index(s, id)
	if index < 0 {
		return {}
	}
	return panel_row_rect_at(s, index)
}

// panel_eye_rect returns a row's eye button.
panel_eye_rect :: proc(row: raster.Rect, ui_scale: f32) -> raster.Rect {
	btn := ui_size(24, ui_scale)
	return raster.Rect{row.x + ui_size(4, ui_scale), row.y + (row.h - btn) / 2, btn, btn}
}

// panel_delete_rect returns a row's delete button.
panel_delete_rect :: proc(row: raster.Rect, ui_scale: f32) -> raster.Rect {
	btn := ui_size(24, ui_scale)
	return raster.Rect {
		row.x + row.w - ui_size(6, ui_scale) - btn,
		row.y + (row.h - btn) / 2,
		btn,
		btn,
	}
}

// panel_row_parts returns the eye, kind, name, dot, size and delete rects of a row.
panel_row_parts :: proc(
	row: raster.Rect,
	ui_scale: f32,
) -> (
	eye, kind, name, dot, size, del: raster.Rect,
) {
	eye = panel_eye_rect(row, ui_scale)
	kind_box := ui_size(16, ui_scale)
	kind = raster.Rect {
		eye.x + eye.w + ui_size(6, ui_scale),
		row.y + (row.h - kind_box) / 2,
		kind_box,
		kind_box,
	}
	del = panel_delete_rect(row, ui_scale)
	size_w := ui_size(22, ui_scale)
	size = raster.Rect{del.x - ui_size(6, ui_scale) - size_w, row.y, size_w, row.h}
	dot_box := ui_size(10, ui_scale)
	dot = raster.Rect {
		size.x - ui_size(6, ui_scale) - dot_box,
		row.y + (row.h - dot_box) / 2,
		dot_box,
		dot_box,
	}
	name_x := kind.x + kind.w + ui_size(6, ui_scale)
	name = raster.Rect{name_x, row.y, dot.x - ui_size(6, ui_scale) - name_x, row.h}
	return eye, kind, name, dot, size, del
}

// panel_row_at returns the shape whose row contains p inside the list rect.
panel_row_at :: proc(s: ^State, p: Point) -> Shape_Id {
	list := panel_list_rect(s)
	if raster.rect_empty(list) || !point_in(list, p) {
		return NO_SHAPE
	}
	h := ui_size(PANEL_ROW_H, s.ui_scale)
	local := i32(p[1]) - (list.y + ui_size(PANEL_LIST_PAD_Y, s.ui_scale)) + s.panel_scroll
	if local < 0 {
		return NO_SHAPE
	}
	id, ok := panel_id_at_display(s, int(local / h))
	if !ok {
		return NO_SHAPE
	}
	return id
}

// panel_gap_at returns the display gap index for a pointer y in the list.
panel_gap_at :: proc(s: ^State, p: Point) -> int {
	count := panel_alive_count(s)
	h := ui_size(PANEL_ROW_H, s.ui_scale)
	for i in 0 ..< count {
		row := panel_row_rect_at(s, i)
		if p[1] < f32(row.y) + f32(h) / 2 {
			return i
		}
	}
	return count
}

// panel_footer_button_rect returns a footer button rect.
panel_footer_button_rect :: proc(s: ^State, act: Panel_Footer) -> raster.Rect {
	foot := panel_footer_rect(s)
	if raster.rect_empty(foot) || act == .None {
		return {}
	}
	btn := ui_size(PANEL_FOOT_BTN, s.ui_scale)
	y := foot.y + (foot.h - btn) / 2
	if act == .Delete {
		return raster.Rect{foot.x + foot.w - ui_size(6, s.ui_scale) - btn, y, btn, btn}
	}
	index := int(act) - 1
	x := foot.x + ui_size(6, s.ui_scale) + i32(index) * (btn + ui_size(2, s.ui_scale))
	return raster.Rect{x, y, btn, btn}
}

// panel_footer_at returns the footer button under p, or None.
panel_footer_at :: proc(s: ^State, p: Point) -> Panel_Footer {
	for act in ([5]Panel_Footer{.Front, .Forward, .Backward, .Back, .Delete}) {
		if point_in(panel_footer_button_rect(s, act), p) {
			return act
		}
	}
	return .None
}

// panel_footer_disabled reports whether a footer button is disabled.
panel_footer_disabled :: proc(s: ^State, act: Panel_Footer) -> bool {
	if len(s.picked) == 0 {
		return true
	}
	switch act {
	case .None, .Delete:
		return len(s.picked) == 0
	case .Front:
		return !can_restack(s, .Front)
	case .Forward:
		return !can_restack(s, .Forward)
	case .Backward:
		return !can_restack(s, .Backward)
	case .Back:
		return !can_restack(s, .Back)
	}
	return true
}

// panel_scroll_max returns the largest list scroll offset.
panel_scroll_max :: proc(s: ^State) -> i32 {
	list := panel_list_rect(s)
	content :=
		2 * ui_size(PANEL_LIST_PAD_Y, s.ui_scale) +
		i32(panel_alive_count(s)) * ui_size(PANEL_ROW_H, s.ui_scale)
	return max(0, content - list.h)
}

// panel_scroll_by scrolls the list by wheel steps; returns the dirty rect.
panel_scroll_by :: proc(s: ^State, steps: i32) -> raster.Rect {
	next := clamp(
		s.panel_scroll - steps * ui_size(PANEL_ROW_H, s.ui_scale),
		0,
		panel_scroll_max(s),
	)
	if next == s.panel_scroll {
		return {}
	}
	s.panel_scroll = next
	return panel_list_rect(s)
}

// hover_outline_rect returns the canvas outline rect for the panel-hovered shape.
hover_outline_rect :: proc(s: ^State) -> raster.Rect {
	if s.hover_shape == NO_SHAPE || !shape_drawable(s, s.hover_shape) {
		return {}
	}
	b := shape_bounds(s, s.hover_shape)
	if raster.rect_empty(b) {
		return {}
	}
	m := ui_size(6, s.ui_scale) + ui_size(2, s.ui_scale) + 1
	return raster.Rect{b.x - m, b.y - m, b.w + 2 * m, b.h + 2 * m}
}
