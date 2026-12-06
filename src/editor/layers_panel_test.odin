package editor

import "../raster"
import "core:testing"

// Returns the center of a rect as a point.
test_center :: proc(r: raster.Rect) -> Point {
	return {f32(r.x) + f32(r.w) / 2, f32(r.y) + f32(r.h) / 2}
}

// Opens the layers panel over a full selection.
test_panel_state :: proc(w, h: i32) -> State {
	s := test_state(w, h)
	s.selection = raster.Rect{0, 0, w, h}
	s.panel_open = true
	return s
}

@(test)
test_panel_placement_two_monitors :: proc(t: ^testing.T) {
	data, _ := make([]u32, 1600 * 600, context.temp_allocator)
	img := raster.Pixels{data, 1600, 600, 1600}
	s: State
	init_err := init(
		&s,
		img,
		[]raster.Rect{{0, 0, 800, 600}, {800, 0, 800, 600}},
		1,
		context.temp_allocator,
		context.temp_allocator,
	)
	testing.expect(t, init_err == nil)
	s.panel_open = true
	// The selection's top-left is on the second monitor.
	s.selection = raster.Rect{900, 50, 200, 200}
	testing.expect_value(t, panel_rect(&s), raster.Rect{800, 0, 280, 600})
	// With no selection, the pointer's monitor holds the panel.
	s.selection = {}
	s.pointer = {100, 100}
	testing.expect_value(t, panel_rect(&s), raster.Rect{0, 0, 280, 600})
	s.pointer = {900, 100}
	testing.expect_value(t, panel_rect(&s), raster.Rect{800, 0, 280, 600})
}

@(test)
test_panel_hit_testing :: proc(t: ^testing.T) {
	s := test_panel_state(800, 600)
	first := test_rect(&s, {300, 10}, {340, 50})
	second := test_rect(&s, {300, 60}, {340, 100})
	third := test_rect(&s, {300, 110}, {340, 150})
	// Rows are topmost first.
	testing.expect_value(t, panel_row_at(&s, test_center(panel_row_rect_at(&s, 0))), third)
	testing.expect_value(t, panel_row_at(&s, test_center(panel_row_rect_at(&s, 2))), first)
	row := panel_row_rect_for_id(&s, second)
	eye, _, _, _, _, del := panel_row_parts(row, s.ui_scale)
	testing.expect_value(t, panel_row_at(&s, test_center(eye)), second)
	testing.expect_value(t, panel_row_at(&s, test_center(del)), second)
	testing.expect(t, point_in(eye, test_center(eye)))
	testing.expect(t, point_in(del, test_center(del)))
	for act in ([5]Panel_Footer{.Front, .Forward, .Backward, .Back, .Delete}) {
		testing.expect_value(
			t,
			panel_footer_at(&s, test_center(panel_footer_button_rect(&s, act))),
			act,
		)
	}
}

@(test)
test_panel_eye_and_delete :: proc(t: ^testing.T) {
	s := test_panel_state(800, 600)
	first := test_rect(&s, {300, 10}, {340, 50})
	second := test_rect(&s, {300, 60}, {340, 100})
	pick_one(&s, first)
	row := panel_row_rect_for_id(&s, first)
	eye, _, _, _, _, _ := panel_row_parts(row, s.ui_scale)
	update(&s, []Event{Pointer_Button{pos = test_center(eye), pressed = true}})
	testing.expect(t, s.shapes[int(u32(first))].hidden)
	testing.expect_value(t, len(s.picked), 0)
	undo(&s)
	testing.expect(t, !s.shapes[int(u32(first))].hidden)
	// The delete button removes the row's shape as one undo step.
	row2 := panel_row_rect_for_id(&s, second)
	_, _, _, _, _, del := panel_row_parts(row2, s.ui_scale)
	update(
		&s,
		[]Event {
			Pointer_Move{pos = test_center(row2)},
			Pointer_Button{pos = test_center(del), pressed = true},
		},
	)
	testing.expect(t, !s.shapes[int(u32(second))].alive)
	undo(&s)
	testing.expect(t, s.shapes[int(u32(second))].alive)
}

