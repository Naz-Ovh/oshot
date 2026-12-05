package platform_linux

import "core:sys/linux"

// Makes the signal descriptor non-blocking.
SFD_NONBLOCK :: 0o4000
// Closes the signal descriptor on exec.
SFD_CLOEXEC :: 0o2000000
// Size of one kernel signalfd signal record.
SIGNALFD_SIGINFO_SIZE :: 128

// Creates a signal descriptor for the supplied mask.
@(require_results)
signalfd :: proc "contextless" (mask: ^linux.Sig_Set, flags: i32) -> (linux.Fd, linux.Errno) {
	ret := linux.syscall(linux.SYS_signalfd4, -1, mask, size_of(linux.Sig_Set), flags)
	if ret < 0 {
		return linux.Fd(-1), linux.Errno(-ret)
	}
	return linux.Fd(ret), .NONE
}
