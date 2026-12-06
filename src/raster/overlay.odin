package raster

import "core:math"

// Immediate-mode overlay helpers. Shapes are in absolute capture coordinates; dst's top-left is at
// origin. The sample point for each pixel uses absolute integer coordinates so anti-aliasing is
// identical no matter which damage tile is redrawn. No allocation, no shared mask.

// Blends a straight color at coverage into one dst pixel at local (x, y).
@(private)
blend_px :: proc(dst: Pixels, x, y: i32, color: u32, coverage: u8) {
	if x < 0 || y < 0 || x >= dst.width || y >= dst.height || coverage == 0 {
		return
	}
	index := i64(y) * i64(dst.stride) + i64(x)
	dst.data[index] = blend_coverage(dst.data[index], color, coverage)
}

// Returns the target-local pixel range covering the absolute box, clipped to dst.
@(private)
overlay_window :: proc(
	dst: Pixels,
	origin: [2]i32,
	ax0, ay0, ax1, ay1: i32,
) -> (
	lx0, ly0, lx1, ly1: i32,
) {
	lx0 = max(ax0 - origin[0], 0)
	ly0 = max(ay0 - origin[1], 0)
	lx1 = min(ax1 - origin[0], dst.width)
	ly1 = min(ay1 - origin[1], dst.height)
	return
}

// Fills a capsule from a to b (absolute) with radius r into dst.
draw_capsule :: proc(dst: Pixels, origin: [2]i32, a, b: [2]f32, r: f32, color: u32) {
	if r <= 0 {
		return
	}
	pre := premultiply(color)
	pad := r + 1
	ax0 := i32(math.floor(min(a[0], b[0]) - pad))
	ay0 := i32(math.floor(min(a[1], b[1]) - pad))
	ax1 := i32(math.ceil(max(a[0], b[0]) + pad))
	ay1 := i32(math.ceil(max(a[1], b[1]) + pad))
	lx0, ly0, lx1, ly1 := overlay_window(dst, origin, ax0, ay0, ax1, ay1)
	dx := b[0] - a[0]
	dy := b[1] - a[1]
	length2 := dx * dx + dy * dy
	for ly in ly0 ..< ly1 {
		py := f32(ly + origin[1]) + 0.5
		for lx in lx0 ..< lx1 {
			px := f32(lx + origin[0]) + 0.5
			t: f32
			if length2 > 0 {
				t = clamp(((px - a[0]) * dx + (py - a[1]) * dy) / length2, 0, 1)
			}
			cx := a[0] + t * dx
			cy := a[1] + t * dy
			dist := math.sqrt((px - cx) * (px - cx) + (py - cy) * (py - cy))
			blend_px(dst, lx, ly, pre, edge_coverage(dist - r))
		}
	}
}

// Fills a convex polygon (absolute points, fan triangulated) into dst.
fill_polygon :: proc(dst: Pixels, origin: [2]i32, points: [][2]f32, color: u32) {
	if len(points) < 3 {
		return
	}
	pre := premultiply(color)
	for i in 1 ..< len(points) - 1 {
		fill_triangle(dst, origin, points[0], points[i], points[i + 1], pre)
	}
}

// Fills one triangle (absolute points) into dst.
fill_triangle :: proc(dst: Pixels, origin: [2]i32, a, b, c: [2]f32, pre: u32) {
	area := (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])
	if area == 0 {
		return
	}
	ax0 := i32(math.floor(min(a[0], min(b[0], c[0])))) - 1
	ay0 := i32(math.floor(min(a[1], min(b[1], c[1])))) - 1
	ax1 := i32(math.ceil(max(a[0], max(b[0], c[0])))) + 1
	ay1 := i32(math.ceil(max(a[1], max(b[1], c[1])))) + 1
	lx0, ly0, lx1, ly1 := overlay_window(dst, origin, ax0, ay0, ax1, ay1)
	verts := [3][2]f32{a, b, c}
	for ly in ly0 ..< ly1 {
		py := f32(ly + origin[1]) + 0.5
		for lx in lx0 ..< lx1 {
			px := f32(lx + origin[0]) + 0.5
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
			blend_px(dst, lx, ly, pre, edge_coverage(distance))
		}
	}
}

// Fills a disc (absolute) into dst.
fill_circle :: proc(dst: Pixels, origin: [2]i32, center: [2]f32, r: f32, color: u32) {
	if r <= 0 {
		return
	}
	pre := premultiply(color)
	ax0 := i32(math.floor(center[0] - r)) - 1
	ay0 := i32(math.floor(center[1] - r)) - 1
	ax1 := i32(math.ceil(center[0] + r)) + 1
	ay1 := i32(math.ceil(center[1] + r)) + 1
	lx0, ly0, lx1, ly1 := overlay_window(dst, origin, ax0, ay0, ax1, ay1)
	for ly in ly0 ..< ly1 {
		py := f32(ly + origin[1]) + 0.5 - center[1]
		for lx in lx0 ..< lx1 {
			px := f32(lx + origin[0]) + 0.5 - center[0]
			dist := math.sqrt(px * px + py * py)
			blend_px(dst, lx, ly, pre, edge_coverage(dist - r))
		}
	}
}