@(test)
test_panel_row_click_and_shift_toggle :: proc(t: ^testing.T) {
	s := test_panel_state(800, 600)
	first := test_rect(&s, {300, 10}, {340, 50})
	second := test_rect(&s, {300, 60}, {340, 100})
	center := test_center(panel_row_rect_for_id(&s, second))
	update(
		&s,
		[]Event {
			Pointer_Button{pos = center, pressed = true},
			Pointer_Button{pos = center, pressed = false},
		},
	)
	testing.expect_value(t, len(s.picked), 1)
	testing.expect(t, is_picked(&s, second))
	s.shift_held = true
	// Picking grew the tool section by a size row, so the row moved down; recompute its center.
	center = test_center(panel_row_rect_for_id(&s, second))
	update(
		&s,
		[]Event {
			Pointer_Button{pos = center, pressed = true},
			Pointer_Button{pos = center, pressed = false},
		},
	)
	testing.expect_value(t, len(s.picked), 0)
	_ = first
}

@(test)
test_panel_drag_reorder :: proc(t: ^testing.T) {
	// Drag the bottom shape to the top gap: one Edit_Reorder from 0 to 2.
	s := test_panel_state(800, 600)
	first := test_rect(&s, {300, 10}, {340, 50})
	second := test_rect(&s, {300, 60}, {340, 100})
	third := test_rect(&s, {300, 110}, {340, 150})
	row := panel_row_rect_for_id(&s, first)
	start := test_center(row)
	top := panel_row_rect_at(&s, 0)
	update(
		&s,
		[]Event {
			Pointer_Button{pos = start, pressed = true},
			Pointer_Move{pos = {start[0], f32(top.y) + 2}},
			Pointer_Button{pos = {start[0], f32(top.y) + 2}, pressed = false},
		},
	)
	testing.expect_value(t, s.order[0], second)
	testing.expect_value(t, s.order[1], third)
	testing.expect_value(t, s.order[2], first)
	testing.expect_value(t, len(s.undo_stack), 1)
	edit, is_reorder := s.undo_stack[0].(Edit_Reorder)
	testing.expect(t, is_reorder)
	testing.expect_value(t, edit.id, first)
	testing.expect_value(t, edit.from, u32(0))
	testing.expect_value(t, edit.to, u32(2))
	testing.expect(t, is_picked(&s, first))
	undo(&s)
	testing.expect_value(t, s.order[0], first)
	// Drag the top shape to the bottom gap: Edit_Reorder from 2 to 0.
	s2 := test_panel_state(800, 600)
	a := test_rect(&s2, {300, 10}, {340, 50})
	b2 := test_rect(&s2, {300, 60}, {340, 100})
	c := test_rect(&s2, {300, 110}, {340, 150})
	row2 := panel_row_rect_for_id(&s2, c)
	start2 := test_center(row2)
	bottom := panel_row_rect_at(&s2, 2)
	update(
		&s2,
		[]Event {
			Pointer_Button{pos = start2, pressed = true},
			Pointer_Move{pos = {start2[0], f32(bottom.y + bottom.h) - 2}},
			Pointer_Button{pos = {start2[0], f32(bottom.y + bottom.h) - 2}, pressed = false},
		},
	)
	testing.expect_value(t, s2.order[0], c)
	testing.expect_value(t, s2.order[1], a)
	testing.expect_value(t, s2.order[2], b2)
	edit2, is_reorder2 := s2.undo_stack[len(s2.undo_stack) - 1].(Edit_Reorder)
	testing.expect(t, is_reorder2)
	testing.expect_value(t, edit2.from, u32(2))
	testing.expect_value(t, edit2.to, u32(0))
}

@(test)
test_panel_scroll_clamping :: proc(t: ^testing.T) {
	s := test_panel_state(400, 300)
	for _ in 0 ..< 30 {
		test_rect(&s, {300, 10}, {340, 50})
	}
	center := test_center(panel_list_rect(&s))
	update(&s, []Event{Pointer_Scroll{pos = center, steps = -1}})
	testing.expect_value(t, s.panel_scroll, i32(32))
	update(&s, []Event{Pointer_Scroll{pos = center, steps = -2}})
	testing.expect_value(t, s.panel_scroll, i32(96))
	update(&s, []Event{Pointer_Scroll{pos = center, steps = 1}})
	testing.expect_value(t, s.panel_scroll, i32(64))
	update(&s, []Event{Pointer_Scroll{pos = center, steps = 100}})
	testing.expect_value(t, s.panel_scroll, i32(0))
	update(&s, []Event{Pointer_Scroll{pos = center, steps = -1000}})
	testing.expect_value(t, s.panel_scroll, panel_scroll_max(&s))
}

