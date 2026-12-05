package platform_linux

import "core:sys/linux"
import "wayland"

// Maximum outputs a display may advertise.
MAX_OUTPUTS :: 16

// Output is one wl_output with its zxdg_output_v1 logical rectangle.
Output :: struct {
	name:       u32, // registry global name
	wl_output:  u32,
	xdg_output: u32,
	version:    u32, // bound wl_output version
	x, y, w, h: i32, // logical, from zxdg_output_v1
	have_pos:   bool,
	have_size:  bool,
}

// Display is one Wayland connection and the globals the editor uses.
Display :: struct {
	conn:            wayland.Connection,
	registry:        u32,
	compositor:      u32,
	shm:             u32,
	wm_base:         u32,
	seat:            u32,
	viewporter:      u32,
	output_manager:  u32,
	cursor_manager:  u32,
	data_device_mgr: u32,
	outputs:         [MAX_OUTPUTS]Output,
	output_count:    int,
	pointer:         u32,
	keyboard:        u32,
	cursor_device:   u32,
	seat_version:    u32,
}

// Display_Error names display start-up failures.
Display_Error :: enum u8 {
	None,
	Protocol_Missing,
}

// Opens a Wayland connection, binds the needed globals and reads each output's logical rectangle.
@(require_results)
display_open :: proc(d: ^Display, allocator := context.allocator) -> (err: Error) {
	d^ = {}
	connect_err := wayland.connect(&d.conn, allocator)
	if connect_err != nil {
		return connect_err
	}
	defer if err != nil {
		display_close(d)
	}
	d.registry = wayland.get_registry(&d.conn) or_return
	roundtrip(d) or_return
	if d.compositor == 0 ||
	   d.shm == 0 ||
	   d.wm_base == 0 ||
	   d.viewporter == 0 ||
	   d.output_manager == 0 {
		return Display_Error.Protocol_Missing
	}
	for i in 0 ..< d.output_count {
		out := &d.outputs[i]
		out.xdg_output = create_child(
			d,
			d.output_manager,
			ZXDG_OUTPUT_MANAGER_V1_REQUEST_GET_XDG_OUTPUT,
			out.wl_output,
		) or_return
	}
	roundtrip(d) or_return
	return nil
}

// Destroys every object this display created, flushes, and closes the connection; safe on a partial open.
display_close :: proc(d: ^Display) {
	if !d.conn.open {
		d^ = {}
		return
	}
	for i in 0 ..< d.output_count {
		out := &d.outputs[i]
		if out.xdg_output != 0 {
			_ = request_empty(d, out.xdg_output, ZXDG_OUTPUT_V1_REQUEST_DESTROY)
		}
		if out.wl_output != 0 && out.version >= 3 {
			_ = request_empty(d, out.wl_output, WL_OUTPUT_REQUEST_RELEASE)
		}
	}
	if d.cursor_device != 0 {
		_ = request_empty(d, d.cursor_device, WP_CURSOR_SHAPE_DEVICE_V1_REQUEST_DESTROY)
	}
	if d.pointer != 0 && d.seat_version >= 3 {
		_ = request_empty(d, d.pointer, WL_POINTER_REQUEST_RELEASE)
	}
	if d.keyboard != 0 && d.seat_version >= 3 {
		_ = request_empty(d, d.keyboard, WL_KEYBOARD_REQUEST_RELEASE)
	}
	if d.seat != 0 && d.seat_version >= 5 {
		_ = request_empty(d, d.seat, WL_SEAT_REQUEST_RELEASE)
	}
	if d.viewporter != 0 {
		_ = request_empty(d, d.viewporter, WP_VIEWPORTER_REQUEST_DESTROY)
	}
	if d.output_manager != 0 {
		_ = request_empty(d, d.output_manager, ZXDG_OUTPUT_MANAGER_V1_REQUEST_DESTROY)
	}
	if d.cursor_manager != 0 {
		_ = request_empty(d, d.cursor_manager, WP_CURSOR_SHAPE_MANAGER_V1_REQUEST_DESTROY)
	}
	if d.wm_base != 0 {
		_ = request_empty(d, d.wm_base, XDG_WM_BASE_REQUEST_DESTROY)
	}
	_ = wayland.flush(&d.conn)
	wayland.close(&d.conn)
	d^ = {}
}

