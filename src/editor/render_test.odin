package editor

import "../raster"
import "core:testing"

// Builds a target with a known image and returns both states.
render_target :: proc(w, h: i32) -> (target_data: []u32, target: raster.Pixels) {
	target_data = make([]u32, int(w) * int(h))
	return target_data, raster.Pixels{target_data, w, h, w}
}

@(test)
test_render_no_selection_dims_all :: proc(t: ^testing.T) {
	s, img := test_state(4, 4)
	defer delete(img)
	for i in 0 ..< len(img) {
		img[i] = 0xFF80_8080
	}
	tdata, target := render_target(4, 4)
	defer delete(tdata)

	render(&s, target, {0, 0}, raster.Rect{0, 0, 4, 4})
	// Every pixel is dimmed.
	for i in 0 ..< len(tdata) {
		testing.expect_value(t, tdata[i], u32(0xFF4D_4D4D))
	}
}

@(test)
test_render_selection_keeps_inside :: proc(t: ^testing.T) {
	s, img := test_state(40, 40)
	defer delete(img)
	for i in 0 ..< len(img) {
		img[i] = 0xFF80_8080
	}
	s.selection = raster.Rect{10, 10, 20, 20}
	tdata, target := render_target(40, 40)
	defer delete(tdata)

	render(&s, target, {0, 0}, raster.Rect{0, 0, 40, 40})
	// Well inside the selection the capture is copied undimmed (away from border/handles).
	testing.expect_value(t, tdata[20 * 40 + 20], u32(0xFF80_8080))
	// Far outside, it is dimmed.
	testing.expect_value(t, tdata[0], u32(0xFF4D_4D4D))
}

@(test)
test_render_origin_offset :: proc(t: ^testing.T) {
	s, img := test_state(10, 10)
	defer delete(img)
	for i in 0 ..< len(img) {
		img[i] = u32(i)
	}
	s.selection = raster.Rect{0, 0, 10, 10}
	tdata, target := render_target(4, 4)
	defer delete(tdata)

	// Target top-left corresponds to capture (5, 5); the selection covers everything so no dim.
	render(&s, target, {5, 5}, raster.Rect{5, 5, 4, 4})
	testing.expect_value(t, tdata[0], img[5 * 10 + 5])
}

@(test)
test_render_area_cuts_handle :: proc(t: ^testing.T) {
	s, img := test_state(20, 20)
	defer delete(img)
	for i in 0 ..< len(img) {
		img[i] = 0xFF00_0000
	}
	s.selection = raster.Rect{5, 5, 10, 10}
	tdata, target := render_target(20, 20)
	defer delete(tdata)

	// Render only a corner region that includes the NW handle.
	render(&s, target, {0, 0}, raster.Rect{0, 0, 6, 6})
	// The handle is drawn near the selection corner (5,5); the pixel just inside is white.
	testing.expect_value(t, tdata[5 * 20 + 5], u32(0xFFFF_FFFF))
}
