package raster

import "core:testing"

// Returns a byte view over a 32-bit pixel buffer for building test input.
test_bytes :: proc(buf: []u32) -> []u8 {
	return ([^]u8)(raw_data(buf))[:len(buf) * 4]
}

@(test)
test_convert_tight :: proc(t: ^testing.T) {
	buf := make([]u32, 4)
	defer delete(buf)
	raw := test_bytes(buf)
	// Top-left pixel: R=0x11 G=0x22 B=0x33 A=0xFF.
	raw[0], raw[1], raw[2], raw[3] = 0x11, 0x22, 0x33, 0xFF

	p, ok := rgba_rows_to_argb_in_place(buf, 2, 2, 8)
	testing.expect(t, ok)
	testing.expect_value(t, p.width, 2)
	testing.expect_value(t, p.height, 2)
	testing.expect_value(t, p.stride, 2)
	testing.expect_value(t, len(p.data), 4)
	testing.expect_value(t, buf[0], u32(0xFF112233))
}

@(test)
test_convert_padding :: proc(t: ^testing.T) {
	buf := make([]u32, 6)
	defer delete(buf)
	raw := test_bytes(buf)
	raw[0], raw[1], raw[2], raw[3] = 0x11, 0x22, 0x33, 0xFF
	raw[4], raw[5], raw[6], raw[7] = 0xAA, 0xBB, 0xCC, 0xDD
	// Bytes 8..11 are row padding and stay untouched.
	raw[12], raw[13], raw[14], raw[15] = 0x44, 0x55, 0x66, 0x77

	p, ok := rgba_rows_to_argb_in_place(buf, 2, 2, 12)
	testing.expect(t, ok)
	testing.expect_value(t, p.width, 2)
	testing.expect_value(t, p.height, 2)
	testing.expect_value(t, p.stride, 2)
	testing.expect_value(t, buf[0], u32(0xFF112233))
	testing.expect_value(t, buf[1], u32(0xDDaabbcc))
	testing.expect_value(t, buf[2], u32(0x77445566))
}

@(test)
test_convert_single_pixel :: proc(t: ^testing.T) {
	buf := [1]u32{0}
	raw := test_bytes(buf[:])
	raw[0], raw[1], raw[2], raw[3] = 0x01, 0x02, 0x03, 0x04

	p, ok := rgba_rows_to_argb_in_place(buf[:], 1, 1, 4)
	testing.expect(t, ok)
	testing.expect_value(t, buf[0], u32(0x04010203))
	testing.expect_value(t, len(p.data), 1)
}

@(test)
test_convert_rejects_bad_input :: proc(t: ^testing.T) {
	short := make([]u32, 1)
	defer delete(short)
	_, ok := rgba_rows_to_argb_in_place(short, 2, 2, 8)
	testing.expect(t, !ok)

	_, ok = rgba_rows_to_argb_in_place(short, 0, 1, 4)
	testing.expect(t, !ok)
	_, ok = rgba_rows_to_argb_in_place(short, 1, 0, 4)
	testing.expect(t, !ok)
	_, ok = rgba_rows_to_argb_in_place(short, 1, 1, 3)
	testing.expect(t, !ok)
	_, ok = rgba_rows_to_argb_in_place(short, 2, 1, 4)
	testing.expect(t, !ok)
	_, ok = rgba_rows_to_argb_in_place(short, 1, 1, 6)
	testing.expect(t, !ok)
}

@(test)
test_convert_rejects_overflowing_width :: proc(t: ^testing.T) {
	buf := [1]u32{}
	_, ok := rgba_rows_to_argb_in_place(buf[:], 1_073_741_824, 1, 4)
	testing.expect(t, !ok)
}
