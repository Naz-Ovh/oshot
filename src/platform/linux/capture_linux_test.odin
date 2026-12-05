package platform_linux

import "../../raster"
import "core:encoding/endian"
import "core:testing"

// A monitor record for building test headers.
Test_Monitor :: struct {
	x, y, w, h: i32,
	primary:    bool,
}

// Writes a little-endian u32 at an offset.
test_put_u32 :: proc(buf: []u8, off: int, v: u32) {
	endian.unchecked_put_u32le(buf[off:off + 4], v)
}

// Copies a byte slice into the temp allocator.
test_clone :: proc(src: []u8) -> []u8 {
	dst, _ := make([]u8, len(src), context.temp_allocator)
	copy(dst, src)
	return dst
}

// Builds a capture header with the given fields.
test_header :: proc(
	width, height, stride: u32,
	scale: f32,
	monitors: []Test_Monitor,
	pixel_bytes: u32,
) -> []u8 {
	n := CAPTURE_FIXED + len(monitors) * CAPTURE_MONITOR_BYTES + 4
	buf, _ := make([]u8, n, context.temp_allocator)
	copy(buf[0:4], "OSHT")
	test_put_u32(buf, 4, 1)
	test_put_u32(buf, 8, width)
	test_put_u32(buf, 12, height)
	test_put_u32(buf, 16, stride)
	test_put_u32(buf, 20, transmute(u32)scale)
	test_put_u32(buf, 24, u32(len(monitors)))
	off := CAPTURE_FIXED
	for m in monitors {
		test_put_u32(buf, off + 0, u32(m.x))
		test_put_u32(buf, off + 4, u32(m.y))
		test_put_u32(buf, off + 8, u32(m.w))
		test_put_u32(buf, off + 12, u32(m.h))
		test_put_u32(buf, off + 16, m.primary ? 1 : 0)
		off += CAPTURE_MONITOR_BYTES
	}
	test_put_u32(buf, off, pixel_bytes)
	return buf
}

@(test)
test_decode_one_monitor :: proc(t: ^testing.T) {
	width, height, stride := u32(1920), u32(1080), u32(7680)
	pixel_bytes := (height - 1) * stride + width * 4
	monitors := [1]Test_Monitor{{0, 0, 1920, 1080, true}}
	buf := test_header(width, height, stride, 1, monitors[:], pixel_bytes)

	h, used, err := decode_header(buf)
	testing.expect_value(t, err, Capture_Error.None)
	testing.expect_value(t, used, CAPTURE_FIXED + CAPTURE_MONITOR_BYTES + 4)
	testing.expect_value(t, h.width, i32(1920))
	testing.expect_value(t, h.height, i32(1080))
	testing.expect_value(t, h.byte_stride, i32(7680))
	testing.expect_value(t, h.monitor_count, 1)
	testing.expect_value(t, h.pixel_bytes, int(pixel_bytes))
	testing.expect_value(t, h.monitors[0].slice, raster.Rect{0, 0, 1920, 1080})
	testing.expect(t, h.monitors[0].primary)
}

@(test)
test_decode_two_monitors_scaled :: proc(t: ^testing.T) {
	width, height, stride := u32(3200), u32(900), u32(12800)
	pixel_bytes := (height - 1) * stride + width * 4
	monitors := [2]Test_Monitor{{0, 0, 1280, 720, true}, {1280, 0, 1280, 720, false}}
	buf := test_header(width, height, stride, 1.25, monitors[:], pixel_bytes)

	h, _, err := decode_header(buf)
	testing.expect_value(t, err, Capture_Error.None)
	testing.expect_value(t, h.monitor_count, 2)
	testing.expect_value(t, h.monitors[0].slice, raster.Rect{0, 0, 1600, 900})
	testing.expect_value(t, h.monitors[1].slice, raster.Rect{1600, 0, 1600, 900})
}

