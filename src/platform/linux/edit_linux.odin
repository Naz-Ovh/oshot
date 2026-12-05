package platform_linux

import "../../editor"
import "../../raster"
import "../../settings"
import "core:fmt"
import vmem "core:mem/virtual"
import "core:sys/linux"
import "core:time"
import "wayland"

// Epoll tag for Wayland display events.
TAG_DISPLAY :: 0
// Epoll tag for signal events.
TAG_SIGNAL :: 1
// Epoll tag for the key-repeat timer.
TAG_REPEAT :: 2

// Runs the editor on a capture read from stdin; returns the process exit code.
@(require_results)
edit :: proc() -> int {
	started := time.tick_now()

	arena: vmem.Arena
	if arena_err := vmem.arena_init_growing(&arena); arena_err != nil {
		fmt.eprintln("oshot: edit: out of memory")
		return 4
	}
	defer vmem.arena_destroy(&arena)
	allocator := vmem.arena_allocator(&arena)

	header, image, capture_err := read_capture(linux.Fd(0), allocator)
	if capture_err != nil {
		fmt.eprintf("oshot: edit: bad capture (%v)\n", capture_err)
		return 3
	}

	mask: linux.Sig_Set
	sig_add(&mask, int(linux.Signal.SIGINT))
	sig_add(&mask, int(linux.Signal.SIGTERM))
	_ = linux.rt_sigprocmask(.SIG_BLOCK, &mask, nil)
	signal_fd, signal_err := signalfd(&mask, i32(SFD_NONBLOCK | SFD_CLOEXEC))
	if signal_err != nil {
		fmt.eprintf("oshot: edit: signalfd: %v\n", signal_err)
		return 4
	}
	defer _ = linux.close(signal_fd)
	pipe_mask: linux.Sig_Set
	sig_add(&pipe_mask, int(linux.Signal.SIGPIPE))
	_ = linux.rt_sigprocmask(.SIG_BLOCK, &pipe_mask, nil)

	display: Display
	if display_err := display_open(&display, allocator); display_err != nil {
		fmt.eprintf("oshot: edit: %v\n", display_err)
		return 4
	}
	defer display_close(&display)

	screens, make_err := make([]Screen, header.monitor_count, allocator)
	if make_err != nil {
		fmt.eprintln("oshot: edit: out of memory")
		return 4
	}
	slices, slices_err := make([]raster.Rect, header.monitor_count, allocator)
	if slices_err != nil {
		fmt.eprintln("oshot: edit: out of memory")
		return 4
	}
	for i in 0 ..< header.monitor_count {
		screens[i].monitor = header.monitors[i]
		slices[i] = header.monitors[i].slice
		if screen_err := screen_open(&display, &screens[i]); screen_err != nil {
			fmt.eprintf("oshot: edit: %v\n", screen_err)
			return 4
		}
	}
	defer {
		for i in 0 ..< header.monitor_count {
			screen_close(&display, &screens[i])
		}
	}

	state: editor.State
	if init_err := editor.init(&state, image, slices, header.scale, allocator, context.allocator);
	   init_err != nil {
		fmt.eprintln("oshot: edit: out of memory")
		return 4
	}
	te: Text_Engine
	defer text_engine_unload(&te)
	defer editor.destroy_heap(&state)

	cfg := load_settings()
	defer settings.destroy(&cfg)
	apply_settings(&state, cfg)

	inp: Input
	if inp_err := input_init(&inp); inp_err != nil {
		fmt.eprintf("oshot: edit: input: %v\n", inp_err)
		return 4
	}
	defer input_destroy(&inp)
	if seat_err := update_seat(&display, display.seat_capabilities); seat_err != nil {
		fmt.eprintf("oshot: edit: input: %v\n", seat_err)
		return 4
	}

	epfd, epoll_err := linux.epoll_create1({.FDCLOEXEC})
	if epoll_err != nil {
		fmt.eprintf("oshot: edit: epoll: %v\n", epoll_err)
		return 4
	}
	defer _ = linux.close(epfd)
	if add_err := add_epoll(epfd, display.conn.fd, TAG_DISPLAY); add_err != nil {
		fmt.eprintf("oshot: edit: epoll: %v\n", add_err)
		return 4
	}
	if add_err := add_epoll(epfd, signal_fd, TAG_SIGNAL); add_err != nil {
		fmt.eprintf("oshot: edit: epoll: %v\n", add_err)
		return 4
	}
	if add_err := add_epoll(epfd, inp.repeat_timer, TAG_REPEAT); add_err != nil {
		fmt.eprintf("oshot: edit: epoll: %v\n", add_err)
		return 4
	}

	clipboard: Clipboard
	clipboard_attach(&clipboard, epfd)

	shown_reported := false
	cursor_shown := state.cursor
	exit_code := 0
	events: [MAX_EVENTS]editor.Event
	ready: [8]linux.EPoll_Event
	loop: for {
		free_all(context.temp_allocator)
		if flush_err := wayland.flush(&display.conn); flush_err != nil {
			fmt.eprintf("oshot: edit: %v\n", flush_err)
			exit_code = 5
			break loop
		}
		n, wait_err := linux.epoll_wait(epfd, raw_data(ready[:]), i32(len(ready)), -1)
		if wait_err == .EINTR {
			continue
		}
		if wait_err != nil {
			fmt.eprintf("oshot: edit: epoll: %v\n", wait_err)
			exit_code = 4
			break loop
		}

		count := 0
		finish := editor.Finish.None
		stop := false
		for i in 0 ..< int(n) {
			tag := ready[i].data.u64
			if tag == TAG_SIGNAL {
				buf: [SIGNALFD_SIGINFO_SIZE]u8
				_, _ = linux.read(signal_fd, buf[:])
				stop = true
				break
			}
			if tag == TAG_REPEAT {
				input_read_repeat(&inp, &events, &count)
				continue
			}
			if clipboard_outgoing(&clipboard, tag) {
				continue
			}
			_, read_err := wayland.read_events(&display.conn)
			if read_err != nil {
				print_event_error(&display, read_err)
				exit_code = 5
				stop = true
				break
			}
			stopped, handle_err := drain_events(
				&display,
				screens,
				&state,
				&inp,
				&clipboard,
				&events,
				&count,
			)
			if handle_err != nil {
				print_event_error(&display, handle_err)
				exit_code = 5
				stop = true
				break
			}
			if stopped {
				stop = true
				break
			}
		}
		if stop {
			break loop
		}

		if count > 0 {
			result := editor.update(&state, events[:count])
			if !raster.rect_empty(result.dirty) {
				queue_damage(screens, result.dirty)
			}
			if result.cursor != cursor_shown {
				cursor_shown = result.cursor
				if cursor_err := set_cursor_shape(&display, &inp, result.cursor);
				   cursor_err != nil {
					fmt.eprintf("oshot: edit: %v\n", cursor_err)
				}
			}
			finish = result.finish
			// Rasterize text runs and feed the answers back before presenting.
			if len(result.text_requests) > 0 {
				apply_text_requests(&state, &te, result.text_requests, screens)
			}
		}

		if present_err := present(&display, &state, screens); present_err != nil {
			fmt.eprintf("oshot: edit: %v\n", present_err)
			exit_code = 5
			break loop
		}
		if !shown_reported && all_shown(screens) {
			shown_reported = true
			ms := time.duration_milliseconds(time.tick_since(started))
			fmt.eprintf("oshot: edit: shown in %.1f ms\n", ms)
		}
		if clipboard.cancelled {
			break loop
		}

		switch finish {
		case .None:
		case .Cancel:
			break loop
		case .Copy:
			// The text engine must not stay loaded while serving the clipboard.
			text_engine_unload(&te)
			exit_code = finish_copy(&display, &state, &inp, &clipboard, screens, epfd)
			break loop
		case .Save:
			if finish_save(&state, cfg) {
				break loop
			}
		}
	}
	return exit_code
}

