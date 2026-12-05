package editor

import "../raster"
import "core:testing"

// Builds a target with a known image and returns both states.
render_target :: proc(w, h: i32) -> (target_data: []u32, target: raster.Pixels) {
	target_data, _ = make([]u32, int(w) * int(h), context.temp_allocator)
	return target_data, raster.Pixels{target_data, w, h, w}
}

@(test)
test_render_no_selection_dims_all :: proc(t: ^testing.T) {
	s := test_state(4, 4)
	for i in 0 ..< len(s.image.data) {
		s.image.data[i] = 0xFF80_8080
	}
	tdata, target := render_target(4, 4)

	render(&s, target, {0, 0}, raster.Rect{0, 0, 4, 4})
	// Every pixel is dimmed (no selection, so no toolbar).
	for i in 0 ..< len(tdata) {
		testing.expect_value(t, tdata[i], u32(0xFF4D_4D4D))
	}
}

@(test)
test_render_selection_keeps_inside :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	for i in 0 ..< len(s.image.data) {
		s.image.data[i] = 0xFF80_8080
	}
	s.selection = raster.Rect{10, 10, 120, 60}
	tdata, target := render_target(200, 200)

	render(&s, target, {0, 0}, raster.Rect{0, 0, 200, 200})
	// Well inside the selection the capture is copied undimmed (away from border/handles/toolbar).
	testing.expect_value(t, tdata[30 * 200 + 40], u32(0xFF80_8080))
	// Far outside, it is dimmed.
	testing.expect_value(t, tdata[0], u32(0xFF4D_4D4D))
}

@(test)
test_render_origin_offset :: proc(t: ^testing.T) {
	s := test_state(10, 10)
	for i in 0 ..< len(s.image.data) {
		s.image.data[i] = u32(i) | 0xFF00_0000
	}
	// No selection so the same pixel is dimmed predictably; compare against a computed dim.
	tdata, target := render_target(4, 4)

	render(&s, target, {5, 5}, raster.Rect{5, 5, 4, 4})
	// The target maps to capture (5,5); the value is the dimmed capture pixel.
	expected := dim_pixel(s.image.data[5 * 10 + 5], DIM_AMOUNT)
	testing.expect_value(t, tdata[0], expected)
}

// Returns the dimmed value of a pixel the same way dim_rect computes it.
dim_pixel :: proc(px: u32, amount: u8) -> u32 {
	factor := i32(255 - int(amount))
	d := proc(c: u32, f: i32) -> u32 {return u32(i32(c) * f / 255)}
	return(
		0xFF00_0000 |
		d((px >> 16) & 0xFF, factor) << 16 |
		d((px >> 8) & 0xFF, factor) << 8 |
		d(px & 0xFF, factor) \
	)
}

@(test)
test_render_area_cuts_handle :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	for i in 0 ..< len(s.image.data) {
		s.image.data[i] = 0xFF00_0000
	}
	s.selection = raster.Rect{20, 20, 100, 80}
	tdata, target := render_target(200, 200)

	// Render only a corner region that includes the NW handle at the selection corner.
	render(&s, target, {0, 0}, raster.Rect{19, 19, 6, 6})
	// The handle at (20,20) is drawn white.
	testing.expect_value(t, tdata[20 * 200 + 20], u32(0xFFFF_FFFF))
}

@(test)
test_render_damage_does_not_touch_other_pixels :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	s.selection = raster.Rect{20, 20, 100, 80}
	data, target := render_target(200, 200)
	for &pixel in data {pixel = 0xFF12_3456}
	render(&s, target, {0, 0}, raster.Rect{19, 19, 6, 6})
	testing.expect_value(t, data[20 * 200 + 20], u32(0xFFFF_FFFF))
	testing.expect_value(t, data[20 * 200 + 30], u32(0xFF12_3456))
}
