package editor

import "../raster"

DIM_AMOUNT :: 100 // out of 255
BORDER_COLOR :: 0xFFFFFFFF
HANDLE_COLOR :: 0xFFFFFFFF
HANDLE_EDGE :: 0xFF000000

// Draws the editor view of area (capture pixels) into target, whose top-left is at origin in capture pixels.
render :: proc(s: ^State, target: raster.Pixels, origin: [2]i32, area: raster.Rect) {
	// Work in "target pixels": shift area from capture to target coordinates.
	local := raster.Rect{area.x - origin[0], area.y - origin[1], area.w, area.h}
	local = raster.rect_intersect(local, raster.pixels_bounds(target))
	if raster.rect_empty(local) {
		return
	}

	// Copy the capture for the same region.
	source := raster.Rect{local.x + origin[0], local.y + origin[1], local.w, local.h}
	raster.copy_rect(target, local.x, local.y, s.image, source)

	// Dim everything outside the selection.
	sel := raster.Rect {
		s.selection.x - origin[0],
		s.selection.y - origin[1],
		s.selection.w,
		s.selection.h,
	}
	if raster.rect_empty(s.selection) {
		raster.dim_rect(target, local, DIM_AMOUNT)
	} else {
		dim_outside(target, local, sel)
	}

	draw_selection(s, target, origin)
}

// Dims the four bands of area that lie outside sel (all in target pixels).
dim_outside :: proc(target: raster.Pixels, area, sel: raster.Rect) {
	inside := raster.rect_intersect(area, sel)
	if raster.rect_empty(inside) {
		raster.dim_rect(target, area, DIM_AMOUNT)
		return
	}
	top := raster.Rect{area.x, area.y, area.w, inside.y - area.y}
	bottom := raster.Rect {
		area.x,
		inside.y + inside.h,
		area.w,
		area.y + area.h - (inside.y + inside.h),
	}
	left := raster.Rect{area.x, inside.y, inside.x - area.x, inside.h}
	right := raster.Rect {
		inside.x + inside.w,
		inside.y,
		area.x + area.w - (inside.x + inside.w),
		inside.h,
	}
	raster.dim_rect(target, top, DIM_AMOUNT)
	raster.dim_rect(target, bottom, DIM_AMOUNT)
	raster.dim_rect(target, left, DIM_AMOUNT)
	raster.dim_rect(target, right, DIM_AMOUNT)
}

// Strokes the border outside the selection and draws the eight handles (target pixels).
draw_selection :: proc(s: ^State, target: raster.Pixels, origin: [2]i32) {
	if raster.rect_empty(s.selection) {
		return
	}
	b := s.border
	sel := raster.Rect {
		s.selection.x - origin[0],
		s.selection.y - origin[1],
		s.selection.w,
		s.selection.h,
	}
	// Border drawn just outside the selection edge.
	outer := raster.Rect{sel.x - b, sel.y - b, sel.w + 2 * b, sel.h + 2 * b}
	raster.stroke_rect(target, outer, b, BORDER_COLOR)

	h := s.handle_size
	if h <= 0 {
		return
	}
	half := h / 2
	xs := [3]i32{sel.x, sel.x + sel.w / 2, sel.x + sel.w}
	ys := [3]i32{sel.y, sel.y + sel.h / 2, sel.y + sel.h}
	for yi in 0 ..< 3 {
		for xi in 0 ..< 3 {
			if xi == 1 && yi == 1 {
				continue // no center handle
			}
			// Edge midpoints and corners only.
			cx := xs[xi]
			cy := ys[yi]
			box := raster.Rect{cx - half, cy - half, h, h}
			raster.fill_rect(target, box, HANDLE_COLOR)
			raster.stroke_rect(target, box, 1, HANDLE_EDGE)
		}
	}
}
