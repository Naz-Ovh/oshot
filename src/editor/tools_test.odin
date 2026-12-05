package editor

import "core:testing"

@(test)
test_tool_key_selects :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	update(&s, []Event{Key_Press{key = .Char, char = 'r'}})
	testing.expect_value(t, s.tool, Tool.Rectangle)
	update(&s, []Event{Key_Press{key = .Char, char = 'a'}})
	testing.expect_value(t, s.tool, Tool.Arrow)
	update(&s, []Event{Key_Press{key = .Char, char = 'v'}})
	testing.expect_value(t, s.tool, Tool.Select)
}

@(test)
test_draw_rectangle :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	s.tool = .Rectangle
	update(&s, []Event{Pointer_Button{pos = {20, 20}, pressed = true}})
	update(&s, []Event{Pointer_Move{pos = {80, 60}}})
	update(&s, []Event{Pointer_Button{pos = {80, 60}, pressed = false}})
	testing.expect_value(t, len(s.shapes), 1)
	testing.expect(t, s.shapes[0].alive)
	_, is_rect := s.shapes[0].kind.(Rect_Shape)
	testing.expect(t, is_rect)
}

@(test)
test_short_drag_draws_nothing :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	s.tool = .Rectangle
	update(&s, []Event{Pointer_Button{pos = {20, 20}, pressed = true}})
	update(&s, []Event{Pointer_Button{pos = {20, 20}, pressed = false}})
	testing.expect_value(t, len(s.shapes), 0)
}

@(test)
test_pen_points :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	s.tool = .Pen
	update(&s, []Event{Pointer_Button{pos = {10, 10}, pressed = true}})
	update(&s, []Event{Pointer_Move{pos = {20, 20}}})
	update(&s, []Event{Pointer_Move{pos = {30, 30}}})
	update(&s, []Event{Pointer_Button{pos = {30, 30}, pressed = false}})
	testing.expect_value(t, len(s.shapes), 1)
	_, is_pen := s.shapes[0].kind.(Pen_Shape)
	testing.expect(t, is_pen)
	testing.expect(t, s.shapes[0].kind.(Pen_Shape).count >= 2)
}

@(test)
test_delete_selected_shape :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	id := test_rect(&s, {10, 10}, {50, 40})
	s.selected = id
	update(&s, []Event{Key_Press{key = .Delete}})
	testing.expect(t, !s.shapes[0].alive)
	testing.expect_value(t, s.selected, NO_SHAPE)
}

@(test)
test_color_key_changes_style :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	update(&s, []Event{Key_Press{key = .Char, char = '3'}})
	testing.expect_value(t, s.style.color, PALETTE[2])
}

@(test)
test_width_keys :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	start := s.style.width
	update(&s, []Event{Key_Press{key = .Char, char = ']'}})
	testing.expect(t, s.style.width > start)
	update(&s, []Event{Key_Press{key = .Char, char = '['}})
	testing.expect_value(t, s.style.width, start)
}

@(test)
test_ctrl_z_undo_through_update :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	s.tool = .Line
	update(&s, []Event{Pointer_Button{pos = {10, 10}, pressed = true}})
	update(&s, []Event{Pointer_Move{pos = {80, 80}}})
	update(&s, []Event{Pointer_Button{pos = {80, 80}, pressed = false}})
	testing.expect_value(t, len(s.shapes), 1)
	update(&s, []Event{Key_Press{key = .Char, char = 'z', ctrl = true}})
	testing.expect(t, !s.shapes[0].alive)
	update(&s, []Event{Key_Press{key = .Char, char = 'y', ctrl = true}})
	testing.expect(t, s.shapes[0].alive)
}

@(test)
test_shift_constrains_rect_to_square :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	s.tool = .Rectangle
	update(&s, []Event{Pointer_Button{pos = {10, 10}, pressed = true}})
	// A shift-drag sets a square via constrain.
	s.drawing.kind = .Rectangle
	s.drawing.a = {10, 10}
	b := constrain(&s, {10, 10}, {60, 30}, true)
	testing.expect_value(t, b, Point{60, 60})
}

@(test)
test_single_point_stroke_is_discarded :: proc(t: ^testing.T) {
	tools := [2]Tool{.Pen, .Marker}
	for tool in tools {
		s := test_state(200, 200)
		s.tool = tool
		update(
			&s,
			[]Event {
				Pointer_Button{pos = {20, 20}, pressed = true},
				Pointer_Button{pos = {20, 20}, pressed = false},
			},
		)
		testing.expect_value(t, len(s.points), 0)
		testing.expect_value(t, len(s.shapes), 0)
	}
}
