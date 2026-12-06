package editor

import "../raster"

DIM_AMOUNT :: 100 // out of 255
BORDER_COLOR :: 0xFFFF_FFFF
HANDLE_COLOR :: 0xFFFF_FFFF
HANDLE_EDGE :: 0xFF00_0000

// Draws the editor view of area (capture pixels) into target, whose top-left is at origin in capture pixels.
render :: proc(s: ^State, buffer: raster.Pixels, buffer_origin: [2]i32, area: raster.Rect) {
	// Work in "target pixels": shift area from capture to target coordinates.
	local := raster.Rect{area.x - buffer_origin[0], area.y - buffer_origin[1], area.w, area.h}
	local = raster.rect_intersect(local, raster.pixels_bounds(buffer))
	if raster.rect_empty(local) {
		return
	}

	// Restrict every drawing operation to the damaged target region.
	target := raster.sub_pixels(buffer, local)
	origin := [2]i32{buffer_origin[0] + local.x, buffer_origin[1] + local.y}
	local = raster.pixels_bounds(target)
	// Copy the capture for the same region.
	source := raster.Rect{origin[0], origin[1], local.w, local.h}
	raster.copy_rect(target, local.x, local.y, s.image, source)

	// Composite committed annotations, then draw the live shape into the target.
	raster.blit_rect_over(target, 0, 0, s.layer, source)
	if s.drawing.kind != .Select &&
	   !raster.rect_empty(raster.rect_intersect(live_shape_bounds(s), source)) {
		live: Shape = live_shape(s)
		draw_shape_value(s, &live, target, origin, local)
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

	if !raster.rect_empty(raster.rect_intersect(grown(s, s.selection), source)) {
		draw_selection(s, target, origin)
	}
	if !raster.rect_empty(raster.rect_intersect(overlay_margin(transform_dirty_rect(s)), source)) {
		draw_transform(s, target, origin)
	}
	if s.hover_shape != NO_SHAPE &&
	   !raster.rect_empty(raster.rect_intersect(overlay_margin(hover_outline_rect(s)), source)) {
		draw_hover_outline(s, target, origin)
	}
	if s.marquee.active &&
	   !raster.rect_empty(raster.rect_intersect(overlay_margin(marquee_dirty(s)), source)) {
		draw_marquee(s, target, origin)
	}
	if !raster.rect_empty(raster.rect_intersect(overlay_margin(size_label_rect(s)), source)) {
		draw_size_label(s, target, origin)
	}
	if !raster.rect_empty(raster.rect_intersect(caret_rect(s), source)) {
		draw_caret(s, target, origin)
	}
	if !raster.rect_empty(raster.rect_intersect(overlay_margin(toolbar_rect(s)), source)) {
		draw_toolbar(s, target, origin)
	}
	if !raster.rect_empty(raster.rect_intersect(overlay_margin(tooltip_rect(s)), source)) {
		draw_tooltip(s, target, origin)
	}
	if !raster.rect_empty(raster.rect_intersect(overlay_margin(symbol_panel_rect(s)), source)) {
		draw_symbols(s, target, origin)
	}
	if !raster.rect_empty(raster.rect_intersect(overlay_margin(size_hud_rect(s)), source)) {
		draw_size_hud(s, target, origin)
	}
	if !raster.rect_empty(raster.rect_intersect(overlay_margin(pointer_ring_rect(s)), source)) {
		draw_pointer_ring(s, target, origin)
	}
	if s.panel_open &&
	   !raster.rect_empty(raster.rect_intersect(overlay_margin(panel_rect(s)), source)) {
		draw_panel(s, target, origin)
	}
	if !raster.rect_empty(raster.rect_intersect(overlay_margin(wheel_dirty_rect(s)), source)) {
		draw_color_wheel(s, target, origin)
	}
}

// overlay_margin grows an overlay rect by its anti-aliasing fringe so a damage tile touching only
// the fringe still draws it.
@(private)
overlay_margin :: proc "contextless" (r: raster.Rect) -> raster.Rect {
	if raster.rect_empty(r) {
		return {}
	}
	m := i32(2)
	return raster.Rect{r.x - m, r.y - m, r.w + 2 * m, r.h + 2 * m}
}

// Returns a Shape value for the live drawing.
@(private)
live_shape :: proc(s: ^State) -> Shape {
	k := s.drawing
	shape := Shape {
		style = Style{color = s.color, width = tool_size_px(s, k.kind)},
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
	case .Crop, .Select, .Text, .Badge:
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