// Drains all pending Wayland events into editor events; stopped is true on close or error.
@(private, require_results)
drain_events :: proc(
	d: ^Display,
	screens: []Screen,
	state: ^editor.State,
	inp: ^Input,
	clipboard: ^Clipboard,
	events: ^[MAX_EVENTS]editor.Event,
	count: ^int,
) -> (
	stopped: bool,
	err: Error,
) {
	for {
		ev, ok, event_err := wayland.next_event(&d.conn)
		if event_err != nil {
			return true, event_err
		}
		if !ok {
			return false, nil
		}
		handled, clip_err := clipboard_event(clipboard, d, &ev)
		if clip_err != nil {
			return true, clip_err
		}
		if handled {
			continue
		}
		stop, ev_err := handle_event(d, screens, state, inp, &ev, events, count)
		if ev_err != nil {
			return true, ev_err
		}
		if stop {
			return true, nil
		}
	}
}

// Prints an event-loop error, with the shell's message for protocol errors.
@(private)
print_event_error :: proc(d: ^Display, err: Error) {
	if we, is_wayland := err.(wayland.Error); is_wayland {
		if w_err, is_w := we.(wayland.Wayland_Error); is_w && w_err == .Protocol_Error {
			fmt.eprintf("oshot: edit: %s\n", wayland.error_message(&d.conn))
			return
		}
	}
	fmt.eprintf("oshot: edit: %v\n", err)
}

