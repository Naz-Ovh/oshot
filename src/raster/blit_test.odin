package raster

import "core:testing"

// A glyph bitmap's first row is empty; blitting must still copy later rows.
@(test)
test_blit_over_blank_first_row :: proc(t: ^testing.T) {
	dst_data := make([]u32, 64 * 64, context.temp_allocator)
	dst := Pixels {
		data   = dst_data,
		width  = 64,
		height = 64,
		stride = 64,
	}

	src_data := make([]u32, 16 * 16, context.temp_allocator)
	for y in 2 ..< 14 {
		for x in 2 ..< 14 {
			src_data[y * 16 + x] = 0xFFFF_FFFF
		}
	}
	src := Pixels {
		data   = src_data,
		width  = 16,
		height = 16,
		stride = 16,
	}

	blit_over(dst, 20, 20, src)

	painted := 0
	for y in 20 ..< 36 {
		for x in 20 ..< 36 {
			if dst_data[y * 64 + x] != 0 {
				painted += 1
			}
		}
	}
	testing.expectf(t, painted == 144, "painted=%d, want 144", painted)
}

// A blit at an offset copies the full source into the destination region.
@(test)
test_blit_over_offsets_full :: proc(t: ^testing.T) {
	dst_data := make([]u32, 64 * 64, context.temp_allocator)
	dst := Pixels {
		data   = dst_data,
		width  = 64,
		height = 64,
		stride = 64,
	}
	src_data := make([]u32, 8 * 8, context.temp_allocator)
	for i in 0 ..< 8 * 8 {
		src_data[i] = 0xFF33_6699
	}
	src := Pixels {
		data   = src_data,
		width  = 8,
		height = 8,
		stride = 8,
	}

	blit_over(dst, 10, 12, src)

	testing.expect_value(t, dst_data[12 * 64 + 10], u32(0xFF33_6699))
	testing.expect_value(t, dst_data[19 * 64 + 17], u32(0xFF33_6699))
	testing.expect_value(t, dst_data[11 * 64 + 10], u32(0))
	testing.expect_value(t, dst_data[20 * 64 + 18], u32(0))
}
