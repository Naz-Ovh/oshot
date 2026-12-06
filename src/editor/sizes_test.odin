package editor

import "../raster"
import "../settings"
import "core:testing"

@(test)
test_size_step_reversible_across_slice :: proc(t: ^testing.T) {
	// Rectangle slice is [1, 32]; 1..8,10,12,14,16,18,20,22,24,28,32.
	lo := SIZE_MIN[.Rect]
	hi := SIZE_MAX[.Rect]
	value := f32(4)
	for _ in 0 ..< 6 {
		up := size_step(value, 1, lo, hi)
		back := size_step(up, -1, lo, hi)
		testing.expect_value(t, back, value)
		value = up
	}
}

@(test)
test_size_step_off_ladder_snaps :: proc(t: ^testing.T) {
	lo := SIZE_MIN[.Rect]
	hi := SIZE_MAX[.Rect]
	// 9 is not a rung; stepping up should land on 10, stepping down on 8.
	testing.expect_value(t, size_step(9, 1, lo, hi), f32(10))
	testing.expect_value(t, size_step(9, -1, lo, hi), f32(8))
	// A value between rungs snaps one rung in the step direction on the first step.
	testing.expect_value(t, size_step(11, 1, lo, hi), f32(12))
}

@(test)
test_size_step_clamps :: proc(t: ^testing.T) {
	lo := SIZE_MIN[.Rect]
	hi := SIZE_MAX[.Rect]
	testing.expect_value(t, size_step(hi, 5, lo, hi), hi)
	testing.expect_value(t, size_step(lo, -5, lo, hi), lo)
}

@(test)
test_size_defaults_and_clamp_per_kind :: proc(t: ^testing.T) {
	for kind in Size_Kind {
		testing.expect(t, SIZE_MIN[kind] <= SIZE_DEFAULT[kind])
		testing.expect(t, SIZE_DEFAULT[kind] <= SIZE_MAX[kind])
		lo := SIZE_MIN[kind]
		hi := SIZE_MAX[kind]
		testing.expect_value(t, size_step(hi, 100, lo, hi), hi)
		testing.expect_value(t, size_step(lo, -100, lo, hi), lo)
	}
}

@(test)
test_three_ticks_then_undo_restores :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	s.tool = .Select
	id := test_rect(&s, {20, 20}, {120, 120})
	s.shapes[0].style.width = 4 * s.ui_scale
	pick_one(&s, id)
	start := s.shapes[0].style.width
	update(&s, []Event{Pointer_Scroll{pos = {50, 50}, steps = 1}})
	update(&s, []Event{Pointer_Scroll{pos = {50, 50}, steps = 1}})
	update(&s, []Event{Pointer_Scroll{pos = {50, 50}, steps = 1}})
	testing.expect(t, s.shapes[0].style.width > start)
	// Coalesced: a single undo restores the original shape width.
	undo(&s)
	testing.expect_value(t, s.shapes[0].style.width, start)
}

@(test)
test_hud_arms_then_hides :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	s.tool = .Rectangle
	result := update(&s, []Event{Pointer_Scroll{pos = {50, 50}, steps = 1}})
	testing.expect(t, s.hud.visible)
	testing.expect_value(t, result.timers[.Hud].action, Timer_Action.Arm)
	testing.expect_value(t, result.timers[.Hud].ms, u32(HUD_MS))
	hide := update(&s, []Event{Timer_Fired{timer = .Hud}})
	testing.expect(t, !s.hud.visible)
	testing.expect(t, !raster.rect_empty(hide.dirty))
	testing.expect_value(t, hide.timers[.Hud].action, Timer_Action.Cancel)
}

@(test)
test_hud_placement_top_right_and_inside :: proc(t: ^testing.T) {
	s := test_state(1200, 800)
	// Room above: the HUD sits above and right-aligned to the selection.
	s.selection = {400, 300, 400, 200}
	hud_show(&s, .Rect, 4, 1, .None)
	layout := capture_hud_layout(&s)
	testing.expect_value(t, layout.rect.x + layout.rect.w, s.selection.x + s.selection.w)
	testing.expect(t, layout.rect.y + layout.rect.h <= s.selection.y)

	// No room above: it goes inside the top-right with an 8 px inset.
	s.selection = {400, 0, 400, 200}
	hud_show(&s, .Rect, 4, 1, .None)
	inside := capture_hud_layout(&s)
	testing.expect(t, inside.rect.y >= s.selection.y)
	testing.expect_value(
		t,
		inside.rect.x + inside.rect.w,
		s.selection.x + s.selection.w - i32(8 * s.ui_scale),
	)
}

