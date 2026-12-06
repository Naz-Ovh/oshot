package editor

import "../raster"
import "core:math"
import "core:testing"

// wheel_point returns the absolute center of slot i's block mid-radius in the given ring.
wheel_point :: proc(s: ^State, outer: bool, i: int) -> Point {
	step := 2 * f32(math.PI) / f32(WHEEL_SLOTS)
	base := -f32(math.PI) / 2
	mid := base + (f32(i) + 0.5) * step
	r0 := f32(WHEEL_R_MID if outer else WHEEL_R_HOLE)
	r1 := f32(WHEEL_R_OUT if outer else WHEEL_R_MID)
	rm := (r0 + r1) / 2 * s.ui_scale
	return {s.wheel.center[0] + math.cos(mid) * rm, s.wheel.center[1] + math.sin(mid) * rm}
}

@(test)
test_wheel_hit_every_inner_slot :: proc(t: ^testing.T) {
	s := test_state(1200, 1200)
	s.selection = raster.Rect{0, 0, 1200, 1200}
	update(&s, []Event{Pointer_Button{pos = {600, 600}, pressed = true, button = .Right}})
	testing.expect(t, s.wheel.open)
	for i in 0 ..< WHEEL_SLOTS {
		hit, ok := wheel_hit(&s, wheel_point(&s, false, i))
		testing.expect(t, ok)
		testing.expect_value(t, hit.ring, false)
		testing.expect_value(t, hit.index, i)
		testing.expect(t, !hit.custom)
	}
}

@(test)
test_wheel_hit_every_outer_slot :: proc(t: ^testing.T) {
	s := test_state(1200, 1200)
	s.selection = raster.Rect{0, 0, 1200, 1200}
	wheel_open_state(&s, {600, 600})
	for i in 0 ..< WHEEL_SLOTS {
		hit, ok := wheel_hit(&s, wheel_point(&s, true, i))
		testing.expect(t, ok)
		testing.expect_value(t, hit.ring, true)
		if i == 6 || i == 7 {
			testing.expect(t, hit.custom)
			testing.expect_value(t, hit.index, 6)
		} else {
			testing.expect_value(t, hit.index, i)
			testing.expect(t, !hit.custom)
		}
	}
}

@(test)
test_wheel_hit_hole_and_outside :: proc(t: ^testing.T) {
	s := test_state(1200, 1200)
	s.selection = raster.Rect{0, 0, 1200, 1200}
	wheel_open_state(&s, {600, 600})
	hole, ok := wheel_hit(&s, {600, 600})
	testing.expect(t, ok)
	testing.expect(t, hole.center)
	_, outside := wheel_hit(&s, {600 + 200, 600})
	testing.expect(t, !outside)
}

@(test)
test_wheel_click_picks_and_closes :: proc(t: ^testing.T) {
	s := test_state(1200, 1200)
	s.selection = raster.Rect{0, 0, 1200, 1200}
	wheel_open_state(&s, {600, 600})
	// Inner slot 0 is light red #E57373.
	target := wheel_point(&s, false, 0)
	update(&s, []Event{Pointer_Button{pos = target, pressed = true, button = .Left}})
	testing.expect(t, !s.wheel.open)
	testing.expect_value(t, s.style.color, u32(0xFFE5_7373))
}

@(test)
test_wheel_right_drag_release_picks :: proc(t: ^testing.T) {
	s := test_state(1200, 1200)
	s.selection = raster.Rect{0, 0, 1200, 1200}
	update(&s, []Event{Pointer_Button{pos = {600, 600}, pressed = true, button = .Right}})
	target := wheel_point(&s, true, 0)
	// Move beyond the drag threshold then release over outer slot 0 (red #E53935).
	update(&s, []Event{Pointer_Move{pos = target}})
	update(&s, []Event{Pointer_Button{pos = target, pressed = false, button = .Right}})
	testing.expect(t, !s.wheel.open)
	testing.expect_value(t, s.style.color, u32(0xFFE5_3935))
}

@(test)
test_wheel_right_press_release_keeps_open :: proc(t: ^testing.T) {
	s := test_state(1200, 1200)
	s.selection = raster.Rect{0, 0, 1200, 1200}
	update(&s, []Event{Pointer_Button{pos = {600, 600}, pressed = true, button = .Right}})
	update(&s, []Event{Pointer_Button{pos = {600, 600}, pressed = false, button = .Right}})
	testing.expect(t, s.wheel.open)
}

@(test)
test_wheel_esc_closes :: proc(t: ^testing.T) {
	s := test_state(1200, 1200)
	s.selection = raster.Rect{0, 0, 1200, 1200}
	wheel_open_state(&s, {600, 600})
	result := update(&s, []Event{Key_Press{key = .Escape}})
	testing.expect(t, !s.wheel.open)
	testing.expect_value(t, result.finish, Finish.None)
}

@(test)
test_wheel_clamped_to_monitor :: proc(t: ^testing.T) {
	s := test_state(1200, 1200)
	s.selection = raster.Rect{0, 0, 1200, 1200}
	wheel_open_state(&s, {2, 2})
	margin := f32((WHEEL_R_BG + 8)) * s.ui_scale
	testing.expect(t, s.wheel.center[0] >= margin - 0.01)
	testing.expect(t, s.wheel.center[1] >= margin - 0.01)
}

@(test)
test_wheel_scroll_ignored_while_open :: proc(t: ^testing.T) {
	s := test_state(1200, 1200)
	s.selection = raster.Rect{0, 0, 1200, 1200}
	s.tool = .Rectangle
	start := s.sizes[.Rect]
	wheel_open_state(&s, {600, 600})
	update(&s, []Event{Pointer_Scroll{pos = {600, 600}, steps = 3}})
	testing.expect_value(t, s.sizes[.Rect], start)
}

@(test)
test_wheel_pick_restyles_selected_shape :: proc(t: ^testing.T) {
	s := test_state(1200, 1200)
	s.selection = raster.Rect{0, 0, 1200, 1200}
	id := test_rect(&s, {100, 100}, {400, 400})
	pick_one(&s, id)
	wheel_open_state(&s, {600, 600})
	target := wheel_point(&s, false, 0)
	update(&s, []Event{Pointer_Button{pos = target, pressed = true, button = .Left}})
	testing.expect_value(t, s.shapes[0].style.color, u32(0xFFE5_7373))
	// One undo restores the original color.
	undo(&s)
	testing.expect(t, s.shapes[0].style.color != 0xFFE5_7373)
}
