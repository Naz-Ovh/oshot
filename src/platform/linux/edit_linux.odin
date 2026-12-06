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
// Epoll tag for the size HUD timer.
TAG_HUD :: 3
// Epoll tag for the tooltip timer.
TAG_TOOLTIP :: 4

// Runs the editor on a capture read from stdin; returns the process exit code.
@(require_results)
edit :: proc() -> int {
	started := time.tick_now()

	arena: vmem.Arena
	if arena_err := vmem.arena_init_growing(&arena); arena_err != nil {
		fmt.eprintln("oshot: edit: out of memory")
		return 4
	}
	arena_active := true
	defer if arena_active {
		vmem.arena_destroy(&arena)
	}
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
	if display_err := display_open(&display, context.allocator); display_err != nil {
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
	screens_active := true
	defer if screens_active {
		for i in 0 ..< header.monitor_count {
			screen_close(&display, &screens[i])
		}
	}
	for i in 0 ..< header.monitor_count {
		screens[i].monitor = header.monitors[i]
		slices[i] = header.monitors[i].slice
		if screen_err := screen_open(&display, &screens[i]); screen_err != nil {
			fmt.eprintf("oshot: edit: %v\n", screen_err)
			return 4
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
	state_active := true
	defer if state_active {
		editor.destroy_heap(&state)
	}

	cfg := load_settings()
	defer settings.destroy(&cfg)
	editor.apply_settings(&state, cfg)

	inp: Input
	if inp_err := input_init(&inp); inp_err != nil {
		fmt.eprintf("oshot: edit: input: %v\n", inp_err)
		return 4
	}
	input_active := true
	defer if input_active {
		input_destroy(&inp)
	}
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

	timers: Ui_Timers
	if timers_err := timers_init(&timers, epfd); timers_err != nil {
		fmt.eprintf("oshot: edit: timer: %v\n", timers_err)
		return 4
	}
	timers_active := true
	defer if timers_active {
		timers_destroy(&timers)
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
			if timer, is_timer := timer_from_tag(tag); is_timer {
				timers_take_fired(&timers, timer, &events, &count)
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
			timers_apply(&timers, result.timers)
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
			bytes, ok := begin_copy(&display, &state, &inp, &clipboard)
			if !ok {
				break loop
			}
			for i in 0 ..< len(screens) {
				screen_close(&display, &screens[i])
			}
			screens_active = false
			input_set_repeat(&inp, false)
			_ = linux.epoll_ctl(epfd, .DEL, inp.repeat_timer, nil)
			timers_destroy(&timers)
			timers_active = false
			text_engine_unload(&te)
			editor.destroy_heap(&state)
			state_active = false
			input_destroy(&inp)
			input_active = false
			vmem.arena_destroy(&arena)
			arena_active = false
			if serve_err := serve_clipboard(&display, &clipboard, epfd); serve_err != nil {
				fmt.eprintf("oshot: copy failed: %v\n", serve_err)
			}
			delete(bytes)
			break loop
		case .Save:
			if finish_save(&state, cfg) {
				break loop
			}
		}
	}
	return exit_code
}
