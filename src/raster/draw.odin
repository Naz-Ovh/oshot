package raster

// Fills r with color (no blending).
fill_rect :: proc(dst: Pixels, r: Rect, color: u32) {
	clipped := rect_intersect(pixels_bounds(dst), r)
	if rect_empty(clipped) {
		return
	}
	for y in clipped.y ..< clipped.y + clipped.h {
		row := dst.data[i64(y) * i64(dst.stride) + i64(clipped.x):][:clipped.w]
		for i in 0 ..< len(row) {
			row[i] = color
		}
	}
}

// Blends straight-alpha color over r into premultiplied dst.
blend_rect :: proc(dst: Pixels, r: Rect, color: u32) {
	a := color >> 24
	if a == 0 {
		return
	}
	if a == 0xFF {
		fill_rect(dst, r, color)
		return
	}
	clipped := rect_intersect(pixels_bounds(dst), r)
	if rect_empty(clipped) {
		return
	}
	src := premultiply(color)
	for y in clipped.y ..< clipped.y + clipped.h {
		row := dst.data[i64(y) * i64(dst.stride) + i64(clipped.x):][:clipped.w]
		for i in 0 ..< len(row) {
			row[i] = over(row[i], src)
		}
	}
}

// Darkens r: each channel c becomes c * (255 - amount) / 255; alpha stays 0xFF.
dim_rect :: proc(dst: Pixels, r: Rect, amount: u8) {
	clipped := rect_intersect(pixels_bounds(dst), r)
	if rect_empty(clipped) {
		return
	}
	factor := i32(255 - int(amount))
	table: [256]u8
	for i in 0 ..< 256 {
		table[i] = u8((i32(i) * factor) / 255)
	}
	for y in clipped.y ..< clipped.y + clipped.h {
		row := dst.data[i64(y) * i64(dst.stride) + i64(clipped.x):][:clipped.w]
		for i in 0 ..< len(row) {
			c := row[i]
			row[i] =
				0xFF00_0000 |
				u32(table[(c >> 16) & 0xFF]) << 16 |
				u32(table[(c >> 8) & 0xFF]) << 8 |
				u32(table[c & 0xFF])
		}
	}
}

// Draws the outline of r, thickness pixels wide, inside r.
stroke_rect :: proc(dst: Pixels, r: Rect, thickness: i32, color: u32) {
	if thickness <= 0 {
		return
	}
	clipped := rect_intersect(pixels_bounds(dst), r)
	if rect_empty(clipped) {
		return
	}
	t := min(thickness, min(r.w, r.h))
	for y in clipped.y ..< clipped.y + clipped.h {
		row := dst.data[i64(y) * i64(dst.stride) + i64(clipped.x):][:clipped.w]
		rel_y := y - r.y
		// Rows in the top or bottom band are solid across the span.
		if rel_y < t || rel_y >= r.h - t {
			for i in 0 ..< len(row) {
				row[i] = color
			}
			continue
		}
		for i in 0 ..< len(row) {
			rel_x := clipped.x + i32(i) - r.x
			if rel_x < t || rel_x >= r.w - t {
				row[i] = color
			}
		}
	}
}
