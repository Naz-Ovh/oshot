package editor

import "../raster"

// Layers panel colors, 0xAARRGGBB.
PANEL_BG :: u32(0xFF18_181B)
PANEL_EDGE :: u32(0x1AFF_FFFF)
PANEL_FG :: u32(0xFFE4_E4E7)
PANEL_MUTED :: u32(0xFFA1_A1AA)
PANEL_ICON :: u32(0xFFD4_D4D8)
PANEL_ICON_OFF :: u32(0x59D4_D4D8)
PANEL_PICKED_BG :: u32(0x2E60_A5FA)
PANEL_HOVER_BG :: u32(0x14FF_FFFF)
PANEL_TRACK_BG :: u32(0x29FF_FFFF)

// panel_draw_run draws a run at image position (x, y), clipped to clip (image coordinates).
@(private)
panel_draw_run :: proc(
	s: ^State,
	target: raster.Pixels,
	origin: [2]i32,
	run_id: Text_Run_Id,
	x, y: i32,
	clip: raster.Rect,
) {
	index := int(u32(run_id))
	if index >= len(s.runs) || len(s.runs[index].bitmap.data) == 0 {
		return
	}
	bitmap := s.runs[index].bitmap
	area := raster.rect_intersect(clip, raster.Rect{x, y, bitmap.width, bitmap.height})
	if raster.rect_empty(area) {
		return
	}
	raster.blit_rect_over(
		target,
		area.x - origin[0],
		area.y - origin[1],
		bitmap,
		raster.Rect{area.x - x, area.y - y, area.w, area.h},
	)
}

// panel_text_y centers a run of the given logical size in a rect.
@(private)
panel_text_y :: proc(s: ^State, run_id: Text_Run_Id, rect: raster.Rect, logical_size: f32) -> i32 {
	h := run_height(s, run_id)
	if h == 0 {
		h = i32(logical_size * s.ui_scale + 0.5)
	}
	return rect.y + (rect.h - h) / 2
}

// draw_panel draws the layers side window into target.
draw_panel :: proc(s: ^State, target: raster.Pixels, origin: [2]i32) {
	r := panel_rect(s)
	if raster.rect_empty(r) {
		return
	}
	raster.fill_rect(target, raster.Rect{r.x - origin[0], r.y - origin[1], r.w, r.h}, PANEL_BG)
	border_w := ui_size(1, s.ui_scale)
	raster.blend_rect(
		target,
		raster.Rect{r.x + r.w - border_w - origin[0], r.y - origin[1], border_w, r.h},
		PANEL_EDGE,
	)
	draw_panel_header(s, target, origin, r)
	draw_panel_tool(s, target, origin)
	draw_panel_subheader(s, target, origin)
	draw_panel_list(s, target, origin)
	draw_panel_footer(s, target, origin)
}

// draw_panel_list draws the shape rows or the empty state.
@(private)
draw_panel_list :: proc(s: ^State, target: raster.Pixels, origin: [2]i32) {
	list := panel_list_rect(s)
	if raster.rect_empty(list) {
		return
	}
	scale := s.ui_scale
	count := panel_alive_count(s)
	if count == 0 {
		y := list.y + ui_size(20, scale)
		line1 := raster.Rect{list.x, y, list.w, ui_size(18, scale)}
		panel_draw_run(
			s,
			target,
			origin,
			s.panel_empty1_run,
			list.x + (list.w - run_width(s, s.panel_empty1_run)) / 2,
			panel_text_y(s, s.panel_empty1_run, line1, 12.5),
			list,
		)
		line2 := raster.Rect{list.x, y + ui_size(18, scale), list.w, ui_size(18, scale)}
		panel_draw_run(
			s,
			target,
			origin,
			s.panel_empty2_run,
			list.x + (list.w - run_width(s, s.panel_empty2_run)) / 2,
			panel_text_y(s, s.panel_empty2_run, line2, 12.5),
			list,
		)
		return
	}
	for i in 0 ..< count {
		id, ok := panel_id_at_display(s, i)
		if !ok {
			continue
		}
		draw_panel_row(s, target, origin, id, panel_row_rect_at(s, i), list)
	}
	if s.panel_drag.active && s.panel_drag.dragging {
		gap := s.panel_drag.gap
		row_top := list.y + ui_size(PANEL_LIST_PAD_Y, scale) - s.panel_scroll
		drop_y := row_top + i32(gap) * ui_size(PANEL_ROW_H, scale)
		line := raster.Rect {
			list.x + ui_size(8, scale),
			drop_y - ui_size(1, scale),
			list.w - ui_size(16, scale),
			ui_size(2, scale),
		}
		visible := raster.rect_intersect(line, list)
		if !raster.rect_empty(visible) {
			raster.fill_rect(
				target,
				raster.Rect{visible.x - origin[0], visible.y - origin[1], visible.w, visible.h},
				ACCENT,
			)
		}
	}
}

