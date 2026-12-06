package editor

import "../raster"

// draw_panel_header draws the title, shape count and close button.
@(private)
draw_panel_header :: proc(s: ^State, target: raster.Pixels, origin: [2]i32, r: raster.Rect) {
	h := panel_header_rect(s)
	scale := s.ui_scale
	// Header bottom border.
	raster.blend_rect(
		target,
		raster.Rect {
			h.x - origin[0],
			h.y + h.h - ui_size(1, scale) - origin[1],
			h.w,
			ui_size(1, scale),
		},
		PANEL_EDGE,
	)
	title_rect := raster.Rect{h.x + ui_size(14, scale), h.y, ui_size(80, scale), h.h}
	panel_draw_run(
		s,
		target,
		origin,
		s.panel_head_run,
		title_rect.x,
		panel_text_y(s, s.panel_head_run, h, 14),
		h,
	)
	title_w := run_width(s, s.panel_head_run)
	count_x := title_rect.x + title_w + ui_size(6, scale)
	panel_draw_run(
		s,
		target,
		origin,
		s.panel_count_run,
		count_x,
		panel_text_y(s, s.panel_count_run, h, 14),
		h,
	)
	close_r := panel_close_rect(s)
	if point_in(close_r, s.pointer) {
		c0 := [4]f32 {
			f32(close_r.x),
			f32(close_r.y),
			f32(close_r.x + close_r.w),
			f32(close_r.y + close_r.h),
		}
		raster.fill_round_rect(target, origin, c0, 6 * scale, PANEL_HOVER_BG)
	}
	icon_box := raster.Rect {
		close_r.x + (close_r.w - ui_size(16, scale)) / 2,
		close_r.y + (close_r.h - ui_size(16, scale)) / 2,
		ui_size(16, scale),
		ui_size(16, scale),
	}
	draw_icon(target, origin, icon_box, "close", PANEL_ICON)
	_ = r
}

// draw_panel_tool draws the active tool section: title, size slider and color.
@(private)
draw_panel_tool :: proc(s: ^State, target: raster.Pixels, origin: [2]i32) {
	tool := panel_tool_rect(s)
	if raster.rect_empty(tool) {
		return
	}
	scale := s.ui_scale
	raster.blend_rect(
		target,
		raster.Rect {
			tool.x - origin[0],
			tool.y + tool.h - ui_size(1, scale) - origin[1],
			tool.w,
			ui_size(1, scale),
		},
		PANEL_EDGE,
	)
	target_info, has_target := size_target(s)
	name_rect := panel_tool_name_rect(s)
	icon_box := raster.Rect {
		name_rect.x,
		name_rect.y + (name_rect.h - ui_size(16, scale)) / 2,
		ui_size(16, scale),
		ui_size(16, scale),
	}
	icon_color := PANEL_ICON
	if has_target {
		draw_kind_icon(target, origin, icon_box, target_info.kind, icon_color)
	} else {
		draw_icon(target, origin, icon_box, "select", icon_color)
	}
	title_x := name_rect.x + ui_size(16, scale) + ui_size(8, scale)
	panel_draw_run(
		s,
		target,
		origin,
		s.panel_title_run,
		title_x,
		panel_text_y(s, s.panel_title_run, name_rect, 13),
		tool,
	)
	if has_target {
		size_row := panel_tool_row_rect(s, 0)
		label_r, track_r, value_r := panel_tool_columns(size_row, s)
		panel_draw_run(
			s,
			target,
			origin,
			s.panel_label_run,
			label_r.x,
			panel_text_y(s, s.panel_label_run, size_row, 12.5),
			tool,
		)
		frac := size_slice_fraction(
			target_info.size,
			SIZE_MIN[target_info.kind],
			SIZE_MAX[target_info.kind],
		)
		track_h := ui_size(4, scale)
		track_y := size_row.y + (size_row.h - track_h) / 2
		track := [4]f32 {
			f32(track_r.x),
			f32(track_y),
			f32(track_r.x + track_r.w),
			f32(track_y + track_h),
		}
		raster.fill_round_rect(target, origin, track, 2 * scale, PANEL_TRACK_BG)
		fill_w := i32(frac * f32(track_r.w))
		if fill_w > 0 {
			fill := [4]f32 {
				f32(track_r.x),
				f32(track_y),
				f32(track_r.x + fill_w),
				f32(track_y + track_h),
			}
			raster.fill_round_rect(target, origin, fill, 2 * scale, 0xFFFF_FFFF)
		}
		knob_x := f32(track_r.x) + frac * f32(track_r.w)
		raster.fill_circle(
			target,
			origin,
			{knob_x, f32(track_y) + f32(track_h) / 2},
			f32(ui_size(6, scale)),
			0xFFFF_FFFF,
		)
		panel_draw_run(
			s,
			target,
			origin,
			s.panel_value_run,
			value_r.x + value_r.w - run_width(s, s.panel_value_run),
			panel_text_y(s, s.panel_value_run, size_row, 12.5),
			tool,
		)
	}
	color_row := panel_tool_row_rect(s, 1)
	label_r, middle_r, value_r := panel_tool_columns(color_row, s)
	panel_draw_run(
		s,
		target,
		origin,
		s.panel_color_run,
		label_r.x,
		panel_text_y(s, s.panel_color_run, color_row, 12.5),
		tool,
	)
	sw := [4]f32 {
		f32(middle_r.x),
		f32(color_row.y),
		f32(middle_r.x + middle_r.w),
		f32(color_row.y + color_row.h),
	}
	raster.fill_round_rect(target, origin, sw, 6 * scale, s.style.color)
	raster.stroke_round_rect(target, origin, sw, 6 * scale, f32(ui_size(1, scale)), 0x40FF_FFFF)
	panel_draw_run(
		s,
		target,
		origin,
		s.panel_hex_run,
		value_r.x + value_r.w - run_width(s, s.panel_hex_run),
		panel_text_y(s, s.panel_hex_run, color_row, 12.5),
		tool,
	)
}

