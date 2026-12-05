package raster

import "core:math"

// Mask holds per-pixel coverage the primitives accumulate before one blend.
Mask :: struct {
	data:   []u8,
	width:  i32,
	height: i32,
	stride: i32,
}

// Returns a coverage edge value for a signed distance with a 1-pixel smooth edge.
@(private)
edge_coverage :: proc "contextless" (distance: f32) -> u8 {
	c := 0.5 - distance
	if c <= 0 {
		return 0
	}
	if c >= 1 {
		return 255
	}
	return u8(c * 255 + 0.5)
}

// Writes coverage into the mask at (x, y), keeping the maximum, when x,y is inside.
@(private)
mask_put :: proc "contextless" (m: Mask, x, y: i32, coverage: u8) {
	if x < 0 || y < 0 || x >= m.width || y >= m.height || coverage == 0 {
		return
	}
	index := i64(y) * i64(m.stride) + i64(x)
	if coverage > m.data[index] {
		m.data[index] = coverage
	}
}

// Returns the bounding box of the touched mask area grown by 1 for anti-aliasing.
mask_bounds :: proc "contextless" (m: Mask, x0, y0, x1, y1: f32) -> Rect {
	left := max(i32(math.floor(x0)) - 1, 0)
	top := max(i32(math.floor(y0)) - 1, 0)
	right := min(i32(math.ceil(x1)) + 1, m.width)
	bottom := min(i32(math.ceil(y1)) + 1, m.height)
	return Rect{left, top, max(right - left, 0), max(bottom - top, 0)}
}

// Draws a thick segment with round caps into the mask; returns the touched box.
mask_capsule :: proc(m: Mask, a, b: [2]f32, radius: f32) -> Rect {
	if radius <= 0 {
		return {}
	}
	pad := radius + 1
	bounds := mask_bounds(
		m,
		min(a[0], b[0]) - pad,
		min(a[1], b[1]) - pad,
		max(a[0], b[0]) + pad,
		max(a[1], b[1]) + pad,
	)
	if rect_empty(bounds) {
		return bounds
	}
	dx := b[0] - a[0]
	dy := b[1] - a[1]
	length2 := dx * dx + dy * dy
	for y in bounds.y ..< bounds.y + bounds.h {
		py := f32(y) + 0.5
		for x in bounds.x ..< bounds.x + bounds.w {
			px := f32(x) + 0.5
			t: f32
			if length2 > 0 {
				t = clamp(((px - a[0]) * dx + (py - a[1]) * dy) / length2, 0, 1)
			}
			cx := a[0] + t * dx
			cy := a[1] + t * dy
			dist2 := (px - cx) * (px - cx) + (py - cy) * (py - cy)
			if dist2 >= (radius + 1) * (radius + 1) {
				continue
			}
			dist := math.sqrt(dist2)
			mask_put(m, x, y, edge_coverage(dist - radius))
		}
	}
	return bounds
}

// Draws an axis-aligned rectangle outline of half-width into the mask; r is x0,y0,x1,y1.
mask_rect :: proc(m: Mask, r: [4]f32, half_width: f32) -> Rect {
	if half_width <= 0 {
		return {}
	}
	pad := half_width + 1
	bounds := mask_bounds(
		m,
		min(r[0], r[2]) - pad,
		min(r[1], r[3]) - pad,
		max(r[0], r[2]) + pad,
		max(r[1], r[3]) + pad,
	)
	if rect_empty(bounds) {
		return bounds
	}
	x0, y0, x1, y1 := min(r[0], r[2]), min(r[1], r[3]), max(r[0], r[2]), max(r[1], r[3])
	for y in bounds.y ..< bounds.y + bounds.h {
		py := f32(y) + 0.5
		x := bounds.x
		for x < bounds.x + bounds.w {
			px := f32(x) + 0.5
			if py > y0 + pad && py < y1 - pad && px > x0 + pad && px < x1 - pad {
				x = max(x + 1, i32(math.floor(x1 - pad - 0.5)))
				continue
			}
			// Distance to the outline: min of distance to each of the four edges.
			edge := min(abs(px - x0), abs(px - x1), abs(py - y0), abs(py - y1))
			inside := px >= x0 && px <= x1 && py >= y0 && py <= y1
			d := edge
			// Outside the rectangle, push distance up so only the near edge shows.
			if !inside {
				d = math.sqrt(
					(px - clamp(px, x0, x1)) * (px - clamp(px, x0, x1)) +
					(py - clamp(py, y0, y1)) * (py - clamp(py, y0, y1)),
				)
				if d > half_width + 1 {
					x += 1
					continue
				}
			}
			mask_put(m, x, y, edge_coverage(d - half_width))
			x += 1
		}
	}
	return bounds
}

