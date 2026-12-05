package editor

import "../raster"

// Returns the next badge number: one more than the highest alive badge.
next_badge_number :: proc(s: ^State) -> u32 {
	highest: u32
	for shape in s.shapes {
		if !shape.alive {
			continue
		}
		if _, is_badge := shape.kind.(Badge_Shape); is_badge {
			highest = max(highest, shape.kind.(Badge_Shape).number)
		}
	}
	return highest + 1
}

// Returns the badge circle radius for a stroke width, in capture pixels.
badge_radius :: proc(s: ^State, width: f32) -> f32 {
	logical := f32(14)
	if width >= 6 * s.ui_scale {
		logical = 18
	}
	if width >= 10 * s.ui_scale {
		logical = 22
	}
	return logical * s.ui_scale
}

// Returns the number color for a badge: white, or black on yellow and white.
badge_number_color :: proc(fill: u32) -> u32 {
	if fill == PALETTE[2] || fill == PALETTE[7] {
		return 0xFF00_0000
	}
	return 0xFFFF_FFFF
}

// Draws a badge: a filled circle in the shape color with the number centered.
draw_badge_shape :: proc(
	s: ^State,
	shape: ^Shape,
	k: Badge_Shape,
	dst: raster.Pixels,
	offset: Point,
	clip: raster.Rect,
) {
	cx := k.center[0] + offset[0]
	cy := k.center[1] + offset[1]
	r := badge_radius(s, shape.style.width)
	circle := raster.mask_ellipse_filled(s.mask, {cx, cy}, r)
	raster.blend_mask(
		dst,
		s.mask,
		raster.rect_intersect(circle, clip),
		raster.premultiply(shape.style.color),
	)
	raster.mask_clear(s.mask, circle)
	// The run holds the number, its color already baked in by the backend.
	x := i32(cx) - run_width(s, k.run) / 2
	y := i32(cy) - run_height(s, k.run) / 2
	index := int(u32(k.run))
	if index < len(s.runs) {
		bitmap := s.runs[index].bitmap
		area := raster.rect_intersect(clip, raster.Rect{x, y, bitmap.width, bitmap.height})
		if !raster.rect_empty(area) {
			raster.blit_rect_over(
				dst,
				area.x,
				area.y,
				bitmap,
				raster.Rect{area.x - x, area.y - y, area.w, area.h},
			)
		}
	}
}
