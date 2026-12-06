package raster

import "core:math"

// Immediate-mode overlay helpers. They blend anti-aliased coverage straight into dst at
// integer pixel coordinates, clipped to dst, with no allocation and no shared mask.

// Blends a straight color at coverage into one dst pixel, keeping it inside dst.
@(private)
blend_px :: proc(dst: Pixels, x, y: i32, color: u32, coverage: u8) {
	if x < 0 || y < 0 || x >= dst.width || y >= dst.height || coverage == 0 {
		return
	}
	index := i64(y) * i64(dst.stride) + i64(x)
	dst.data[index] = blend_coverage(dst.data[index], color, coverage)
}

// Fills a capsule from a to b with radius r into dst.
draw_capsule :: proc(dst: Pixels, a, b: [2]f32, r: f32, color: u32) {
	if r <= 0 {
		return
	}
	pre := premultiply(color)
	pad := r + 1
	x0 := i32(math.floor(min(a[0], b[0]) - pad))
	y0 := i32(math.floor(min(a[1], b[1]) - pad))
	x1 := i32(math.ceil(max(a[0], b[0]) + pad))
	y1 := i32(math.ceil(max(a[1], b[1]) + pad))
	draw_capsule_box(dst, a, b, r, pre, x0, y0, x1, y1)
}

// Fills a capsule into dst within an explicit integer box (already padded).
draw_capsule_box :: proc(dst: Pixels, a, b: [2]f32, r: f32, pre: u32, x0, y0, x1, y1: i32) {
	dx := b[0] - a[0]
	dy := b[1] - a[1]
	length2 := dx * dx + dy * dy
	for y in y0 ..< y1 {
		py := f32(y) + 0.5
		for x in x0 ..< x1 {
			px := f32(x) + 0.5
			t: f32
			if length2 > 0 {
				t = clamp(((px - a[0]) * dx + (py - a[1]) * dy) / length2, 0, 1)
			}
			cx := a[0] + t * dx
			cy := a[1] + t * dy
			dist := math.sqrt((px - cx) * (px - cx) + (py - cy) * (py - cy))
			blend_px(dst, x, y, pre, edge_coverage(dist - r))
		}
	}
}

// Fills a convex polygon (fan triangulated) into dst.
fill_polygon :: proc(dst: Pixels, points: [][2]f32, color: u32) {
	if len(points) < 3 {
		return
	}
	pre := premultiply(color)
	for i in 1 ..< len(points) - 1 {
		fill_triangle(dst, points[0], points[i], points[i + 1], pre)
	}
}

// Fills one triangle into dst with coverage blending.
fill_triangle :: proc(dst: Pixels, a, b, c: [2]f32, pre: u32) {
	area := (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])
	if area == 0 {
		return
	}
	x0 := i32(math.floor(min(a[0], min(b[0], c[0])))) - 1
	y0 := i32(math.floor(min(a[1], min(b[1], c[1])))) - 1
	x1 := i32(math.ceil(max(a[0], max(b[0], c[0])))) + 1
	y1 := i32(math.ceil(max(a[1], max(b[1], c[1])))) + 1
	verts := [3][2]f32{a, b, c}
	for y in y0 ..< y1 {
		py := f32(y) + 0.5
		for x in x0 ..< x1 {
			px := f32(x) + 0.5
			distance := f32(1e9)
			inside := true
			for i in 0 ..< 3 {
				v := verts[i]
				w := verts[(i + 1) % 3]
				distance = min(distance, seg_dist_f32(px, py, v, w))
				cross := (w[0] - v[0]) * (py - v[1]) - (w[1] - v[1]) * (px - v[0])
				if cross * area < 0 {
					inside = false
				}
			}
			if inside {
				distance = -distance
			}
			blend_px(dst, x, y, pre, edge_coverage(distance))
		}
	}
}

// Fills an anti-aliased disc into dst.
fill_circle :: proc(dst: Pixels, center: [2]f32, r: f32, color: u32) {
	if r <= 0 {
		return
	}
	pre := premultiply(color)
	x0 := i32(math.floor(center[0] - r)) - 1
	y0 := i32(math.floor(center[1] - r)) - 1
	x1 := i32(math.ceil(center[0] + r)) + 1
	y1 := i32(math.ceil(center[1] + r)) + 1
	for y in y0 ..< y1 {
		py := f32(y) + 0.5 - center[1]
		for x in x0 ..< x1 {
			px := f32(x) + 0.5 - center[0]
			dist := math.sqrt(px * px + py * py)
			blend_px(dst, x, y, pre, edge_coverage(dist - r))
		}
	}
}

// Strokes an anti-aliased circle into dst.
stroke_circle :: proc(dst: Pixels, center: [2]f32, r, thickness: f32, color: u32) {
	if r <= 0 || thickness <= 0 {
		return
	}
	pre := premultiply(color)
	half := thickness / 2
	pad := half + 1
	x0 := i32(math.floor(center[0] - r - pad))
	y0 := i32(math.floor(center[1] - r - pad))
	x1 := i32(math.ceil(center[0] + r + pad))
	y1 := i32(math.ceil(center[1] + r + pad))
	for y in y0 ..< y1 {
		py := f32(y) + 0.5 - center[1]
		for x in x0 ..< x1 {
			px := f32(x) + 0.5 - center[0]
			dist := math.sqrt(px * px + py * py)
			blend_px(dst, x, y, pre, edge_coverage(abs(dist - r) - half))
		}
	}
}

