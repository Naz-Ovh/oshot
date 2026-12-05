package raster

// Returns color with every channel multiplied by its alpha.
premultiply :: proc "contextless" (color: u32) -> u32 {
	a := color >> 24
	if a == 0 {
		return 0
	}
	if a == 255 {
		return color
	}
	r := (color >> 16) & 0xFF
	g := (color >> 8) & 0xFF
	b := color & 0xFF
	return(
		a << 24 |
		((r * a + 127) / 255) << 16 |
		((g * a + 127) / 255) << 8 |
		((b * a + 127) / 255) \
	)
}

// src over dst, both premultiplied; exact integer math with rounding.
over :: proc "contextless" (dst, src: u32) -> u32 {
	inv := 255 - (src >> 24)
	// out = src + dst * (1 - src_alpha)
	r := ((src >> 16) & 0xFF) + (((dst >> 16) & 0xFF) * inv + 127) / 255
	g := ((src >> 8) & 0xFF) + (((dst >> 8) & 0xFF) * inv + 127) / 255
	b := (src & 0xFF) + ((dst & 0xFF) * inv + 127) / 255
	a := (src >> 24) + ((dst >> 24) * inv + 127) / 255
	return min(a, 255) << 24 | min(r, 255) << 16 | min(g, 255) << 8 | min(b, 255)
}

// Blends premultiplied color at coverage (0..255) onto dst.
blend_coverage :: proc "contextless" (dst: u32, color: u32, coverage: u8) -> u32 {
	if coverage == 0 {
		return dst
	}
	if coverage == 255 {
		return over(dst, color)
	}
	c := u32(coverage)
	scaled :=
		(((color >> 24) * c + 127) / 255) << 24 |
		((((color >> 16) & 0xFF) * c + 127) / 255) << 16 |
		((((color >> 8) & 0xFF) * c + 127) / 255) << 8 |
		((color & 0xFF) * c + 127) / 255
	return over(dst, scaled)
}

// Composites a premultiplied layer onto dst over r (same coordinates in both).
composite_rect :: proc(dst: Pixels, layer: Pixels, r: Rect) {
	clipped := rect_intersect(rect_intersect(pixels_bounds(dst), pixels_bounds(layer)), r)
	if rect_empty(clipped) {
		return
	}
	for y in clipped.y ..< clipped.y + clipped.h {
		dst_row := dst.data[i64(y) * i64(dst.stride) + i64(clipped.x):][:clipped.w]
		src_row := layer.data[i64(y) * i64(layer.stride) + i64(clipped.x):][:clipped.w]
		for i in 0 ..< len(dst_row) {
			src := src_row[i]
			if src >> 24 == 0 {
				continue
			}
			dst_row[i] = src if src >> 24 == 255 else over(dst_row[i], src)
		}
	}
}

// blit_over composites a standalone premultiplied bitmap into dst at (x, y).
blit_over :: proc(dst: Pixels, x, y: i32, src: Pixels) {
	blit_rect_over(dst, x, y, src, Rect{0, 0, src.width, src.height})
}

// blit_rect_over composites a premultiplied source rect into dst at (dst_x, dst_y).
blit_rect_over :: proc(dst: Pixels, dst_x, dst_y: i32, src: Pixels, src_rect: Rect) {
	sr := rect_intersect(src_rect, pixels_bounds(src))
	if rect_empty(sr) {
		return
	}
	dx := dst_x + (sr.x - src_rect.x)
	dy := dst_y + (sr.y - src_rect.y)
	clip := rect_intersect(Rect{dx, dy, sr.w, sr.h}, pixels_bounds(dst))
	if rect_empty(clip) {
		return
	}
	for row in 0 ..< clip.h {
		sy := sr.y + (clip.y - dy) + row
		sx := sr.x + (clip.x - dx)
		dst_row := dst.data[i64(clip.y + row) * i64(dst.stride) + i64(clip.x):][:clip.w]
		src_row := src.data[i64(sy) * i64(src.stride) + i64(sx):][:clip.w]
		for i in 0 ..< len(dst_row) {
			s := src_row[i]
			if s >> 24 == 0 {
				continue
			}
			dst_row[i] = s if s >> 24 == 255 else over(dst_row[i], s)
		}
	}
}