@(test)
test_hud_stacks_away_from_size_label :: proc(t: ^testing.T) {
	// Placement must not overlap the size label at the selection's top-left.
	s := test_state(1600, 800)
	s.selection = {600, 400, 200, 200}
	s.tool = .Rectangle
	hud_show(&s, .Rect, 4, 1, .None)
	update_size_label(&s, new(raster.Rect, context.temp_allocator))
	// With such a wide selection gap the HUD stays top-right above; no overlap is possible.
	hud := size_hud_rect(&s)
	label := size_label_rect(&s)
	overlap :=
		hud.x < label.x + label.w &&
		label.x < hud.x + hud.w &&
		hud.y < label.y + label.h &&
		label.y < hud.y + hud.h
	testing.expect(t, !overlap)
}

@(test)
test_settings_width_seeds_stroke_kinds_only :: proc(t: ^testing.T) {
	state: State
	state.ui_scale = 2
	cfg := settings.Settings {
		width = 10,
	}
	// Seed the non-stroke defaults so we can confirm they are untouched.
	for kind in Size_Kind {
		state.sizes[kind] = SIZE_DEFAULT[kind]
	}
	apply_settings(&state, cfg)
	testing.expect_value(t, state.sizes[.Rect], f32(10))
	testing.expect_value(t, state.sizes[.Ellipse], f32(10))
	testing.expect_value(t, state.sizes[.Line], f32(10))
	testing.expect_value(t, state.sizes[.Arrow], f32(10))
	testing.expect_value(t, state.sizes[.Pen], f32(10))
	// Text keeps its default; it no longer derives from the settings width.
	testing.expect_value(t, state.sizes[.Text], SIZE_DEFAULT[.Text])
	testing.expect_value(t, state.sizes[.Marker], SIZE_DEFAULT[.Marker])
}

@(test)
test_pointer_ring_only_for_stroke_tool_in_selection :: proc(t: ^testing.T) {
	s := test_state(400, 400)
	s.selection = {100, 100, 200, 200}
	s.tool = .Rectangle
	s.pointer = {150, 150}
	hud_show(&s, .Rect, 4, 1, .None)
	testing.expect(t, hud_should_show_ring(&s))
	// Outside the selection: no ring.
	s.pointer = {10, 10}
	testing.expect(t, !hud_should_show_ring(&s))
	// Text tool: no ring even inside.
	s.pointer = {150, 150}
	s.tool = .Text
	hud_show(&s, .Text, 18, 1, .None)
	testing.expect(t, !hud_should_show_ring(&s))
}

@(test)
test_hud_wheel_dirties_full_readout :: proc(t: ^testing.T) {
	s := test_state(600, 400)
	s.selection = {50, 50, 500, 300}
	s.tool = .Rectangle
	// First wheel step shows the HUD; second wheel step changes value with the same rect.
	update(&s, []Event{Pointer_Scroll{pos = {100, 100}, steps = 1}})
	hud := size_hud_rect(&s)
	testing.expect(t, !raster.rect_empty(hud))
	res := update(&s, []Event{Pointer_Scroll{pos = {100, 100}, steps = 1}})
	inter := raster.rect_intersect(res.dirty, hud)
	testing.expect_value(t, inter, hud)
}

@(test)
test_hud_preview_dot_differs_between_rungs :: proc(t: ^testing.T) {
	stroke_kinds := [6]Size_Kind{.Rect, .Ellipse, .Line, .Arrow, .Pen, .Marker}
	for kind in stroke_kinds {
		rungs: [len(SIZE_LADDER)]f32
		n := ladder_rungs(rungs[:], SIZE_MIN[kind], SIZE_MAX[kind])
		testing.expect(t, n >= 2)
		d0 := hud_dot_diameter(kind, rungs[0], 1)
		d1 := hud_dot_diameter(kind, rungs[1], 1)
		testing.expectf(t, d1 > d0, "kind %v rungs 0..1 did not grow: %f vs %f", kind, d0, d1)
	}
}
