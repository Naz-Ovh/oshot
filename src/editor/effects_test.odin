package editor

import "../raster"
import "core:testing"

// Fills the test image with one opaque color.
fill_image :: proc(s: ^State, color: u32) {
	for &p in s.image.data {
		p = color
	}
}

@(test)
test_blur_commit_computes_cache :: proc(t: ^testing.T) {
	s := test_state(80, 80)
	fill_image(&s, 0xFF33_6699)
	s.tool = .Blur
	s.style.width = 4 * s.ui_scale
	update(&s, []Event{Pointer_Button{pos = {10, 10}, pressed = true}})
	update(&s, []Event{Pointer_Move{pos = {40, 40}}})
	update(&s, []Event{Pointer_Button{pos = {40, 40}, pressed = false}})
	testing.expect_value(t, len(s.shapes), 1)
	blur, is_blur := s.shapes[0].kind.(Blur_Shape)
	testing.expect(t, is_blur)
	testing.expect(t, blur.cache_valid)
	testing.expect_value(t, blur.cache.width, i32(30))
	testing.expect_value(t, blur.cache.height, i32(30))
	// The cache is opaque and uniform for a uniform source.
	for p in blur.cache.data {
		testing.expect_value(t, p & 0xFF00_0000, u32(0xFF00_0000))
		testing.expect(t, (p & 0x00FF_FFFF) == (0x0033_6699 & 0x00FF_FFFF))
	}
}

@(test)
test_pixelate_commit_computes_cache :: proc(t: ^testing.T) {
	s := test_state(80, 80)
	fill_image(&s, 0xFF20_4060)
	s.tool = .Pixelate
	s.style.width = 4 * s.ui_scale
	update(&s, []Event{Pointer_Button{pos = {5, 5}, pressed = true}})
	update(&s, []Event{Pointer_Move{pos = {35, 35}}})
	update(&s, []Event{Pointer_Button{pos = {35, 35}, pressed = false}})
	testing.expect_value(t, len(s.shapes), 1)
	px, is_px := s.shapes[0].kind.(Pixelate_Shape)
	testing.expect(t, is_px)
	testing.expect(t, px.cache_valid)
	testing.expect_value(t, px.cache.width, i32(30))
}

@(test)
test_effect_region_too_small_not_added :: proc(t: ^testing.T) {
	s := test_state(80, 80)
	s.tool = .Blur
	update(&s, []Event{Pointer_Button{pos = {10, 10}, pressed = true}})
	update(&s, []Event{Pointer_Button{pos = {11, 11}, pressed = false}})
	testing.expect_value(t, len(s.shapes), 0)
}

@(test)
test_effect_recompute_on_move :: proc(t: ^testing.T) {
	s := test_state(80, 80)
	fill_image(&s, 0xFF33_6699)
	s.tool = .Blur
	s.style.width = 4 * s.ui_scale
	update(&s, []Event{Pointer_Button{pos = {10, 10}, pressed = true}})
	update(&s, []Event{Pointer_Move{pos = {40, 40}}})
	update(&s, []Event{Pointer_Button{pos = {40, 40}, pressed = false}})

	shape := shape_mut(&s, Shape_Id(0))
	shape.offset = {6, 6}
	effect_recompute(&s, Shape_Id(0))
	moved, _ := s.shapes[0].kind.(Blur_Shape)
	testing.expect(t, moved.cache_valid)
	testing.expect_value(t, moved.cache.width, i32(30))
}

@(test)
test_effect_draw_copies_cache :: proc(t: ^testing.T) {
	s := test_state(80, 80)
	fill_image(&s, 0xFF33_6699)
	s.tool = .Pixelate
	s.style.width = 4 * s.ui_scale
	update(&s, []Event{Pointer_Button{pos = {10, 10}, pressed = true}})
	update(&s, []Event{Pointer_Move{pos = {30, 30}}})
	update(&s, []Event{Pointer_Button{pos = {30, 30}, pressed = false}})
	// The layer region under the effect is the effect's opaque pixels.
	p := s.layer.data[15 * s.layer.stride + 15]
	testing.expect_value(t, p & 0xFF00_0000, u32(0xFF00_0000))
}

@(test)
test_effects_cross_image_edges :: proc(t: ^testing.T) {
	cases := [4]struct {
		a, b: Point,
	}{{{-10, -10}, {30, 30}}, {{60, -10}, {90, 30}}, {{-10, 60}, {30, 90}}, {{60, 60}, {90, 90}}}
	for tool in ([2]Tool{.Blur, .Pixelate}) {
		for c in cases {
			s := test_state(80, 80)
			fill_image(&s, 0xFF33_6699)
			s.tool = tool
			update(
				&s,
				[]Event {
					Pointer_Button{pos = c.a, pressed = true},
					Pointer_Move{pos = c.b},
					Pointer_Button{pos = c.b, pressed = false},
				},
			)
			testing.expect_value(t, len(s.shapes), 1)
			r := raster.rect_intersect(rect_of(c.a, c.b, {}), raster.pixels_bounds(s.image))
			testing.expect_value(
				t,
				s.layer.data[int(r.y) * int(s.layer.stride) + int(r.x)],
				u32(0xFF33_6699),
			)
		}
	}
}
