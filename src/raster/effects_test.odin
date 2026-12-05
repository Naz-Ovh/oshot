package raster

import "core:testing"

// test_image builds a w*h pixel buffer on the temp allocator.
effect_image :: proc(w, h: i32) -> Pixels {
	data, _ := make([]u32, int(w) * int(h), context.temp_allocator)
	return Pixels{data = data, width = w, height = h, stride = w}
}

@(test)
test_blit_over_far_from_origin :: proc(t: ^testing.T) {
	dst := effect_image(400, 300)
	src := effect_image(14, 25)
	for &p in src.data {
		p = 0xFFFF_FFFF
	}
	blit_over(dst, 300, 200, src)
	testing.expect_value(t, dst.data[200 * 400 + 300], u32(0xFFFF_FFFF))
	testing.expect_value(t, dst.data[224 * 400 + 313], u32(0xFFFF_FFFF))
	testing.expect_value(t, dst.data[0], u32(0))
}

@(test)
test_blit_rect_over_offset :: proc(t: ^testing.T) {
	dst := effect_image(8, 8)
	src := effect_image(4, 4)
	for &p in src.data {
		p = 0xFFFF_FFFF
	}
	blit_rect_over(dst, 2, 2, src, Rect{0, 0, 4, 4})
	testing.expect_value(t, dst.data[2 * 8 + 2], u32(0xFFFF_FFFF))
	testing.expect_value(t, dst.data[5 * 8 + 5], u32(0xFFFF_FFFF))
	testing.expect_value(t, dst.data[0], u32(0))
	testing.expect_value(t, dst.data[7 * 8 + 7], u32(0))
}

@(test)
test_blur_uniform_stays_uniform :: proc(t: ^testing.T) {
	src := effect_image(16, 16)
	for &p in src.data {
		p = 0xFF808080
	}
	dst := effect_image(16, 16)
	scratch, _ := make([]u32, 16 * 16 * 2, context.temp_allocator)
	testing.expect(t, blur_rect(dst, src, Rect{0, 0, 16, 16}, 3, scratch))
	for p in dst.data {
		testing.expect_value(t, p, u32(0xFF808080))
	}
}

@(test)
test_blur_bright_pixel_spreads :: proc(t: ^testing.T) {
	src := effect_image(21, 21)
	for &p in src.data {
		p = 0xFF00_0000
	}
	src.data[10 * 21 + 10] = 0xFFFF_FFFF
	dst := effect_image(21, 21)
	scratch, _ := make([]u32, 21 * 21 * 2, context.temp_allocator)
	testing.expect(t, blur_rect(dst, src, Rect{0, 0, 21, 21}, 2, scratch))
	// The bright pixel spreads: neighbors are brighter than black.
	testing.expect(t, dst.data[10 * 21 + 11] != 0xFF00_0000)
	testing.expect(t, dst.data[10 * 21 + 10] != 0xFF00_0000)
	// The total red energy is preserved within rounding.
	total: u32
	for p in dst.data {
		total += (p >> 16) & 0xFF
	}
	testing.expect(t, total >= 240 && total <= 270)
}

@(test)
test_blur_corner_clamps :: proc(t: ^testing.T) {
	src := effect_image(8, 8)
	for &p in src.data {
		p = 0xFF404040
	}
	dst := effect_image(4, 4)
	scratch, _ := make([]u32, 8 * 8 * 2, context.temp_allocator)
	testing.expect(t, blur_rect(dst, src, Rect{0, 0, 4, 4}, 2, scratch))
	for p in dst.data {
		testing.expect_value(t, p, u32(0xFF404040))
	}
}

@(test)
test_blur_small_scratch_draws_nothing :: proc(t: ^testing.T) {
	src := effect_image(8, 8)
	for &p in src.data {
		p = 0xFFFF_FFFF
	}
	dst := effect_image(8, 8)
	for &p in dst.data {
		p = 0xFF12_3456
	}
	scratch, _ := make([]u32, 1, context.temp_allocator)
	testing.expect(t, !blur_rect(dst, src, Rect{0, 0, 8, 8}, 2, scratch))
	for p in dst.data {
		testing.expect_value(t, p, u32(0xFF12_3456))
	}
}

@(test)
test_pixelate_checkerboard :: proc(t: ^testing.T) {
	src := effect_image(4, 4)
	for y in 0 ..< 4 {
		for x in 0 ..< 4 {
			black := (x + y) % 2 == 0
			src.data[y * 4 + x] = 0xFF00_0000 if black else 0xFFFF_FFFF
		}
	}
	dst := effect_image(4, 4)
	pixelate_rect(dst, src, Rect{0, 0, 4, 4}, 2)
	// Each 2x2 cell averages two black and two white pixels.
	for y in 0 ..< 4 {
		for x in 0 ..< 4 {
			p := dst.data[y * 4 + x]
			r := (p >> 16) & 0xFF
			testing.expect(t, r >= 126 && r <= 128)
		}
	}
}

@(test)
test_pixelate_alpha_opaque :: proc(t: ^testing.T) {
	src := effect_image(4, 4)
	for &p in src.data {
		p = 0xFF20_4060
	}
	dst := effect_image(4, 4)
	pixelate_rect(dst, src, Rect{0, 0, 4, 4}, 2)
	for p in dst.data {
		testing.expect_value(t, p, u32(0xFF20_4060))
	}
}

@(test)
test_effects_clip_outside_source_and_destination :: proc(t: ^testing.T) {
	src := effect_image(4, 4)
	for &p in src.data {p = 0xFF12_3456}
	rects := [4]Rect{{-2, -2, 4, 4}, {2, -2, 4, 4}, {-2, 2, 4, 4}, {2, 2, 4, 4}}
	for r in rects {
		dst := effect_image(4, 4)
		scratch, _ := make([]u32, 32, context.temp_allocator)
		testing.expect(t, blur_rect(dst, src, r, 1, scratch))
		x := max(0, -r.x)
		y := max(0, -r.y)
		testing.expect_value(t, dst.data[y * dst.stride + x], u32(0xFF12_3456))
		dst = effect_image(4, 4)
		pixelate_rect(dst, src, r, 2)
		testing.expect_value(t, dst.data[y * dst.stride + x], u32(0xFF12_3456))
	}
}