@(test)
test_decode_validation :: proc(t: ^testing.T) {
	valid_monitors := [1]Test_Monitor{{0, 0, 100, 100, true}}
	good_pixels := u32(99 * 400 + 400)
	good := test_header(100, 100, 400, 1, valid_monitors[:], good_pixels)

	bad := test_clone(good)
	bad[0] = 'X'
	_, _, err := decode_header(bad)
	testing.expect_value(t, err, Capture_Error.Bad_Magic)

	bad = test_clone(good)
	test_put_u32(bad, 4, 2)
	_, _, err = decode_header(bad)
	testing.expect_value(t, err, Capture_Error.Bad_Version)

	bad = test_clone(good)
	test_put_u32(bad, 8, 0)
	_, _, err = decode_header(bad)
	testing.expect_value(t, err, Capture_Error.Bad_Size)

	bad = test_clone(good)
	test_put_u32(bad, 8, MAX_SIDE + 1)
	_, _, err = decode_header(bad)
	testing.expect_value(t, err, Capture_Error.Bad_Size)

	bad = test_clone(good)
	test_put_u32(bad, 8, MAX_SIDE)
	test_put_u32(bad, 12, MAX_SIDE)
	test_put_u32(bad, 20, transmute(u32)f32(1))
	_, _, err = decode_header(bad)
	testing.expect_value(t, err, Capture_Error.Bad_Size)

	bad = test_clone(good)
	test_put_u32(bad, 16, 4)
	_, _, err = decode_header(bad)
	testing.expect_value(t, err, Capture_Error.Bad_Size)

	bad = test_clone(good)
	test_put_u32(bad, 16, 400 + 260)
	_, _, err = decode_header(bad)
	testing.expect_value(t, err, Capture_Error.Bad_Size)

	bad = test_clone(good)
	test_put_u32(bad, 20, transmute(u32)f32(0.4))
	_, _, err = decode_header(bad)
	testing.expect_value(t, err, Capture_Error.Bad_Scale)

	bad = test_clone(good)
	test_put_u32(bad, 20, transmute(u32)f32(9))
	_, _, err = decode_header(bad)
	testing.expect_value(t, err, Capture_Error.Bad_Scale)

	bad = test_clone(good)
	test_put_u32(bad, 24, 0)
	_, _, err = decode_header(bad)
	testing.expect_value(t, err, Capture_Error.Bad_Monitor)

	bad = test_clone(good)
	test_put_u32(bad, 24, MAX_MONITORS + 1)
	_, _, err = decode_header(bad)
	testing.expect_value(t, err, Capture_Error.Bad_Monitor)

	bad = test_clone(good)
	test_put_u32(bad, CAPTURE_FIXED + 8, 0)
	_, _, err = decode_header(bad)
	testing.expect_value(t, err, Capture_Error.Bad_Monitor)

	bad = test_clone(good)
	test_put_u32(bad, CAPTURE_FIXED + 0, 0xFFFFFFFF)
	_, _, err = decode_header(bad)
	testing.expect_value(t, err, Capture_Error.Bad_Monitor)

	bad = test_clone(good)
	test_put_u32(bad, len(bad) - 4, 1)
	_, _, err = decode_header(bad)
	testing.expect_value(t, err, Capture_Error.Bad_Length)
}

@(test)
test_decode_two_primaries :: proc(t: ^testing.T) {
	width, height, stride := u32(200), u32(100), u32(800)
	pixel_bytes := (height - 1) * stride + width * 4
	monitors := [2]Test_Monitor{{0, 0, 100, 100, true}, {100, 0, 100, 100, true}}
	buf := test_header(width, height, stride, 1, monitors[:], pixel_bytes)
	_, _, err := decode_header(buf)
	testing.expect_value(t, err, Capture_Error.Bad_Monitor)
}

@(test)
test_decode_cut_short :: proc(t: ^testing.T) {
	monitors := [1]Test_Monitor{{0, 0, 100, 100, true}}
	buf := test_header(100, 100, 400, 1, monitors[:], 99 * 400 + 400)

	_, _, err := decode_header(buf[:CAPTURE_FIXED - 1])
	testing.expect_value(t, err, Capture_Error.Bad_Length)

	_, _, err = decode_header(buf[:CAPTURE_FIXED + 4])
	testing.expect_value(t, err, Capture_Error.Bad_Length)
}