// Handles one Wayland event; stop is true when the editor should exit.
@(private, require_results)
handle_event :: proc(
	d: ^Display,
	screens: []Screen,
	state: ^editor.State,
	inp: ^Input,
	ev: ^wayland.Event,
	events: ^[MAX_EVENTS]editor.Event,
	count: ^int,
) -> (
	stop: bool,
	err: Error,
) {
	if ev.object == d.wm_base && ev.opcode == XDG_WM_BASE_EVENT_PING {
		serial := read_uint(ev) or_return
		request_uint(d, d.wm_base, XDG_WM_BASE_REQUEST_PONG, serial) or_return
		return false, nil
	}
	if ev.object == d.seat && ev.opcode == WL_SEAT_EVENT_CAPABILITIES {
		caps := read_uint(ev) or_return
		update_seat(d, caps) or_return
		return false, nil
	}
	if d.keyboard != 0 && ev.object == d.keyboard {
		return keyboard_event(d, inp, ev, events, count)
	}
	if d.pointer != 0 && ev.object == d.pointer {
		return pointer_event(d, screens, state, inp, ev, events, count)
	}
	for i in 0 ..< len(screens) {
		s := &screens[i]
		if s.xdg_surface != 0 &&
		   ev.object == s.xdg_surface &&
		   ev.opcode == XDG_SURFACE_EVENT_CONFIGURE {
			serial := read_uint(ev) or_return
			screen_configure(d, s, serial) or_return
			return false, nil
		}
		if s.toplevel != 0 && ev.object == s.toplevel && ev.opcode == XDG_TOPLEVEL_EVENT_CLOSE {
			return true, nil
		}
		if s.frame_callback != 0 &&
		   ev.object == s.frame_callback &&
		   ev.opcode == WL_CALLBACK_EVENT_DONE {
			screen_frame_done(s, s.frame_callback)
			return false, nil
		}
		for id in s.buffers {
			if id != 0 && ev.object == id && ev.opcode == WL_BUFFER_EVENT_RELEASE {
				screen_buffer_release(s, id)
				return false, nil
			}
		}
	}
	return false, nil
}

