package editor

import "../raster"
import "core:testing"

// Builds a state over a w*h image with one screen covering it.
test_state :: proc(w, h: i32) -> (s: State, data: []u32) {
	data = make([]u32, int(w) * int(h))
	img := raster.Pixels{data, w, h, w}
	init(&s, img, []raster.Rect{{0, 0, w, h}}, 1)
	return s, data
}

@(test)
test_hit_test :: proc(t: ^testing.T) {
	s, data := test_state(100, 100)
	defer delete(data)
	s.selection = raster.Rect{20, 20, 40, 40}
	testing.expect_value(t, hit_test(&s, {20, 20}), Handle.NW)
	testing.expect_value(t, hit_test(&s, {60, 20}), Handle.NE)
	testing.expect_value(t, hit_test(&s, {20, 60}), Handle.SW)
	testing.expect_value(t, hit_test(&s, {60, 60}), Handle.SE)
	testing.expect_value(t, hit_test(&s, {40, 20}), Handle.N)
	testing.expect_value(t, hit_test(&s, {40, 60}), Handle.S)
	testing.expect_value(t, hit_test(&s, {20, 40}), Handle.W)
	testing.expect_value(t, hit_test(&s, {60, 40}), Handle.E)
	testing.expect_value(t, hit_test(&s, {40, 40}), Handle.Inside)
	testing.expect_value(t, hit_test(&s, {90, 90}), Handle.None)
}

@(test)
test_cursor_for :: proc(t: ^testing.T) {
	testing.expect_value(t, cursor_for(.N), Cursor.Resize_NS)
	testing.expect_value(t, cursor_for(.E), Cursor.Resize_EW)
	testing.expect_value(t, cursor_for(.NW), Cursor.Resize_NWSE)
	testing.expect_value(t, cursor_for(.NE), Cursor.Resize_NESW)
	testing.expect_value(t, cursor_for(.Inside), Cursor.Move)
	testing.expect_value(t, cursor_for(.None), Cursor.Crosshair)
}

@(test)
test_create_selection_directions :: proc(t: ^testing.T) {
	cases := []struct {
		dir:  int,
		end:  Point,
		want: raster.Rect,
	} {
		{0, {30, 30}, {30, 30, 20, 20}}, // up-left
		{1, {70, 30}, {50, 30, 20, 20}}, // up-right
		{2, {30, 70}, {30, 50, 20, 20}}, // down-left
		{3, {70, 70}, {50, 50, 20, 20}}, // down-right
	}
	for c in cases {
		s, data := test_state(100, 100)
		s.drag = Drag {
			active    = true,
			handle    = .None,
			start     = {50, 50},
			start_sel = {},
		}
		s.pointer = c.end
		drag_update(&s)
		testing.expect_value(t, s.selection, c.want)
		delete(data)
	}
}

@(test)
test_create_selection_clamps_to_image :: proc(t: ^testing.T) {
	s, data := test_state(100, 100)
	defer delete(data)
	s.drag = Drag {
		active = true,
		handle = .None,
		start  = {10, 10},
	}
	s.pointer = {-50, 200}
	drag_update(&s)
	testing.expect_value(t, s.selection, raster.Rect{0, 10, 10, 90})
}

@(test)
test_move_clamps :: proc(t: ^testing.T) {
	s, data := test_state(100, 100)
	defer delete(data)
	s.selection = raster.Rect{40, 40, 20, 20}
	s.drag = Drag {
		active    = true,
		handle    = .Inside,
		start     = {50, 50},
		start_sel = s.selection,
	}
	s.pointer = {-10, 50}
	drag_update(&s)
	testing.expect_value(t, s.selection, raster.Rect{0, 40, 20, 20})
}

@(test)
test_move_clamps_bottom :: proc(t: ^testing.T) {
	s, data := test_state(100, 100)
	defer delete(data)
	s.selection = raster.Rect{40, 40, 20, 20}
	s.drag = Drag {
		active    = true,
		handle    = .Inside,
		start     = {50, 50},
		start_sel = s.selection,
	}
	s.pointer = {50, 1000}
	drag_update(&s)
	testing.expect_value(t, s.selection, raster.Rect{40, 80, 20, 20})
}