// Strokes a circle (absolute) into dst.
stroke_circle :: proc(dst: Pixels, origin: [2]i32, center: [2]f32, r, thickness: f32, color: u32) {
	if r <= 0 || thickness <= 0 {
		return
	}
	pre := premultiply(color)
	half := thickness / 2
	pad := half + 1
	ax0 := i32(math.floor(center[0] - r - pad))
	ay0 := i32(math.floor(center[1] - r - pad))
	ax1 := i32(math.ceil(center[0] + r + pad))
	ay1 := i32(math.ceil(center[1] + r + pad))
	lx0, ly0, lx1, ly1 := overlay_window(dst, origin, ax0, ay0, ax1, ay1)
	for ly in ly0 ..< ly1 {
		py := f32(ly + origin[1]) + 0.5 - center[1]
		for lx in lx0 ..< lx1 {
			px := f32(lx + origin[0]) + 0.5 - center[0]
			dist := math.sqrt(px * px + py * py)
			blend_px(dst, lx, ly, pre, edge_coverage(abs(dist - r) - half))
		}
	}
}

// Strokes an axis-aligned rectangle outline (absolute, r is x0,y0,x1,y1) into dst.
draw_rect_outline :: proc(dst: Pixels, origin: [2]i32, r: [4]f32, thickness: f32, color: u32) {
	if thickness <= 0 {
		return
	}
	pre := premultiply(color)
	half := thickness / 2
	x0, y0 := min(r[0], r[2]), min(r[1], r[3])
	x1, y1 := max(r[0], r[2]), max(r[1], r[3])
	pad := half + 1
	ax0 := i32(math.floor(x0 - pad))
	ay0 := i32(math.floor(y0 - pad))
	ax1 := i32(math.ceil(x1 + pad))
	ay1 := i32(math.ceil(y1 + pad))
	lx0, ly0, lx1, ly1 := overlay_window(dst, origin, ax0, ay0, ax1, ay1)
	for ly in ly0 ..< ly1 {
		py := f32(ly + origin[1]) + 0.5
		for lx in lx0 ..< lx1 {
			px := f32(lx + origin[0]) + 0.5
			distance := rect_edge_distance(px, py, x0, y0, x1, y1)
			blend_px(dst, lx, ly, pre, edge_coverage(abs(distance) - half))
		}
	}
}

// Fills a rounded rectangle (absolute) into dst.
fill_round_rect :: proc(dst: Pixels, origin: [2]i32, r: [4]f32, radius: f32, color: u32) {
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
	ax0 := i32(math.floor(x0)) - 1
	ay0 := i32(math.floor(y0)) - 1
	ax1 := i32(math.ceil(x1)) + 1
	ay1 := i32(math.ceil(y1)) + 1
	lx0, ly0, lx1, ly1 := overlay_window(dst, origin, ax0, ay0, ax1, ay1)
	for ly in ly0 ..< ly1 {
		py := f32(ly + origin[1]) + 0.5 - cy
		for lx in lx0 ..< lx1 {
			px := f32(lx + origin[0]) + 0.5 - cx
			blend_px(
				dst,
				lx,
				ly,
				pre,
				edge_coverage(round_box_sdf(px, py, half_w, half_h, corner)),
			)
		}
	}
}

