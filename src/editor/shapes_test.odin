package editor

import "../raster"
import "core:testing"

// Adds a rectangle shape directly and returns its id.
test_rect :: proc(s: ^State, a, b: Point) -> Shape_Id {
	append(
		&s.shapes,
		Shape{kind = Rect_Shape{a = a, b = b}, style = {color = s.color, width = 4}, alive = true},
	)
	id := Shape_Id(u32(len(s.shapes) - 1))
	append(&s.order, id)
	return id
}

@(test)
test_shape_bounds_rect :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	id := test_rect(&s, {10, 10}, {50, 40})
	bounds := shape_bounds(&s, id)
	// Bounds include half the stroke (2) plus 1 pixel of AA.
	testing.expect_value(t, bounds.x, i32(10 - 2 - 1))
	testing.expect_value(t, bounds.y, i32(10 - 2 - 1))
	testing.expect(t, bounds.w > 40)
	testing.expect(t, bounds.h > 30)
}

@(test)
test_shape_hit_rect_outline :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	id := test_rect(&s, {10, 10}, {50, 40})
	// On the top edge.
	testing.expect(t, shape_hit(&s, id, {30, 10}))
	// In the center (interior of an outline shape) is not a hit.
	testing.expect(t, !shape_hit(&s, id, {30, 25}))
	// Far away is not a hit.
	testing.expect(t, !shape_hit(&s, id, {150, 150}))
}

@(test)
test_shape_hit_line :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	append(
		&s.shapes,
		Shape {
			kind = Line_Shape{a = {10, 10}, b = {90, 90}},
			style = {color = s.color, width = 4},
			alive = true,
		},
	)
	id := Shape_Id(u32(len(s.shapes) - 1))
	testing.expect(t, shape_hit(&s, id, {50, 50}))
	testing.expect(t, !shape_hit(&s, id, {10, 90}))
}

@(test)
test_shape_dead_not_hit :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	id := test_rect(&s, {10, 10}, {50, 40})
	s.shapes[0].alive = false
	testing.expect(t, !shape_hit(&s, id, {30, 10}))
	testing.expect(t, raster.rect_empty(shape_bounds(&s, id)))
}

@(test)
test_topmost_hit :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	first := test_rect(&s, {10, 10}, {50, 40})
	second := test_rect(&s, {10, 10}, {50, 40})
	testing.expect_value(t, topmost_hit(&s, {30, 10}), second)
	testing.expect_value(t, topmost_hit(&s, {90, 90}), NO_SHAPE)
	_ = first
}

@(test)
test_arrow_head_and_marker_hit :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	append(
		&s.shapes,
		Shape {
			kind = Arrow_Shape{a = {20, 80}, b = {140, 80}},
			style = {color = s.color, width = 8},
			alive = true,
		},
	)
	testing.expect(t, shape_hit(&s, Shape_Id(0), {112, 92}))
	append(&s.points, Point{20, 140}, Point{140, 140})
	append(
		&s.shapes,
		Shape {
			kind = Marker_Shape{first = 0, count = 2},
			style = {color = s.color, width = 32},
			alive = true,
		},
	)
	// A marker 32 px wide hits within 16 px of its line, so y = 154 is inside.
	testing.expect(t, shape_hit(&s, Shape_Id(1), {80, 154}))
}
