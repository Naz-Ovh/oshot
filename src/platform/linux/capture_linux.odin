package platform_linux

import "../../raster"
import "base:runtime"
import "core:encoding/endian"
import "core:math"
import "core:sys/linux"

// Maximum number of monitors in a capture.
MAX_MONITORS :: 16
// Maximum width or height of a capture.
MAX_SIDE :: 32768
// Maximum pixel count of a capture.
MAX_PIXELS :: 268_435_455

// Bytes of the fixed capture header before the monitor table.
CAPTURE_FIXED :: 28
// Bytes of each monitor record.
CAPTURE_MONITOR_BYTES :: 20
// Largest possible header: fixed part, every monitor, and pixel_bytes.
CAPTURE_HEADER_MAX :: CAPTURE_FIXED + MAX_MONITORS * CAPTURE_MONITOR_BYTES + 4

// One monitor's logical rectangle and its slice in capture pixels.
Monitor :: struct {
	x, y, w, h: i32,
	primary:    bool,
	slice:      raster.Rect,
}

// The decoded fixed part and monitor table of a capture stream.
Capture_Header :: struct {
	width, height, byte_stride: i32,
	scale:                      f32,
	monitors:                   [MAX_MONITORS]Monitor,
	monitor_count:              int,
	pixel_bytes:                int,
}

// Capture_Error names the ways a capture stream can be rejected.
Capture_Error :: enum u8 {
	None,
	Bad_Magic,
	Bad_Version,
	Bad_Size,
	Bad_Scale,
	Bad_Monitor,
	Bad_Length,
	Truncated,
}

// Decodes and validates the fixed part and the monitor table from bytes.
@(require_results)
decode_header :: proc(bytes: []u8) -> (h: Capture_Header, used: int, err: Capture_Error) {
	if len(bytes) < CAPTURE_FIXED {
		return {}, 0, .Bad_Length
	}
	if bytes[0] != 'O' || bytes[1] != 'S' || bytes[2] != 'H' || bytes[3] != 'T' {
		return {}, 0, .Bad_Magic
	}
	version := endian.unchecked_get_u32le(bytes[4:8])
	if version != 1 {
		return {}, 0, .Bad_Version
	}
	width := i64(endian.unchecked_get_u32le(bytes[8:12]))
	height := i64(endian.unchecked_get_u32le(bytes[12:16]))
	byte_stride := i64(endian.unchecked_get_u32le(bytes[16:20]))
	scale := transmute(f32)endian.unchecked_get_u32le(bytes[20:24])
	monitor_count := int(endian.unchecked_get_u32le(bytes[24:28]))

	if width < 1 || width > MAX_SIDE || height < 1 || height > MAX_SIDE {
		return {}, 0, .Bad_Size
	}
	if width * height > MAX_PIXELS {
		return {}, 0, .Bad_Size
	}
	if byte_stride < width * 4 || byte_stride > width * 4 + 256 || byte_stride % 4 != 0 {
		return {}, 0, .Bad_Size
	}
	if !(scale >= 0.5 && scale <= 8) {
		return {}, 0, .Bad_Scale
	}
	if monitor_count < 1 || monitor_count > MAX_MONITORS {
		return {}, 0, .Bad_Monitor
	}
	required := CAPTURE_FIXED + monitor_count * CAPTURE_MONITOR_BYTES + 4
	if len(bytes) < required {
		return {}, 0, .Bad_Length
	}

	h.width = i32(width)
	h.height = i32(height)
	h.byte_stride = i32(byte_stride)
	h.scale = scale
	h.monitor_count = monitor_count

	primaries := 0
	scale64 := f64(scale)
	for i in 0 ..< monitor_count {
		base := CAPTURE_FIXED + i * CAPTURE_MONITOR_BYTES
		m: Monitor
		m.x = i32(endian.unchecked_get_u32le(bytes[base + 0:base + 4]))
		m.y = i32(endian.unchecked_get_u32le(bytes[base + 4:base + 8]))
		m.w = i32(endian.unchecked_get_u32le(bytes[base + 8:base + 12]))
		m.h = i32(endian.unchecked_get_u32le(bytes[base + 12:base + 16]))
		m.primary = endian.unchecked_get_u32le(bytes[base + 16:base + 20]) != 0
		if m.w <= 0 || m.h <= 0 || m.x < 0 || m.y < 0 {
			return {}, 0, .Bad_Monitor
		}
		if m.primary {
			primaries += 1
			if primaries > 1 {
				return {}, 0, .Bad_Monitor
			}
		}

		ux0 := i64(math.round(f64(m.x) * scale64))
		uy0 := i64(math.round(f64(m.y) * scale64))
		ux1 := i64(math.round(f64(i64(m.x) + i64(m.w)) * scale64))
		uy1 := i64(math.round(f64(i64(m.y) + i64(m.h)) * scale64))
		x0, y0 := ux0, uy0
		x1 := min(ux1, width)
		y1 := min(uy1, height)
		clamped_w := x1 - x0
		clamped_h := y1 - y0
		if clamped_w <= 0 || clamped_h <= 0 {
			return {}, 0, .Bad_Monitor
		}
		if (ux1 - ux0) - clamped_w > 2 || (uy1 - uy0) - clamped_h > 2 {
			return {}, 0, .Bad_Monitor
		}
		m.slice = raster.Rect{i32(x0), i32(y0), i32(clamped_w), i32(clamped_h)}
		h.monitors[i] = m
	}

	pixel_bytes := i64(endian.unchecked_get_u32le(bytes[required - 4:required]))
	expected := (height - 1) * byte_stride + width * 4
	if pixel_bytes != expected {
		return {}, 0, .Bad_Length
	}
	h.pixel_bytes = int(pixel_bytes)
	return h, required, .None
}

