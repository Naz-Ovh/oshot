package editor

import "../raster"
import "core:image"
import "core:image/png"
import "core:testing"

// Adds a line shape directly and returns its id.
test_line :: proc(s: ^State, a, b: Point) -> Shape_Id {
	append(
		&s.shapes,
		Shape{kind = Line_Shape{a = a, b = b}, style = {color = s.color, width = 4}, alive = true},
	)
	id := Shape_Id(u32(len(s.shapes) - 1))
	append(&s.order, id)
	return id
}

// Drags a transform handle to p and releases it.
test_transform_drag :: proc(s: ^State, h: Transform_Handle, p: Point, shift := false) {
	transform_begin(s, h)
	_ = transform_update(s, p, shift)
	_ = transform_finish(s)
}

// Returns the SE corner of the picked visible box, grown by (dx, dy).
test_se_point :: proc(s: ^State, dx, dy: f32) -> Point {
	vis, _ := picked_visible_box(s)
	return {f32(vis.x + vis.w) + dx, f32(vis.y + vis.h) + dy}
}

@(test)
test_order_rebuild_and_export :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	red := test_line(&s, {20, 100}, {180, 100})
	s.shapes[int(u32(red))].style = Style {
		color = 0xFFFF_0000,
		width = 40,
	}
	blue := test_line(&s, {100, 20}, {100, 180})
	s.shapes[int(u32(blue))].style = Style {
		color = 0xFF00_00FF,
		width = 40,
	}
	rebuild_layer(&s, raster.Rect{0, 0, 200, 200})
	// The blue line is on top, so the crossing shows blue in the layer and the export.
	testing.expect_value(t, s.layer.data[100 * 200 + 100], u32(0xFF00_00FF))
	bytes, err := export_png(&s, raster.Rect{0, 0, 200, 200})
	if !testing.expect(t, err == nil) {return}
	defer delete(bytes)
	decoded := png.load_from_bytes(bytes) or_else nil
	if testing.expect(t, decoded != nil) {
		mid := (100 * 200 + 100) * 4
		testing.expect_value(t, decoded.pixels[mid], u8(0))
		testing.expect_value(t, decoded.pixels[mid + 2], u8(255))
		image.destroy(decoded)
	}
	// Sending blue to the back puts red on top at the crossing.
	pick_one(&s, blue)
	reorder_picked(&s, .Back)
	testing.expect_value(t, s.layer.data[100 * 200 + 100], u32(0xFFFF_0000))
}

@(test)
test_hidden_excluded_everywhere :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	id := test_line(&s, {20, 100}, {180, 100})
	rebuild_layer(&s, raster.Rect{0, 0, 200, 200})
	testing.expect(t, s.layer.data[100 * 200 + 100] != 0)
	pick_one(&s, id)
	_ = apply_edit(&s, Edit_Visibility{id = id, hidden = true}, true)
	testing.expect(t, s.shapes[0].hidden)
	testing.expect_value(t, len(s.picked), 0)
	testing.expect_value(t, s.layer.data[100 * 200 + 100], u32(0))
	testing.expect(t, !shape_hit(&s, id, {100, 100}))
	testing.expect_value(t, topmost_pickable(&s, {100, 100}), NO_SHAPE)
	bytes, err := export_png(&s, raster.Rect{0, 0, 200, 200})
	if !testing.expect(t, err == nil) {return}
	defer delete(bytes)
	decoded := png.load_from_bytes(bytes) or_else nil
	if testing.expect(t, decoded != nil) {
		// The capture is transparent black here, so the hidden line exports nothing.
		testing.expect_value(t, decoded.pixels[(100 * 200 + 100) * 4 + 3], u8(0))
		image.destroy(decoded)
	}
}

@(test)
test_ctrl_a_picks_visible_only :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	first := test_rect(&s, {10, 10}, {50, 50})
	second := test_rect(&s, {60, 60}, {90, 90})
	third := test_rect(&s, {100, 100}, {140, 140})
	s.shapes[int(u32(third))].hidden = true
	update(&s, []Event{Key_Press{key = .Char, char = 'a', ctrl = true}})
	testing.expect_value(t, len(s.picked), 2)
	testing.expect(t, is_picked(&s, first) && is_picked(&s, second))
	testing.expect(t, !is_picked(&s, third))
}

