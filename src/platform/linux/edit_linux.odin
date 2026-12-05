package platform_linux

import "core:fmt"
import vmem "core:mem/virtual"
import "core:sys/linux"
import "core:time"
import "wayland"

// Epoll tag for Wayland display events.
TAG_DISPLAY :: 0
// Epoll tag for signal events.
TAG_SIGNAL :: 1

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
	for i in 0 ..< header.monitor_count {
		screens[i].monitor = header.monitors[i]
		screens[i].capture = image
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

	epfd, epoll_err := linux.epoll_create1({.FDCLOEXEC})
	if epoll_err != nil {
		fmt.eprintf("oshot: edit: epoll: %v\n", epoll_err)
		return 4
	}
	defer _ = linux.close(epfd)
	ready := linux.EPoll_Event {
		events = {.IN},
		data = {u64 = TAG_DISPLAY},
	}
	if ctl_err := linux.epoll_ctl(epfd, .ADD, display.conn.fd, &ready); ctl_err != nil {
		fmt.eprintf("oshot: edit: epoll: %v\n", ctl_err)
		return 4
	}
	ready = linux.EPoll_Event {
		events = {.IN},
		data = {u64 = TAG_SIGNAL},
	}
	if ctl_err := linux.epoll_ctl(epfd, .ADD, signal_fd, &ready); ctl_err != nil {
		fmt.eprintf("oshot: edit: epoll: %v\n", ctl_err)
		return 4
	}

	shown_reported := false
	exit_code := 0
	events: [8]linux.EPoll_Event
	loop: for {
		if flush_err := wayland.flush(&display.conn); flush_err != nil {
			fmt.eprintf("oshot: edit: %v\n", flush_err)
			exit_code = 5
			break loop
		}
		n, wait_err := linux.epoll_wait(epfd, raw_data(events[:]), i32(len(events)), -1)
		if wait_err == .EINTR {
			continue
		}
		if wait_err != nil {
			fmt.eprintf("oshot: edit: epoll: %v\n", wait_err)
			exit_code = 4
			break loop
		}
		for i in 0 ..< int(n) {
			tag := events[i].data.u64
			if tag == TAG_SIGNAL {
				buf: [SIGNALFD_SIGINFO_SIZE]u8
				_, _ = linux.read(signal_fd, buf[:])
				break loop
			}
			_, read_err := wayland.read_events(&display.conn)
			if read_err != nil {
				fmt.eprintf("oshot: edit: %v\n", read_err)
				exit_code = 5
				break loop
			}
			stop := false
			for {
				ev, ok, event_err := wayland.next_event(&display.conn)
				if event_err != nil {
					if we, is_wayland := event_err.(wayland.Wayland_Error);
					   is_wayland && we == .Protocol_Error {
						fmt.eprintf("oshot: edit: %s\n", wayland.error_message(&display.conn))
					} else {
						fmt.eprintf("oshot: edit: %v\n", event_err)
					}
					exit_code = 5
					stop = true
					break
				}
				if !ok {
					break
				}
				handled_stop, handle_err := handle_event(&display, screens, &ev)
				if handle_err != nil {
					fmt.eprintf("oshot: edit: %v\n", handle_err)
					exit_code = 5
					stop = true
					break
				}
				if handled_stop {
					stop = true
					break
				}
			}
			if stop {
				break loop
			}
		}
		if !shown_reported && all_shown(screens) {
			shown_reported = true
			ms := time.duration_milliseconds(time.tick_since(started))
			fmt.eprintf("oshot: edit: shown in %.1f ms\n", ms)
		}
	}
	return exit_code
}

// Handles one Wayland event; stop is true when the editor should exit.
@(private, require_results)
handle_event :: proc(
	d: ^Display,
	screens: []Screen,
	ev: ^wayland.Event,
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
		switch ev.opcode {
		case WL_KEYBOARD_EVENT_KEYMAP:
			_ = read_uint(ev) or_return
			_ = read_uint(ev) or_return
			fd, fd_err := wayland.take_fd(&d.conn)
			if fd_err != nil {
				return false, fd_err
			}
			_ = linux.close(fd)
			return false, nil
		case WL_KEYBOARD_EVENT_KEY:
			_ = read_uint(ev) or_return
			_ = read_uint(ev) or_return
			key := read_uint(ev) or_return
			state := read_uint(ev) or_return
			if key == KEY_ESC && state == INPUT_STATE_PRESSED {
				return true, nil
			}
			return false, nil
		case:
			return false, nil
		}
	}
	if d.pointer != 0 && ev.object == d.pointer && ev.opcode == WL_POINTER_EVENT_ENTER {
		serial := read_uint(ev) or_return
		_ = read_uint(ev) or_return
		_ = read_int(ev) or_return
		_ = read_int(ev) or_return
		if d.cursor_device != 0 {
			set_crosshair(d, serial) or_return
		}
		return false, nil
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

// Sets the crosshair cursor for the pointer that entered a window.
@(private, require_results)
set_crosshair :: proc(d: ^Display, serial: u32) -> Error {
	m: wayland.Message
	wayland.message_begin(&m, d.cursor_device, WP_CURSOR_SHAPE_DEVICE_V1_REQUEST_SET_SHAPE)
	wayland.put_uint(&m, serial)
	wayland.put_uint(&m, CURSOR_SHAPE_CROSSHAIR)
	return wayland.send(&d.conn, &m)
}

// Reports whether every screen has presented its first frame.
@(private)
all_shown :: proc(screens: []Screen) -> bool {
	for s in screens {
		if !s.shown {
			return false
		}
	}
	return true
}

// Adds a signal number to a signal mask.
@(private)
sig_add :: proc(set: ^linux.Sig_Set, sig: int) {
	bits := 8 * size_of(uint)
	index := (sig - 1) / bits
	bit := uint((sig - 1) % bits)
	set[index] |= 1 << bit
}