// Reads the header and pixels from fd and converts them; the buffer is allocated with allocator.
@(require_results)
read_capture :: proc(
	fd: linux.Fd,
	allocator: runtime.Allocator,
) -> (
	h: Capture_Header,
	image: raster.Pixels,
	err: Error,
) {
	header_buf: [CAPTURE_HEADER_MAX]u8
	if read_err := read_exact(fd, header_buf[:CAPTURE_FIXED]); read_err != nil {
		return {}, {}, read_err
	}
	count := int(endian.unchecked_get_u32le(header_buf[24:28]))
	if count < 1 || count > MAX_MONITORS {
		_, _, decode_err := decode_header(header_buf[:CAPTURE_FIXED])
		return {}, {}, decode_err
	}
	total := CAPTURE_FIXED + count * CAPTURE_MONITOR_BYTES + 4
	if read_err := read_exact(fd, header_buf[CAPTURE_FIXED:total]); read_err != nil {
		return {}, {}, read_err
	}
	decoded, _, decode_err := decode_header(header_buf[:total])
	if decode_err != .None {
		return {}, {}, decode_err
	}
	h = decoded

	words := (h.pixel_bytes + 3) / 4
	buf, alloc_err := make([]u32, words, allocator)
	if alloc_err != nil {
		return {}, {}, alloc_err
	}
	pixel_bytes_view := ([^]u8)(raw_data(buf))[:h.pixel_bytes]
	if read_err := read_exact(fd, pixel_bytes_view); read_err != nil {
		delete(buf, allocator)
		return {}, {}, read_err
	}
	converted, ok := raster.rgba_rows_to_argb_in_place(buf, h.width, h.height, h.byte_stride)
	if !ok {
		delete(buf, allocator)
		return {}, {}, Capture_Error.Bad_Length
	}
	return h, converted, nil
}

// Reads exactly len(dst) bytes, retrying on EINTR and reporting a short stream.
@(private)
read_exact :: proc(fd: linux.Fd, dst: []u8) -> Error {
	pos := 0
	for pos < len(dst) {
		n, err := linux.read(fd, dst[pos:])
		if err == .EINTR {
			continue
		}
		if err != nil {
			return err
		}
		if n == 0 {
			return Capture_Error.Truncated
		}
		pos += n
	}
	return nil
}
