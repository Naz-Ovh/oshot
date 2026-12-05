package platform_linux

import "../../raster"
import "core:sys/linux"
import "wayland"

// Screen is one fullscreen window on one monitor, with two shared-memory buffers.
Screen :: struct {
	monitor:        Monitor, // from the capture header, with its slice
	capture:        raster.Pixels, // the whole capture, copied into buffer 0 on show
	output:         int, // index into Display.outputs
	surface:        u32,
	xdg_surface:    u32,
	toplevel:       u32,
	viewport:       u32,
	frame_callback: u32,
	configured:     bool,
	shown:          bool,
	pool:           u32,
	buffers:        [2]u32,
	busy:           [2]bool,
	memfd:          linux.Fd,
	memfd_open:     bool,
	mapping:        rawptr,
	mapping_bytes:  uint,
	buffer_pixels:  [2]raster.Pixels,
}

// Screen_Error names screen creation failures.
Screen_Error :: enum u8 {
	None,
	No_Matching_Output,
}

// Creates the fullscreen surface, viewport, opaque region and buffers for one monitor.
@(require_results)
screen_open :: proc(d: ^Display, s: ^Screen) -> (err: Error) {
	s.output = -1
	for i in 0 ..< d.output_count {
		out := &d.outputs[i]
		if out.have_pos &&
		   out.have_size &&
		   out.x == s.monitor.x &&
		   out.y == s.monitor.y &&
		   out.w == s.monitor.w &&
		   out.h == s.monitor.h {
			s.output = i
			break
		}
	}
	if s.output < 0 {
		return Screen_Error.No_Matching_Output
	}
	out := &d.outputs[s.output]
	defer if err != nil {
		screen_close(d, s)
	}

	s.surface = create_child(d, d.compositor, WL_COMPOSITOR_REQUEST_CREATE_SURFACE, 0) or_return
	s.xdg_surface = create_child(
		d,
		d.wm_base,
		XDG_WM_BASE_REQUEST_GET_XDG_SURFACE,
		s.surface,
	) or_return
	s.toplevel = create_child(d, s.xdg_surface, XDG_SURFACE_REQUEST_GET_TOPLEVEL, 0) or_return

	m: wayland.Message
	wayland.message_begin(&m, s.toplevel, XDG_TOPLEVEL_REQUEST_SET_TITLE)
	wayland.put_string(&m, "Oshot")
	wayland.send(&d.conn, &m) or_return
	wayland.message_begin(&m, s.toplevel, XDG_TOPLEVEL_REQUEST_SET_APP_ID)
	wayland.put_string(&m, "oshot")
	wayland.send(&d.conn, &m) or_return
	request_uint(d, s.toplevel, XDG_TOPLEVEL_REQUEST_SET_FULLSCREEN, out.wl_output) or_return

	s.viewport = create_child(
		d,
		d.viewporter,
		WP_VIEWPORTER_REQUEST_GET_VIEWPORT,
		s.surface,
	) or_return

	region := create_child(d, d.compositor, WL_COMPOSITOR_REQUEST_CREATE_REGION, 0) or_return
	request_quad(
		d,
		region,
		WL_REGION_REQUEST_ADD,
		0,
		0,
		s.monitor.slice.w,
		s.monitor.slice.h,
	) or_return
	wayland.message_begin(&m, s.surface, WL_SURFACE_REQUEST_SET_OPAQUE_REGION)
	wayland.put_object(&m, region)
	wayland.send(&d.conn, &m) or_return
	request_empty(d, region, WL_REGION_REQUEST_DESTROY) or_return

	request_empty(d, s.surface, WL_SURFACE_REQUEST_COMMIT) or_return
	create_buffers(d, s) or_return
	return wayland.flush(&d.conn)
}

// Acknowledges a configure and presents the first frame once.
@(require_results)
screen_configure :: proc(d: ^Display, s: ^Screen, serial: u32) -> Error {
	request_uint(d, s.xdg_surface, XDG_SURFACE_REQUEST_ACK_CONFIGURE, serial) or_return
	s.configured = true
	if !s.shown {
		screen_present(d, s) or_return
	}
	return wayland.flush(&d.conn)
}

// Copies the monitor's slice into buffer 0, sets the destination and commits.
@(private, require_results)
screen_present :: proc(d: ^Display, s: ^Screen) -> Error {
	slice := s.monitor.slice
	raster.copy_rect(s.buffer_pixels[0], 0, 0, s.capture, slice)
	request_pair(
		d,
		s.viewport,
		WP_VIEWPORT_REQUEST_SET_DESTINATION,
		s.monitor.w,
		s.monitor.h,
	) or_return

	m: wayland.Message
	wayland.message_begin(&m, s.surface, WL_SURFACE_REQUEST_ATTACH)
	wayland.put_object(&m, s.buffers[0])
	wayland.put_int(&m, 0)
	wayland.put_int(&m, 0)
	wayland.send(&d.conn, &m) or_return
	request_quad(d, s.surface, WL_SURFACE_REQUEST_DAMAGE_BUFFER, 0, 0, slice.w, slice.h) or_return

	s.frame_callback = create_child(d, s.surface, WL_SURFACE_REQUEST_FRAME, 0) or_return
	s.busy[0] = true
	s.shown = true
	return request_empty(d, s.surface, WL_SURFACE_REQUEST_COMMIT)
}

