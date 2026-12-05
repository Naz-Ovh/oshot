package editor

import "../raster"
import "core:testing"

@(test)
test_surface_to_image_scale_one :: proc(t: ^testing.T) {
	slice := raster.Rect{0, 0, 100, 100}
	got := surface_to_image(slice, 100, 100, 30, 40)
	testing.expect_value(t, got, Point{30, 40})
}

@(test)
test_surface_to_image_fractional :: proc(t: ^testing.T) {
	// A 1.25x capture: a 1000x800 slice covers an 800x640 logical screen.
	slice := raster.Rect{0, 0, 1000, 800}
	got := surface_to_image(slice, 800, 640, 80, 64)
	testing.expect_value(t, got, Point{100, 80})
}

@(test)
test_surface_to_image_second_monitor :: proc(t: ^testing.T) {
	slice := raster.Rect{1920, 0, 3840, 2160}
	got := surface_to_image(slice, 3840, 2160, 100, 200)
	testing.expect_value(t, got, Point{2020, 200})
}

@(test)
test_surface_to_image_scale_two :: proc(t: ^testing.T) {
	slice := raster.Rect{0, 0, 200, 200}
	got := surface_to_image(slice, 100, 100, 10, 10)
	testing.expect_value(t, got, Point{20, 20})
}

@(test)
test_screen_for :: proc(t: ^testing.T) {
	s: State
	init_err := init(
		&s,
		raster.Pixels{},
		[]raster.Rect{{0, 0, 100, 100}, {100, 0, 100, 100}},
		1,
		context.temp_allocator,
	)
	testing.expect(t, init_err == nil)
	testing.expect_value(t, screen_for(&s, {50, 50}), raster.Rect{0, 0, 100, 100})
	testing.expect_value(t, screen_for(&s, {150, 50}), raster.Rect{100, 0, 100, 100})
}
