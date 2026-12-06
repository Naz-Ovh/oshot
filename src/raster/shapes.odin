package raster

import "core:math"

// Returns the signed distance from a point to a rounded box of half size with corner radius.
@(private)
round_box_distance :: proc "contextless" (px, py, half_w, half_h, radius: f32) -> f32 {
	qx := abs(px) - (half_w - radius)
	qy := abs(py) - (half_h - radius)
	outside := math.sqrt(max(qx, 0) * max(qx, 0) + max(qy, 0) * max(qy, 0)) + min(max(qx, qy), 0)
	return outside - radius
}

// Fills an anti-aliased rounded rectangle (r is x0,y0,x1,y1) into the mask; returns the touched box.
mask_round_rect :: proc(m: Mask, r: [4]f32, radius: f32) -> Rect {
	x0, y0 := min(r[0], r[2]), min(r[1], r[3])
	x1, y1 := max(r[0], r[2]), max(r[1], r[3])
	half_w := (x1 - x0) / 2
	half_h := (y1 - y0) / 2
	if half_w <= 0 || half_h <= 0 {
		return {}
	}
	corner := clamp(radius, 0, min(half_w, half_h))
	cx := (x0 + x1) / 2
	cy := (y0 + y1) / 2
	bounds := mask_bounds(m, x0 - 1, y0 - 1, x1 + 1, y1 + 1)
	if rect_empty(bounds) {
		return bounds
	}
	for y in bounds.y ..< bounds.y + bounds.h {
		py := f32(y) + 0.5 - cy
		for x in bounds.x ..< bounds.x + bounds.w {
			px := f32(x) + 0.5 - cx
			d := round_box_distance(px, py, half_w, half_h, corner)
			mask_put(m, x, y, edge_coverage(d))
		}
	}
	return bounds
}

// Strokes an anti-aliased rounded rectangle of the given thickness into the mask; returns the touched box.
mask_round_rect_stroke :: proc(m: Mask, r: [4]f32, radius: f32, thickness: f32) -> Rect {
	if thickness <= 0 {
		return {}
	}
	x0, y0 := min(r[0], r[2]), min(r[1], r[3])
	x1, y1 := max(r[0], r[2]), max(r[1], r[3])
	half_w := (x1 - x0) / 2
	half_h := (y1 - y0) / 2
	if half_w <= 0 || half_h <= 0 {
		return {}
	}
	corner := clamp(radius, 0, min(half_w, half_h))
	cx := (x0 + x1) / 2
	cy := (y0 + y1) / 2
	half_thickness := thickness / 2
	pad := half_thickness + 1
	bounds := mask_bounds(m, x0 - pad, y0 - pad, x1 + pad, y1 + pad)
	if rect_empty(bounds) {
		return bounds
	}
	for y in bounds.y ..< bounds.y + bounds.h {
		py := f32(y) + 0.5 - cy
		for x in bounds.x ..< bounds.x + bounds.w {
			px := f32(x) + 0.5 - cx
			d := round_box_distance(px, py, half_w, half_h, corner)
			mask_put(m, x, y, edge_coverage(abs(d) - half_thickness))
		}
	}
	return bounds
}

// Returns an angle wrapped into [0, 2π).
@(private)
wrap_angle :: proc "contextless" (a: f32) -> f32 {
	tau := 2 * f32(math.PI)
	w := a - f32(int(a / tau)) * tau
	if w < 0 {
		w += tau
	}
	return w
}

// Fills an anti-aliased annular sector into the mask; angles are radians, clockwise in screen space.
// The sector runs clockwise from a0 to a1 and may wrap past 2π.
mask_ring_sector :: proc(m: Mask, center: [2]f32, r0, r1, a0, a1: f32) -> Rect {
	if r1 <= 0 || r1 <= r0 {
		return {}
	}
	tau := 2 * f32(math.PI)
	sweep := a1 - a0
	if sweep < 0 {
		sweep += tau
	}
	if sweep >= tau {
		return mask_ring_sector_full(m, center, r0, r1)
	}
	bounds := mask_bounds(
		m,
		center[0] - r1 - 1,
		center[1] - r1 - 1,
		center[0] + r1 + 1,
		center[1] + r1 + 1,
	)
	if rect_empty(bounds) {
		return bounds
	}
	for y in bounds.y ..< bounds.y + bounds.h {
		py := f32(y) + 0.5 - center[1]
		for x in bounds.x ..< bounds.x + bounds.w {
			px := f32(x) + 0.5 - center[0]
			dist := math.sqrt(px * px + py * py)
			// Negative inside the annulus.
			radial := max(r0 - dist, dist - r1)
			// Signed angular distance to the swept wedge, in radians scaled by the radius.
			relative := wrap_angle(math.atan2(py, px) - a0)
			angular: f32
			if relative <= sweep {
				angular = -min(relative, sweep - relative) * dist
			} else {
				angular = min(relative - sweep, tau - relative) * dist
			}
			mask_put(m, x, y, edge_coverage(max(radial, angular)))
		}
	}
	return bounds
}

// Fills a full anti-aliased annulus into the mask; returns the touched box.
@(private)
mask_ring_sector_full :: proc(m: Mask, center: [2]f32, r0, r1: f32) -> Rect {
	bounds := mask_bounds(
		m,
		center[0] - r1 - 1,
		center[1] - r1 - 1,
		center[0] + r1 + 1,
		center[1] + r1 + 1,
	)
	if rect_empty(bounds) {
		return bounds
	}
	for y in bounds.y ..< bounds.y + bounds.h {
		py := f32(y) + 0.5 - center[1]
		for x in bounds.x ..< bounds.x + bounds.w {
			px := f32(x) + 0.5 - center[0]
			dist := math.sqrt(px * px + py * py)
			mask_put(m, x, y, edge_coverage(max(r0 - dist, dist - r1)))
		}
	}
	return bounds
}
