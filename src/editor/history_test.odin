package editor

import "../raster"
import "core:mem"
import "core:testing"

@(test)
test_history_add_undo_redo :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	id := test_rect(&s, {10, 10}, {50, 40})
	push_edit(&s, Edit_Add{id = id})
	undo(&s)
	testing.expect(t, !s.shapes[0].alive)
	redo(&s)
	testing.expect(t, s.shapes[0].alive)
}

@(test)
test_history_delete_undo :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	id := test_rect(&s, {10, 10}, {50, 40})
	push_edit(&s, Edit_Delete{id = id})
	s.shapes[0].alive = false
	undo(&s)
	testing.expect(t, s.shapes[0].alive)
	redo(&s)
	testing.expect(t, !s.shapes[0].alive)
}

@(test)
test_history_move_undo :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	id := test_rect(&s, {10, 10}, {50, 40})
	s.shapes[0].offset = {5, 7}
	push_edit(&s, Edit_Move{id = id, delta = {5, 7}})
	undo(&s)
	testing.expect_value(t, s.shapes[0].offset, Point{0, 0})
	redo(&s)
	testing.expect_value(t, s.shapes[0].offset, Point{5, 7})
}

@(test)
test_history_style_undo :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	id := test_rect(&s, {10, 10}, {50, 40})
	before := s.shapes[0].style
	after := Style {
		color = 0xFF00_FF00,
		width = 8,
	}
	s.shapes[0].style = after
	push_edit(&s, Edit_Style{id = id, before = before, after = after})
	undo(&s)
	testing.expect_value(t, s.shapes[0].style, before)
	redo(&s)
	testing.expect_value(t, s.shapes[0].style, after)
}

@(test)
test_new_edit_clears_redo :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	id := test_rect(&s, {10, 10}, {50, 40})
	push_edit(&s, Edit_Add{id = id})
	undo(&s)
	testing.expect_value(t, len(s.redo_stack), 1)
	push_edit(&s, Edit_Add{id = id})
	testing.expect_value(t, len(s.redo_stack), 0)
}

@(test)
test_style_undo_updates_text_run :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	new_text_at(&s, {30, 30})
	id := s.selected
	shape := &s.shapes[int(u32(id))]
	ts := shape.kind.(Text_Shape)
	before := shape.style
	after := Style {
		color = 0xFF00_FF00,
		width = 10 * s.ui_scale,
	}
	shape.style = after
	push_edit(&s, Edit_Style{id = id, before = before, after = after})
	undo(&s)
	testing.expect_value(t, s.runs[int(u32(ts.run))].color, before.color)
	testing.expect_value(t, s.runs[int(u32(ts.run))].size_px, text_size_for(&s, before.width))
	redo(&s)
	testing.expect_value(t, s.runs[int(u32(ts.run))].color, after.color)
	testing.expect_value(t, s.runs[int(u32(ts.run))].size_px, text_size_for(&s, after.width))
}

@(test)
test_destroy_heap_then_destroy_frees_bitmaps_once :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	s := test_state(100, 100)
	s.bitmap_allocator = mem.tracking_allocator(&track)
	id := new_run(&s, "test", 12, 0xFFFF_FFFF)
	data := make([]u32, 4, s.bitmap_allocator)
	s.runs[int(u32(id))].bitmap = raster.Pixels{data, 2, 2, 2}
	destroy_heap(&s)
	destroy(&s, context.temp_allocator)
	testing.expect_value(t, len(track.allocation_map), 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
}

@(test)
test_style_undo_updates_badge_run :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	press_badge(&s, {50, 50})
	id := Shape_Id(0)
	badge := s.shapes[0].kind.(Badge_Shape)
	before := s.shapes[0].style
	after := Style {
		color = PALETTE[2],
		width = 10 * s.ui_scale,
	}
	s.shapes[0].style = after
	push_edit(&s, Edit_Style{id = id, before = before, after = after})
	undo(&s)
	testing.expect_value(t, s.runs[int(u32(badge.run))].color, badge_number_color(before.color))
	testing.expect_value(
		t,
		s.runs[int(u32(badge.run))].size_px,
		badge_radius(&s, before.width) * 1.2,
	)
	redo(&s)
	testing.expect_value(t, s.runs[int(u32(badge.run))].color, badge_number_color(after.color))
	testing.expect_value(
		t,
		s.runs[int(u32(badge.run))].size_px,
		badge_radius(&s, after.width) * 1.2,
	)
}