@(test)
test_drawn_badge_symbol_text_are_picked :: proc(t: ^testing.T) {
	// A drawn rectangle is picked when it finishes.
	s := test_state(300, 300)
	s.tool = .Rectangle
	update(
		&s,
		[]Event {
			Pointer_Button{pos = {20, 20}, pressed = true},
			Pointer_Move{pos = {80, 60}},
			Pointer_Button{pos = {80, 60}, pressed = false},
		},
	)
	testing.expect_value(t, len(s.picked), 1)
	testing.expect_value(t, s.picked[0], Shape_Id(0))
	// A released badge is picked.
	s2 := test_state(300, 300)
	s2.selection = raster.Rect{0, 0, 300, 300}
	s2.tool = .Badge
	update(
		&s2,
		[]Event {
			Pointer_Button{pos = {100, 100}, pressed = true},
			Pointer_Move{pos = {100, 150}},
			Pointer_Button{pos = {100, 150}, pressed = false},
		},
	)
	testing.expect_value(t, len(s2.picked), 1)
	testing.expect_value(t, s2.picked[0], Shape_Id(0))
	// A placed symbol is picked.
	s3 := test_state(300, 300)
	s3.selection = raster.Rect{0, 0, 300, 300}
	s3.symbol_index = 2
	update(&s3, []Event{Pointer_Button{pos = {100, 100}, pressed = true}})
	testing.expect_value(t, len(s3.picked), 1)
	testing.expect_value(t, s3.picked[0], Shape_Id(0))
	// Text ended with text is picked, even when it was edited after creation elsewhere.
	s4 := test_state(300, 300)
	new_text_at(&s4, {30, 30})
	update(&s4, []Event{Key_Press{key = .Char, char = 'a', text = 'a'}})
	update(&s4, []Event{Key_Press{key = .Enter}})
	testing.expect_value(t, len(s4.picked), 1)
	testing.expect_value(t, s4.picked[0], Shape_Id(0))
	testing.expect(t, s4.shapes[0].alive)
}

@(test)
test_drawing_tool_clears_picks_and_transform_wins :: proc(t: ^testing.T) {
	s := test_state(400, 400)
	s.selection = raster.Rect{0, 0, 400, 400}
	id := test_rect(&s, {20, 20}, {80, 80})
	pick_one(&s, id)
	// A press on the SE transform handle starts a transform, not a drawing shape.
	s.tool = .Rectangle
	hp := test_se_point(&s, 0, 0)
	update(&s, []Event{Pointer_Button{pos = hp, pressed = true}})
	testing.expect(t, s.transform.active)
	testing.expect_value(t, s.drawing.kind, Tool.Select)
	testing.expect_value(t, len(s.picked), 1)
	update(&s, []Event{Pointer_Button{pos = hp, pressed = false}})
	// A press with a drawing tool elsewhere clears the picks before drawing.
	update(&s, []Event{Pointer_Button{pos = {200, 200}, pressed = true}})
	testing.expect_value(t, len(s.picked), 0)
	testing.expect_value(t, s.drawing.kind, Tool.Rectangle)
	update(&s, []Event{Pointer_Button{pos = {200, 200}, pressed = false}})
}

