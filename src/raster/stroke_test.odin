package raster

import "core:testing"

// Makes a zeroed mask and backing array of w*h.
make_mask :: proc(w, h: i32) -> (data: []u8, m: Mask) {
	data = make([]u8, int(w) * int(h))
	return data, Mask{data, w, h, w}
}

@(test)
test_capsule_axis_coverage :: proc(t: ^testing.T) {
	data, m := make_mask(40, 20)
	defer delete(data)
	// Horizontal capsule radius 3 from (5,10) to (35,10).
	mask_capsule(m, {5, 10}, {35, 10}, 3)
	// On the axis, coverage is full.
	testing.expect_value(t, m.data[10 * 40 + 20], u8(255))
	// Two pixels outside the radius, coverage is zero.
	testing.expect_value(t, m.data[(10 + 6) * 40 + 20], u8(0))
	testing.expect_value(t, m.data[(10 - 6) * 40 + 20], u8(0))
}

@(test)
test_capsule_dot :: proc(t: ^testing.T) {
	data, m := make_mask(10, 10)
	defer delete(data)
	mask_capsule(m, {5, 5}, {5, 5}, 2)
	testing.expect(t, m.data[5 * 10 + 5] > 0)
}

@(test)
test_primitives_outside_touch_nothing :: proc(t: ^testing.T) {
	data, m := make_mask(10, 10)
	defer delete(data)
	mask_capsule(m, {-100, -100}, {-90, -90}, 2)
	mask_rect(m, {-100, -100, -90, -90}, 2)
	mask_ellipse(m, {-50, -50}, {5, 5}, 2)
	mask_triangle(m, {-10, -10}, {-5, -10}, {-10, -5})
	for v in data {
		testing.expect_value(t, v, u8(0))
	}
}

@(test)
test_blend_mask_clears :: proc(t: ^testing.T) {
	dst_data := make([]u32, 100)
	defer delete(dst_data)
	for i in 0 ..< len(dst_data) {
		dst_data[i] = 0xFF00_0000
	}
	dst := Pixels{dst_data, 10, 10, 10}
	data, m := make_mask(10, 10)
	defer delete(data)
	mask_capsule(m, {2, 2}, {8, 8}, 2)
	r := Rect{0, 0, 10, 10}
	blend_mask(dst, m, r, 0xFFFF_FFFF)
	// The mask is cleared in r.
	for v in data {
		testing.expect_value(t, v, u8(0))
	}
	// The blended pixel is lighter than black.
	testing.expect(t, dst_data[2 * 10 + 2] > 0xFF00_0000)
}

@(test)
test_mask_rect_outline :: proc(t: ^testing.T) {
	data, m := make_mask(20, 20)
	defer delete(data)
	mask_rect(m, {2, 2, 18, 18}, 1)
	// On the top edge, coverage is present.
	testing.expect(t, m.data[2 * 20 + 10] > 0)
	// In the center, no coverage.
	testing.expect_value(t, m.data[10 * 20 + 10], u8(0))
}

@(test)
test_mask_ellipse_outline :: proc(t: ^testing.T) {
	data, m := make_mask(20, 20)
	defer delete(data)
	mask_ellipse(m, {10, 10}, {6, 4}, 1)
	// On the horizontal radius, coverage is present.
	testing.expect(t, m.data[10 * 20 + 4] > 0)
	// At the center, no coverage.
	testing.expect_value(t, m.data[10 * 20 + 10], u8(0))
}
