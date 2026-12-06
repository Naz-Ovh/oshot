package platform_linux

import "../../editor"
import "core:sys/linux"
import "core:testing"

@(test)
test_timer_spec_splits_seconds :: proc(t: ^testing.T) {
	spec := timer_spec_ms(1200)
	testing.expect_value(t, spec.value.time_sec, uint(1))
	testing.expect_value(t, spec.value.time_nsec, uint(200_000_000))
	short := timer_spec_ms(500)
	testing.expect_value(t, short.value.time_sec, uint(0))
	testing.expect_value(t, short.value.time_nsec, uint(500_000_000))
}

@(test)
test_timers_apply_arms_hud_over_one_second :: proc(t: ^testing.T) {
	epfd, ep_err := linux.epoll_create1({.FDCLOEXEC})
	testing.expect_value(t, ep_err, linux.Errno.NONE)
	defer linux.close(epfd)
	timers: Ui_Timers
	testing.expect(t, timers_init(&timers, epfd) == nil)
	defer timers_destroy(&timers)
	changes: [editor.Ui_Timer]editor.Timer_Change
	changes[.Hud] = {
		action = .Arm,
		ms     = editor.HUD_MS,
	}
	timers_apply(&timers, changes)
	current: linux.ITimer_Spec
	testing.expect_value(t, linux.timerfd_gettime(timers.fds[.Hud], &current), linux.Errno.NONE)
	armed := current.value.time_sec > 0 || current.value.time_nsec > 0
	testing.expect(t, armed, "the HUD timer must be armed for HUD_MS")
}