// Handles keyboard events: keymap, modifiers, keys and repeat info.
@(private, require_results)
keyboard_event :: proc(
	d: ^Display,
	inp: ^Input,
	ev: ^wayland.Event,
	events: ^[MAX_EVENTS]editor.Event,
	count: ^int,
) -> (
	stop: bool,
	err: Error,
) {
	switch ev.opcode {
	case WL_KEYBOARD_EVENT_KEYMAP:
		_ = read_uint(ev) or_return
		size := read_uint(ev) or_return
		fd, fd_err := wayland.take_fd(&d.conn)
		if fd_err != nil {
			return false, fd_err
		}
		input_keymap(inp, fd, size) or_return
		return false, nil
	case WL_KEYBOARD_EVENT_LEAVE:
		input_set_repeat(inp, false)
		return false, nil
	case WL_KEYBOARD_EVENT_MODIFIERS:
		_ = read_uint(ev) or_return
		depressed := read_uint(ev) or_return
		latched := read_uint(ev) or_return
		locked := read_uint(ev) or_return
		group := read_uint(ev) or_return
		input_modifiers(inp, depressed, latched, locked, group)
		return false, nil
	case WL_KEYBOARD_EVENT_KEY:
		serial := read_uint(ev) or_return
		_ = read_uint(ev) or_return
		key := read_uint(ev) or_return
		pstate := read_uint(ev) or_return
		if pstate != INPUT_STATE_PRESSED {
			if inp.repeating && inp.repeat_key == key {
				input_set_repeat(inp, false)
			}
			return false, nil
		}
		inp.last_serial = serial
		if translate_key(inp, key, events, count) {
			inp.repeat_key = key
			input_set_repeat(inp, true)
		}
		return false, nil
	case WL_KEYBOARD_EVENT_REPEAT_INFO:
		rate := read_int(ev) or_return
		delay := read_int(ev) or_return
		input_repeat_info(inp, rate, delay)
		return false, nil
	case:
		return false, nil
	}
}

// Handles pointer enter/leave/motion/button, converting to editor events.
@(private, require_results)
pointer_event :: proc(
	d: ^Display,
	screens: []Screen,
	state: ^editor.State,
	inp: ^Input,
	ev: ^wayland.Event,
	events: ^[MAX_EVENTS]editor.Event,
	count: ^int,
) -> (
	stop: bool,
	err: Error,
) {
	switch ev.opcode {
	case WL_POINTER_EVENT_ENTER:
		serial := read_uint(ev) or_return
		surface := read_uint(ev) or_return
		x := read_int(ev) or_return
		y := read_int(ev) or_return
		inp.last_serial = serial
		inp.enter_serial = serial
		inp.pointer_surface = surface_index(screens, surface)
		pointer_move(screens, inp, f32(x) / 256.0, f32(y) / 256.0, events, count)
		set_cursor_shape(d, inp, state.cursor) or_return
		return false, nil
	case WL_POINTER_EVENT_LEAVE:
		_ = read_uint(ev) or_return
		_ = read_uint(ev) or_return
		inp.pointer_surface = -1
		inp.enter_serial = 0
		return false, nil
	case WL_POINTER_EVENT_MOTION:
		_ = read_uint(ev) or_return
		x := read_int(ev) or_return
		y := read_int(ev) or_return
		pointer_move(screens, inp, f32(x) / 256.0, f32(y) / 256.0, events, count)
		return false, nil
	case WL_POINTER_EVENT_BUTTON:
		serial := read_uint(ev) or_return
		_ = read_uint(ev) or_return
		button := read_uint(ev) or_return
		pstate := read_uint(ev) or_return
		if button != BTN_LEFT {
			return false, nil
		}
		inp.last_serial = serial
		pressed := pstate == INPUT_STATE_PRESSED
		push_event(events, count, editor.Pointer_Button{pos = inp.pointer_pos, pressed = pressed})
		return false, nil
	case:
		return false, nil
	}
}

// Converts an enter/motion into an editor Pointer_Move using the tracked screen.
@(private)
pointer_move :: proc(
	screens: []Screen,
	inp: ^Input,
	local_x, local_y: f32,
	events: ^[MAX_EVENTS]editor.Event,
	count: ^int,
) {
	if inp.pointer_surface < 0 {
		return
	}
	m := screens[inp.pointer_surface].monitor
	p := editor.surface_to_image(m.slice, m.w, m.h, local_x, local_y)
	inp.pointer_pos = p
	push_event(events, count, editor.Pointer_Move{pos = p})
}

