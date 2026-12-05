package editor

import "../raster"
import "core:image"
import "core:image/png"
import "core:mem"
import "core:testing"

@(test)
test_export_no_leak :: proc(t: ^testing.T) {
	s, img := test_state(3, 2)
	defer delete(img)
	img[0] = 0xFF11_2233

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
	s, img := test_state(3, 2)
	defer delete(img)
	// Distinct pixels to check conversion: R, G, B, A.
	img[0] = 0xFF11_2233
	img[1] = 0xFF44_5566
	img[2] = 0xFF77_8899
	img[3] = 0xFFAA_BBCC
	img[4] = 0xFFDD_EE00
	img[5] = 0xFF01_0203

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
	s, img := test_state(4, 4)
	defer delete(img)
	_, err := export_png(&s, raster.Rect{10, 10, 5, 5})
	testing.expect(t, err == Save_Error.Empty_Rect)
}
