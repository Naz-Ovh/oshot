package editor

import "../raster"
import "core:testing"

@(test)
test_update_escape_cancels :: proc(t: ^testing.T) {
	s := test_state(100, 100)
	result := update(&s, []Event{Key_Press{key = .Escape}})
	testing.expect_value(t, result.finish, Finish.Cancel)
}

@(test)
test_update_enter_copies :: proc(t: ^testing.T) {
	s := test_state(100, 100)
	testing.expect_value(t, update(&s, []Event{Key_Press{key = .Enter}}).finish, Finish.Copy)
}

@(test)
test_update_ctrl_s_saves :: proc(t: ^testing.T) {
	s := test_state(100, 100)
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
	s := test_state(100, 100)
	result := update(&s, []Event{Key_Press{key = .Escape}, Key_Press{key = .Enter}})
	testing.expect_value(t, result.finish, Finish.Cancel)
}

@(test)
test_update_arrows_move :: proc(t: ^testing.T) {
	s := test_state(100, 100)
	s.selection = raster.Rect{40, 40, 20, 20}
	update(&s, []Event{Key_Press{key = .Left}})
	testing.expect_value(t, s.selection.x, i32(39))
	update(&s, []Event{Key_Press{key = .Down, shift = true}})
	testing.expect_value(t, s.selection.y, i32(50))
}

@(test)
test_update_cursor_follows_hit :: proc(t: ^testing.T) {
	s := test_state(1000, 400)
	result := update(&s, []Event{Pointer_Move{pos = {10, 10}}})
	testing.expect_value(t, result.cursor, Cursor.Crosshair)

	// Place the selection near the top so the toolbar sits below it, clear of the checked points.
	s.selection = raster.Rect{40, 40, 200, 100}
	result = update(&s, []Event{Pointer_Move{pos = {140, 90}}})
	testing.expect_value(t, result.cursor, Cursor.Move)
	result = update(&s, []Event{Pointer_Move{pos = {40, 40}}})
	testing.expect_value(t, result.cursor, Cursor.Resize_NWSE)
}

@(test)
test_update_drag_keeps_cursor :: proc(t: ^testing.T) {
	s := test_state(100, 100)
	// Start a new selection drag; the cursor stays crosshair during the drag.
	update(&s, []Event{Pointer_Button{pos = {10, 10}, pressed = true}})
	result := update(&s, []Event{Pointer_Move{pos = {50, 50}}})
	testing.expect(t, s.drag.active)
	testing.expect_value(t, result.cursor, Cursor.Crosshair)
}

@(test)
test_action_rect_uses_screen_when_empty :: proc(t: ^testing.T) {
	s := test_state(100, 100)
	s.pointer = {10, 10}
	testing.expect_value(t, action_rect(&s), raster.Rect{0, 0, 100, 100})
	s.selection = raster.Rect{10, 10, 5, 5}
	testing.expect_value(t, action_rect(&s), raster.Rect{10, 10, 5, 5})
}

@(test)
test_shape_drag_release_undo_redo :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	id := test_rect(&s, {20, 20}, {80, 80})
	s.selected = id
	s.shape_dragging = true
	s.shape_drag_start = {20, 20}
	s.shape_drag_start_offset = {3, 4}
	s.shapes[0].offset = {3, 4}
	update(
		&s,
		[]Event{Pointer_Move{pos = {30, 25}}, Pointer_Button{pos = {35, 28}, pressed = false}},
	)
	testing.expect_value(t, s.shapes[0].offset, Point{18, 12})
	undo(&s)
	testing.expect_value(t, s.shapes[0].offset, Point{3, 4})
	redo(&s)
	testing.expect_value(t, s.shapes[0].offset, Point{18, 12})
}

@(test)
test_pointer_motion_without_changes_is_clean :: proc(t: ^testing.T) {
	s := test_state(400, 300)
	s.selection = raster.Rect{40, 40, 100, 100}
	update_size_label(&s, new(raster.Rect, context.temp_allocator))
	result := update(&s, []Event{Pointer_Move{pos = {250, 250}}})
	testing.expect(t, raster.rect_empty(result.dirty))
}