// Strokes an axis-aligned rectangle outline into dst; r is x0,y0,x1,y1.
draw_rect_outline :: proc(dst: Pixels, r: [4]f32, thickness: f32, color: u32) {
	if thickness <= 0 {
		return
	}
	pre := premultiply(color)
	half := thickness / 2
	x0, y0 := min(r[0], r[2]), min(r[1], r[3])
	x1, y1 := max(r[0], r[2]), max(r[1], r[3])
	pad := half + 1
	bx0 := i32(math.floor(x0 - pad))
	by0 := i32(math.floor(y0 - pad))
	bx1 := i32(math.ceil(x1 + pad))
	by1 := i32(math.ceil(y1 + pad))
	for y in by0 ..< by1 {
		py := f32(y) + 0.5
		for x in bx0 ..< bx1 {
			px := f32(x) + 0.5
			distance := rect_edge_distance(px, py, x0, y0, x1, y1)
			blend_px(dst, x, y, pre, edge_coverage(abs(distance) - half))
		}
	}
}

// Fills a rounded rectangle into dst.
fill_round_rect :: proc(dst: Pixels, r: [4]f32, radius: f32, color: u32) {
	pre := premultiply(color)
	x0, y0 := min(r[0], r[2]), min(r[1], r[3])
	x1, y1 := max(r[0], r[2]), max(r[1], r[3])
	cx := (x0 + x1) / 2
	cy := (y0 + y1) / 2
	half_w := (x1 - x0) / 2
	half_h := (y1 - y0) / 2
	if half_w <= 0 || half_h <= 0 {
		return
	}
	corner := clamp(radius, 0, min(half_w, half_h))
	for y := i32(math.floor(y0)) - 1; y < i32(math.ceil(y1)) + 1; y += 1 {
		py := f32(y) + 0.5 - cy
		for x := i32(math.floor(x0)) - 1; x < i32(math.ceil(x1)) + 1; x += 1 {
			px := f32(x) + 0.5 - cx
			blend_px(dst, x, y, pre, edge_coverage(round_box_sdf(px, py, half_w, half_h, corner)))
		}
	}
}

// Strokes a rounded rectangle into dst.
stroke_round_rect :: proc(dst: Pixels, r: [4]f32, radius, thickness: f32, color: u32) {
	if thickness <= 0 {
		return
	}
	pre := premultiply(color)
	x0, y0 := min(r[0], r[2]), min(r[1], r[3])
	x1, y1 := max(r[0], r[2]), max(r[1], r[3])
	cx := (x0 + x1) / 2
	cy := (y0 + y1) / 2
	half_w := (x1 - x0) / 2
	half_h := (y1 - y0) / 2
	if half_w <= 0 || half_h <= 0 {
		return
	}
	corner := clamp(radius, 0, min(half_w, half_h))
	half := thickness / 2
	pad := half + 1
	for y := i32(math.floor(y0 - pad)); y < i32(math.ceil(y1 + pad)); y += 1 {
		py := f32(y) + 0.5 - cy
		for x := i32(math.floor(x0 - pad)); x < i32(math.ceil(x1 + pad)); x += 1 {
			px := f32(x) + 0.5 - cx
			d := round_box_sdf(px, py, half_w, half_h, corner)
			blend_px(dst, x, y, pre, edge_coverage(abs(d) - half))
		}
	}
}

// Returns the signed distance to a rounded box of the given half size and corner radius.
round_box_sdf :: proc "contextless" (px, py, half_w, half_h, radius: f32) -> f32 {
	qx := abs(px) - (half_w - radius)
	qy := abs(py) - (half_h - radius)
	outside := math.sqrt(max(qx, 0) * max(qx, 0) + max(qy, 0) * max(qy, 0)) + min(max(qx, qy), 0)
	return outside - radius
}

// Returns the signed distance to the nearest rectangle edge (negative inside).
@(private)
rect_edge_distance :: proc "contextless" (px, py, x0, y0, x1, y1: f32) -> f32 {
	inside := px >= x0 && px <= x1 && py >= y0 && py <= y1
	if inside {
		return -min(min(px - x0, x1 - px), min(py - y0, y1 - py))
	}
	cx := clamp(px, x0, x1)
	cy := clamp(py, y0, y1)
	return math.sqrt((px - cx) * (px - cx) + (py - cy) * (py - cy))
}

// Returns the distance from a point to a segment.
@(private)
seg_dist_f32 :: proc "contextless" (x, y: f32, a, b: [2]f32) -> f32 {
	dx := b[0] - a[0]
	dy := b[1] - a[1]
	length2 := dx * dx + dy * dy
	t: f32
	if length2 > 0 {
		t = clamp(((x - a[0]) * dx + (y - a[1]) * dy) / length2, 0, 1)
	}
	cx := a[0] + t * dx
	cy := a[1] + t * dy
	return math.sqrt((x - cx) * (x - cx) + (y - cy) * (y - cy))
}