@(test)
test_resize_handle_flips :: proc(t: ^testing.T) {
	s, data := test_state(100, 100)
	defer delete(data)
	s.selection = raster.Rect{40, 40, 20, 20}
	s.drag = Drag {
		active    = true,
		handle    = .W,
		start     = {40, 50},
		start_sel = s.selection,
	}
	// Drag the west edge past the east edge.
	s.pointer = {70, 50}
	drag_update(&s)
	testing.expect_value(t, s.selection, raster.Rect{60, 40, 10, 20})
}

@(test)
test_resize_each_handle :: proc(t: ^testing.T) {
	base := raster.Rect{40, 40, 20, 20}
	cases := []struct {
		h:    Handle,
		x, y: i32,
		want: raster.Rect,
	} {
		{.N, 50, 10, {40, 10, 20, 50}},
		{.S, 50, 90, {40, 40, 20, 50}},
		{.E, 90, 50, {40, 40, 50, 20}},
		{.W, 10, 50, {10, 40, 50, 20}},
		{.NE, 90, 10, {40, 10, 50, 50}},
		{.NW, 10, 10, {10, 10, 50, 50}},
		{.SE, 90, 90, {40, 40, 50, 50}},
		{.SW, 10, 90, {10, 40, 50, 50}},
	}
	for c in cases {
		s, data := test_state(100, 100)
		s.selection = base
		s.drag = Drag {
			active    = true,
			handle    = c.h,
			start     = {50, 50},
			start_sel = base,
		}
		s.pointer = {f32(c.x), f32(c.y)}
		drag_update(&s)
		testing.expectf(t, s.selection == c.want, "handle %v: got %v", c.h, s.selection)
		delete(data)
	}
}

@(test)
test_small_release_clears :: proc(t: ^testing.T) {
	s, data := test_state(100, 100)
	defer delete(data)
	s.selection = raster.Rect{10, 10, 1, 40}
	// A release without an active drag leaves the selection alone.
	pointer_button(&s, {pos = {10, 10}, pressed = false})
	testing.expect_value(t, s.selection, raster.Rect{10, 10, 1, 40})

	// A just-created selection smaller than 2x2 is cleared on release.
	s.selection = {}
	s.drag = Drag {
		active    = true,
		handle    = .None,
		start     = {10, 10},
		start_sel = {},
	}
	pointer_button(&s, {pos = {10, 10}, pressed = false})
	testing.expect(t, raster.rect_empty(s.selection))
}

@(test)
test_arrow_keys :: proc(t: ^testing.T) {
	s, data := test_state(100, 100)
	defer delete(data)
	s.selection = raster.Rect{40, 40, 20, 20}
	move_selection(&s, 1, 0)
	testing.expect_value(t, s.selection.x, i32(41))
	move_selection(&s, 0, 10)
	testing.expect_value(t, s.selection.y, i32(50))
	// Clamp at the right edge.
	move_selection(&s, 1000, 0)
	testing.expect_value(t, s.selection.x, i32(80))
}

@(test)
test_dirty_creating_selection :: proc(t: ^testing.T) {
	s, data := test_state(100, 100)
	defer delete(data)
	s.drag = Drag {
		active = true,
		handle = .None,
		start  = {10, 10},
	}
	s.pointer = {50, 50}
	dirty := drag_update(&s)
	// Creating a selection dims the whole image, so the dirty rect is the whole image.
	testing.expect_value(t, dirty, raster.Rect{0, 0, 100, 100})
}

@(test)
test_dirty_moving_selection :: proc(t: ^testing.T) {
	s, data := test_state(200, 200)
	defer delete(data)
	s.selection = raster.Rect{80, 80, 40, 40}
	s.drag = Drag {
		active    = true,
		handle    = .Inside,
		start     = {100, 100},
		start_sel = s.selection,
	}
	s.pointer = {110, 100}
	dirty := drag_update(&s)
	// Union of old and new grown by handle_size + border.
	grown_old := grown(&s, raster.Rect{80, 80, 40, 40})
	grown_new := grown(&s, raster.Rect{90, 80, 40, 40})
	testing.expect_value(t, dirty, raster.rect_union(grown_old, grown_new))
}
