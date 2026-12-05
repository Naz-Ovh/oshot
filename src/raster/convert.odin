package raster

// Converts tightly packed or padded RGBA8 rows (as GdkPixbuf gives them) to 0xAARRGGBB in place.
// buf holds the rows as received; returns a Pixels view of width*height pixels with stride = width.
@(require_results)
rgba_rows_to_argb_in_place :: proc(
	buf: []u32,
	width, height, byte_stride: i32,
) -> (
	p: Pixels,
	ok: bool,
) {
	if width <= 0 || height <= 0 || i64(byte_stride) < i64(width) * 4 || byte_stride % 4 != 0 {
		return {}, false
	}
	required := (i64(height) - 1) * i64(byte_stride) + i64(width) * 4
	if i64(len(buf)) * 4 < required {
		return {}, false
	}

	bytes := ([^]u8)(raw_data(buf))[:len(buf) * 4]
	stride_words := int(byte_stride / 4)
	row_words := int(width)
	for y in 0 ..< int(height) {
		src_row := y * stride_words
		dst_row := y * row_words
		for x in 0 ..< row_words {
			src := (src_row + x) * 4
			r := u32(bytes[src])
			g := u32(bytes[src + 1])
			b := u32(bytes[src + 2])
			a := u32(bytes[src + 3])
			buf[dst_row + x] = a << 24 | r << 16 | g << 8 | b
		}
	}

	return Pixels {
			data = buf[:row_words * int(height)],
			width = width,
			height = height,
			stride = width,
		},
		true
}