// Performs one sync roundtrip, binding globals and reading output rectangles as events arrive.
@(private)
roundtrip :: proc(d: ^Display) -> Error {
	callback := wayland.sync(&d.conn) or_return
	wayland.flush(&d.conn) or_return
	for {
		wayland.wait_readable(&d.conn, 1000) or_return
		_, read_err := wayland.read_events(&d.conn)
		if read_err != nil {
			return read_err
		}
		for {
			ev, ok, event_err := wayland.next_event(&d.conn)
			if event_err != nil {
				return event_err
			}
			if !ok {
				break
			}
			if ev.object == callback {
				return nil
			}
			startup_event(d, &ev) or_return
		}
	}
}

// Handles the events that can arrive during start-up: globals, outputs and early input events.
@(private)
startup_event :: proc(d: ^Display, ev: ^wayland.Event) -> Error {
	if ev.object == d.registry && ev.opcode == wayland.REGISTRY_GLOBAL {
		g, ge := wayland.read_global(ev)
		if ge != .None {
			return wayland.Error(ge)
		}
		bind_global(d, g) or_return
		return nil
	}
	// The seat advertises capabilities right after it is bound; create input objects now.
	if d.seat != 0 && ev.object == d.seat && ev.opcode == WL_SEAT_EVENT_CAPABILITIES {
		caps := read_uint(ev) or_return
		update_seat(d, caps) or_return
		return nil
	}
	// Close the keymap fd if the compositor answers get_keyboard during start-up.
	if d.keyboard != 0 && ev.object == d.keyboard && ev.opcode == WL_KEYBOARD_EVENT_KEYMAP {
		_ = read_uint(ev) or_return
		_ = read_uint(ev) or_return
		fd, fd_err := wayland.take_fd(&d.conn)
		if fd_err != nil {
			return fd_err
		}
		_ = linux.close(fd)
		return nil
	}
	for i in 0 ..< d.output_count {
		out := &d.outputs[i]
		if out.xdg_output == 0 || ev.object != out.xdg_output {
			continue
		}
		switch ev.opcode {
		case ZXDG_OUTPUT_V1_EVENT_LOGICAL_POSITION:
			out.x = read_int(ev) or_return
			out.y = read_int(ev) or_return
			out.have_pos = true
		case ZXDG_OUTPUT_V1_EVENT_LOGICAL_SIZE:
			out.w = read_int(ev) or_return
			out.h = read_int(ev) or_return
			out.have_size = true
		case:
		}
		return nil
	}
	return nil
}

