package platform_linux

import "../../editor"
import "core:sys/linux"

// Ui_Timers holds one one-shot timerfd per core UI timer.
Ui_Timers :: struct {
	fds:  [editor.Ui_Timer]linux.Fd,
	open: bool,
	epfd: linux.Fd,
}

// Creates a timerfd per UI timer and adds it to epoll; the caller owns closing.
@(require_results)
timers_init :: proc(t: ^Ui_Timers, epfd: linux.Fd) -> Error {
	t^ = Ui_Timers {
		epfd = epfd,
		open = true,
	}
	for timer in editor.Ui_Timer {
		fd, fd_err := linux.timerfd_create(.MONOTONIC, {.NONBLOCK, .CLOEXEC})
		if fd_err != nil {
			timers_destroy(t)
			return fd_err
		}
		t.fds[timer] = fd
		if add_err := add_epoll(epfd, fd, timer_tag(timer)); add_err != nil {
			_ = linux.close(fd)
			t.fds[timer] = 0
			timers_destroy(t)
			return add_err
		}
	}
	return nil
}

// Disarms, removes and closes every timer; safe when called twice.
timers_destroy :: proc(t: ^Ui_Timers) {
	if !t.open {
		return
	}
	for timer in editor.Ui_Timer {
		fd := t.fds[timer]
		if fd == 0 {
			continue
		}
		timers_disarm_one(t.epfd, fd)
		_ = linux.close(fd)
		t.fds[timer] = 0
	}
	t.open = false
}

// Applies one update's timer requests to the matching timerfds.
timers_apply :: proc(t: ^Ui_Timers, changes: [editor.Ui_Timer]editor.Timer_Change) {
	if !t.open {
		return
	}
	for timer in editor.Ui_Timer {
		change := changes[timer]
		fd := t.fds[timer]
		if fd == 0 {
			continue
		}
		switch change.action {
		case .Arm:
			spec := timer_spec_ms(change.ms)
			_ = linux.timerfd_settime(fd, {}, &spec, nil)
		case .Cancel:
			spec: linux.ITimer_Spec
			_ = linux.timerfd_settime(fd, {}, &spec, nil)
		case .Keep:
		}
	}
}

// Builds a one-shot timer spec for ms milliseconds; the kernel rejects time_nsec of a second or more.
timer_spec_ms :: proc "contextless" (ms: u32) -> linux.ITimer_Spec {
	return linux.ITimer_Spec {
		value = {time_sec = uint(ms / 1000), time_nsec = uint(ms % 1000) * 1_000_000},
	}
}

// Reads a fired timer's count and reports it; returns false when it was not ready.
timers_take_fired :: proc(
	t: ^Ui_Timers,
	timer: editor.Ui_Timer,
	events: ^[MAX_EVENTS]editor.Event,
	count: ^int,
) -> bool {
	fd := t.fds[timer]
	if fd == 0 {
		return false
	}
	expirations: u64
	bytes := (cast([^]byte)&expirations)[:size_of(u64)]
	_, err := linux.read(fd, bytes)
	if err != nil {
		return false
	}
	push_event(events, count, editor.Timer_Fired{timer = timer})
	return true
}

// Returns the epoll tag for a UI timer.
timer_tag :: proc(timer: editor.Ui_Timer) -> u64 {
	switch timer {
	case .Hud:
		return TAG_HUD
	case .Tooltip:
		return TAG_TOOLTIP
	}
	return TAG_HUD
}

// Maps an epoll tag back to a UI timer.
timer_from_tag :: proc(tag: u64) -> (timer: editor.Ui_Timer, ok: bool) {
	switch tag {
	case TAG_HUD:
		return .Hud, true
	case TAG_TOOLTIP:
		return .Tooltip, true
	}
	return .Hud, false
}

// Disarms one timer fd and removes it from epoll.
@(private)
timers_disarm_one :: proc(epfd: linux.Fd, fd: linux.Fd) {
	spec: linux.ITimer_Spec
	_ = linux.timerfd_settime(fd, {}, &spec, nil)
	_ = linux.epoll_ctl(epfd, .DEL, fd, nil)
}