@(test)
test_panel_space_toggles_and_types :: proc(t: ^testing.T) {
	s := test_state(400, 400)
	update(&s, []Event{Key_Press{key = .Char, char = ' '}})
	testing.expect(t, s.panel_open)
	update(&s, []Event{Key_Press{key = .Char, char = ' '}})
	testing.expect(t, !s.panel_open)
	// While typing, Space types a space and leaves the panel alone.
	new_text_at(&s, {30, 30})
	update(&s, []Event{Key_Press{key = .Char, char = ' ', text = ' '}})
	testing.expect(t, s.typed.active)
	testing.expect(t, !s.panel_open)
	shape := s.shapes[0].kind.(Text_Shape)
	testing.expect_value(t, run_text(&s, s.runs[int(u32(shape.run))]), " ")
}

@(test)
test_panel_disabled_states_and_footer :: proc(t: ^testing.T) {
	s := test_panel_state(800, 600)
	first := test_rect(&s, {300, 10}, {340, 50})
	second := test_rect(&s, {300, 60}, {340, 100})
	for act in ([5]Panel_Footer{.Front, .Forward, .Backward, .Back, .Delete}) {
		testing.expect(t, panel_footer_disabled(&s, act))
	}
	pick_one(&s, second)
	testing.expect(t, panel_footer_disabled(&s, .Front))
	testing.expect(t, panel_footer_disabled(&s, .Forward))
	testing.expect(t, !panel_footer_disabled(&s, .Backward))
	testing.expect(t, !panel_footer_disabled(&s, .Back))
	testing.expect(t, !panel_footer_disabled(&s, .Delete))
	pick_one(&s, first)
	testing.expect(t, !panel_footer_disabled(&s, .Front))
	testing.expect(t, panel_footer_disabled(&s, .Back))
	// Pressing Front moves the picked shape to the top.
	front_center := test_center(panel_footer_button_rect(&s, .Front))
	update(&s, []Event{Pointer_Button{pos = front_center, pressed = true}})
	testing.expect_value(t, s.order[1], first)
}

@(test)
test_panel_slider_and_swatch_and_close :: proc(t: ^testing.T) {
	s := test_panel_state(800, 600)
	s.tool = .Rectangle
	track := panel_track_rect(&s)
	testing.expect(t, !raster.rect_empty(track))
	end := Point{f32(track.x + track.w) - 1, f32(track.y) + f32(track.h) / 2}
	update(&s, []Event{Pointer_Button{pos = end, pressed = true}})
	testing.expect_value(t, s.sizes[.Rect], SIZE_MAX[.Rect])
	update(&s, []Event{Pointer_Button{pos = end, pressed = false}})
	testing.expect(t, !s.panel_slider)
	// The swatch opens the color wheel.
	swatch := panel_swatch_rect(&s)
	update(&s, []Event{Pointer_Button{pos = test_center(swatch), pressed = true}})
	testing.expect(t, s.wheel.open)
	update(&s, []Event{Key_Press{key = .Escape}})
	// The close button closes the panel.
	close_center := test_center(panel_close_rect(&s))
	update(&s, []Event{Pointer_Button{pos = close_center, pressed = true}})
	testing.expect(t, !s.panel_open)
}

@(test)
test_panel_hover_and_input_priority :: proc(t: ^testing.T) {
	s := test_panel_state(800, 600)
	first := test_rect(&s, {300, 10}, {340, 50})
	second := test_rect(&s, {300, 60}, {340, 100})
	row_center := test_center(panel_row_rect_for_id(&s, first))
	update(&s, []Event{Pointer_Move{pos = row_center}})
	testing.expect_value(t, s.hover_shape, first)
	update(&s, []Event{Pointer_Move{pos = {600, 300}}})
	testing.expect_value(t, s.hover_shape, NO_SHAPE)
	// A press inside the panel starts a row drag, not a canvas shape drag.
	update(&s, []Event{Pointer_Button{pos = row_center, pressed = true}})
	testing.expect(t, s.panel_drag.active)
	testing.expect(t, !s.shape_dragging)
	testing.expect_value(t, s.panel_drag.id, first)
	update(&s, []Event{Pointer_Button{pos = row_center, pressed = false}})
	_ = second
}

