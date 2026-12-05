package raster

import "core:testing"

@(test)
test_rect_empty :: proc(t: ^testing.T) {
	testing.expect(t, rect_empty({}))
	testing.expect(t, rect_empty({0, 0, 0, 5}))
	testing.expect(t, rect_empty({0, 0, 5, 0}))
	testing.expect(t, rect_empty({0, 0, -1, 5}))
	testing.expect(t, !rect_empty({0, 0, 1, 1}))
}

@(test)
test_rect_intersect :: proc(t: ^testing.T) {
	a := Rect{0, 0, 10, 10}
	testing.expect_value(t, rect_intersect(a, Rect{5, 5, 10, 10}), Rect{5, 5, 5, 5})
	testing.expect(t, rect_empty(rect_intersect(a, Rect{10, 0, 5, 5})))
	testing.expect(t, rect_empty(rect_intersect(a, Rect{0, 10, 5, 5})))
	testing.expect(t, rect_empty(rect_intersect(a, Rect{20, 20, 5, 5})))
	testing.expect_value(t, rect_intersect(a, Rect{2, 2, 3, 3}), Rect{2, 2, 3, 3})
	testing.expect(t, rect_empty(rect_intersect(a, {})))
}

@(test)
test_rect_union :: proc(t: ^testing.T) {
	testing.expect_value(t, rect_union(Rect{0, 0, 10, 10}, Rect{5, 5, 10, 10}), Rect{0, 0, 15, 15})
	testing.expect_value(t, rect_union({}, Rect{3, 4, 5, 6}), Rect{3, 4, 5, 6})
	testing.expect_value(t, rect_union(Rect{3, 4, 5, 6}, {}), Rect{3, 4, 5, 6})
}

@(test)
test_sub_pixels :: proc(t: ^testing.T) {
	data := make([]u32, 100)
	defer delete(data)
	p := Pixels{data, 10, 10, 10}

	s := sub_pixels(p, Rect{2, 3, 4, 5})
	testing.expect_value(t, s.width, 4)
	testing.expect_value(t, s.height, 5)
	testing.expect_value(t, s.stride, 10)
	testing.expect_value(t, len(s.data), len(data) - (3 * 10 + 2))

	clipped := sub_pixels(p, Rect{-5, -5, 7, 7})
	testing.expect_value(t, clipped.width, 2)
	testing.expect_value(t, clipped.height, 2)

	testing.expect(t, rect_empty(pixels_bounds(sub_pixels(p, Rect{20, 20, 5, 5}))))
}

@(test)
test_copy_rect_borders :: proc(t: ^testing.T) {
	src_data := make([]u32, 100)
	dst_data := make([]u32, 100)
	defer delete(src_data)
	defer delete(dst_data)
	for i in 0 ..< 100 {
		src_data[i] = u32(i + 1)
	}
	src := Pixels{src_data, 10, 10, 10}
	dst := Pixels{dst_data, 10, 10, 10}

	copy_rect(dst, 0, 0, src, Rect{0, 0, 10, 10})
	for i in 0 ..< 100 {
		testing.expect_value(t, dst_data[i], src_data[i])
	}

	for i in 0 ..< 100 {
		dst_data[i] = 0
	}
	// Negative destination position clips the top-left and shifts the source.
	copy_rect(dst, -3, -2, src, Rect{0, 0, 10, 10})
	testing.expect_value(t, dst_data[0], src_data[2 * 10 + 3])
	testing.expect_value(t, dst_data[6 * 10 + 6], src_data[(2 + 6) * 10 + 3 + 6])
	testing.expect_value(t, dst_data[7 * 10 + 7], u32(0))

	for i in 0 ..< 100 {
		dst_data[i] = 0
	}
	// Bottom-right clipping keeps only the overlapping 2x2 corner.
	copy_rect(dst, 8, 8, src, Rect{0, 0, 10, 10})
	testing.expect_value(t, dst_data[8 * 10 + 8], src_data[0])
	testing.expect_value(t, dst_data[9 * 10 + 9], src_data[11])
	testing.expect_value(t, dst_data[8 * 10 + 7], u32(0))
}

@(test)
test_copy_rect_source_clip :: proc(t: ^testing.T) {
	data := [9]u32{1, 2, 3, 4, 5, 6, 7, 8, 9}
	dst_data := [9]u32{}
	src := Pixels{data[:], 3, 3, 3}
	dst := Pixels{dst_data[:], 3, 3, 3}

	// The clipped source retains its offset in the destination.
	copy_rect(dst, 0, 0, src, Rect{-2, -2, 10, 10})
	testing.expect_value(t, dst_data[0], u32(0))
	testing.expect_value(t, dst_data[8], u32(1))
}

@(test)
test_rect_intersection_near_integer_limit :: proc(t: ^testing.T) {
	m := max(i32)
	a := Rect{m - 5, 0, 10, 5}
	b := Rect{m - 2, 0, 4, 5}
	testing.expect_value(t, rect_intersect(a, b), b)
}