@(test)
test_shape_drag_released_at_start_restores_offset :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	id := test_rect(&s, {20, 20}, {80, 80})
	s.selected = id
	s.shape_dragging = true
	s.shape_drag_start = {20, 20}
	update(
		&s,
		[]Event{Pointer_Move{pos = {30, 30}}, Pointer_Button{pos = {20, 20}, pressed = false}},
	)
	testing.expect_value(t, s.shapes[0].offset, Point{0, 0})
	testing.expect_value(t, len(s.undo_stack), 0)
}

@(test)
test_typing_shortcuts_commit_session_before_action :: proc(t: ^testing.T) {
	for key in ([3]rune{'z', 'y', 's'}) {
		s := test_state(200, 200)
		new_text_at(&s, {30, 30})
		update(&s, []Event{Key_Press{key = .Char, char = 'a', text = 'a'}})
		result := update(&s, []Event{Key_Press{key = .Char, char = key, ctrl = true}})
		testing.expect(t, !s.typed.active)
		if key == 'z' {
			testing.expect(t, !s.shapes[0].alive)
			testing.expect_value(t, s.selected, NO_SHAPE)
		} else if key == 's' {
			testing.expect_value(t, result.finish, Finish.Save)
			testing.expect(t, len(s.undo_stack) > 0)
		}
	}
}

@(test)
test_shape_move_dirty_covers_selection_box :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	id := test_rect(&s, {20, 20}, {80, 80})
	s.selected = id
	s.shape_dragging = true
	s.shape_drag_start = {20, 20}
	before := shape_bounds(&s, id)
	result := update(&s, []Event{Pointer_Move{pos = {35, 30}}})
	after := shape_bounds(&s, id)
	expected := grow_ui(&s, raster.rect_union(before, after))
	testing.expect(t, result.dirty.x <= expected.x)
	testing.expect(t, result.dirty.y <= expected.y)
	testing.expect(t, result.dirty.x + result.dirty.w >= expected.x + expected.w)
	testing.expect(t, result.dirty.y + result.dirty.h >= expected.y + expected.h)
}

@(test)
test_update_ctrl_c_copies :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	testing.expect_value(
		t,
		update(&s, []Event{Key_Press{key = .Char, char = 'c'}}).finish,
		Finish.None,
	)
	testing.expect_value(
		t,
		update(&s, []Event{Key_Press{key = .Char, char = 'c', ctrl = true}}).finish,
		Finish.Copy,
	)

	new_text_at(&s, {30, 30})
	update(&s, []Event{Key_Press{key = .Char, char = 'a', text = 'a'}})
	result := update(&s, []Event{Key_Press{key = .Char, char = 'c', ctrl = true}})
	testing.expect(t, !s.typed.active)
	testing.expect_value(t, result.finish, Finish.Copy)
	testing.expect(t, len(s.undo_stack) > 0)
}

@(test)
test_selection_move_dirties_previous_toolbar :: proc(t: ^testing.T) {
	s := test_state(1200, 800)
	s.selection = raster.Rect{100, 100, 300, 200}
	old_toolbar := toolbar_rect(&s)
	testing.expect(t, !raster.rect_empty(old_toolbar))

	press := update(&s, []Event{Pointer_Button{pos = {200, 200}, pressed = true}})
	testing.expect(t, press.dirty.x <= old_toolbar.x)
	testing.expect(t, press.dirty.y <= old_toolbar.y)
	testing.expect(t, press.dirty.x + press.dirty.w >= old_toolbar.x + old_toolbar.w)
	testing.expect(t, press.dirty.y + press.dirty.h >= old_toolbar.y + old_toolbar.h)

	update(&s, []Event{Pointer_Move{pos = {280, 260}}})
	release := update(&s, []Event{Pointer_Button{pos = {280, 260}, pressed = false}})
	new_toolbar := toolbar_rect(&s)
	testing.expect(t, new_toolbar != old_toolbar)
	testing.expect(t, release.dirty.x <= new_toolbar.x)
	testing.expect(t, release.dirty.y <= new_toolbar.y)
	testing.expect(t, release.dirty.x + release.dirty.w >= new_toolbar.x + new_toolbar.w)
	testing.expect(t, release.dirty.y + release.dirty.h >= new_toolbar.y + new_toolbar.h)
}
