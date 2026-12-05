package raster

import "core:mem"

// Pixels is a view of 32-bit 0xAARRGGBB pixels; stride is in pixels, not bytes.
Pixels :: struct {
	data:   []u32,
	width:  i32,
	height: i32,
	stride: i32,
}

// Rect is an integer rectangle; w <= 0 or h <= 0 means empty.
Rect :: struct {
	x, y, w, h: i32,
}

// Reports whether r covers no pixels.
rect_empty :: proc "contextless" (r: Rect) -> bool {
	return r.w <= 0 || r.h <= 0
}

// Returns the overlap of a and b, or an empty rect when they do not overlap.
rect_intersect :: proc "contextless" (a, b: Rect) -> Rect {
	if rect_empty(a) || rect_empty(b) {
		return {}
	}
	x0 := max(a.x, b.x)
	y0 := max(a.y, b.y)
	x1 := min(i64(a.x) + i64(a.w), i64(b.x) + i64(b.w))
	y1 := min(i64(a.y) + i64(a.h), i64(b.y) + i64(b.h))
	if x1 <= i64(x0) || y1 <= i64(y0) {
		return {}
	}
	return Rect {
		x0,
		y0,
		i32(min(i64(max(i32)), x1 - i64(x0))),
		i32(min(i64(max(i32)), y1 - i64(y0))),
	}
}

// Returns the smallest rect covering a and b; an empty side does not affect it.
rect_union :: proc "contextless" (a, b: Rect) -> Rect {
	if rect_empty(a) {
		return b
	}
	if rect_empty(b) {
		return a
	}
	x0 := min(a.x, b.x)
	y0 := min(a.y, b.y)
	x1 := max(i64(a.x) + i64(a.w), i64(b.x) + i64(b.w))
	y1 := max(i64(a.y) + i64(a.h), i64(b.y) + i64(b.h))
	return Rect {
		x0,
		y0,
		i32(min(i64(max(i32)), x1 - i64(x0))),
		i32(min(i64(max(i32)), y1 - i64(y0))),
	}
}

// Returns the full area of p as a rect.
pixels_bounds :: proc "contextless" (p: Pixels) -> Rect {
	return Rect{0, 0, p.width, p.height}
}

// Returns the sub-view of p covered by r, clipped to p.
sub_pixels :: proc "contextless" (p: Pixels, r: Rect) -> Pixels {
	clipped := rect_intersect(pixels_bounds(p), r)
	if rect_empty(clipped) {
		return {}
	}
	offset := i64(clipped.y) * i64(p.stride) + i64(clipped.x)
	return Pixels{data = p.data[offset:], width = clipped.w, height = clipped.h, stride = p.stride}
}

// Copies src_rect of src to (dst_x, dst_y) in dst, clipped to both; one mem.copy per row.
copy_rect :: proc(dst: Pixels, dst_x, dst_y: i32, src: Pixels, src_rect: Rect) {
	source := rect_intersect(pixels_bounds(src), src_rect)
	if rect_empty(source) {
		return
	}
	dx := dst_x + (source.x - src_rect.x)
	dy := dst_y + (source.y - src_rect.y)
	dest := rect_intersect(pixels_bounds(dst), Rect{dx, dy, source.w, source.h})
	if rect_empty(dest) {
		return
	}
	skip_x := dest.x - dx
	skip_y := dest.y - dy
	width_bytes := int(dest.w) * 4
	for row in 0 ..< int(dest.h) {
		src_index := i64(source.y + skip_y + i32(row)) * i64(src.stride) + i64(source.x + skip_x)
		dst_index := i64(dest.y + i32(row)) * i64(dst.stride) + i64(dest.x)
		mem.copy(rawptr(&dst.data[int(dst_index)]), rawptr(&src.data[int(src_index)]), width_bytes)
	}
}