// Clears the busy flag when the compositor releases a buffer.
screen_buffer_release :: proc(s: ^Screen, buffer: u32) {
	for id, i in s.buffers {
		if id != 0 && id == buffer {
			s.busy[i] = false
			return
		}
	}
}

// Clears the pending frame callback when it completes.
screen_frame_done :: proc(s: ^Screen, callback: u32) {
	if s.frame_callback != 0 && s.frame_callback == callback {
		s.frame_callback = 0
	}
}

// Allocates a single memfd pool with two ARGB8888 buffers the size of the monitor's slice.
@(private, require_results)
create_buffers :: proc(d: ^Display, s: ^Screen) -> (err: Error) {
	width := s.monitor.slice.w
	height := s.monitor.slice.h
	if width <= 0 || height <= 0 {
		return linux.Errno.EINVAL
	}
	stride := width * 4
	size := i64(stride) * i64(height)
	fd, fd_err := linux.memfd_create("oshot-screen", {.CLOEXEC})
	if fd_err != nil {
		return fd_err
	}
	s.memfd = fd
	s.memfd_open = true
	if trunc_err := linux.ftruncate(fd, size * 2); trunc_err != nil {
		return trunc_err
	}
	mapping, map_err := linux.mmap(0, uint(size * 2), {.READ, .WRITE}, {.SHARED}, fd, 0)
	if map_err != nil {
		return map_err
	}
	s.mapping = mapping
	s.mapping_bytes = uint(size * 2)

	words := int(width) * int(height)
	base := ([^]u32)(mapping)
	s.buffer_pixels[0] = raster.Pixels {
		data   = base[:words],
		width  = width,
		height = height,
		stride = width,
	}
	s.buffer_pixels[1] = raster.Pixels {
		data   = base[words:][:words],
		width  = width,
		height = height,
		stride = width,
	}

	pool, pool_err := wayland.new_id(&d.conn)
	if pool_err != nil {
		return pool_err
	}
	dup_fd, dup_err := linux.dup(fd)
	if dup_err != nil {
		return dup_err
	}
	m: wayland.Message
	wayland.message_begin(&m, d.shm, WL_SHM_REQUEST_CREATE_POOL)
	wayland.put_new_id(&m, pool)
	if !wayland.put_fd(&m, i32(dup_fd)) {
		_ = linux.close(dup_fd)
		return wayland.Error(wayland.Wayland_Error.Too_Many_Fds)
	}
	wayland.put_int(&m, i32(size * 2))
	wayland.send(&d.conn, &m) or_return
	s.pool = pool

	for i in 0 ..< 2 {
		buffer, buffer_err := wayland.new_id(&d.conn)
		if buffer_err != nil {
			return buffer_err
		}
		wayland.message_begin(&m, s.pool, WL_SHM_POOL_REQUEST_CREATE_BUFFER)
		wayland.put_new_id(&m, buffer)
		wayland.put_int(&m, i32(size) * i32(i))
		wayland.put_int(&m, width)
		wayland.put_int(&m, height)
		wayland.put_int(&m, stride)
		wayland.put_uint(&m, SHM_FORMAT_ARGB8888)
		wayland.send(&d.conn, &m) or_return
		s.buffers[i] = buffer
	}
	return nil
}

// Destroys the screen's objects and unmaps its buffers; safe on a partly opened screen.
screen_close :: proc(d: ^Display, s: ^Screen) {
	if d.conn.open {
		if s.viewport != 0 {
			_ = request_empty(d, s.viewport, WP_VIEWPORT_REQUEST_DESTROY)
		}
		if s.toplevel != 0 {
			_ = request_empty(d, s.toplevel, XDG_TOPLEVEL_REQUEST_DESTROY)
		}
		if s.xdg_surface != 0 {
			_ = request_empty(d, s.xdg_surface, XDG_SURFACE_REQUEST_DESTROY)
		}
		for id in s.buffers {
			if id != 0 {
				_ = request_empty(d, id, WL_BUFFER_REQUEST_DESTROY)
			}
		}
		if s.pool != 0 {
			_ = request_empty(d, s.pool, WL_SHM_POOL_REQUEST_DESTROY)
		}
		if s.surface != 0 {
			_ = request_empty(d, s.surface, WL_SURFACE_REQUEST_DESTROY)
		}
		_ = wayland.flush(&d.conn)
	}
	if s.mapping != nil && s.mapping_bytes > 0 {
		_ = linux.munmap(s.mapping, s.mapping_bytes)
	}
	if s.memfd_open {
		_ = linux.close(s.memfd)
	}
	s^ = {}
}
