package editor

import "../raster"

// Draws the size readout pill and its contents into target. All geometry is in capture
// coordinates; origin maps it into the damage tile.
draw_size_hud :: proc(s: ^State, target: raster.Pixels, origin: [2]i32) {
	layout := capture_hud_layout(s)
	if raster.rect_empty(layout.rect) {
		return
	}
	scale := s.ui_scale
	radius := HUD_RADIUS * scale
	r := layout.rect
	r0 := [4]f32{f32(r.x), f32(r.y), f32(r.x + r.w), f32(r.y + r.h)}
	raster.fill_round_rect(target, origin, r0, radius, 0xF7_18181B)
	raster.stroke_round_rect(target, origin, r0, radius, scale, 0x1AFF_FFFF)

	mid_y := r.y + r.h / 2
	icon_box := raster.Rect {
		layout.icon_x,
		mid_y - i32(8 * scale),
		i32(16 * scale),
		i32(16 * scale),
	}
	draw_kind_icon(target, origin, icon_box, s.hud.kind, 0xFFD4_D4D8)
	draw_hud_preview(s, target, origin, layout, mid_y)
	if s.hud.label_run != NO_RUN {
		lh := run_height(s, s.hud.label_run)
		draw_run_bitmap(
			s,
			s.hud.label_run,
			target,
			layout.label_x - origin[0],
			mid_y - lh / 2 - origin[1],
		)
	}
	draw_value_right(s, target, origin, layout, mid_y)
	draw_hud_bar(s, target, origin, layout, mid_y)
	if s.hud.limit_run != NO_RUN {
		lx := layout.bar_x + i32(HUD_BAR_WIDTH * scale) + i32(HUD_GAP * scale)
		lh := run_height(s, s.hud.limit_run)
		draw_run_bitmap(s, s.hud.limit_run, target, lx - origin[0], mid_y - lh / 2 - origin[1])
	}
}

// Returns the preview dot diameter in pixels for stroke and badge kinds.
@(private)
hud_dot_diameter :: proc(kind: Size_Kind, value, scale: f32) -> f32 {
	frac := size_slice_fraction(value, SIZE_MIN[kind], SIZE_MAX[kind])
	return (4 + 18 * frac) * scale
}

// Draws the 24×24 preview: a disc, "Aa", or the kind icon.
@(private)
draw_hud_preview :: proc(
	s: ^State,
	target: raster.Pixels,
	origin: [2]i32,
	layout: Hud_Layout,
	mid_y: i32,
) {
	kind := s.hud.kind
	size := s.hud.value
	slot := i32(HUD_PREVIEW * s.ui_scale)
	switch kind {
	case .Rect, .Ellipse, .Line, .Arrow, .Pen, .Marker:
		d := hud_dot_diameter(kind, size, s.ui_scale)
		cx := f32(layout.preview_x) + f32(slot) / 2
		color := s.style.color
		if kind == .Marker {
			color = (s.style.color & 0x00FF_FFFF) | 0xB300_0000
		}
		raster.fill_circle(target, origin, {cx, f32(mid_y)}, d / 2, color)
	case .Text, .Symbol:
		if s.hud.preview_run != NO_RUN {
			w := run_width(s, s.hud.preview_run)
			h := run_height(s, s.hud.preview_run)
			draw_run_bitmap(
				s,
				s.hud.preview_run,
				target,
				layout.preview_x + (slot - w) / 2 - origin[0],
				mid_y - h / 2 - origin[1],
			)
		}
	case .Badge:
		d := hud_dot_diameter(kind, size, s.ui_scale)
		cx := f32(layout.preview_x) + f32(slot) / 2
		raster.fill_circle(target, origin, {cx, f32(mid_y)}, d / 2, s.style.color)
	case .Blur, .Pixelate:
		box := raster.Rect {
			layout.preview_x,
			mid_y - i32(8 * s.ui_scale),
			i32(16 * s.ui_scale),
			i32(16 * s.ui_scale),
		}
		draw_kind_icon(target, origin, box, kind, 0xFFD4_D4D8)
	}
}

// Draws the value text right-aligned within its slot.
@(private)
draw_value_right :: proc(
	s: ^State,
	target: raster.Pixels,
	origin: [2]i32,
	layout: Hud_Layout,
	mid_y: i32,
) {
	if s.hud.value_run == NO_RUN {
		return
	}
	w := run_width(s, s.hud.value_run)
	h := run_height(s, s.hud.value_run)
	slot := i32(HUD_VALUE_WIDTH * s.ui_scale)
	draw_run_bitmap(
		s,
		s.hud.value_run,
		target,
		layout.value_x + slot - w - origin[0],
		mid_y - h / 2 - origin[1],
	)
}

// Draws the rung bar: a track and a white filled portion.
@(private)
draw_hud_bar :: proc(
	s: ^State,
	target: raster.Pixels,
	origin: [2]i32,
	layout: Hud_Layout,
	mid_y: i32,
) {
	width := i32(HUD_BAR_WIDTH * s.ui_scale)
	height := max(1, i32(HUD_BAR_HEIGHT * s.ui_scale))
	x := layout.bar_x - origin[0]
	y := mid_y - height / 2 - origin[1]
	raster.blend_rect(target, raster.Rect{x, y, width, height}, 0x29FF_FFFF)
	fraction := size_slice_fraction(s.hud.value, SIZE_MIN[s.hud.kind], SIZE_MAX[s.hud.kind])
	fill := i32(fraction * f32(width))
	if fill > 0 {
		raster.fill_rect(target, raster.Rect{x, y, fill, height}, 0xFFFF_FFFF)
	}
}

// Draws the pointer ring around the pointer.
draw_pointer_ring :: proc(s: ^State, target: raster.Pixels, origin: [2]i32) {
	center, outer_r, outer_w, inner_r, inner_w, ok := pointer_ring_geom(s)
	if !ok {
		return
	}
	raster.stroke_circle(target, origin, center, outer_r, outer_w, 0x9900_0000)
	raster.stroke_circle(target, origin, center, inner_r, inner_w, 0xFFFF_FFFF)
}