@(test)
test_marquee_picking_and_shift_keeps :: proc(t: ^testing.T) {
	s := test_state(400, 400)
	s.selection = raster.Rect{0, 0, 400, 400}
	first := test_rect(&s, {20, 20}, {60, 60})
	second := test_rect(&s, {200, 200}, {240, 240})
	update(
		&s,
		[]Event {
			Pointer_Button{pos = {150, 150}, pressed = true},
			Pointer_Move{pos = {55, 55}},
			Pointer_Button{pos = {55, 55}, pressed = false},
		},
	)
	testing.expect_value(t, len(s.picked), 1)
	testing.expect(t, is_picked(&s, first))
	// A Shift marquee keeps the earlier picks and adds the ones it touches.
	pick_one(&s, second)
	s.shift_held = true
	update(
		&s,
		[]Event {
			Pointer_Button{pos = {150, 150}, pressed = true},
			Pointer_Move{pos = {55, 55}},
			Pointer_Button{pos = {55, 55}, pressed = false},
		},
	)
	s.shift_held = false
	testing.expect_value(t, len(s.picked), 2)
	testing.expect(t, is_picked(&s, first) && is_picked(&s, second))
}

@(test)
test_shift_toggle_pick :: proc(t: ^testing.T) {
	s := test_state(400, 400)
	s.selection = raster.Rect{0, 0, 400, 400}
	id := test_rect(&s, {20, 20}, {80, 80})
	pick_one(&s, id)
	s.shift_held = true
	update(&s, []Event{Pointer_Button{pos = {35, 20}, pressed = true}})
	testing.expect_value(t, len(s.picked), 0)
	testing.expect(t, !s.shape_dragging)
	update(&s, []Event{Pointer_Button{pos = {35, 20}, pressed = false}})
	update(&s, []Event{Pointer_Button{pos = {35, 20}, pressed = true}})
	testing.expect_value(t, len(s.picked), 1)
	testing.expect(t, is_picked(&s, id))
}

@(test)
test_restack_modes_and_noop :: proc(t: ^testing.T) {
	for how in Restack_How {
		s := test_state(200, 200)
		ids := [4]Shape_Id{}
		for i in 0 ..< 4 {
			ids[i] = test_rect(&s, {10, 10}, {20, 20})
		}
		pick_one(&s, ids[1])
		reorder_picked(&s, how)
		switch how {
		case .Front:
			testing.expect_value(t, s.order[3], ids[1])
		case .Back:
			testing.expect_value(t, s.order[0], ids[1])
		case .Forward:
			testing.expect_value(t, s.order[1], ids[2])
			testing.expect_value(t, s.order[2], ids[1])
		case .Backward:
			testing.expect_value(t, s.order[0], ids[1])
			testing.expect_value(t, s.order[1], ids[0])
		}
	}
	// A restack that changes nothing pushes no edit.
	s := test_state(200, 200)
	first := test_rect(&s, {10, 10}, {20, 20})
	second := test_rect(&s, {30, 30}, {40, 40})
	pick_one(&s, second)
	testing.expect(t, !can_restack(&s, .Front))
	reorder_picked(&s, .Front)
	testing.expect_value(t, len(s.undo_stack), 0)
	testing.expect_value(t, s.order[0], first)
}

@(test)
test_group_undo_redo_restack_and_delete :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	a := test_rect(&s, {10, 10}, {30, 30})
	b := test_rect(&s, {40, 40}, {60, 60})
	c := test_rect(&s, {70, 70}, {90, 90})
	// Restack two picked shapes to the front as one group; undo and redo restore exactly.
	append(&s.picked, a, c)
	reorder_picked(&s, .Front)
	testing.expect_value(t, s.order[0], b)
	testing.expect_value(t, s.order[1], a)
	testing.expect_value(t, s.order[2], c)
	undo(&s)
	testing.expect_value(t, s.order[0], a)
	testing.expect_value(t, s.order[1], b)
	testing.expect_value(t, s.order[2], c)
	redo(&s)
	testing.expect_value(t, s.order[0], b)
	testing.expect_value(t, s.order[1], a)
	testing.expect_value(t, s.order[2], c)
	// Delete all three picked shapes as one group, then undo and redo.
	pick_clear(&s)
	append(&s.picked, a, b, c)
	delete_selected(&s)
	testing.expect(t, !s.shapes[0].alive && !s.shapes[1].alive && !s.shapes[2].alive)
	undo(&s)
	testing.expect(t, s.shapes[0].alive && s.shapes[1].alive && s.shapes[2].alive)
	redo(&s)
	testing.expect(t, !s.shapes[0].alive && !s.shapes[1].alive && !s.shapes[2].alive)
}

