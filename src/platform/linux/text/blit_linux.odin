package text

import raster "../../../raster"

// blend_gray composites an A8 coverage glyph into dst with a straight color.
blend_gray :: proc(dst: raster.Pixels, px, py: i32, mask: []u8, w, h, stride: i32, color: u32) {
	bounds := raster.rect_intersect(
		raster.rect_intersect(raster.pixels_bounds(dst), raster.Rect{px, py, w, h}),
		raster.pixels_bounds(dst),
	)
	if raster.rect_empty(bounds) {
		return
	}
	premult := raster.premultiply(color)
	for yy in bounds.y ..< bounds.y + bounds.h {
		row := dst.data[i64(yy) * i64(dst.stride) + i64(bounds.x):][:bounds.w]
		src := mask[int(yy - py) * int(stride) + int(bounds.x - px):][:bounds.w]
		for xx in 0 ..< len(row) {
			cov := src[xx]
			if cov == 0 {
				continue
			}
			row[xx] = raster.blend_coverage(row[xx], premult, cov)
		}
	}
}

// blend_bitmap composites a premultiplied ARGB bitmap into dst.
blend_argb :: proc(dst: raster.Pixels, px, py: i32, src: []u32, w, h, stride: i32) {
	bounds := raster.rect_intersect(raster.pixels_bounds(dst), raster.Rect{px, py, w, h})
	if raster.rect_empty(bounds) {
		return
	}
	for yy in bounds.y ..< bounds.y + bounds.h {
		dst_row := dst.data[i64(yy) * i64(dst.stride) + i64(bounds.x):][:bounds.w]
		src_row := src[int(yy - py) * int(stride) + int(bounds.x - px):][:bounds.w]
		for xx in 0 ..< len(dst_row) {
			s := src_row[xx]
			a := s >> 24
			if a == 0 {
				continue
			}
			dst_row[xx] = raster.over(dst_row[xx], s) if a != 255 else s
		}
	}
}

// scale_argb box-filters premultiplied ARGB pixels into a packed bitmap.
scale_argb :: proc(dst: []u32, dst_w, dst_h: i32, src: []u32, src_w, src_h, src_stride: i32) {
	if dst_w <= 0 || dst_h <= 0 || src_w <= 0 || src_h <= 0 {
		return
	}
	for y in 0 ..< dst_h {
		y0, y1 := i64(y) * i64(src_h), i64(y + 1) * i64(src_h)
		if dst_h >= src_h {
			y0 = i64(y) * i64(src_h) / i64(dst_h) * i64(dst_h)
			y1 = y0 + i64(dst_h)
		}
		for x in 0 ..< dst_w {
			x0, x1 := i64(x) * i64(src_w), i64(x + 1) * i64(src_w)
			if dst_w >= src_w {
				x0 = i64(x) * i64(src_w) / i64(dst_w) * i64(dst_w)
				x1 = x0 + i64(dst_w)
			}
			acc: [4]u64
			for sy in y0 / i64(dst_h) ..< (y1 + i64(dst_h) - 1) / i64(dst_h) {
				wy := min(y1, (sy + 1) * i64(dst_h)) - max(y0, sy * i64(dst_h))
				for sx in x0 / i64(dst_w) ..< (x1 + i64(dst_w) - 1) / i64(dst_w) {
					wx := min(x1, (sx + 1) * i64(dst_w)) - max(x0, sx * i64(dst_w))
					pixel := src[int(sy * i64(src_stride) + sx)]
					for k in 0 ..< 4 {
						acc[k] += u64((pixel >> uint(k * 8)) & 255) * u64(wx * wy)
					}
				}
			}
			total := u64((x1 - x0) * (y1 - y0))
			pixel: u32
			for k in 0 ..< 4 {
				pixel |= u32((acc[k] + total / 2) / total) << uint(k * 8)
			}
			dst[int(y) * int(dst_w) + int(x)] = pixel
		}
	}
}