@(test)
test_panel_escape_order :: proc(t: ^testing.T) {
	s := test_panel_state(800, 600)
	id := test_rect(&s, {300, 10}, {340, 50})
	pick_one(&s, id)
	update(&s, []Event{Key_Press{key = .Escape}})
	testing.expect_value(t, len(s.picked), 0)
	testing.expect(t, s.panel_open)
	update(&s, []Event{Key_Press{key = .Escape}})
	testing.expect(t, !s.panel_open)
}

@(test)
test_shape_names :: proc(t: ^testing.T) {
	s := test_state(400, 400)
	// Per-kind sequence name.
	test_rect(&s, {10, 10}, {50, 50})
	s.shapes[0].seq = 2
	testing.expect_value(t, shape_name(&s, &s.shapes[0]), "Rectangle 2")
	// Long text keeps 17 runes plus an ellipsis inside curly quotes.
	long_run := new_run(&s, "12345678901234567890", 18, 0xFFFF_FFFF)
	append(&s.shapes, Shape{kind = Text_Shape{run = long_run, pos = {0, 0}}, alive = true})
	testing.expect_value(t, shape_name(&s, &s.shapes[1]), "Text “12345678901234567…”")
	// Newlines become spaces.
	nl_run := new_run(&s, "ab\ncd", 18, 0xFFFF_FFFF)
	append(&s.shapes, Shape{kind = Text_Shape{run = nl_run, pos = {0, 0}}, alive = true})
	testing.expect_value(t, shape_name(&s, &s.shapes[2]), "Text “ab cd”")
	// Empty text has no quote body.
	empty_run := new_run(&s, "", 18, 0xFFFF_FFFF)
	append(&s.shapes, Shape{kind = Text_Shape{run = empty_run, pos = {0, 0}}, alive = true})
	testing.expect_value(t, shape_name(&s, &s.shapes[3]), "Text")
	// Badge and symbol names.
	append(&s.shapes, Shape{kind = Badge_Shape{center = {0, 0}, number = 3}, alive = true})
	testing.expect_value(t, shape_name(&s, &s.shapes[4]), "Badge 3")
	sym_run := new_run(&s, "★", 32, 0xFFFF_FFFF)
	append(
		&s.shapes,
		Shape{kind = Text_Shape{run = sym_run, pos = {0, 0}, symbol = true}, alive = true},
	)
	testing.expect_value(t, shape_name(&s, &s.shapes[5]), "Symbol ★")
}

@(test)
test_panel_text_runs_sync :: proc(t: ^testing.T) {
	s := test_panel_state(800, 600)
	id := test_rect(&s, {300, 10}, {340, 50})
	s.shapes[0].seq = 1
	sync_panel_texts(&s)
	testing.expect(t, s.panel_synced)
	idx := int(u32(id))
	testing.expect(t, idx < len(s.panel_name_runs))
	name_run := s.panel_name_runs[idx]
	testing.expect_value(t, run_text(&s, s.runs[int(u32(name_run))]), "Rectangle 1")
	has_size_run := idx < len(s.panel_size_runs) && s.panel_size_runs[idx] != NO_RUN
	testing.expect(t, has_size_run)
}

@(test)
test_ctrl_z_then_modifiers_release_picks_only_clicked_row :: proc(t: ^testing.T) {
	s := test_panel_state(800, 600)
	first := test_rect(&s, {300, 10}, {340, 50})
	second := test_rect(&s, {300, 60}, {340, 100})
	pick_one(&s, first)
	testing.expect(t, is_picked(&s, first))
	update(&s, []Event{Key_Press{key = .Char, char = 'z', ctrl = true}})
	update(&s, []Event{Modifiers_Changed{}})
	center := test_center(panel_row_rect_for_id(&s, second))
	update(
		&s,
		[]Event {
			Pointer_Button{pos = center, pressed = true},
			Pointer_Button{pos = center, pressed = false},
		},
	)
	testing.expect_value(t, len(s.picked), 1)
	testing.expect(t, is_picked(&s, second))
	_ = first
}
