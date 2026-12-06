package editor

import "../raster"
import "core:math"
import "core:testing"

// within_channel reports whether two colors are within ±tol per channel.
within_color :: proc(a, b: u32, tol: i32) -> bool {
	for shift in ([3]uint{16, 8, 0}) {
		av := i32((a >> shift) & 0xFF)
		bv := i32((b >> shift) & 0xFF)
		if abs(av - bv) > tol {
			return false
		}
	}
	return true
}

@(test)
test_badge_cone_tangents :: proc(t: ^testing.T) {
	cone := badge_cone_tangents({100, 100}, 20, {200, 100})
	testing.expect(t, cone.ok)
	// For a tip straight right, the tangent points are symmetric about the x axis through the center.
	testing.expect(t, abs((cone.t1[1] - 100) + (cone.t2[1] - 100)) < 0.001)
	// The tangent points sit on the circle of radius 20 around the center.
	r1 := math.sqrt(
		(cone.t1[0] - 100) * (cone.t1[0] - 100) + (cone.t1[1] - 100) * (cone.t1[1] - 100),
	)
	testing.expect(t, abs(r1 - 20) < 0.01)
	// The tip inside the circle yields no cone.
	inner := badge_cone_tangents({100, 100}, 20, {105, 100})
	testing.expect(t, !inner.ok)
}

@(test)
test_badge_tip_threshold :: proc(t: ^testing.T) {
	s := test_state(400, 400)
	s.selection = raster.Rect{0, 0, 400, 400}
	s.tool = .Badge
	update(&s, []Event{Pointer_Button{pos = {100, 100}, pressed = true}})
	// Radius is 14 logical = 14 px at scale 1; threshold is radius + 4 = 18.
	update(&s, []Event{Pointer_Move{pos = {110, 100}}})
	badge := s.shapes[0].kind.(Badge_Shape)
	testing.expect(t, !badge.has_tip)
	update(&s, []Event{Pointer_Move{pos = {100, 140}}})
	badge = s.shapes[0].kind.(Badge_Shape)
	testing.expect(t, badge.has_tip)
	update(&s, []Event{Pointer_Button{pos = {100, 140}, pressed = false}})
	testing.expect(t, !s.badge_dragging)
	testing.expect(t, len(s.undo_stack) == 1)
}

@(test)
test_badge_bounds_cover_tip :: proc(t: ^testing.T) {
	s := test_state(400, 400)
	append(
		&s.shapes,
		Shape {
			kind = Badge_Shape{center = {100, 100}, tip = {200, 200}, has_tip = true, number = 1},
			style = Style{color = 0xFFFF_FFFF, width = 28},
			alive = true,
		},
	)
	id := Shape_Id(0)
	bounds := shape_bounds(&s, id)
	testing.expect(t, bounds.x <= 100 - 14)
	testing.expect(t, bounds.x + bounds.w >= 200)
	testing.expect(t, bounds.y + bounds.h >= 200)
}

@(test)
test_badge_hit_on_cone :: proc(t: ^testing.T) {
	s := test_state(400, 400)
	append(
		&s.shapes,
		Shape {
			kind = Badge_Shape{center = {100, 100}, tip = {200, 100}, has_tip = true, number = 1},
			style = Style{color = 0xFFFF_FFFF, width = 28},
			alive = true,
		},
	)
	id := Shape_Id(0)
	// On the center-to-tip segment, outside the circle.
	testing.expect(t, shape_hit(&s, id, {150, 100}))
	// Inside the circle.
	testing.expect(t, shape_hit(&s, id, {100, 110}))
	// Far from both.
	testing.expect(t, !shape_hit(&s, id, {150, 200}))
}

@(test)
test_badge_ring_shade_values :: proc(t: ^testing.T) {
	cases := [7][2]u32 {
		{0xFFE5_3935, 0xFFEF_8986},
		{0xFFB7_1C1C, 0xFFE4_4B4B},
		{0xFFE5_7373, 0xFFD5_2828},
		{0xFF1E_88E5, 0xFF70_B4EF},
		{0xFFFD_D835, 0xFFD4_AD02},
		{0xFFFF_FFFF, 0xFFD1_D1D1},
		{0xFF00_0000, 0xFF2E_2E2E},
	}
	for c in cases {
		got := ring_shade(c[0])
		testing.expectf(t, within_color(got, c[1], 1), "%08x -> %08x, want %08x", c[0], got, c[1])
	}
}

@(test)
test_badge_undo_redo_with_tip :: proc(t: ^testing.T) {
	s := test_state(400, 400)
	s.selection = raster.Rect{0, 0, 400, 400}
	s.tool = .Badge
	update(&s, []Event{Pointer_Button{pos = {100, 100}, pressed = true}})
	update(&s, []Event{Pointer_Move{pos = {200, 100}}})
	update(&s, []Event{Pointer_Button{pos = {200, 100}, pressed = false}})
	testing.expect(t, s.shapes[0].alive)
	testing.expect(t, s.shapes[0].kind.(Badge_Shape).has_tip)
	undo(&s)
	testing.expect(t, !s.shapes[0].alive)
	redo(&s)
	testing.expect(t, s.shapes[0].alive)
	testing.expect(t, s.shapes[0].kind.(Badge_Shape).has_tip)
}

@(test)
test_badge_shift_snaps_tip :: proc(t: ^testing.T) {
	s := test_state(400, 400)
	s.selection = raster.Rect{0, 0, 400, 400}
	s.tool = .Badge
	update(&s, []Event{Pointer_Button{pos = {100, 100}, pressed = true}})
	// Hold Shift, then drag mostly right and a bit up: it snaps to horizontal.
	s.shift_held = true
	update(&s, []Event{Pointer_Move{pos = {200, 90}}})
	badge := s.shapes[0].kind.(Badge_Shape)
	testing.expect(t, badge.has_tip)
	testing.expect(t, abs(badge.tip[1] - 100) < 0.001)
}
