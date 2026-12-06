package editor

import "../raster"
import "core:math"

// Returns the next badge number: one more than the highest alive badge.
next_badge_number :: proc(s: ^State) -> u32 {
	highest: u32
	for shape in s.shapes {
		if !shape.alive {
			continue
		}
		if badge, is_badge := shape.kind.(Badge_Shape); is_badge {
			highest = max(highest, badge.number)
		}
	}
	return highest + 1
}

// Returns the relative luminance of a straight color, 0..1.
luminance :: proc "contextless" (color: u32) -> f32 {
	lin := proc "contextless" (channel: u32) -> f32 {
		c := f32(channel) / 255
		if c <= 0.03928 {
			return c / 12.92
		}
		return math.pow((c + 0.055) / 1.055, 2.4)
	}
	r := lin((color >> 16) & 0xFF)
	g := lin((color >> 8) & 0xFF)
	b := lin(color & 0xFF)
	return 0.2126 * r + 0.7152 * g + 0.0722 * b
}

// Returns the number color for a badge: black on a light fill, white otherwise.
badge_number_color :: proc(fill: u32) -> u32 {
	if luminance(fill) > 0.5 {
		return 0xFF00_0000
	}
	return 0xFFFF_FFFF
}

// RING_SHIFT is how far the badge ring's HSL lightness moves from the badge color.
RING_SHIFT :: 0.18

// Returns the ring color: the badge color's HSL lightness moved by RING_SHIFT.
ring_shade :: proc "contextless" (color: u32) -> u32 {
	return hsl_shift_lightness(color, RING_SHIFT)
}

// Returns color with HSL lightness moved by +/- shift, darker when the color is light.
@(private)
hsl_shift_lightness :: proc "contextless" (color: u32, shift: f32) -> u32 {
	r := f32((color >> 16) & 0xFF) / 255
	g := f32((color >> 8) & 0xFF) / 255
	b := f32(color & 0xFF) / 255
	hi := math.max(r, max(g, b))
	lo := math.min(r, min(g, b))
	l := (hi + lo) / 2
	d := hi - lo
	h, sat: f32
	if d > 0 {
		sat = d / (1 - abs(2 * l - 1))
		switch {
		case hi == r:
			h = math.mod((g - b) / d, 6)
		case hi == g:
			h = (b - r) / d + 2
		case:
			h = (r - g) / d + 4
		}
		h *= 60
	}
	l2 := clamp(l - shift if l >= 0.6 else l + shift, 0, 1)
	c := (1 - abs(2 * l2 - 1)) * sat
	x := c * (1 - abs(math.mod(h / 60, 2) - 1))
	m := l2 - c / 2
	r1, g1, b1: f32
	switch {
	case h < 60:
		r1, g1, b1 = c, x, 0
	case h < 120:
		r1, g1, b1 = x, c, 0
	case h < 180:
		r1, g1, b1 = 0, c, x
	case h < 240:
		r1, g1, b1 = 0, x, c
	case h < 300:
		r1, g1, b1 = x, 0, c
	case:
		r1, g1, b1 = c, 0, x
	}
	return(
		0xFF00_0000 |
		u32(math.round((r1 + m) * 255)) << 16 |
		u32(math.round((g1 + m) * 255)) << 8 |
		u32(math.round((b1 + m) * 255)) \
	)
}

// Returns a badge's circle radius in capture pixels from its diameter (style width).
badge_radius_px :: proc "contextless" (shape: ^Shape) -> f32 {
	return shape.style.width / 2
}

// Draws a badge: cone, circle, ring, then the number.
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
	r := badge_radius_px(shape)
	color := raster.premultiply(shape.style.color)
	// Cone first, so the circle covers its base.
	if k.has_tip {
		tip := Point{k.tip[0] + offset[0], k.tip[1] + offset[1]}
		if cone := badge_cone_tangents([2]f32{cx, cy}, r, tip); cone.ok {
			tri := raster.mask_triangle(s.mask, tip, cone.t1, cone.t2)
			raster.blend_mask(dst, s.mask, raster.rect_intersect(tri, clip), color)
			raster.mask_clear(s.mask, tri)
		}
	}
	circle := raster.mask_ellipse_filled(s.mask, {cx, cy}, {r, r})
	raster.blend_mask(dst, s.mask, raster.rect_intersect(circle, clip), color)
	raster.mask_clear(s.mask, circle)
	// Ring inside the edge, in a shifted shade of the badge color.
	ring := max(1.5, 0.07 * shape.style.width)
	ring_mask := raster.mask_ellipse(s.mask, {cx, cy}, {r - ring / 2, r - ring / 2}, ring / 2)
	raster.blend_mask(
		dst,
		s.mask,
		raster.rect_intersect(ring_mask, clip),
		raster.premultiply(ring_shade(shape.style.color)),
	)
	raster.mask_clear(s.mask, ring_mask)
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

// Badge_Cone holds a badge cone's two tangent points, or ok = false when there is no cone.
Badge_Cone :: struct {
	t1, t2: [2]f32,
	ok:     bool,
}

// Returns the two circle tangent points seen from tip, or ok = false when the tip is inside.
badge_cone_tangents :: proc "contextless" (center: [2]f32, r: f32, tip: Point) -> Badge_Cone {
	dx := tip[0] - center[0]
	dy := tip[1] - center[1]
	d := math.sqrt(dx * dx + dy * dy)
	if d <= r {
		return {}
	}
	phi := math.atan2(dy, dx)
	theta := math.acos(r / d)
	t1 := [2]f32{center[0] + r * math.cos(phi + theta), center[1] + r * math.sin(phi + theta)}
	t2 := [2]f32{center[0] + r * math.cos(phi - theta), center[1] + r * math.sin(phi - theta)}
	return Badge_Cone{t1 = t1, t2 = t2, ok = true}
}
