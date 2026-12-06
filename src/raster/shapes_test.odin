package raster

import "core:math"
import "core:testing"

@(test)
test_round_rect_fills_inside :: proc(t: ^testing.T) {
	data, m := make_mask(40, 40)
	defer delete(data)
	bounds := mask_round_rect(m, {5, 5, 35, 35}, 8)
	testing.expect(t, !rect_empty(bounds))
	// Center is fully covered.
	testing.expect_value(t, m.data[20 * 40 + 20], u8(255))
	// Just outside the shape is empty.
	testing.expect_value(t, m.data[2 * 40 + 20], u8(0))
}

@(test)
test_round_rect_corners_are_cut :: proc(t: ^testing.T) {
	data, m := make_mask(40, 40)
	defer delete(data)
	mask_round_rect(m, {5, 5, 35, 35}, 10)
	// The square corner (5,5) is rounded away, so the very corner pixel is uncovered.
	testing.expect_value(t, m.data[5 * 40 + 5], u8(0))
	// The edge midpoint is covered.
	testing.expect_value(t, m.data[5 * 40 + 20], u8(255))
}

@(test)
test_round_rect_zero_size_is_empty :: proc(t: ^testing.T) {
	data, m := make_mask(10, 10)
	defer delete(data)
	testing.expect(t, rect_empty(mask_round_rect(m, {5, 5, 5, 20}, 4)))
	testing.expect(t, rect_empty(mask_round_rect(m, {5, 5, 20, 5}, 4)))
	testing.expect(t, rect_empty(mask_round_rect_stroke(m, {5, 5, 5, 5}, 4, 2)))
}

@(test)
test_round_rect_radius_larger_than_half :: proc(t: ^testing.T) {
	data, m := make_mask(40, 20)
	defer delete(data)
	// A radius of 50 on a 20-tall box clamps to a capsule; the center stays covered.
	mask_round_rect(m, {0, 0, 40, 20}, 50)
	testing.expect_value(t, m.data[10 * 40 + 20], u8(255))
	testing.expect_value(t, m.data[0 * 40 + 0], u8(0))
}

@(test)
test_round_rect_clips_at_border :: proc(t: ^testing.T) {
	data, m := make_mask(20, 20)
	defer delete(data)
	// A shape extending past the left edge is clipped, not wrapped.
	bounds := mask_round_rect(m, {-10, 2, 10, 18}, 4)
	testing.expect(t, bounds.x >= 0)
	testing.expect(t, m.data[10 * 20 + 0] > 0)
}

@(test)
test_round_rect_stroke_hollow_center :: proc(t: ^testing.T) {
	data, m := make_mask(40, 40)
	defer delete(data)
	mask_round_rect_stroke(m, {5, 5, 35, 35}, 8, 2)
	// On the top edge, coverage is present.
	testing.expect(t, m.data[5 * 40 + 20] > 0)
	// The center is hollow.
	testing.expect_value(t, m.data[20 * 40 + 20], u8(0))
}

@(test)
test_ring_sector_basic_block :: proc(t: ^testing.T) {
	data, m := make_mask(120, 120)
	defer delete(data)
	// Inner ring from 36 to 72, slot from -90° to -90°+360/14 at 12 o'clock.
	step := 2 * f32(math.PI) / 14
	a0 := -f32(math.PI) / 2
	mask_ring_sector(m, {60, 60}, 36, 72, a0, a0 + step)
	// A point straight up at radius 54 is inside the first slot.
	x := i32(60)
	y := i32(60) - 54
	testing.expect(t, m.data[y * 120 + x] > 0)
	// The hole is empty.
	testing.expect_value(t, m.data[60 * 120 + 60], u8(0))
	// A point at radius 20 is inside the hole and empty.
	above := (i32(60) - 20) * 120 + 60
	testing.expect_value(t, m.data[above], u8(0))
}

@(test)
test_ring_sector_wraps_past_two_pi :: proc(t: ^testing.T) {
	data, m := make_mask(160, 160)
	defer delete(data)
	// A slot straddling 0 radians (just past 3 o'clock on the right).
	half := f32(math.PI) / 8
	mask_ring_sector(m, {80, 80}, 20, 60, -half, half)
	// Straight right at radius 40 is inside the wedge.
	testing.expect(t, m.data[80 * 160 + (80 + 40)] > 0)
	// Straight left (angle π) is outside the wedge.
	testing.expect_value(t, m.data[80 * 160 + (80 - 40)], u8(0))
}

@(test)
test_ring_sector_angles_clockwise :: proc(t: ^testing.T) {
	data, m := make_mask(160, 160)
	defer delete(data)
	// First quarter clockwise from 12 o'clock occupies the upper-right quadrant.
	quarter := f32(math.PI) / 2
	mask_ring_sector(m, {80, 80}, 20, 60, -quarter, 0)
	// Up-right at 45° is inside.
	dx := i32(math.round(f32(80) + 40 * 0.7071))
	dy := i32(math.round(f32(80) - 40 * 0.7071))
	testing.expect(t, m.data[dy * 160 + dx] > 0)
	// Up-left is outside.
	testing.expect_value(t, m.data[dy * 160 + (80 - 40)], u8(0))
}

@(test)
test_ring_sector_full_turn :: proc(t: ^testing.T) {
	data, m := make_mask(160, 160)
	defer delete(data)
	mask_ring_sector(m, {80, 80}, 20, 60, 0, 2 * f32(math.PI))
	testing.expect(t, m.data[40 * 160 + 80] > 0)
	testing.expect_value(t, m.data[80 * 160 + 80], u8(0))
}

@(test)
test_ring_sector_zero_or_inverted_radius :: proc(t: ^testing.T) {
	data, m := make_mask(20, 20)
	defer delete(data)
	testing.expect(t, rect_empty(mask_ring_sector(m, {10, 10}, 5, 5, 0, 1)))
	testing.expect(t, rect_empty(mask_ring_sector(m, {10, 10}, 6, 2, 0, 1)))
	testing.expect(t, rect_empty(mask_ring_sector(m, {10, 10}, 0, 0, 0, 1)))
}