// Binds a supported global at the version this editor understands.
@(private)
bind_global :: proc(d: ^Display, g: wayland.Global) -> Error {
	switch g.interface {
	case WL_COMPOSITOR_INTERFACE:
		if d.compositor == 0 {
			d.compositor = wayland.bind(
				&d.conn,
				d.registry,
				g.name,
				g.interface,
				min(6, g.version),
			) or_return
		}
	case WL_SHM_INTERFACE:
		if d.shm == 0 {
			d.shm = wayland.bind(&d.conn, d.registry, g.name, g.interface, 1) or_return
		}
	case XDG_WM_BASE_INTERFACE:
		if d.wm_base == 0 {
			d.wm_base = wayland.bind(
				&d.conn,
				d.registry,
				g.name,
				g.interface,
				min(6, g.version),
			) or_return
		}
	case WL_SEAT_INTERFACE:
		if d.seat == 0 {
			version := min(7, g.version)
			d.seat = wayland.bind(&d.conn, d.registry, g.name, g.interface, version) or_return
			d.seat_version = version
		}
	case WP_VIEWPORTER_INTERFACE:
		if d.viewporter == 0 {
			d.viewporter = wayland.bind(&d.conn, d.registry, g.name, g.interface, 1) or_return
		}
	case WP_CURSOR_SHAPE_MANAGER_V1_INTERFACE:
		if d.cursor_manager == 0 {
			d.cursor_manager = wayland.bind(&d.conn, d.registry, g.name, g.interface, 1) or_return
		}
	case ZXDG_OUTPUT_MANAGER_V1_INTERFACE:
		if d.output_manager == 0 {
			d.output_manager = wayland.bind(
				&d.conn,
				d.registry,
				g.name,
				g.interface,
				min(3, g.version),
			) or_return
		}
	case WL_DATA_DEVICE_MANAGER_INTERFACE:
		if d.data_device_mgr == 0 {
			d.data_device_mgr = wayland.bind(
				&d.conn,
				d.registry,
				g.name,
				g.interface,
				min(3, g.version),
			) or_return
		}
	case WL_OUTPUT_INTERFACE:
		if d.output_count < MAX_OUTPUTS {
			version := min(4, g.version)
			id := wayland.bind(&d.conn, d.registry, g.name, g.interface, version) or_return
			out := &d.outputs[d.output_count]
			out^ = {
				name      = g.name,
				wl_output = id,
				version   = version,
			}
			d.output_count += 1
		}
	case:
	}
	return nil
}

// Queues a request with no arguments.
@(private, require_results)
request_empty :: proc(d: ^Display, object: u32, opcode: u16) -> Error {
	m: wayland.Message
	wayland.message_begin(&m, object, opcode)
	return wayland.send(&d.conn, &m)
}

// Queues a request containing one unsigned argument.
@(private, require_results)
request_uint :: proc(d: ^Display, object: u32, opcode: u16, value: u32) -> Error {
	m: wayland.Message
	wayland.message_begin(&m, object, opcode)
	wayland.put_uint(&m, value)
	return wayland.send(&d.conn, &m)
}

// Queues a request containing two signed arguments.
@(private, require_results)
request_pair :: proc(d: ^Display, object: u32, opcode: u16, a, b: i32) -> Error {
	m: wayland.Message
	wayland.message_begin(&m, object, opcode)
	wayland.put_int(&m, a)
	wayland.put_int(&m, b)
	return wayland.send(&d.conn, &m)
}

// Queues a request containing four signed arguments.
@(private, require_results)
request_quad :: proc(d: ^Display, object: u32, opcode: u16, a, b, c, e: i32) -> Error {
	m: wayland.Message
	wayland.message_begin(&m, object, opcode)
	wayland.put_int(&m, a)
	wayland.put_int(&m, b)
	wayland.put_int(&m, c)
	wayland.put_int(&m, e)
	return wayland.send(&d.conn, &m)
}

// Creates a protocol object with one parent object argument.
@(private, require_results)
create_child :: proc(d: ^Display, parent: u32, opcode: u16, object: u32) -> (id: u32, err: Error) {
	id = wayland.new_id(&d.conn) or_return
	m: wayland.Message
	wayland.message_begin(&m, parent, opcode)
	wayland.put_new_id(&m, id)
	if object != 0 {
		wayland.put_object(&m, object)
	}
	err = wayland.send(&d.conn, &m)
	return
}

// Reads a signed wire argument and converts its error.
@(private, require_results)
read_int :: proc(ev: ^wayland.Event) -> (i32, Error) {
	value, err := wayland.read_int(&ev.args)
	if err != .None {
		return 0, wayland.Error(err)
	}
	return value, nil
}

// Reads an unsigned wire argument and converts its error.
@(private, require_results)
read_uint :: proc(ev: ^wayland.Event) -> (u32, Error) {
	value, err := wayland.read_uint(&ev.args)
	if err != .None {
		return 0, wayland.Error(err)
	}
	return value, nil
}
