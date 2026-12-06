package editor

import "../raster"
import "core:testing"

@(test)
test_toolbar_hidden_without_selection :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	testing.expect(t, raster.rect_empty(toolbar_rect(&s)))
}

@(test)
test_toolbar_visible_with_selection :: proc(t: ^testing.T) {
	s := test_state(1000, 400)
	s.selection = raster.Rect{200, 60, 300, 100}
	r := toolbar_rect(&s)
	testing.expect(t, !raster.rect_empty(r))
	testing.expect(t, r.y >= s.selection.y + s.selection.h)
}

@(test)
test_toolbar_width_at_scales :: proc(t: ^testing.T) {
	// At scale 1 the toolbar is 782 wide and 46 high.
	s := test_state(2000, 800)
	s.ui_scale = 1
	s.selection = raster.Rect{200, 200, 800, 300}
	m := toolbar_metrics(&s)
	testing.expect_value(t, m.width, i32(782))
	testing.expect_value(t, m.height, i32(46))

	// At scale 2 the metrics double.
	s2 := test_state(4000, 1600)
	s2.ui_scale = 2
	s2.selection = raster.Rect{400, 400, 1600, 600}
	m2 := toolbar_metrics(&s2)
	testing.expect_value(t, m2.width, i32(1564))
	testing.expect_value(t, m2.height, i32(92))
}

@(test)
test_toolbar_hit_first_middle_last :: proc(t: ^testing.T) {
	s := test_state(2000, 800)
	s.selection = raster.Rect{200, 200, 1000, 300}
	first := toolbar_button_rect(&s, .Crop)
	testing.expect_value(
		t,
		toolbar_hit(&s, {f32(first.x + first.w / 2), f32(first.y + first.h / 2)}),
		Button.Crop,
	)

	middle := toolbar_button_rect(&s, .Badge)
	testing.expect_value(
		t,
		toolbar_hit(&s, {f32(middle.x + middle.w / 2), f32(middle.y + middle.h / 2)}),
		Button.Badge,
	)

	last := toolbar_button_rect(&s, .Close)
	testing.expect_value(
		t,
		toolbar_hit(&s, {f32(last.x + last.w / 2), f32(last.y + last.h / 2)}),
		Button.Close,
	)

	testing.expect_value(t, toolbar_hit(&s, {1, 1}), Button.None)
}

@(test)
test_toolbar_press_changes_tool :: proc(t: ^testing.T) {
	s := test_state(2000, 800)
	s.selection = raster.Rect{200, 200, 1000, 300}
	cell := toolbar_button_rect(&s, .Rect)
	center := Point{f32(cell.x + cell.w / 2), f32(cell.y + cell.h / 2)}
	update(&s, []Event{Pointer_Button{pos = center, pressed = true}})
	testing.expect_value(t, s.tool, Tool.Rectangle)
}

@(test)
test_toolbar_close_cancels :: proc(t: ^testing.T) {
	s := test_state(2000, 800)
	s.selection = raster.Rect{200, 200, 1000, 300}
	cell := toolbar_button_rect(&s, .Close)
	center := Point{f32(cell.x + cell.w / 2), f32(cell.y + cell.h / 2)}
	result := update(&s, []Event{Pointer_Button{pos = center, pressed = true}})
	testing.expect_value(t, result.finish, Finish.Cancel)
}

@(test)
test_style_chip_opens_wheel :: proc(t: ^testing.T) {
	s := test_state(2000, 800)
	s.selection = raster.Rect{200, 200, 1000, 300}
	cell := toolbar_button_rect(&s, .Style)
	center := Point{f32(cell.x + cell.w / 2), f32(cell.y + cell.h / 2)}
	update(&s, []Event{Pointer_Button{pos = center, pressed = true}})
	testing.expect(t, s.wheel.open)
}

@(test)
test_toolbar_undo_disabled_when_empty :: proc(t: ^testing.T) {
	s := test_state(2000, 800)
	s.selection = raster.Rect{200, 200, 1000, 300}
	testing.expect(t, toolbar_button_disabled(&s, .Undo))
	testing.expect(t, toolbar_button_disabled(&s, .Redo))
	id := test_rect(&s, {20, 20}, {80, 80})
	push_edit(&s, Edit_Add{id = id})
	testing.expect(t, !toolbar_button_disabled(&s, .Undo))
}

@(test)
test_tooltip_timer_arms_and_hides :: proc(t: ^testing.T) {
	s := test_state(2000, 800)
	s.selection = raster.Rect{200, 200, 1000, 300}
	cell := toolbar_button_rect(&s, .Rect)
	center := Point{f32(cell.x + cell.w / 2), f32(cell.y + cell.h / 2)}
	// Move onto the button: the tooltip timer arms.
	move := update(&s, []Event{Pointer_Move{pos = center}})
	testing.expect_value(t, s.hover, Button.Rect)
	testing.expect_value(t, move.timers[.Tooltip].action, Timer_Action.Arm)
	testing.expect_value(t, s.tooltip.visible, false)
	// The timer fires: the tooltip shows.
	fire := update(&s, []Event{Timer_Fired{timer = .Tooltip}})
	testing.expect(t, s.tooltip.visible)
	testing.expect(t, !raster.rect_empty(fire.dirty))
	// Moving off hides it and cancels the timer.
	away := update(&s, []Event{Pointer_Move{pos = {10, 10}}})
	testing.expect(t, !s.tooltip.visible)
	testing.expect_value(t, away.timers[.Tooltip].action, Timer_Action.Cancel)
}

@(test)
test_ellipse_icon_is_oval :: proc(t: ^testing.T) {
	buf := make([]u32, 20 * 20, context.temp_allocator)
	target := raster.Pixels {
		data   = buf,
		width  = 20,
		height = 20,
		stride = 20,
	}
	draw_icon(target, {0, 0}, raster.Rect{0, 0, 20, 20}, "ellipse", 0xFFFF_FFFF)
	// Top edge (ry = 5.5 -> y = 4.5) and left edge (rx = 6.75 -> x = 3.25) are painted.
	testing.expect(t, buf[4 * 20 + 10] != 0)
	testing.expect(t, buf[10 * 20 + 3] != 0)
	// Circle of r = 6.75 would paint y = 3.25 strongly; an ellipse with ry = 5.5 is dimmer/empty outside.
	testing.expect(t, buf[2 * 20 + 10] == 0)
	testing.expect(t, buf[4 * 20 + 10] > buf[3 * 20 + 10])
}

@(test)
test_toolbar_crop_first_and_separators :: proc(t: ^testing.T) {
	testing.expect_value(t, BUTTON_COUNT, 20)
	testing.expect_value(t, len(BUTTON_ORDER), 20)
	testing.expect_value(t, BUTTON_ORDER[0], Button.Crop)
	testing.expect_value(t, BUTTON_ORDER[1], Button.Select)
	expected_ends := [6]int{1, 7, 10, 12, 13, 16}
	testing.expect_value(t, BUTTON_GROUP_END, expected_ends)
}
