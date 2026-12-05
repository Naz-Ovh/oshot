package platform_linux

import "../../editor"
import "../../raster"
import "wayland"

// Queues a damaged capture region for every screen that overlaps it.
queue_damage :: proc(screens: []Screen, dirty: raster.Rect) {
	if raster.rect_empty(dirty) {
		return
	}
	for i in 0 ..< len(screens) {
		s := &screens[i]
		slice := s.monitor.slice
		overlap := raster.rect_intersect(dirty, slice)
		if raster.rect_empty(overlap) {
			continue
		}
		// Store the damage in slice-local coordinates.
		local := raster.Rect{overlap.x - slice.x, overlap.y - slice.y, overlap.w, overlap.h}
		s.pending[0] = raster.rect_union(s.pending[0], local)
		s.pending[1] = raster.rect_union(s.pending[1], local)
		s.needs_present = true
	}
}

// Draws and commits every screen that has damage and a free buffer, without a frame pending.
@(require_results)
present :: proc(d: ^Display, s: ^editor.State, screens: []Screen) -> Error {
	for i in 0 ..< len(screens) {
		screen := &screens[i]
		if !screen.configured || !screen.needs_present || screen.frame_callback != 0 {
			continue
		}
		slot := -1
		for b in 0 ..< 2 {
			if !screen.busy[b] && !raster.rect_empty(screen.pending[b]) {
				slot = b
				break
			}
		}
		if slot < 0 {
			continue
		}
		present_screen(d, s, screen, slot) or_return
	}
	return wayland.flush(&d.conn)
}

// Renders the pending damage of one buffer and commits it.
@(private, require_results)
present_screen :: proc(d: ^Display, s: ^editor.State, screen: ^Screen, slot: int) -> Error {
	slice := screen.monitor.slice
	local := screen.pending[slot]
	// Present the damage in capture coordinates to the core.
	area := raster.Rect{local.x + slice.x, local.y + slice.y, local.w, local.h}
	editor.render(s, screen.buffer_pixels[slot], {slice.x, slice.y}, area)

	request_pair(
		d,
		screen.viewport,
		WP_VIEWPORT_REQUEST_SET_DESTINATION,
		screen.monitor.w,
		screen.monitor.h,
	) or_return

	m: wayland.Message
	wayland.message_begin(&m, screen.surface, WL_SURFACE_REQUEST_ATTACH)
	wayland.put_object(&m, screen.buffers[slot])
	wayland.put_int(&m, 0)
	wayland.put_int(&m, 0)
	wayland.send(&d.conn, &m) or_return
	request_quad(
		d,
		screen.surface,
		WL_SURFACE_REQUEST_DAMAGE_BUFFER,
		local.x,
		local.y,
		local.w,
		local.h,
	) or_return

	screen.frame_callback = create_child(d, screen.surface, WL_SURFACE_REQUEST_FRAME, 0) or_return
	screen.busy[slot] = true
	screen.pending[slot] = {}
	screen.needs_present = false
	screen.shown = true
	return request_empty(d, screen.surface, WL_SURFACE_REQUEST_COMMIT)
}

// Reports whether every screen has presented at least one frame.
all_shown :: proc(screens: []Screen) -> bool {
	for s in screens {
		if !s.shown {
			return false
		}
	}
	return true
}