// draw_panel_subheader draws the list subheader line.
@(private)
draw_panel_subheader :: proc(s: ^State, target: raster.Pixels, origin: [2]i32) {
	sub := panel_sub_rect(s)
	if raster.rect_empty(sub) {
		return
	}
	scale := s.ui_scale
	x := sub.x + ui_size(14, scale)
	panel_draw_run(
		s,
		target,
		origin,
		s.panel_sub_run,
		x,
		panel_text_y(s, s.panel_sub_run, sub, 12),
		sub,
	)
	x += run_width(s, s.panel_sub_run) + ui_size(6, scale)
	panel_draw_run(
		s,
		target,
		origin,
		s.panel_sub_muted_run,
		x,
		panel_text_y(s, s.panel_sub_muted_run, sub, 12),
		sub,
	)
}

// draw_panel_footer draws the restack and delete buttons.
@(private)
draw_panel_footer :: proc(s: ^State, target: raster.Pixels, origin: [2]i32) {
	foot := panel_footer_rect(s)
	if raster.rect_empty(foot) {
		return
	}
	scale := s.ui_scale
	raster.blend_rect(
		target,
		raster.Rect{foot.x - origin[0], foot.y - origin[1], foot.w, ui_size(1, scale)},
		PANEL_EDGE,
	)
	icons := [5]string{"front", "forward", "backward", "back", "trash"}
	acts := [5]Panel_Footer{.Front, .Forward, .Backward, .Back, .Delete}
	for act, i in acts {
		r := panel_footer_button_rect(s, act)
		disabled := panel_footer_disabled(s, act)
		if !disabled && point_in(r, s.pointer) {
			b0 := [4]f32{f32(r.x), f32(r.y), f32(r.x + r.w), f32(r.y + r.h)}
			raster.fill_round_rect(target, origin, b0, 6 * scale, PANEL_HOVER_BG)
		}
		box := raster.Rect {
			r.x + (r.w - ui_size(16, scale)) / 2,
			r.y + (r.h - ui_size(16, scale)) / 2,
			ui_size(16, scale),
			ui_size(16, scale),
		}
		color := PANEL_ICON_OFF if disabled else PANEL_ICON
		draw_icon(target, origin, box, icons[i], color)
	}
}
