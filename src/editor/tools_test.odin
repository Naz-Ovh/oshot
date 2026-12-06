package editor

import "../raster"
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
	pick_one(&s, id)
	update(&s, []Event{Key_Press{key = .Delete}})
	testing.expect(t, !s.shapes[0].alive)
	testing.expect_value(t, len(s.picked), 0)
}

@(test)
test_color_key_changes_style :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	update(&s, []Event{Key_Press{key = .Char, char = '3'}})
	testing.expect_value(t, s.color, PALETTE[2])
}

@(test)
test_width_keys :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	s.tool = .Rectangle
	start := s.sizes[.Rect]
	update(&s, []Event{Key_Press{key = .Char, char = ']'}})
	testing.expect(t, s.sizes[.Rect] > start)
	update(&s, []Event{Key_Press{key = .Char, char = '['}})
	testing.expect_value(t, s.sizes[.Rect], start)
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

@(test)
test_crop_tool_moves_resizes_reselects_and_ignores_shapes :: proc(t: ^testing.T) {
	s := test_state(400, 400)
	s.selection = {50, 50, 100, 80}
	_ = test_rect(&s, {70, 70}, {110, 100})
	s.tool = .Crop

	// Press and drag inside the selection (even over a shape): moves selection, does not pick.
	update(
		&s,
		[]Event {
			Pointer_Button{pos = {75, 70}, pressed = true},
			Pointer_Move{pos = {95, 85}},
			Pointer_Button{pos = {95, 85}, pressed = false},
		},
	)
	testing.expect_value(t, len(s.picked), 0)
	testing.expect_value(t, s.selection, raster.Rect{70, 65, 100, 80})

	// Drag on SE handle resizes the selection.
	update(
		&s,
		[]Event {
			Pointer_Button{pos = {170, 145}, pressed = true},
			Pointer_Move{pos = {190, 165}},
			Pointer_Button{pos = {190, 165}, pressed = false},
		},
	)
	testing.expect_value(t, s.selection, raster.Rect{70, 65, 120, 100})

	// Drag outside creates a new selection.
	update(
		&s,
		[]Event {
			Pointer_Button{pos = {10, 10}, pressed = true},
			Pointer_Move{pos = {40, 45}},
			Pointer_Button{pos = {40, 45}, pressed = false},
		},
	)
	testing.expect_value(t, s.selection, raster.Rect{10, 10, 30, 35})
}

@(test)
test_crop_key_shortcut_vs_copy_and_typing :: proc(t: ^testing.T) {
	s := test_state(400, 400)
	s.tool = .Rectangle
	update(&s, []Event{Key_Press{key = .Char, char = 'c'}})
	testing.expect_value(t, s.tool, Tool.Crop)

	res := update(&s, []Event{Key_Press{key = .Char, char = 'c', ctrl = true}})
	testing.expect_value(t, res.finish, Finish.Copy)

	new_text_at(&s, {20, 20})
	update(&s, []Event{Key_Press{key = .Char, char = 'c', text = 'c'}})
	ts := s.shapes[0].kind.(Text_Shape)
	testing.expect_value(t, run_text(&s, s.runs[int(u32(ts.run))]), "c")
}

@(test)
test_marker_append_point_dirties_only_new_segment :: proc(t: ^testing.T) {
	s := test_state(1000, 1000)
	s.selection = {0, 0, 1000, 1000}
	s.tool = .Marker
	s.sizes[.Marker] = 20
	update(&s, []Event{Pointer_Button{pos = {50, 50}, pressed = true}})

	radius := s.sizes[.Marker] * s.ui_scale / 2
	pad := i32(radius + 2)
	prev := Point{50, 50}
	for i in 1 ..= 200 {
		next := Point{50 + f32(i) * 3, 50 + f32((i * 7) % 40)}
		res := update(&s, []Event{Pointer_Move{pos = next}})
		max_w := i32(abs(next[0] - prev[0])) + 2 * pad + 2
		max_h := i32(abs(next[1] - prev[1])) + 2 * pad + 2
		testing.expect(t, res.dirty.w <= max_w && res.dirty.h <= max_h)
		if i == 100 {
			expected := raster.Rect {
				i32(min(prev[0], next[0])) - pad,
				i32(min(prev[1], next[1])) - pad,
				i32(max(prev[0], next[0])) + pad - (i32(min(prev[0], next[0])) - pad),
				i32(max(prev[1], next[1])) + pad - (i32(min(prev[1], next[1])) - pad),
			}
			testing.expect_value(t, res.dirty, expected)
		}
		prev = next
	}
	update(&s, []Event{Pointer_Button{pos = prev, pressed = false}})
}
