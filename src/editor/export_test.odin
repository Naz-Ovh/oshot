package editor

import "../raster"
import "core:image"
import "core:image/png"
import "core:mem"
import "core:testing"

@(test)
test_export_no_leak :: proc(t: ^testing.T) {
	s := test_state(3, 2)
	s.image.data[0] = 0xFF11_2233

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	context.allocator = mem.tracking_allocator(&track)

	bytes, err := export_png(&s, raster.Rect{0, 0, 3, 2})
	if testing.expect(t, err == nil) {
		delete(bytes)
	}
	testing.expect_value(t, len(track.allocation_map), 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
}

@(test)
test_export_round_trip :: proc(t: ^testing.T) {
	s := test_state(3, 2)
	// Distinct pixels to check conversion: R, G, B, A.
	s.image.data[0] = 0xFF11_2233
	s.image.data[1] = 0xFF44_5566
	s.image.data[2] = 0xFF77_8899
	s.image.data[3] = 0xFFAA_BBCC
	s.image.data[4] = 0xFFDD_EE00
	s.image.data[5] = 0xFF01_0203

	bytes, err := export_png(&s, raster.Rect{0, 0, 3, 2})
	testing.expect(t, err == nil)
	defer delete(bytes)

	decoded := png.load_from_bytes(bytes) or_else nil
	if testing.expect(t, decoded != nil) {
		testing.expect_value(t, decoded.width, 3)
		testing.expect_value(t, decoded.height, 2)
		// First pixel R,G,B,A = 0x11, 0x22, 0x33, 0xFF.
		testing.expect_value(t, decoded.pixels[0], u8(0x11))
		testing.expect_value(t, decoded.pixels[1], u8(0x22))
		testing.expect_value(t, decoded.pixels[2], u8(0x33))
		testing.expect_value(t, decoded.pixels[3], u8(0xFF))
		image.destroy(decoded)
	}
}

@(test)
test_export_empty_rect :: proc(t: ^testing.T) {
	s := test_state(4, 4)
	_, err := export_png(&s, raster.Rect{10, 10, 5, 5})
	testing.expect(t, err == Save_Error.Empty_Rect)
}

@(test)
test_export_includes_shapes :: proc(t: ^testing.T) {
	s := test_state(40, 40)
	// A red line across the middle, drawn into the layer.
	append(
		&s.shapes,
		Shape {
			kind = Line_Shape{a = {2, 20}, b = {38, 20}},
			style = Style{color = 0xFFFF_0000, width = 4},
			alive = true,
		},
	)
	add_to_layer(&s, Shape_Id(0))
	bytes, err := export_png(&s, raster.Rect{0, 0, 40, 40})
	testing.expect(t, err == nil)
	defer delete(bytes)
	decoded := png.load_from_bytes(bytes) or_else nil
	if testing.expect(t, decoded != nil) {
		// The middle pixel is red (the line), not the black capture.
		mid := (20 * 40 + 20) * 4
		testing.expect(t, decoded.pixels[mid] > 0xC0)
		testing.expect_value(t, decoded.pixels[mid + 1], u8(0))
		image.destroy(decoded)
	}
}

@(test)
test_export_transparent_pixel_uses_straight_alpha :: proc(t: ^testing.T) {
	s := test_state(1, 1)
	s.image.data[0] = 0x8080_4020
	bytes, err := export_png(&s, raster.Rect{0, 0, 1, 1})
	if !testing.expect(t, err == nil) {return}
	defer delete(bytes)
	decoded := png.load_from_bytes(bytes) or_else nil
	if testing.expect(t, decoded != nil) {
		defer image.destroy(decoded)
		testing.expect_value(t, decoded.pixels[0], u8(128))
		testing.expect_value(t, decoded.pixels[1], u8(64))
		testing.expect_value(t, decoded.pixels[2], u8(32))
		testing.expect_value(t, decoded.pixels[3], u8(128))
	}
}