@(test)
test_group_move_restyle_and_wheel_size :: proc(t: ^testing.T) {
	// Move two picked shapes: one undo restores both offsets.
	s := test_state(300, 300)
	first := test_rect(&s, {20, 20}, {60, 60})
	second := test_rect(&s, {100, 100}, {140, 140})
	append(&s.picked, first, second)
	begin_move(&s, {0, 0})
	update(
		&s,
		[]Event{Pointer_Move{pos = {10, 5}}, Pointer_Button{pos = {10, 5}, pressed = false}},
	)
	testing.expect_value(t, s.shapes[0].offset, Point{10, 5})
	testing.expect_value(t, s.shapes[1].offset, Point{10, 5})
	undo(&s)
	testing.expect_value(t, s.shapes[0].offset, Point{0, 0})
	testing.expect_value(t, s.shapes[1].offset, Point{0, 0})
	redo(&s)
	testing.expect_value(t, s.shapes[0].offset, Point{10, 5})
	// Restyle both picked shapes with one color application.
	s2 := test_state(300, 300)
	a := test_rect(&s2, {20, 20}, {60, 60})
	b := test_rect(&s2, {100, 100}, {140, 140})
	append(&s2.picked, a, b)
	apply_color(&s2, 0xFF00_00FF)
	testing.expect_value(t, s2.shapes[0].style.color, u32(0xFF00_00FF))
	testing.expect_value(t, s2.shapes[1].style.color, u32(0xFF00_00FF))
	undo(&s2)
	testing.expect_value(t, s2.shapes[0].style.color, PALETTE[0])
	testing.expect_value(t, s2.shapes[1].style.color, PALETTE[0])
	// Wheel sizing steps both picked shapes and coalesces into one undo step.
	s3 := test_state(300, 300)
	x := test_rect(&s3, {20, 20}, {60, 60})
	y := test_rect(&s3, {100, 100}, {140, 140})
	s3.shapes[0].style.width = 4
	s3.shapes[1].style.width = 4
	append(&s3.picked, x, y)
	update(&s3, []Event{Pointer_Scroll{pos = {50, 50}, steps = 1}})
	update(&s3, []Event{Pointer_Scroll{pos = {50, 50}, steps = 1}})
	testing.expect(t, s3.shapes[0].style.width > 4 && s3.shapes[1].style.width > 4)
	testing.expect_value(t, s3.hud.count, i32(2))
	undo(&s3)
	testing.expect_value(t, s3.shapes[0].style.width, f32(4))
	testing.expect_value(t, s3.shapes[1].style.width, f32(4))
}

@(test)
test_resize_anchoring_and_padding :: proc(t: ^testing.T) {
	// SE drag: the NW corner and the visible left edge stay put.
	s := test_state(400, 400)
	id := test_rect(&s, {20, 20}, {80, 60})
	pick_one(&s, id)
	vis_before, _ := picked_visible_box(&s)
	test_transform_drag(&s, .SE, test_se_point(&s, 60, 40))
	r := s.shapes[0].kind.(Rect_Shape)
	testing.expect_value(t, r.a, Point{20, 20})
	testing.expect(t, r.b[0] > 80 && r.b[1] > 60)
	vis_after, _ := picked_visible_box(&s)
	testing.expect_value(t, vis_after.x, vis_before.x)
	testing.expect_value(t, vis_after.y, vis_before.y)
	// NW drag: the SE corner stays put.
	s2 := test_state(400, 400)
	id2 := test_rect(&s2, {20, 20}, {80, 60})
	pick_one(&s2, id2)
	vis2, _ := picked_visible_box(&s2)
	test_transform_drag(&s2, .NW, {f32(vis2.x) - 30, f32(vis2.y) - 20})
	r2 := s2.shapes[0].kind.(Rect_Shape)
	testing.expect_value(t, r2.b, Point{80, 60})
	testing.expect(t, r2.a[0] < 20)
}

