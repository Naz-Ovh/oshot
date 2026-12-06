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

@(test)
test_tiled_redraw_matches_full_frame_with_overlays :: proc(t: ^testing.T) {
	s := test_state(1200, 300)
	for &p in s.image.data {
		p = 0xFF80_8080
	}
	s.selection = raster.Rect{100, 100, 800, 120}
	new_text_at(&s, {300, 140})
	toggle_symbols(&s)
	full_data, full := render_target(1200, 300)
	tiled_data, tiled := render_target(1200, 300)
	render(&s, full, {0, 0}, raster.Rect{0, 0, 1200, 300})
	for y := i32(0); y < 300; y += 37 {
		for x := i32(0); x < 1200; x += 43 {
			render(&s, tiled, {0, 0}, raster.Rect{x, y, min(43, 1200 - x), min(37, 300 - y)})
		}
	}
	for i in 0 ..< len(full_data) {
		if full_data[i] != tiled_data[i] {
			testing.expectf(
				t,
				false,
				"pixel %d differs: %08x != %08x",
				i,
				tiled_data[i],
				full_data[i],
			)
			return
		}
	}
}

@(test)
test_tiled_live_shapes_match_full_frame :: proc(t: ^testing.T) {
	tools := [8]Tool{.Rectangle, .Ellipse, .Line, .Arrow, .Pen, .Marker, .Blur, .Pixelate}
	for tool in tools {
		s := test_state(200, 150)
		for &p in s.image.data {
			p = 0xFF80_8080
		}
		s.selection = raster.Rect{0, 0, 200, 150}
		s.tool = tool
		update(
			&s,
			[]Event {
				Pointer_Button{pos = {25, 30}, pressed = true},
				Pointer_Move{pos = {170, 110}},
			},
		)
		full_data, full := render_target(200, 150)
		tiled_data, tiled := render_target(200, 150)
		render(&s, full, {0, 0}, raster.Rect{0, 0, 200, 150})
		for y := i32(0); y < 150; y += 23 {
			for x := i32(0); x < 200; x += 29 {
				render(&s, tiled, {0, 0}, raster.Rect{x, y, min(29, 200 - x), min(23, 150 - y)})
			}
		}
		for i in 0 ..< len(full_data) {
			if full_data[i] != tiled_data[i] {
				testing.expectf(
					t,
					false,
					"tool %v pixel %d differs: %08x != %08x",
					tool,
					i,
					tiled_data[i],
					full_data[i],
				)
				return
			}
		}
	}
}

// Renders state A, applies events, redraws only result.dirty, and compares with a full render.
expect_damage_matches_full :: proc(t: ^testing.T, s: ^State, events: []Event, label: string) {
	w, h := s.image.width, s.image.height
	full_rect := raster.Rect{0, 0, w, h}
	inc_data, inc := render_target(w, h)
	full_data, full := render_target(w, h)
	render(s, inc, {0, 0}, full_rect)
	res := update(s, events)
	dirty := raster.rect_intersect(res.dirty, full_rect)
	if !raster.rect_empty(dirty) {
		render(s, inc, {0, 0}, dirty)
	}
	render(s, full, {0, 0}, full_rect)
	for i in 0 ..< len(full_data) {
		if full_data[i] != inc_data[i] {
			x := i32(i) % w
			y := i32(i) / w
			testing.expectf(
				t,
				false,
				"%s pixel (%d,%d) differs: inc=%08x full=%08x",
				label,
				x,
				y,
				inc_data[i],
				full_data[i],
			)
			return
		}
	}
}

@(test)
test_damage_pointer_ring_moves_and_hides :: proc(t: ^testing.T) {
	s := test_state(300, 200)
	for &p in s.image.data {
		p = 0xFF80_8080
	}
	s.selection = raster.Rect{0, 0, 300, 200}
	s.tool = .Marker
	update(
		&s,
		[]Event{Pointer_Move{pos = {100, 100}}, Pointer_Scroll{pos = {100, 100}, steps = 2}},
	)
	expect_damage_matches_full(t, &s, []Event{Pointer_Move{pos = {107, 103}}}, "ring move (7,3)")
	expect_damage_matches_full(
		t,
		&s,
		[]Event{Pointer_Move{pos = {107.5, 103.5}}},
		"ring move (0.5,0.5)",
	)
	expect_damage_matches_full(t, &s, []Event{Timer_Fired{timer = .Hud}}, "ring hide on Hud")
}

@(test)
test_damage_transform_box_moves :: proc(t: ^testing.T) {
	s := test_state(300, 200)
	for &p in s.image.data {
		p = 0xFF80_8080
	}
	s.selection = raster.Rect{0, 0, 300, 200}
	_ = test_rect(&s, {40, 40}, {100, 80})
	update(
		&s,
		[]Event {
			Pointer_Button{pos = {45, 40}, pressed = true},
			Pointer_Button{pos = {45, 40}, pressed = false},
		},
	)
	update(&s, []Event{Pointer_Button{pos = {60, 40}, pressed = true}})
	expect_damage_matches_full(t, &s, []Event{Pointer_Move{pos = {95, 70}}}, "transform box move")
	expect_damage_matches_full(
		t,
		&s,
		[]Event{Pointer_Button{pos = {95, 70}, pressed = false}},
		"transform box release",
	)
}

@(test)
test_damage_pen_and_crossing_marker_with_offset :: proc(t: ^testing.T) {
	for tool in ([2]Tool{.Pen, .Marker}) {
		s := test_state(300, 300)
		for &p in s.image.data {
			p = 0xFF80_8080
		}
		s.selection = {0, 0, 300, 300}
		// Pre-existing shape with non-zero offset so both offset and live drawing are exercised.
		append(&s.points, Point{20, 20}, Point{80, 20})
		append(
			&s.shapes,
			Shape {
				kind = Pen_Shape{first = 0, count = 2},
				style = Style{color = PALETTE[1], width = 6},
				offset = {15, 25},
				alive = true,
			},
		)
		append(&s.order, Shape_Id(0))
		rebuild_layer(&s, {0, 0, 300, 300})

		s.tool = tool
		update(&s, []Event{Pointer_Button{pos = {60, 120}, pressed = true}})
		for i in 1 ..= 50 {
			// Loop back across the earlier path so the stroke crosses itself.
			p: Point
			if i <= 25 {
				p = {60 + f32(i) * 5, 120 + f32(i) * 2}
			} else {
				p = {60 + f32(50 - i) * 5, 170 - f32(i - 25) * 3}
			}
			expect_damage_matches_full(t, &s, []Event{Pointer_Move{pos = p}}, "stroke move")
		}
		expect_damage_matches_full(
			t,
			&s,
			[]Event{Pointer_Button{pos = {60, 95}, pressed = false}},
			"stroke commit",
		)
	}
}