// Appends one editor event when there is room.
@(private)
push_event :: proc(events: ^[MAX_EVENTS]editor.Event, count: ^int, ev: editor.Event) {
	if count^ < MAX_EVENTS {
		events[count^] = ev
		count^ += 1
	}
}

// Returns the index of the screen whose surface matches, or -1.
@(private)
surface_index :: proc(screens: []Screen, surface: u32) -> int {
	for i in 0 ..< len(screens) {
		if screens[i].surface == surface {
			return i
		}
	}
	return -1
}

// Creates the pointer and keyboard objects the seat advertises.
@(private, require_results)
update_seat :: proc(d: ^Display, caps: u32) -> Error {
	if caps & SEAT_CAPABILITY_POINTER != 0 && d.pointer == 0 {
		d.pointer = create_child(d, d.seat, WL_SEAT_REQUEST_GET_POINTER, 0) or_return
		if d.cursor_manager != 0 {
			d.cursor_device = create_child(
				d,
				d.cursor_manager,
				WP_CURSOR_SHAPE_MANAGER_V1_REQUEST_GET_POINTER,
				d.pointer,
			) or_return
		}
	}
	if caps & SEAT_CAPABILITY_KEYBOARD != 0 && d.keyboard == 0 {
		d.keyboard = create_child(d, d.seat, WL_SEAT_REQUEST_GET_KEYBOARD, 0) or_return
	}
	return nil
}

// Adds a descriptor to the epoll set.
@(private, require_results)
add_epoll :: proc(epfd: linux.Fd, fd: linux.Fd, tag: u64) -> Error {
	ev := linux.EPoll_Event {
		events = {.IN},
		data = {u64 = tag},
	}
	return linux.epoll_ctl(epfd, .ADD, fd, &ev)
}

// Adds a signal number to a signal mask.
@(private)
sig_add :: proc(set: ^linux.Sig_Set, sig: int) {
	bits := 8 * size_of(uint)
	index := (sig - 1) / bits
	bit := uint((sig - 1) % bits)
	set[index] |= 1 << bit
}

// Applies the settings color, width and starting tool to the editor state.
@(private)
apply_settings :: proc(state: ^editor.State, cfg: settings.Settings) {
	if color, ok := parse_hex_color(cfg.color); ok {
		state.style.color = color
	}
	state.style.width = f32(cfg.width) * state.ui_scale
	state.tool = tool_from_name(cfg.tool)
}

// Converts "#RRGGBB" into an opaque 0xAARRGGBB color.
@(private)
parse_hex_color :: proc(value: string) -> (color: u32, ok: bool) {
	if len(value) != 7 || value[0] != '#' {
		return 0, false
	}
	digits: u32
	for i in 1 ..< 7 {
		nibble, nibble_ok := hex_digit(value[i])
		if !nibble_ok {
			return 0, false
		}
		digits = digits << 4 | u32(nibble)
	}
	return 0xFF00_0000 | u32(digits), true
}

// Returns the value of one hexadecimal digit.
@(private)
hex_digit :: proc(c: u8) -> (u8, bool) {
	switch {
	case c >= '0' && c <= '9':
		return c - '0', true
	case c >= 'a' && c <= 'f':
		return c - 'a' + 10, true
	case c >= 'A' && c <= 'F':
		return c - 'A' + 10, true
	}
	return 0, false
}

// Maps a settings tool name to an editor tool; unknown names fall back to Select.
@(private)
tool_from_name :: proc(name: string) -> editor.Tool {
	switch name {
	case "rectangle":
		return .Rectangle
	case "ellipse":
		return .Ellipse
	case "line":
		return .Line
	case "arrow":
		return .Arrow
	case "pen":
		return .Pen
	case "marker":
		return .Marker
	case "text":
		return .Text
	case "badge":
		return .Badge
	case "blur":
		return .Blur
	case "pixelate":
		return .Pixelate
	}
	return .Select
}