@(test)
test_resize_shift_aspect_and_group_undo :: proc(t: ^testing.T) {
	s := test_state(500, 500)
	first := test_rect(&s, {20, 20}, {80, 50})
	second := test_rect(&s, {120, 20}, {180, 50})
	append(&s.picked, first, second)
	test_transform_drag(&s, .SE, test_se_point(&s, 80, 10), true)
	r := s.shapes[0].kind.(Rect_Shape)
	w := r.b[0] - r.a[0]
	h := r.b[1] - r.a[1]
	testing.expect(t, abs(w - 2 * h) < 2)
	// One undo restores both shapes' geometry exactly.
	undo(&s)
	testing.expect_value(t, s.shapes[0].kind.(Rect_Shape).b, Point{80, 50})
	testing.expect_value(t, s.shapes[1].kind.(Rect_Shape).b, Point{180, 50})
	redo(&s)
	testing.expect(t, s.shapes[0].kind.(Rect_Shape).b[0] > 80)
	testing.expect(t, s.shapes[1].kind.(Rect_Shape).b[0] > 180)
}

@(test)
test_pen_resize_keeps_old_range :: proc(t: ^testing.T) {
	s := test_state(400, 400)
	append(&s.points, Point{10, 10}, Point{50, 10}, Point{50, 50})
	append(
		&s.shapes,
		Shape {
			kind = Pen_Shape{first = 0, count = 3},
			style = {color = s.color, width = 4},
			alive = true,
		},
	)
	append(&s.order, Shape_Id(0))
	pick_one(&s, Shape_Id(0))
	old_count := len(s.points)
	test_transform_drag(&s, .SE, test_se_point(&s, 50, 50))
	pen := s.shapes[0].kind.(Pen_Shape)
	testing.expect(t, pen.first != 0)
	testing.expect_value(t, int(pen.count), 3)
	testing.expect_value(t, len(s.points) > old_count, true)
	// The old range is untouched, so undo points the shape back at it.
	testing.expect_value(t, s.points[0], Point{10, 10})
	testing.expect_value(t, s.points[2], Point{50, 50})
	undo(&s)
	pen = s.shapes[0].kind.(Pen_Shape)
	testing.expect_value(t, pen.first, u32(0))
	redo(&s)
	pen = s.shapes[0].kind.(Pen_Shape)
	testing.expect(t, pen.first != 0)
}

@(test)
test_endpoint_and_tip_drags :: proc(t: ^testing.T) {
	// A single line shows its two endpoint handles.
	s := test_state(400, 400)
	id := test_line(&s, {20, 20}, {80, 20})
	pick_one(&s, id)
	points: [12]Transform_Point
	testing.expect_value(t, transform_handle_points(&s, points[:]), 2)
	test_transform_drag(&s, .B, {80, 70})
	line := s.shapes[0].kind.(Line_Shape)
	testing.expect_value(t, line.a, Point{20, 20})
	testing.expect_value(t, line.b, Point{80, 70})
	undo(&s)
	testing.expect_value(t, s.shapes[0].kind.(Line_Shape).b, Point{80, 20})
	// A badge tip drag moves the tip, and dragging into the circle clears it.
	s2 := test_state(400, 400)
	append(
		&s2.shapes,
		Shape {
			kind = Badge_Shape{center = {100, 100}, tip = {160, 100}, has_tip = true, number = 1},
			style = Style{color = PALETTE[0], width = 28},
			alive = true,
		},
	)
	append(&s2.order, Shape_Id(0))
	pick_one(&s2, Shape_Id(0))
	testing.expect_value(t, transform_handle_points(&s2, points[:]), 9)
	test_transform_drag(&s2, .Tip, {100, 180})
	badge := s2.shapes[0].kind.(Badge_Shape)
	testing.expect(t, badge.has_tip)
	testing.expect_value(t, badge.tip, Point{100, 180})
	undo(&s2)
	testing.expect_value(t, s2.shapes[0].kind.(Badge_Shape).tip, Point{160, 100})
	test_transform_drag(&s2, .Tip, {105, 100})
	testing.expect(t, !s2.shapes[0].kind.(Badge_Shape).has_tip)
}

