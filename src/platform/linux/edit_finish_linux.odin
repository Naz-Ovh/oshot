package platform_linux

import "../../editor"
import "../../settings"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:sys/linux"
import "core:time"
import "wayland"

// Resolves the screenshot folder: save_dir when set, else $HOME/Pictures/Screenshots.
@(private, require_results)
save_folder :: proc(s: settings.Settings) -> (dir: string, ok: bool) {
	if len(s.save_dir) > 0 {
		return s.save_dir, true
	}
	home, found := os.lookup_env("HOME", context.temp_allocator)
	if !found || home == "" {
		return "", false
	}
	joined, err := strings.concatenate({home, "/Pictures/Screenshots"}, context.temp_allocator)
	return joined, err == nil
}

// Loads settings from the settings file, falling back to the defaults on any error.
@(private, require_results)
load_settings :: proc() -> settings.Settings {
	path, path_ok := settings_path(context.temp_allocator)
	if !path_ok {
		s, _ := settings.defaults()
		return s
	}
	s, line, err := settings.load(path)
	if err != nil {
		fmt.eprintf("oshot: settings: line %d: %v\n", line, err)
		s, _ = settings.defaults()
	}
	return s
}

// Exports the action rect and serves it on the clipboard; returns the exit code.
@(private)
finish_copy :: proc(
	d: ^Display,
	state: ^editor.State,
	inp: ^Input,
	clipboard: ^Clipboard,
	screens: []Screen,
	epfd: linux.Fd,
) -> int {
	rect := editor.action_rect(state)
	bytes, export_err := editor.export_png(state, rect)
	if export_err != nil {
		fmt.eprintf("oshot: copy failed: %v\n", export_err)
		return 0
	}

	// Offer the selection while the windows still have focus.
	if offer_err := clipboard_offer(clipboard, d, bytes, inp.last_serial); offer_err != nil {
		fmt.eprintf("oshot: copy failed: %v\n", offer_err)
		delete(bytes)
		return 0
	}

	for i in 0 ..< len(screens) {
		screen_close(d, &screens[i])
	}
	// The session arena is destroyed by edit's defer; clipboard bytes use the heap allocator.

	if serve_err := serve_clipboard(d, clipboard, epfd); serve_err != nil {
		fmt.eprintf("oshot: copy failed: %v\n", serve_err)
	}
	delete(bytes)
	return 0
}

// Serves clipboard requests until the source is cancelled or a signal arrives.
@(private, require_results)
serve_clipboard :: proc(d: ^Display, clipboard: ^Clipboard, epfd: linux.Fd) -> Error {
	mask: linux.Sig_Set
	sig_add(&mask, int(linux.Signal.SIGINT))
	sig_add(&mask, int(linux.Signal.SIGTERM))
	_ = linux.rt_sigprocmask(.SIG_BLOCK, &mask, nil)
	signal_fd, signal_err := signalfd(&mask, i32(SFD_NONBLOCK | SFD_CLOEXEC))
	if signal_err != nil {
		return signal_err
	}
	defer _ = linux.close(signal_fd)
	add_epoll(epfd, signal_fd, TAG_SIGNAL) or_return
	if d.conn.fd >= 0 {
		add_epoll(epfd, d.conn.fd, TAG_DISPLAY) or_return
	}

	ready: [8]linux.EPoll_Event
	for !clipboard.cancelled {
		if flush_err := wayland.flush(&d.conn); flush_err != nil {
			return flush_err
		}
		n, wait_err := linux.epoll_wait(epfd, raw_data(ready[:]), i32(len(ready)), -1)
		if wait_err == .EINTR {
			continue
		}
		if wait_err != nil {
			return wait_err
		}
		for i in 0 ..< int(n) {
			tag := ready[i].data.u64
			if tag == TAG_SIGNAL {
				return nil
			}
			if clipboard_outgoing(clipboard, tag) {
				continue
			}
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
				_, clip_err := clipboard_event(clipboard, d, &ev)
				if clip_err != nil {
					return clip_err
				}
			}
		}
	}
	return nil
}

// Exports the action rect and writes it to the save folder; the editor stays open on error.
@(private)
finish_save :: proc(state: ^editor.State) {
	rect := editor.action_rect(state)
	bytes, export_err := editor.export_png(state, rect)
	if export_err != nil {
		fmt.eprintf("oshot: save failed: %v\n", export_err)
		return
	}
	defer delete(bytes)

	cfg := load_settings()
	defer settings.destroy(&cfg)
	dir, ok := save_folder(cfg)
	if !ok {
		fmt.eprintf("oshot: save failed: no HOME for the default folder\n")
		return
	}
	_, save_err := editor.save_png(dir, bytes, time.now())
	if save_err != nil {
		fmt.eprintf("oshot: save failed: %v\n", save_err)
		return
	}
	fmt.eprintf("oshot: saved %d bytes\n", len(bytes))
}
