package platform_linux

import "../../editor"
import "core:sys/linux"
import "core:unicode/utf8"
import "wayland"
import "xkb"

// How many events one loop iteration may collect before flushing to update.
MAX_EVENTS :: 256

// Input tracks the transcoding state between Wayland events and editor events.
Input :: struct {
	xkb:             xkb.Keyboard,
	pointer_surface: int, // index into screens, or -1
	last_serial:     u32,
	enter_serial:    u32,
	pointer_pos:     editor.Point,
	scroll:          Scroll_Accum,
	repeat_timer:    linux.Fd,
	repeat_open:     bool,
	repeat_rate:     i32,
	repeat_delay:    i32,
	repeat_key:      u32,
	repeating:       bool,
}

// Loads libxkbcommon and creates the repeat timer.
@(require_results)
input_init :: proc(inp: ^Input) -> Error {
	inp.pointer_surface = -1
	inp.last_serial = 0
	inp.repeat_rate = 25
	inp.repeat_delay = 600
	xkb.load(&inp.xkb) or_return
	fd, fd_err := linux.timerfd_create(.MONOTONIC, {.NONBLOCK, .CLOEXEC})
	if fd_err != nil {
		xkb.unload(&inp.xkb)
		return fd_err
	}
	inp.repeat_timer = fd
	inp.repeat_open = true
	return nil
}

// Releases the keyboard and repeat timer.
input_destroy :: proc(inp: ^Input) {
	if inp.repeat_open {
		_ = linux.close(inp.repeat_timer)
	}
	xkb.unload(&inp.xkb)
	inp^ = {}
}

// Installs a keymap descriptor from the compositor.
@(require_results)
input_keymap :: proc(inp: ^Input, fd: linux.Fd, size: u32) -> Error {
	return xkb.set_keymap_fd(&inp.xkb, fd, size)
}

// Applies modifier and layout masks.
input_modifiers :: proc(inp: ^Input, depressed, latched, locked, group: u32) {
	xkb.update_mods(&inp.xkb, depressed, latched, locked, group)
}

// Emits a Modifiers_Changed event from the current xkb modifier state.
input_emit_modifiers :: proc(inp: ^Input, events: ^[MAX_EVENTS]editor.Event, count: ^int) {
	mods := xkb.modifiers(&inp.xkb)
	push_event(
		events,
		count,
		editor.Modifiers_Changed {
			shift = .Shift in mods,
			ctrl = .Ctrl in mods,
			alt = .Alt in mods,
		},
	)
}

// Stores the repeat settings from the compositor.
input_repeat_info :: proc(inp: ^Input, rate, delay: i32) {
	inp.repeat_rate = max(rate, 0)
	inp.repeat_delay = max(delay, 0)
	if inp.repeat_rate == 0 {
		input_set_repeat(inp, false)
	}
}

// Arms or disarms the auto-repeat timer for the held key.
input_set_repeat :: proc(inp: ^Input, enabled: bool) {
	spec: linux.ITimer_Spec
	if enabled && inp.repeat_rate > 0 {
		delay := max(inp.repeat_delay, 1)
		interval := max(1000 / inp.repeat_rate, 1)
		spec.value = {uint(delay / 1000), uint(delay % 1000) * 1000000}
		spec.interval = {uint(interval / 1000), uint(interval % 1000) * 1000000}
	}
	inp.repeating = enabled && inp.repeat_rate > 0
	_ = linux.timerfd_settime(inp.repeat_timer, {}, &spec, nil)
}

// Converts one pressed key into an editor Key_Press; returns whether it maps.
translate_key :: proc(
	inp: ^Input,
	keycode: u32,
	events: ^[MAX_EVENTS]editor.Event,
	count: ^int,
) -> bool {
	buf: [128]byte
	sym, utf8_text := xkb.key(&inp.xkb, keycode, buf[:])
	mods := xkb.modifiers(&inp.xkb)
	press := editor.Key_Press {
		ctrl  = .Ctrl in mods,
		shift = .Shift in mods,
		alt   = .Alt in mods,
	}
	switch sym {
	case xkb.KEY_ESCAPE:
		press.key = .Escape
	case xkb.KEY_RETURN, xkb.KEY_KP_ENTER:
		press.key = .Enter
	case xkb.KEY_LEFT:
		press.key = .Left
	case xkb.KEY_RIGHT:
		press.key = .Right
	case xkb.KEY_UP:
		press.key = .Up
	case xkb.KEY_DOWN:
		press.key = .Down
	case xkb.KEY_DELETE:
		press.key = .Delete
	case xkb.KEY_BACKSPACE:
		press.key = .Backspace
	case:
		// Modifier and dead keys have no UTF-8 output; never emit a replacement rune.
		if len(utf8_text) == 0 {
			return false
		}
		r, size := utf8.decode_rune_in_string(utf8_text)
		if size == 0 || r == 0 || r == utf8.RUNE_ERROR || r > 0x10FFFF {
			return false
		}
		press.key = .Char
		press.text = r
		press.char = lower_rune(r)
		if press.ctrl || press.alt {
			press.char = lower_rune(xkb.keysym_rune(&inp.xkb, sym))
		}
	}
	return push_event(events, count, press)
}

// Returns the lower-case form of an ASCII letter.
@(private)
lower_rune :: proc(r: rune) -> rune {
	if r >= 'A' && r <= 'Z' {
		return r + ('a' - 'A')
	}
	return r
}

// Emits events for the repeat timer's expirations, at most eight per wakeup.
input_read_repeat :: proc(inp: ^Input, events: ^[MAX_EVENTS]editor.Event, count: ^int) {
	if !inp.repeat_open {
		return
	}
	ticks: u64
	bytes := (cast([^]byte)&ticks)[:size_of(u64)]
	n, err := linux.read(inp.repeat_timer, bytes)
	if err == .EAGAIN || err != nil {
		return
	}
	if n != size_of(u64) {
		return
	}
	if inp.repeating {
		for _ in 0 ..< min(ticks, 8) {
			translate_key(inp, inp.repeat_key, events, count)
		}
	}
}

// Maps an editor cursor to its cursor-shape protocol value.
cursor_shape_value :: proc(c: editor.Cursor) -> u32 {
	switch c {
	case .Crosshair:
		return CURSOR_SHAPE_CROSSHAIR
	case .Move:
		return CURSOR_SHAPE_MOVE
	case .Resize_NS:
		return CURSOR_SHAPE_NS_RESIZE
	case .Resize_EW:
		return CURSOR_SHAPE_EW_RESIZE
	case .Resize_NWSE:
		return CURSOR_SHAPE_NWSE_RESIZE
	case .Resize_NESW:
		return CURSOR_SHAPE_NESW_RESIZE
	case .Default:
		return CURSOR_SHAPE_DEFAULT
	}
	return CURSOR_SHAPE_CROSSHAIR
}

// Sets the cursor shape for the pointer that most recently entered a window.
@(require_results)
set_cursor_shape :: proc(d: ^Display, inp: ^Input, cursor: editor.Cursor) -> Error {
	if d.cursor_device == 0 || inp.enter_serial == 0 {
		return nil
	}
	m: wayland.Message
	wayland.message_begin(&m, d.cursor_device, WP_CURSOR_SHAPE_DEVICE_V1_REQUEST_SET_SHAPE)
	wayland.put_uint(&m, inp.enter_serial)
	wayland.put_uint(&m, cursor_shape_value(cursor))
	return wayland.send(&d.conn, &m)
}
