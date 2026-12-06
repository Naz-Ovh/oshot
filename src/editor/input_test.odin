package editor

import "../raster"
import "core:testing"

@(test)
test_pointer_button_zero_value_is_left :: proc(t: ^testing.T) {
	button := Pointer_Button{}
	testing.expect_value(t, button.button, Mouse_Button.Left)
}

@(test)
test_right_and_middle_buttons_change_nothing :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	s.selection = raster.Rect{40, 40, 100, 100}
	s.tool = .Rectangle
	before := s.shapes[:]
	update(
		&s,
		[]Event {
			Pointer_Button{pos = {80, 80}, pressed = true, button = .Right},
			Pointer_Button{pos = {80, 80}, pressed = false, button = .Right},
			Pointer_Button{pos = {80, 80}, pressed = true, button = .Middle},
			Pointer_Button{pos = {80, 80}, pressed = false, button = .Middle},
		},
	)
	testing.expect_value(t, len(s.shapes), len(before))
	testing.expect(t, s.drawing.kind == .Select)
}

@(test)
test_scroll_and_timer_change_nothing :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	s.selection = raster.Rect{40, 40, 100, 100}
	s.tool = .Rectangle
	result := update(
		&s,
		[]Event {
			Pointer_Scroll{pos = {80, 80}, steps = 3},
			Timer_Fired{timer = .Hud},
			Timer_Fired{timer = .Tooltip},
		},
	)
	testing.expect(t, raster.rect_empty(result.dirty))
	testing.expect_value(t, len(s.shapes), 0)
	for timer in Ui_Timer {
		testing.expect_value(t, result.timers[timer].action, Timer_Action.Keep)
	}
}
