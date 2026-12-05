package platform_linux

import "core:sys/linux"
import "wayland"

// Epoll tag for outgoing clipboard transfers.
TAG_OUTGOING_BASE :: 100
// Maximum simultaneous clipboard transfers.
MAX_SENDS :: 8
// The single MIME type the editor serves.
PNG_MIME :: "image/png"

// Outgoing is one non-blocking clipboard write.
Outgoing :: struct {
	fd:     linux.Fd,
	offset: int,
	active: bool,
}

// Clipboard owns the data source that serves the copied PNG after the windows close.
Clipboard :: struct {
	data_device: u32,
	source:      u32,
	bytes:       []byte,
	sends:       [MAX_SENDS]Outgoing,
	epoll_fd:    linux.Fd,
	cancelled:   bool,
}

// Offers the PNG bytes on the clipboard while the editor still has focus.
@(require_results)
clipboard_offer :: proc(c: ^Clipboard, d: ^Display, bytes: []byte, serial: u32) -> Error {
	c.bytes = bytes
	if d.data_device_mgr == 0 || d.seat == 0 || serial == 0 {
		c.cancelled = true
		return nil
	}
	c.data_device = create_child(
		d,
		d.data_device_mgr,
		WL_DATA_DEVICE_MANAGER_REQUEST_GET_DATA_DEVICE,
		d.seat,
	) or_return
	c.source = create_child(
		d,
		d.data_device_mgr,
		WL_DATA_DEVICE_MANAGER_REQUEST_CREATE_DATA_SOURCE,
		0,
	) or_return
	m: wayland.Message
	wayland.message_begin(&m, c.source, WL_DATA_SOURCE_REQUEST_OFFER)
	wayland.put_string(&m, PNG_MIME)
	wayland.send(&d.conn, &m) or_return
	wayland.message_begin(&m, c.data_device, WL_DATA_DEVICE_REQUEST_SET_SELECTION)
	wayland.put_object(&m, c.source)
	wayland.put_uint(&m, serial)
	wayland.send(&d.conn, &m) or_return
	return wayland.flush(&d.conn)
}

// Registers the clipboard connection fds with the given epoll instance.
clipboard_attach :: proc(c: ^Clipboard, epfd: linux.Fd) {
	c.epoll_fd = epfd
}

// Handles a data source send or cancel event; returns whether the event was ours.
@(require_results)
clipboard_event :: proc(
	c: ^Clipboard,
	d: ^Display,
	ev: ^wayland.Event,
) -> (
	handled: bool,
	err: Error,
) {
	if c.source != 0 && ev.object == c.source {
		switch ev.opcode {
		case WL_DATA_SOURCE_EVENT_SEND:
			mime, mime_err := wayland.read_string(&ev.args)
			if mime_err != .None {
				return true, wayland.Error(mime_err)
			}
			fd, fd_err := wayland.take_fd(&d.conn)
			if fd_err != nil {
				return true, fd_err
			}
			if mime != PNG_MIME {
				_ = linux.close(fd)
				return true, nil
			}
			start_send(c, fd)
			return true, nil
		case WL_DATA_SOURCE_EVENT_CANCELLED:
			c.cancelled = true
			_ = request_empty(d, c.source, WL_DATA_SOURCE_REQUEST_DESTROY)
			c.source = 0
			abort_sends(c)
			return true, nil
		case:
			return true, nil
		}
	}
	if c.data_device != 0 &&
	   ev.object == c.data_device &&
	   ev.opcode == WL_DATA_DEVICE_EVENT_DATA_OFFER {
		id := read_uint(ev) or_return
		_ = request_empty(d, id, WL_DATA_OFFER_REQUEST_DESTROY)
		return true, nil
	}
	return false, nil
}

// Takes an outgoing descriptor and registers it for writing.
@(private)
start_send :: proc(c: ^Clipboard, fd: linux.Fd) {
	for i in 0 ..< MAX_SENDS {
		if c.sends[i].active {
			continue
		}
		flags, get_err := linux.fcntl_getfl(fd, .GETFL)
		if get_err != nil {
			break
		}
		flags += {.NONBLOCK}
		if linux.fcntl_setfl(fd, .SETFL, flags) != nil {
			break
		}
		ev := linux.EPoll_Event {
			events = {.OUT},
			data = {u64 = TAG_OUTGOING_BASE + u64(i)},
		}
		if linux.epoll_ctl(c.epoll_fd, .ADD, fd, &ev) != nil {
			break
		}
		c.sends[i] = Outgoing {
			fd     = fd,
			active = true,
		}
		return
	}
	_ = linux.close(fd)
}

// Writes available bytes of one transfer; a closed reader yields EPIPE (SIGPIPE is ignored).
clipboard_write :: proc(c: ^Clipboard, slot: int) {
	send := &c.sends[slot]
	if !send.active {
		return
	}
	for send.offset < len(c.bytes) {
		n, err := linux.write(send.fd, c.bytes[send.offset:])
		if err == .EINTR {
			continue
		}
		if err == .EAGAIN {
			return
		}
		if err != nil || n == 0 {
			close_send(c, slot)
			return
		}
		send.offset += n
	}
	close_send(c, slot)
}

// Handles ready outgoing slots; returns whether the tag belongs to the clipboard.
clipboard_outgoing :: proc(c: ^Clipboard, tag: u64) -> bool {
	if tag < TAG_OUTGOING_BASE || tag >= TAG_OUTGOING_BASE + MAX_SENDS {
		return false
	}
	clipboard_write(c, int(tag - TAG_OUTGOING_BASE))
	return true
}

// Closes one transfer.
@(private)
close_send :: proc(c: ^Clipboard, slot: int) {
	if c.sends[slot].active {
		_ = linux.epoll_ctl(c.epoll_fd, .DEL, c.sends[slot].fd, nil)
		_ = linux.close(c.sends[slot].fd)
		c.sends[slot] = {}
	}
}

// Cancels every transfer.
@(private)
abort_sends :: proc(c: ^Clipboard) {
	for i in 0 ..< MAX_SENDS {
		close_send(c, i)
	}
}
