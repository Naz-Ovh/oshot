package raster

import "core:testing"

// Returns a test image with a known pattern and a given size.
test_image :: proc(w, h: i32) -> (data: []u32, pixels: Pixels) {
	data = make([]u32, int(w) * int(h))
	for i in 0 ..< len(data) {
		data[i] = 0xFF00_0000 | u32(i & 0xFFFFFF)
	}
	return data, Pixels{data, w, h, w}
}

@(test)
test_fill_rect_clip :: proc(t: ^testing.T) {
	data, p := test_image(4, 4)
	defer delete(data)
	fill_rect(p, Rect{-2, -2, 4, 4}, 0xFF12_3456)
	testing.expect_value(t, data[0], u32(0xFF12_3456))
	testing.expect_value(t, data[1], u32(0xFF12_3456))
	testing.expect_value(t, data[4], u32(0xFF12_3456))
	testing.expect_value(t, data[5], u32(0xFF12_3456))
	testing.expect(t, data[6] != 0xFF12_3456)
}

@(test)
test_fill_rect_zero_and_negative :: proc(t: ^testing.T) {
	data, p := test_image(4, 4)
	defer delete(data)
	before := data[0]
	fill_rect(p, Rect{1, 1, 0, 0}, 0xFFFFFFFF)
	fill_rect(p, Rect{1, 1, -3, 5}, 0xFFFFFFFF)
	testing.expect_value(t, data[0], before)
}

@(test)
test_dim_rect_values :: proc(t: ^testing.T) {
	data, p := test_image(1, 1)
	defer delete(data)
	pixel := u32(0xFF64_C864)

	data[0] = pixel
	dim_rect(p, Rect{0, 0, 1, 1}, 0)
	testing.expect_value(t, data[0], pixel)

	data[0] = pixel
	dim_rect(p, Rect{0, 0, 1, 1}, 128)
	// 100*127/255 = 49 (0x31), 200*127/255 = 99 (0x63).
	testing.expect_value(t, data[0], u32(0xFF31_6331))

	data[0] = pixel
	dim_rect(p, Rect{0, 0, 1, 1}, 255)
	testing.expect_value(t, data[0], u32(0xFF00_0000))
}

@(test)
test_dim_rect_clip :: proc(t: ^testing.T) {
	data, p := test_image(3, 3)
	defer delete(data)
	for i in 0 ..< len(data) {
		data[i] = 0xFFFFFFFF
	}
	dim_rect(p, Rect{-1, -1, 2, 2}, 255)
	testing.expect_value(t, data[0], u32(0xFF00_0000))
	testing.expect_value(t, data[1], u32(0xFFFFFFFF))
}

@(test)
test_stroke_rect :: proc(t: ^testing.T) {
	data, p := test_image(5, 5)
	defer delete(data)
	for i in 0 ..< len(data) {
		data[i] = 0
	}
	stroke_rect(p, Rect{0, 0, 5, 5}, 1, 0xFFFFFFFF)
	// Border pixels are set; the center is untouched.
	testing.expect_value(t, data[0], u32(0xFFFFFFFF))
	testing.expect_value(t, data[4], u32(0xFFFFFFFF))
	testing.expect_value(t, data[20], u32(0xFFFFFFFF))
	testing.expect_value(t, data[12], u32(0))
}

@(test)
test_stroke_rect_thick_and_clip :: proc(t: ^testing.T) {
	data, p := test_image(4, 4)
	defer delete(data)
	for i in 0 ..< len(data) {
		data[i] = 0
	}
	// Thickness larger than the rect fills it entirely.
	stroke_rect(p, Rect{0, 0, 4, 4}, 10, 0xFFFFFFFF)
	for i in 0 ..< len(data) {
		testing.expect_value(t, data[i], u32(0xFFFFFFFF))
	}
	// Zero thickness and negative sizes do nothing.
	for i in 0 ..< len(data) {
		data[i] = 0
	}
	stroke_rect(p, Rect{0, 0, 4, 4}, 0, 0xFFFFFFFF)
	stroke_rect(p, Rect{0, 0, -1, 4}, 1, 0xFFFFFFFF)
	testing.expect_value(t, data[0], u32(0))
}

@(test)
test_blend_rect_translucent_opaque_and_transparent :: proc(t: ^testing.T) {
	data, p := test_image(2, 2)
	defer delete(data)
	for i in 0 ..< len(data) {
		data[i] = 0xFF00_0000
	}
	blend_rect(p, Rect{0, 0, 1, 1}, 0x1AFF_FFFF)
	testing.expect_value(t, data[0], over(0xFF00_0000, premultiply(0x1AFF_FFFF)))

	blend_rect(p, Rect{1, 0, 1, 1}, 0xFF12_3456)
	testing.expect_value(t, data[1], u32(0xFF12_3456))

	blend_rect(p, Rect{0, 1, 1, 1}, 0x00FF_FFFF)
	testing.expect_value(t, data[2], u32(0xFF00_0000))
}

@(test)
test_blend_rect_clip :: proc(t: ^testing.T) {
	data, p := test_image(4, 4)
	defer delete(data)
	for i in 0 ..< len(data) {
		data[i] = 0xFF00_0000
	}
	blend_rect(p, Rect{-2, -2, 4, 4}, 0x80FF_FFFF)
	expected := over(0xFF00_0000, premultiply(0x80FF_FFFF))
	testing.expect_value(t, data[0], expected)
	testing.expect_value(t, data[1], expected)
	testing.expect_value(t, data[4], expected)
	testing.expect_value(t, data[5], expected)
	testing.expect_value(t, data[6], u32(0xFF00_0000))
}
