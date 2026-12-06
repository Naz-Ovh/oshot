package editor

import "../raster"

// Draws the size readout pill and its contents into target.
draw_size_hud :: proc(s: ^State, target: raster.Pixels, origin: [2]i32) {
	layout := capture_hud_layout(s)
	if raster.rect_empty(layout.rect) {
		return
	}
	local := raster.Rect {
		layout.rect.x - origin[0],
		layout.rect.y - origin[1],
		layout.rect.w,
		layout.rect.h,
	}
	scale := s.ui_scale
	radius := HUD_RADIUS * scale
	r0 := [4]f32{f32(local.x), f32(local.y), f32(local.x + local.w), f32(local.y + local.h)}
	raster.fill_round_rect(target, r0, radius, 0xF7_18181B)
	raster.stroke_round_rect(target, r0, radius, scale, 0x1AFF_FFFF)

	icon_x := layout.icon_x - origin[0]
	preview_x := layout.preview_x - origin[0]
	label_x := layout.label_x - origin[0]
	value_x := layout.value_x - origin[0]
	bar_x := layout.bar_x - origin[0]
	mid_y := local.y + local.h / 2

	icon_box := raster.Rect{icon_x, mid_y - i32(8 * scale), i32(16 * scale), i32(16 * scale)}
	draw_kind_icon(target, icon_box, s.hud.kind, 0xFFD4_D4D8)
	draw_hud_preview(s, target, preview_x, mid_y)
	if s.hud.label_run != NO_RUN {
		lh := run_height(s, s.hud.label_run)
		draw_run_bitmap(s, s.hud.label_run, target, label_x, mid_y - lh / 2)
	}
	draw_value_right(s, s.hud.value_run, target, value_x, mid_y)
	draw_hud_bar(s, target, bar_x, mid_y)
	if s.hud.limit_run != NO_RUN {
		lx := bar_x + i32(HUD_BAR_WIDTH * scale) + i32(HUD_GAP * scale)
		lh := run_height(s, s.hud.limit_run)
		draw_run_bitmap(s, s.hud.limit_run, target, lx, mid_y - lh / 2)
	}
}

// Draws the 24×24 preview: a disc, "Aa", or the kind icon.
@(private)
draw_hud_preview :: proc(s: ^State, target: raster.Pixels, x, mid_y: i32) {
	kind := s.hud.kind
	size := s.hud.value
	slot := i32(HUD_PREVIEW * s.ui_scale)
	switch kind {
	case .Rect, .Ellipse, .Line, .Arrow, .Pen, .Marker:
		d := min(size, 22) * s.ui_scale
		cx := f32(x) + f32(slot) / 2
		cy := f32(mid_y)
		color := s.style.color
		if kind == .Marker {
			color = (s.style.color & 0x00FF_FFFF) | 0x7300_0000
		}
		raster.fill_circle(target, {cx, cy}, d / 2, color)
	case .Text, .Symbol:
		if s.hud.preview_run != NO_RUN {
			w := run_width(s, s.hud.preview_run)
			h := run_height(s, s.hud.preview_run)
			draw_run_bitmap(s, s.hud.preview_run, target, x + (slot - w) / 2, mid_y - h / 2)
		}
	case .Badge:
		// A filled disc at the badge diameter, capped to the preview slot.
		d := min(size, 22) * s.ui_scale
		cx := f32(x) + f32(slot) / 2
		raster.fill_circle(target, {cx, f32(mid_y)}, d / 2, s.style.color)
	case .Blur, .Pixelate:
		box := raster.Rect {
			x,
			mid_y - i32(8 * s.ui_scale),
			i32(16 * s.ui_scale),
			i32(16 * s.ui_scale),
		}
		draw_kind_icon(target, box, kind, 0xFFD4_D4D8)
	}
}

// Draws the value text right-aligned within its slot.
@(private)
draw_value_right :: proc(s: ^State, id: Text_Run_Id, target: raster.Pixels, x, mid_y: i32) {
	if id == NO_RUN {
		return
	}
	w := run_width(s, id)
	h := run_height(s, id)
	slot := i32(HUD_VALUE_WIDTH * s.ui_scale)
	draw_run_bitmap(s, id, target, x + slot - w, mid_y - h / 2)
}

// Draws the rung bar: a track and a white filled portion.
@(private)
draw_hud_bar :: proc(s: ^State, target: raster.Pixels, x, mid_y: i32) {
	width := i32(HUD_BAR_WIDTH * s.ui_scale)
	height := max(1, i32(HUD_BAR_HEIGHT * s.ui_scale))
	y := mid_y - height / 2
	raster.fill_rect(target, raster.Rect{x, y, width, height}, 0x29FF_FFFF)
	fraction := size_slice_fraction(s.hud.value, SIZE_MIN[s.hud.kind], SIZE_MAX[s.hud.kind])
	fill := i32(fraction * f32(width))
	if fill > 0 {
		raster.fill_rect(target, raster.Rect{x, y, fill, height}, 0xFFFF_FFFF)
	}
}

// Draws the pointer ring around the pointer.
draw_pointer_ring :: proc(s: ^State, target: raster.Pixels, origin: [2]i32) {
	r := pointer_ring_rect(s)
	if raster.rect_empty(r) {
		return
	}
	local := raster.Rect{r.x - origin[0], r.y - origin[1], r.w, r.h}
	cx := f32(local.x) + f32(local.w) / 2
	cy := f32(local.y) + f32(local.h) / 2
	radius := f32(local.w) / 2
	scale := s.ui_scale
	raster.stroke_circle(target, {cx, cy}, radius - 0.5, 2 * scale, 0x9900_0000)
	raster.stroke_circle(target, {cx, cy}, radius - 0.5 - scale, scale, 0xFFFF_FFFF)
}