// draw_panel_row draws one shape row, clipped to the list rect.
@(private)
draw_panel_row :: proc(
	s: ^State,
	target: raster.Pixels,
	origin: [2]i32,
	id: Shape_Id,
	row: raster.Rect,
	list: raster.Rect,
) {
	shape := shape_mut(s, id)
	if shape == nil {
		return
	}
	scale := s.ui_scale
	visible := raster.rect_intersect(row, list)
	if raster.rect_empty(visible) {
		return
	}
	picked := is_picked(s, id)
	hovered := s.hover_shape == id
	if picked {
		bg := [4]f32 {
			f32(visible.x),
			f32(visible.y),
			f32(visible.x + visible.w),
			f32(visible.y + visible.h),
		}
		raster.fill_round_rect(target, origin, bg, 6 * scale, PANEL_PICKED_BG)
		bar_w := ui_size(2, scale)
		raster.fill_rect(
			target,
			raster.Rect{visible.x - origin[0], visible.y - origin[1], bar_w, visible.h},
			ACCENT,
		)
	} else if hovered {
		bg := [4]f32 {
			f32(visible.x),
			f32(visible.y),
			f32(visible.x + visible.w),
			f32(visible.y + visible.h),
		}
		raster.fill_round_rect(target, origin, bg, 6 * scale, PANEL_HOVER_BG)
	}
	eye_r, kind_r, name_r, dot_r, size_r, del_r := panel_row_parts(row, scale)
	icon_alpha_color := PANEL_ICON if !shape.hidden else u32(0x66D4_D4D8)
	// Eye button.
	if point_in(eye_r, s.pointer) {
		e0 := [4]f32{f32(eye_r.x), f32(eye_r.y), f32(eye_r.x + eye_r.w), f32(eye_r.y + eye_r.h)}
		raster.fill_round_rect(target, origin, e0, 6 * scale, PANEL_HOVER_BG)
	}
	eye_box := raster.Rect {
		eye_r.x + (eye_r.w - ui_size(16, scale)) / 2,
		eye_r.y + (eye_r.h - ui_size(16, scale)) / 2,
		ui_size(16, scale),
		ui_size(16, scale),
	}
	draw_icon(target, origin, eye_box, "eyeoff" if shape.hidden else "eye", PANEL_ICON)
	// Kind icon.
	draw_kind_icon(target, origin, kind_r, size_kind_for_shape(shape.kind), icon_alpha_color)
	// Name, clipped to the name rect and the visible row.
	idx := int(u32(id))
	if idx < len(s.panel_name_runs) && s.panel_name_runs[idx] != NO_RUN {
		clip := raster.rect_intersect(list, name_r)
		panel_draw_run(
			s,
			target,
			origin,
			s.panel_name_runs[idx],
			name_r.x,
			panel_text_y(s, s.panel_name_runs[idx], row, 12.5),
			clip,
		)
	}
	// Color dot.
	dot_color := shape.style.color
	if shape.hidden {
		dot_color = (shape.style.color & 0x00FF_FFFF) | 0x6600_0000
	}
	raster.fill_circle(
		target,
		origin,
		{f32(dot_r.x) + f32(dot_r.w) / 2, f32(dot_r.y) + f32(dot_r.h) / 2},
		f32(dot_r.w) / 2,
		dot_color,
	)
	// Size text, right aligned.
	if idx < len(s.panel_size_runs) && s.panel_size_runs[idx] != NO_RUN {
		panel_draw_run(
			s,
			target,
			origin,
			s.panel_size_runs[idx],
			size_r.x + size_r.w - run_width(s, s.panel_size_runs[idx]),
			panel_text_y(s, s.panel_size_runs[idx], row, 12.5),
			list,
		)
	}
	// Delete button, shown on hover or when picked.
	if hovered || picked {
		if point_in(del_r, s.pointer) {
			d0 := [4]f32 {
				f32(del_r.x),
				f32(del_r.y),
				f32(del_r.x + del_r.w),
				f32(del_r.y + del_r.h),
			}
			raster.fill_round_rect(target, origin, d0, 6 * scale, PANEL_HOVER_BG)
		}
		del_box := raster.Rect {
			del_r.x + (del_r.w - ui_size(16, scale)) / 2,
			del_r.y + (del_r.h - ui_size(16, scale)) / 2,
			ui_size(16, scale),
			ui_size(16, scale),
		}
		draw_icon(target, origin, del_box, "trash", PANEL_ICON)
	}
}

// draw_hover_outline draws the dashed outline of the panel-hovered shape on the canvas.
draw_hover_outline :: proc(s: ^State, target: raster.Pixels, origin: [2]i32) {
	if s.hover_shape == NO_SHAPE || !shape_drawable(s, s.hover_shape) {
		return
	}
	b := shape_bounds(s, s.hover_shape)
	if raster.rect_empty(b) {
		return
	}
	m := ui_size(6, s.ui_scale)
	grown := raster.Rect{b.x - m, b.y - m, b.w + 2 * m, b.h + 2 * m}
	r := [4]f32{f32(grown.x), f32(grown.y), f32(grown.x + grown.w), f32(grown.y + grown.h)}
	raster.stroke_round_rect(target, origin, r, 0, 3 * s.ui_scale, BOX_SHADOW)
	local := raster.Rect{grown.x - origin[0], grown.y - origin[1], grown.w, grown.h}
	dashed_rect(target, local, max(1, i32(s.ui_scale)), ACCENT)
}