// Draws an ellipse outline into the mask; center and radii in pixels.
mask_ellipse :: proc(m: Mask, center, radii: [2]f32, half_width: f32) -> Rect {
	if half_width <= 0 || radii[0] <= 0 || radii[1] <= 0 {
		return {}
	}
	pad := half_width + 1
	bounds := mask_bounds(
		m,
		center[0] - radii[0] - pad,
		center[1] - radii[1] - pad,
		center[0] + radii[0] + pad,
		center[1] + radii[1] + pad,
	)
	if rect_empty(bounds) {
		return bounds
	}
	for y in bounds.y ..< bounds.y + bounds.h {
		py := f32(y) + 0.5 - center[1]
		for x in bounds.x ..< bounds.x + bounds.w {
			px := f32(x) + 0.5 - center[0]
			d := ellipse_distance(px, py, radii)
			mask_put(m, x, y, edge_coverage(abs(d) - half_width))
		}
	}
	return bounds
}

// Returns the gradient-normalized signed distance to an axis-aligned ellipse.
@(private)
ellipse_distance :: proc "contextless" (dx, dy: f32, radii: [2]f32) -> f32 {
	nx := dx / radii[0]
	ny := dy / radii[1]
	norm := math.sqrt(nx * nx + ny * ny)
	gradient := math.sqrt(
		(nx / radii[0]) * (nx / radii[0]) + (ny / radii[1]) * (ny / radii[1]),
	)
	if gradient > 0 {
		return (norm - 1) * norm / gradient
	}
	return -min(radii[0], radii[1])
}

// Draws a filled triangle into the mask (either winding).
mask_triangle :: proc(m: Mask, a, b, c: [2]f32) -> Rect {
	area := (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])
	if area == 0 {
		return {}
	}
	bounds := mask_bounds(
		m,
		min(a[0], b[0], c[0]),
		min(a[1], b[1], c[1]),
		max(a[0], b[0], c[0]),
		max(a[1], b[1], c[1]),
	)
	if rect_empty(bounds) {
		return bounds
	}
	verts := [3][2]f32{a, b, c}
	for y in bounds.y ..< bounds.y + bounds.h {
		py := f32(y) + 0.5
		for x in bounds.x ..< bounds.x + bounds.w {
			px := f32(x) + 0.5
			distance := f32(1e9)
			inside := true
			for i in 0 ..< 3 {
				v := verts[i]
				w := verts[(i + 1) % 3]
				distance = min(distance, segment_distance(px, py, v, w))
				cross := (w[0] - v[0]) * (py - v[1]) - (w[1] - v[1]) * (px - v[0])
				if cross * area < 0 {
					inside = false
				}
			}
			if inside {
				distance = -distance
			}
			mask_put(m, x, y, edge_coverage(distance))
		}
	}
	return bounds
}

// Returns the distance from a point to a segment.
@(private)
segment_distance :: proc "contextless" (x, y: f32, a, b: [2]f32) -> f32 {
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

// Blends color (premultiplied) by the mask over r into dst, then clears the mask in r.
blend_mask :: proc(dst: Pixels, m: Mask, r: Rect, color: u32) {
	clipped := rect_intersect(rect_intersect(pixels_bounds(dst), Rect{0, 0, m.width, m.height}), r)
	if rect_empty(clipped) {
		return
	}
	for y in clipped.y ..< clipped.y + clipped.h {
		dst_row := dst.data[i64(y) * i64(dst.stride) + i64(clipped.x):][:clipped.w]
		mask_row := m.data[i64(y) * i64(m.stride) + i64(clipped.x):][:clipped.w]
		for i in 0 ..< len(dst_row) {
			coverage := mask_row[i]
			if coverage != 0 {
				dst_row[i] = blend_coverage(dst_row[i], color, coverage)
				mask_row[i] = 0
			}
		}
	}
}

// Draws a filled ellipse into the mask; returns the touched box.
mask_ellipse_filled :: proc(m: Mask, center, radii: [2]f32) -> Rect {
	if radii[0] <= 0 || radii[1] <= 0 {
		return {}
	}
	bounds := mask_bounds(
		m,
		center[0] - radii[0],
		center[1] - radii[1],
		center[0] + radii[0],
		center[1] + radii[1],
	)
	if rect_empty(bounds) {
		return bounds
	}
	for y in bounds.y ..< bounds.y + bounds.h {
		py := f32(y) + 0.5 - center[1]
		for x in bounds.x ..< bounds.x + bounds.w {
			px := f32(x) + 0.5 - center[0]
			mask_put(m, x, y, edge_coverage(ellipse_distance(px, py, radii)))
		}
	}
	return bounds
}

// Clears the mask inside r.
mask_clear :: proc(m: Mask, r: Rect) {
	clipped := rect_intersect(Rect{0, 0, m.width, m.height}, r)
	if rect_empty(clipped) {
		return
	}
	for y in clipped.y ..< clipped.y + clipped.h {
		row := m.data[i64(y) * i64(m.stride) + i64(clipped.x):][:clipped.w]
		for i in 0 ..< len(row) {
			row[i] = 0
		}
	}
}
