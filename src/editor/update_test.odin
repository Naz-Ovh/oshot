package editor

import "../raster"
import "core:testing"

@(test)
test_update_escape_cancels :: proc(t: ^testing.T) {
	s, data := test_state(100, 100)
	defer delete(data)
	result := update(&s, []Event{Key_Press{key = .Escape}})
	testing.expect_value(t, result.finish, Finish.Cancel)
}

@(test)
test_update_enter_copies :: proc(t: ^testing.T) {
	s, data := test_state(100, 100)
	defer delete(data)
	testing.expect_value(t, update(&s, []Event{Key_Press{key = .Enter}}).finish, Finish.Copy)
}

@(test)
test_update_ctrl_s_saves :: proc(t: ^testing.T) {
	s, data := test_state(100, 100)
	defer delete(data)
	result := update(&s, []Event{Key_Press{key = .Char, char = 's', ctrl = true}})
	testing.expect_value(t, result.finish, Finish.Save)
	// Plain 's' does nothing.
	testing.expect_value(
		t,
		update(&s, []Event{Key_Press{key = .Char, char = 's'}}).finish,
		Finish.None,
	)
}

@(test)
test_update_finish_ends_batch :: proc(t: ^testing.T) {
	s, data := test_state(100, 100)
	defer delete(data)
	result := update(&s, []Event{Key_Press{key = .Escape}, Key_Press{key = .Enter}})
	testing.expect_value(t, result.finish, Finish.Cancel)
}

@(test)
test_update_arrows_move :: proc(t: ^testing.T) {
	s, data := test_state(100, 100)
	defer delete(data)
	s.selection = raster.Rect{40, 40, 20, 20}
	update(&s, []Event{Key_Press{key = .Left}})
	testing.expect_value(t, s.selection.x, i32(39))
	update(&s, []Event{Key_Press{key = .Down, shift = true}})
	testing.expect_value(t, s.selection.y, i32(50))
}

@(test)
test_update_cursor_follows_hit :: proc(t: ^testing.T) {
	s, data := test_state(100, 100)
	defer delete(data)
	result := update(&s, []Event{Pointer_Move{pos = {10, 10}}})
	testing.expect_value(t, result.cursor, Cursor.Crosshair)

	s.selection = raster.Rect{40, 40, 24, 24}
	result = update(&s, []Event{Pointer_Move{pos = {52, 52}}})
	testing.expect_value(t, result.cursor, Cursor.Move)
	result = update(&s, []Event{Pointer_Move{pos = {40, 40}}})
	testing.expect_value(t, result.cursor, Cursor.Resize_NWSE)
}

@(test)
test_update_drag_keeps_cursor :: proc(t: ^testing.T) {
	s, data := test_state(100, 100)
	defer delete(data)
	// Start a new selection drag; the cursor stays crosshair during the drag.
	update(&s, []Event{Pointer_Button{pos = {10, 10}, pressed = true}})
	result := update(&s, []Event{Pointer_Move{pos = {50, 50}}})
	testing.expect(t, s.drag.active)
	testing.expect_value(t, result.cursor, Cursor.Crosshair)
}

@(test)
test_action_rect_uses_screen_when_empty :: proc(t: ^testing.T) {
	s, data := test_state(100, 100)
	defer delete(data)
	s.pointer = {10, 10}
	testing.expect_value(t, action_rect(&s), raster.Rect{0, 0, 100, 100})
	s.selection = raster.Rect{10, 10, 5, 5}
	testing.expect_value(t, action_rect(&s), raster.Rect{10, 10, 5, 5})
}
