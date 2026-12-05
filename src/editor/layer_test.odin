package editor

import "../raster"
import "core:testing"

@(test)
test_layer_draws_alive_shapes :: proc(t: ^testing.T) {
	s := test_state(100, 100)
	id := test_rect(&s, {10, 10}, {50, 40})
	add_to_layer(&s, id)
	// Some pixel on the rectangle edge is non-zero in the layer.
	testing.expect(t, s.layer.data[10 * 100 + 30] != 0)
}

@(test)
test_rebuild_clears_dead :: proc(t: ^testing.T) {
	s := test_state(100, 100)
	id := test_rect(&s, {10, 10}, {50, 40})
	add_to_layer(&s, id)
	s.shapes[0].alive = false
	rebuild_layer(&s, raster.Rect{0, 0, 100, 100})
	// The layer is now empty in the rectangle region.
	testing.expect_value(t, s.layer.data[10 * 100 + 30], u32(0))
}

@(test)
test_rebuild_partial_region :: proc(t: ^testing.T) {
	s := test_state(100, 100)
	// A shape far from the rebuild region stays untouched (it was never drawn there).
	id := test_rect(&s, {60, 60}, {90, 90})
	add_to_layer(&s, id)
	// Clear a region away from the shape; the shape pixels remain.
	rebuild_layer(&s, raster.Rect{0, 0, 30, 30})
	testing.expect(t, s.layer.data[60 * 100 + 75] != 0)
}

@(test)
test_partial_rebuild_preserves_marker_outside_clip :: proc(t: ^testing.T) {
	s := test_state(100, 100)
	s.tool = .Marker
	update(
		&s,
		[]Event {
			Pointer_Button{pos = {10, 50}, pressed = true},
			Pointer_Move{pos = {90, 50}},
			Pointer_Button{pos = {90, 50}, pressed = false},
		},
	)
	before := s.layer.data[50 * 100 + 70]
	rebuild_layer(&s, raster.Rect{10, 40, 20, 20})
	testing.expect(t, before != 0)
	testing.expect_value(t, s.layer.data[50 * 100 + 70], before)
}

@(test)
test_partial_rebuild_preserves_shape_above_effect :: proc(t: ^testing.T) {
	s := test_state(100, 100)
	fill_image(&s, 0xFF20_4060)
	s.tool = .Blur
	update(
		&s,
		[]Event {
			Pointer_Button{pos = {10, 10}, pressed = true},
			Pointer_Move{pos = {90, 90}},
			Pointer_Button{pos = {90, 90}, pressed = false},
		},
	)
	id := test_rect(&s, {20, 20}, {80, 80})
	add_to_layer(&s, id)
	before := s.layer.data[20 * 100 + 70]
	rebuild_layer(&s, raster.Rect{15, 15, 20, 20})
	testing.expect(t, before != 0xFF20_4060)
	testing.expect_value(t, s.layer.data[20 * 100 + 70], before)
}
