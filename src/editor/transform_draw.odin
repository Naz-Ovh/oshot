package editor

import "../raster"

// Transform UI colors.
ACCENT :: u32(0xFF60_A5FA)
ACCENT_SOFT :: u32(0x99_60A5FA) // 60% accent outline
BOX_SHADOW :: u32(0x7300_0000)

// transform_dirty_rect returns the rect covering the transform box and handles.
transform_dirty_rect :: proc(s: ^State) -> raster.Rect {
	if s.typed.active ||
	   s.badge_dragging ||
	   s.drawing.kind != .Select ||
	   s.tool == .Crop ||
	   len(s.picked) == 0 {
		return {}
	}
	dirty: raster.Rect
	vis, ok := picked_visible_box(s)
	if !ok {
		return {}
	}
	m := i32(12 * s.ui_scale)
	dirty = raster.Rect{vis.x - m, vis.y - m, vis.w + 2 * m, vis.h + 2 * m}
	// Per-shape outlines when several are picked.
	if len(s.picked) > 1 {
		for id in s.picked {
			if !shape_drawable(s, id) {
				continue
			}
			b := shape_bounds(s, id)
			dirty = raster.rect_union(
				dirty,
				raster.Rect{b.x - m, b.y - m, b.w + 2 * m, b.h + 2 * m},
			)
		}
	}
	return dirty
}

// draw_transform draws the transform box, outlines, handles and marquee.
draw_transform :: proc(s: ^State, target: raster.Pixels, origin: [2]i32) {
	if s.typed.active ||
	   s.badge_dragging ||
	   s.drawing.kind != .Select ||
	   s.tool == .Crop ||
	   len(s.picked) == 0 {
		return
	}
	scale := s.ui_scale
	// Per-shape soft outlines when several are picked.
	if len(s.picked) > 1 {
		for id in s.picked {
			if !shape_drawable(s, id) {
				continue
			}
			b := shape_bounds(s, id)
			r := [4]f32{f32(b.x), f32(b.y), f32(b.x + b.w), f32(b.y + b.h)}
			raster.stroke_round_rect(target, origin, r, 0, 1 * scale, ACCENT_SOFT)
		}
	}
	points: [12]Transform_Point
	n := transform_handle_points(s, points[:])
	// The box is drawn unless a single line/arrow shows endpoint handles instead.
	show_box := true
	if len(s.picked) == 1 {
		if _, is_line := single_line_like(s); is_line {
			show_box = false
		}
	}
	if show_box {
		if vis, ok := picked_visible_box(s); ok {
			r := [4]f32{f32(vis.x), f32(vis.y), f32(vis.x + vis.w), f32(vis.y + vis.h)}
			raster.stroke_round_rect(target, origin, r, 0, 3 * scale, BOX_SHADOW)
			raster.stroke_round_rect(target, origin, r, 0, 1 * scale, ACCENT)
		}
	}
	for i in 0 ..< n {
		p := points[i]
		if p.round {
			raster.fill_circle(target, origin, p.pos, 5 * scale, 0xFFFF_FFFF)
			raster.stroke_circle(target, origin, p.pos, 5 * scale, 1.5 * scale, ACCENT)
		} else {
			half := 4 * scale
			r := [4]f32{p.pos[0] - half, p.pos[1] - half, p.pos[0] + half, p.pos[1] + half}
			raster.fill_round_rect(target, origin, r, 0, 0xFFFF_FFFF)
			raster.stroke_round_rect(target, origin, r, 0, 1.5 * scale, ACCENT)
		}
	}
}

// draw_marquee draws the in-progress marquee with its fill and dashed accent outline.
draw_marquee :: proc(s: ^State, target: raster.Pixels, origin: [2]i32) {
	if !s.marquee.active {
		return
	}
	m := s.marquee.rect
	if raster.rect_empty(m) {
		return
	}
	r := [4]f32{f32(m.x), f32(m.y), f32(m.x + m.w), f32(m.y + m.h)}
	raster.fill_round_rect(target, origin, r, 0, 0x14_60A5FA)
	draw_marquee_outline(s, target, origin, m)
}

// draw_marquee_outline draws a dashed accent outline around m.
@(private)
draw_marquee_outline :: proc(s: ^State, target: raster.Pixels, origin: [2]i32, m: raster.Rect) {
	local := raster.Rect{m.x - origin[0], m.y - origin[1], m.w, m.h}
	dashed_rect(target, local, max(1, i32(s.ui_scale)), ACCENT)
}
