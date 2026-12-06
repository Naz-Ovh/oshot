package platform_linux

import editor "../../editor"
import "core:testing"

@(test)
test_value120_splits_into_steps :: proc(t: ^testing.T) {
	steps, rest := value120_to_steps(240)
	testing.expect_value(t, steps, i32(2))
	testing.expect_value(t, rest, i32(0))

	steps, rest = value120_to_steps(30)
	testing.expect_value(t, steps, i32(0))
	testing.expect_value(t, rest, i32(30))

	steps, rest = value120_to_steps(-360)
	testing.expect_value(t, steps, i32(-3))
	testing.expect_value(t, rest, i32(0))
}

@(test)
test_axis_splits_into_steps :: proc(t: ^testing.T) {
	steps, rest := axis_to_steps(25)
	testing.expect_value(t, steps, i32(2))
	testing.expect(t, rest > 4.99 && rest < 5.01)

	steps, rest = axis_to_steps(-4)
	testing.expect_value(t, steps, i32(0))
	testing.expect(t, rest < 0)
}

@(test)
test_value120_accumulates_across_frames :: proc(t: ^testing.T) {
	sc: Scroll_Accum
	scroll_add_value120(&sc, 60)
	testing.expect_value(t, scroll_frame_steps(&sc), i32(0))
	scroll_add_value120(&sc, 60)
	// Scrolling down is positive on the wire, so one notch up inverts to -1.
	testing.expect_value(t, scroll_frame_steps(&sc), i32(-1))
	testing.expect_value(t, sc.v120, i32(0))
}

@(test)
test_value120_wins_over_discrete_and_axis :: proc(t: ^testing.T) {
	sc: Scroll_Accum
	scroll_add_continuous(&sc, 40)
	scroll_add_discrete(&sc, 3)
	scroll_add_value120(&sc, -120)
	// The -120 up value becomes +1 up-positive step.
	testing.expect_value(t, scroll_frame_steps(&sc), i32(1))
}

@(test)
test_discrete_used_without_value120 :: proc(t: ^testing.T) {
	sc: Scroll_Accum
	scroll_add_continuous(&sc, 40)
	scroll_add_discrete(&sc, -2)
	testing.expect_value(t, scroll_frame_steps(&sc), i32(2))
}

@(test)
test_continuous_accumulates :: proc(t: ^testing.T) {
	sc: Scroll_Accum
	scroll_add_continuous(&sc, 6)
	testing.expect_value(t, scroll_frame_steps(&sc), i32(0))
	scroll_add_continuous(&sc, 6)
	testing.expect_value(t, scroll_frame_steps(&sc), i32(-1))
	scroll_add_continuous(&sc, 1)
	testing.expect_value(t, scroll_frame_steps(&sc), i32(0))
}

@(test)
test_empty_frame_reports_no_steps :: proc(t: ^testing.T) {
	sc: Scroll_Accum
	testing.expect_value(t, scroll_frame_steps(&sc), i32(0))
}

@(test)
test_mouse_button_mapping :: proc(t: ^testing.T) {
	left, left_ok := mouse_button(BTN_LEFT)
	testing.expect(t, left_ok)
	testing.expect_value(t, left, editor.Mouse_Button.Left)

	right, right_ok := mouse_button(BTN_RIGHT)
	testing.expect(t, right_ok)
	testing.expect_value(t, right, editor.Mouse_Button.Right)

	middle, middle_ok := mouse_button(BTN_MIDDLE)
	testing.expect(t, middle_ok)
	testing.expect_value(t, middle, editor.Mouse_Button.Middle)

	_, other_ok := mouse_button(0x113)
	testing.expect(t, !other_ok)
}