// Strokes a rounded rectangle (absolute) into dst.
stroke_round_rect :: proc(
	dst: Pixels,
	origin: [2]i32,
	r: [4]f32,
	radius, thickness: f32,
	color: u32,
) {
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
	ax0 := i32(math.floor(x0 - pad))
	ay0 := i32(math.floor(y0 - pad))
	ax1 := i32(math.ceil(x1 + pad))
	ay1 := i32(math.ceil(y1 + pad))
	lx0, ly0, lx1, ly1 := overlay_window(dst, origin, ax0, ay0, ax1, ay1)
	for ly in ly0 ..< ly1 {
		py := f32(ly + origin[1]) + 0.5 - cy
		for lx in lx0 ..< lx1 {
			px := f32(lx + origin[0]) + 0.5 - cx
			d := round_box_sdf(px, py, half_w, half_h, corner)
			blend_px(dst, lx, ly, pre, edge_coverage(abs(d) - half))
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

// Sector_Sample returns the color for a gradient fraction t, 0..1.
Sector_Gradient :: #type proc "contextless" (t: f32) -> u32

// Returns the signed distance to the annular sector centered at the origin, radii r0..r1, swept
// clockwise from a0 to a1 in radians (screen space, y down).
sector_sdf :: proc "contextless" (px, py, r0, r1, a0, a1: f32) -> f32 {
	dist := math.sqrt(px * px + py * py)
	radial := max(r0 - dist, dist - r1)
	sweep := a1 - a0
	tau := 2 * f32(math.PI)
	rel := wrap_angle(math.atan2(py, px) - a0)
	angular: f32
	if rel <= sweep {
		angular = -min(rel, sweep - rel) * dist
	} else {
		angular = min(rel - sweep, tau - rel) * dist
	}
	return max(radial, angular)
}

// Fills an annular sector (absolute) into dst with a solid color.
fill_sector :: proc(dst: Pixels, origin: [2]i32, center: [2]f32, r0, r1, a0, a1: f32, color: u32) {
	if r1 <= 0 || r1 <= r0 {
		return
	}
	pre := premultiply(color)
	ax0 := i32(math.floor(center[0] - r1)) - 1
	ay0 := i32(math.floor(center[1] - r1)) - 1
	ax1 := i32(math.ceil(center[0] + r1)) + 1
	ay1 := i32(math.ceil(center[1] + r1)) + 1
	lx0, ly0, lx1, ly1 := overlay_window(dst, origin, ax0, ay0, ax1, ay1)
	for ly in ly0 ..< ly1 {
		py := f32(ly + origin[1]) + 0.5 - center[1]
		for lx in lx0 ..< lx1 {
			px := f32(lx + origin[0]) + 0.5 - center[0]
			blend_px(dst, lx, ly, pre, edge_coverage(sector_sdf(px, py, r0, r1, a0, a1)))
		}
	}
}

// Fills an annular sector (absolute) with a horizontal gradient across its bounding box.
fill_sector_gradient :: proc(
	dst: Pixels,
	origin: [2]i32,
	center: [2]f32,
	r0, r1, a0, a1: f32,
	gradient: Sector_Gradient,
) {
	if r1 <= 0 || r1 <= r0 {
		return
	}
	bx0 := f32(1e9)
	bx1 := f32(-1e9)
	for i in 0 ..= 24 {
		a := a0 + (a1 - a0) * f32(i) / 24
		x := center[0] + math.cos(a) * r1
		bx0 = min(bx0, x)
		bx1 = max(bx1, x)
	}
	if bx1 <= bx0 {
		bx1 = bx0 + 1
	}
	ax0 := i32(math.floor(center[0] - r1)) - 1
	ay0 := i32(math.floor(center[1] - r1)) - 1
	ax1 := i32(math.ceil(center[0] + r1)) + 1
	ay1 := i32(math.ceil(center[1] + r1)) + 1
	lx0, ly0, lx1, ly1 := overlay_window(dst, origin, ax0, ay0, ax1, ay1)
	for ly in ly0 ..< ly1 {
		py := f32(ly + origin[1]) + 0.5 - center[1]
		for lx in lx0 ..< lx1 {
			ax := f32(lx + origin[0]) + 0.5
			px := ax - center[0]
			cov := edge_coverage(sector_sdf(px, py, r0, r1, a0, a1))
			if cov == 0 {
				continue
			}
			t := clamp((ax - bx0) / (bx1 - bx0), 0, 1)
			blend_px(dst, lx, ly, premultiply(gradient(t)), cov)
		}
	}
}

// Strokes the boundary of an annular sector (absolute) with a thin outline.
stroke_sector :: proc(
	dst: Pixels,
	origin: [2]i32,
	center: [2]f32,
	r0, r1, a0, a1, thickness: f32,
	color: u32,
) {
	if r1 <= 0 || r1 <= r0 {
		return
	}
	pre := premultiply(color)
	half := thickness / 2
	ax0 := i32(math.floor(center[0] - r1)) - 2
	ay0 := i32(math.floor(center[1] - r1)) - 2
	ax1 := i32(math.ceil(center[0] + r1)) + 2
	ay1 := i32(math.ceil(center[1] + r1)) + 2
	lx0, ly0, lx1, ly1 := overlay_window(dst, origin, ax0, ay0, ax1, ay1)
	for ly in ly0 ..< ly1 {
		py := f32(ly + origin[1]) + 0.5 - center[1]
		for lx in lx0 ..< lx1 {
			px := f32(lx + origin[0]) + 0.5 - center[0]
			d := sector_sdf(px, py, r0, r1, a0, a1)
			blend_px(dst, lx, ly, pre, edge_coverage(abs(d) - half))
		}
	}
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