@(test)
test_blur_transform_outline_and_recompute :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	fill_image(&s, 0xFF33_6699)
	s.tool = .Blur
	update(
		&s,
		[]Event {
			Pointer_Button{pos = {20, 20}, pressed = true},
			Pointer_Move{pos = {100, 100}},
			Pointer_Button{pos = {100, 100}, pressed = false},
		},
	)
	testing.expect_value(t, len(s.picked), 1)
	blur := s.shapes[0].kind.(Blur_Shape)
	testing.expect(t, blur.cache_valid)
	transform_begin(&s, .SE)
	_ = transform_update(&s, test_se_point(&s, 40, 40), false)
	// While transforming, the cache is dropped so only the dashed outline shows.
	blur = s.shapes[0].kind.(Blur_Shape)
	testing.expect(t, !blur.cache_valid)
	_ = transform_finish(&s)
	blur = s.shapes[0].kind.(Blur_Shape)
	testing.expect(t, blur.cache_valid)
}

@(test)
test_text_size_scales_on_resize :: proc(t: ^testing.T) {
	s := test_state(500, 500)
	new_text_at(&s, {20, 20})
	update(&s, []Event{Key_Press{key = .Char, char = 'a', text = 'a'}})
	update(&s, []Event{Key_Press{key = .Enter}})
	before := s.shapes[0].style.width
	test_transform_drag(&s, .SE, test_se_point(&s, 80, 80))
	testing.expect(t, s.shapes[0].style.width > before)
	undo(&s)
	testing.expect_value(t, s.shapes[0].style.width, before)
}

@(test)
test_modifiers_changed_shift_select_adds_shape :: proc(t: ^testing.T) {
	s := test_state(400, 400)
	s.selection = raster.Rect{0, 0, 400, 400}
	first := test_rect(&s, {20, 20}, {80, 80})
	second := test_rect(&s, {140, 20}, {200, 80})
	update(
		&s,
		[]Event {
			Pointer_Button{pos = {25, 20}, pressed = true},
			Pointer_Button{pos = {25, 20}, pressed = false},
		},
	)
	testing.expect_value(t, len(s.picked), 1)
	testing.expect(t, is_picked(&s, first))
	update(
		&s,
		[]Event {
			Modifiers_Changed{shift = true},
			Pointer_Button{pos = {145, 20}, pressed = true},
			Pointer_Button{pos = {145, 20}, pressed = false},
		},
	)
	testing.expect_value(t, len(s.picked), 2)
	testing.expect(t, is_picked(&s, first) && is_picked(&s, second))
}

@(test)
test_modifiers_changed_shift_during_corner_resize :: proc(t: ^testing.T) {
	s := test_state(400, 400)
	s.selection = raster.Rect{0, 0, 400, 400}
	_ = test_rect(&s, {20, 20}, {120, 70})
	update(
		&s,
		[]Event {
			Pointer_Button{pos = {25, 20}, pressed = true},
			Pointer_Button{pos = {25, 20}, pressed = false},
		},
	)
	se := test_se_point(&s, 0, 0)
	// Drag SE unevenly, then press Shift: aspect ratio (2:1) must snap immediately.
	update(
		&s,
		[]Event {
			Pointer_Button{pos = se, pressed = true},
			Pointer_Move{pos = {se[0] + 40, se[1] + 80}},
		},
	)
	r_free := shape_bounds(&s, 0)
	testing.expect(t, r_free.w != r_free.h * 2)
	res := update(&s, []Event{Modifiers_Changed{shift = true}})
	testing.expect(t, !raster.rect_empty(res.dirty))
	rect := s.shapes[0].kind.(Rect_Shape)
	testing.expect_value(t, rect.b[0] - rect.a[0], (rect.b[1] - rect.a[1]) * 2)
	update(&s, []Event{Pointer_Button{pos = {se[0] + 40, se[1] + 80}, pressed = false}})
}
