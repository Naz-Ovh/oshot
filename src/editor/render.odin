package editor

import "../raster"

DIM_AMOUNT :: 100 // out of 255
BORDER_COLOR :: 0xFFFF_FFFF
HANDLE_COLOR :: 0xFFFF_FFFF
HANDLE_EDGE :: 0xFF00_0000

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

	// Composite the annotation layer, including the live shape if one is being drawn.
	live_bounds: raster.Rect
	if s.drawing.kind != .Select {
		live_bounds = grow_ui(s, live_shape_bounds(s))
		live: Shape = live_shape(s)
		draw_shape_value(s, &live, s.layer, {0, 0}, live_bounds)
	}
	raster.blit_rect_over(target, local.x, local.y, s.layer, source)
	if !raster.rect_empty(live_bounds) {
		// Restore the layer to committed-only so the next screen and export are clean.
		rebuild_layer(s, live_bounds)
	}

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
	draw_selected_box(s, target, origin)
	draw_size_label(s, target, origin)
	draw_caret(s, target, origin)
	draw_toolbar(s, target, origin)
	draw_symbols(s, target, origin)
}

// Returns a Shape value for the live drawing.
@(private)
live_shape :: proc(s: ^State) -> Shape {
	k := s.drawing
	shape := Shape {
		style = s.style,
		alive = true,
	}
	switch k.kind {
	case .Rectangle:
		shape.kind = Rect_Shape {
			a = k.a,
			b = k.b,
		}
	case .Ellipse:
		shape.kind = Ellipse_Shape {
			a = k.a,
			b = k.b,
		}
	case .Line:
		shape.kind = Line_Shape {
			a = k.a,
			b = k.b,
		}
	case .Arrow:
		shape.kind = Arrow_Shape {
			a = k.a,
			b = k.b,
		}
	case .Pen:
		shape.kind = Pen_Shape {
			first = k.first,
			count = k.count,
		}
	case .Marker:
		shape.kind = Marker_Shape {
			first = k.first,
			count = k.count,
		}
	case .Blur:
		shape.kind = Blur_Shape {
			a = k.a,
			b = k.b,
		}
	case .Pixelate:
		shape.kind = Pixelate_Shape {
			a = k.a,
			b = k.b,
		}
	case .Select, .Text, .Badge:
	}
	return shape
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
				continue
			}
			box := raster.Rect{xs[xi] - half, ys[yi] - half, h, h}
			raster.fill_rect(target, box, HANDLE_COLOR)
			raster.stroke_rect(target, box, 1, HANDLE_EDGE)
		}
	}
}

// Draws a dashed box around the selected shape.
draw_selected_box :: proc(s: ^State, target: raster.Pixels, origin: [2]i32) {
	if s.selected == NO_SHAPE {
		return
	}
	bounds := shape_bounds(s, s.selected)
	if raster.rect_empty(bounds) {
		return
	}
	local := raster.Rect {
		bounds.x - origin[0] - 2,
		bounds.y - origin[1] - 2,
		bounds.w + 4,
		bounds.h + 4,
	}
	dashed_rect(target, local, 1, BORDER_COLOR)
}
