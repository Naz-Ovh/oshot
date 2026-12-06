package platform_linux

import "../../editor"
import "core:fmt"
import "core:sys/linux"
import "wayland"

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
		push_event(events, count, editor.Modifiers_Changed{})
		return false, nil
	case WL_KEYBOARD_EVENT_MODIFIERS:
		_ = read_uint(ev) or_return
		depressed := read_uint(ev) or_return
		latched := read_uint(ev) or_return
		locked := read_uint(ev) or_return
		group := read_uint(ev) or_return
		input_modifiers(inp, depressed, latched, locked, group)
		input_emit_modifiers(inp, events, count)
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
		button_kind, mapped := mouse_button(button)
		if !mapped {
			return false, nil
		}
		inp.last_serial = serial
		pressed := pstate == INPUT_STATE_PRESSED
		push_event(
			events,
			count,
			editor.Pointer_Button{pos = inp.pointer_pos, pressed = pressed, button = button_kind},
		)
		return false, nil
	case WL_POINTER_EVENT_AXIS:
		_ = read_uint(ev) or_return
		axis := read_uint(ev) or_return
		value := read_fixed(ev) or_return
		if axis == AXIS_VERTICAL_SCROLL {
			scroll_add_continuous(&inp.scroll, value)
		}
		return false, nil
	case WL_POINTER_EVENT_AXIS_SOURCE:
		_ = read_uint(ev) or_return
		return false, nil
	case WL_POINTER_EVENT_AXIS_STOP:
		_ = read_uint(ev) or_return
		_ = read_uint(ev) or_return
		return false, nil
	case WL_POINTER_EVENT_AXIS_DISCRETE:
		axis := read_uint(ev) or_return
		discrete := read_int(ev) or_return
		if axis == AXIS_VERTICAL_SCROLL {
			scroll_add_discrete(&inp.scroll, discrete)
		}
		return false, nil
	case WL_POINTER_EVENT_AXIS_VALUE120:
		axis := read_uint(ev) or_return
		value120 := read_int(ev) or_return
		if axis == AXIS_VERTICAL_SCROLL {
			scroll_add_value120(&inp.scroll, value120)
		}
		return false, nil
	case WL_POINTER_EVENT_FRAME:
		steps := scroll_frame_steps(&inp.scroll)
		if steps != 0 {
			push_event(events, count, editor.Pointer_Scroll{pos = inp.pointer_pos, steps = steps})
		}
		return false, nil
	case:
		return false, nil
	}
}

// Maps an evdev button code to a core mouse button; other buttons are dropped.
@(private)
mouse_button :: proc(button: u32) -> (kind: editor.Mouse_Button, ok: bool) {
	switch button {
	case BTN_LEFT:
		return .Left, true
	case BTN_RIGHT:
		return .Right, true
	case BTN_MIDDLE:
		return .Middle, true
	}
	return .Left, false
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
push_event :: proc(events: ^[MAX_EVENTS]editor.Event, count: ^int, ev: editor.Event) -> bool {
	if _, is_move := ev.(editor.Pointer_Move); is_move && count^ > 0 {
		if _, previous_move := events[count^ - 1].(editor.Pointer_Move); previous_move {
			events[count^ - 1] = ev
			return true
		}
	}
	if count^ == MAX_EVENTS {
		if _, is_move := ev.(editor.Pointer_Move); is_move {
			return false
		}
		for i in 0 ..< count^ {
			if _, is_move := events[i].(editor.Pointer_Move); is_move {
				copy(events[i:count^ - 1], events[i + 1:count^])
				count^ -= 1
				break
			}
		}
	}
	if count^ < MAX_EVENTS {
		events[count^] = ev
		count^ += 1
		return true
	}
	return false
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
