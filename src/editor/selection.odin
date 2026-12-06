package editor

import "../raster"

// Returns the selection rect normalized so w and h are non-negative.
normalize :: proc "contextless" (r: raster.Rect) -> raster.Rect {
	x0 := min(r.x, r.x + r.w)
	y0 := min(r.y, r.y + r.h)
	x1 := max(r.x, r.x + r.w)
	y1 := max(r.y, r.y + r.h)
	return raster.Rect{x0, y0, x1 - x0, y1 - y0}
}

// Clamps r so it lies fully inside the image, keeping its size when it fits.
clamp_rect :: proc "contextless" (s: ^State, r: raster.Rect) -> raster.Rect {
	x := clamp(r.x, 0, max(s.image.width - r.w, 0))
	y := clamp(r.y, 0, max(s.image.height - r.h, 0))
	return raster.Rect{x, y, r.w, r.h}
}

// Reports whether p is inside r.
point_in :: proc "contextless" (r: raster.Rect, p: Point) -> bool {
	return p[0] >= f32(r.x) && p[0] < f32(r.x + r.w) && p[1] >= f32(r.y) && p[1] < f32(r.y + r.h)
}

// on_selection_border reports whether p is on the selection's border band (not a handle).
on_selection_border :: proc "contextless" (s: ^State, p: Point) -> bool {
	if raster.rect_empty(s.selection) {
		return false
	}
	r := s.selection
	b := f32(6 * s.ui_scale)
	in_x := p[0] >= f32(r.x) - b && p[0] <= f32(r.x + r.w) + b
	in_y := p[1] >= f32(r.y) - b && p[1] <= f32(r.y + r.h) + b
	on_h := in_x && (abs(p[1] - f32(r.y)) <= b || abs(p[1] - f32(r.y + r.h)) <= b)
	on_v := in_y && (abs(p[0] - f32(r.x)) <= b || abs(p[0] - f32(r.x + r.w)) <= b)
	return on_h || on_v
}

// Returns whether the point lies within radius of an axis-aligned circle.
near :: proc "contextless" (p, center: Point, radius: f32) -> bool {
	dx := p[0] - center[0]
	dy := p[1] - center[1]
	return dx * dx + dy * dy <= radius * radius
}

// Returns which part of the selection, if any, is under p.
hit_test :: proc(s: ^State, p: Point) -> Handle {
	if raster.rect_empty(s.selection) {
		return .None
	}
	r := s.selection
	rx, ry, rw, rh := f32(r.x), f32(r.y), f32(r.w), f32(r.h)
	radius := f32(s.hit_radius)
	left, midx, right := rx, rx + rw / 2, rx + rw
	top, midy, bottom := ry, ry + rh / 2, ry + rh
	// Corners first, then edge midpoints.
	if near(p, {left, top}, radius) {
		return .NW
	}
	if near(p, {right, top}, radius) {
		return .NE
	}
	if near(p, {left, bottom}, radius) {
		return .SW
	}
	if near(p, {right, bottom}, radius) {
		return .SE
	}
	if near(p, {midx, top}, radius) {
		return .N
	}
	if near(p, {midx, bottom}, radius) {
		return .S
	}
	if near(p, {left, midy}, radius) {
		return .W
	}
	if near(p, {right, midy}, radius) {
		return .E
	}
	if p[0] >= rx && p[0] < rx + rw && p[1] >= ry && p[1] < ry + rh {
		return .Inside
	}
	return .None
}

// Maps a handle to the cursor to show.
cursor_for :: proc "contextless" (h: Handle) -> Cursor {
	switch h {
	case .None:
		return .Crosshair
	case .Inside:
		return .Move
	case .N, .S:
		return .Resize_NS
	case .E, .W:
		return .Resize_EW
	case .NW, .SE:
		return .Resize_NWSE
	case .NE, .SW:
		return .Resize_NESW
	}
	return .Crosshair
}

// Returns the selection grown by the handle and border draw margin on every side.
grown :: proc "contextless" (s: ^State, r: raster.Rect) -> raster.Rect {
	if raster.rect_empty(r) {
		return {}
	}
	m := s.handle_size + s.border
	return raster.Rect{r.x - m, r.y - m, r.w + 2 * m, r.h + 2 * m}
}

// Returns the dirty rect for changing from old to new: both grown, unioned. Empty old dirties all.
dirty_change :: proc "contextless" (s: ^State, old, new: raster.Rect) -> raster.Rect {
	if raster.rect_empty(old) || raster.rect_empty(new) {
		return raster.pixels_bounds(s.image)
	}
	return raster.rect_union(grown(s, old), grown(s, new))
}

// Applies the current drag to the selection and returns the dirty rect.
drag_update :: proc(s: ^State) -> raster.Rect {
	old := s.selection
	p := s.pointer
	img := raster.pixels_bounds(s.image)
	switch s.drag.handle {
	case .None:
		s.selection = normalize(
			raster.Rect {
				i32(s.drag.start[0]),
				i32(s.drag.start[1]),
				i32(p[0]) - i32(s.drag.start[0]),
				i32(p[1]) - i32(s.drag.start[1]),
			},
		)
		s.selection = raster.rect_intersect(s.selection, img)
	case .Inside:
		dx := i32(p[0] - s.drag.start[0])
		dy := i32(p[1] - s.drag.start[1])
		moved := raster.Rect {
			s.drag.start_sel.x + dx,
			s.drag.start_sel.y + dy,
			s.drag.start_sel.w,
			s.drag.start_sel.h,
		}
		s.selection = clamp_rect(s, moved)
	case .N, .S, .E, .W, .NE, .NW, .SE, .SW:
		s.selection = resize_rect(s, s.drag.start_sel, s.drag.handle, i32(p[0]), i32(p[1]))
	}
	return dirty_change(s, old, s.selection)
}

// Moves the edges the handle owns to (x, y), normalizing and clamping to the image.
resize_rect :: proc "contextless" (
	s: ^State,
	base: raster.Rect,
	h: Handle,
	x, y: i32,
) -> raster.Rect {
	x0, y0 := base.x, base.y
	x1, y1 := base.x + base.w, base.y + base.h
	if h == .W || h == .NW || h == .SW {
		x0 = x
	}
	if h == .E || h == .NE || h == .SE {
		x1 = x
	}
	if h == .N || h == .NE || h == .NW {
		y0 = y
	}
	if h == .S || h == .SE || h == .SW {
		y1 = y
	}
	r := normalize(raster.Rect{x0, y0, x1 - x0, y1 - y0})
	return raster.rect_intersect(r, raster.pixels_bounds(s.image))
}

// Moves the selection by (dx, dy) pixels, clamped inside the image.
move_selection :: proc(s: ^State, dx, dy: i32) -> raster.Rect {
	if raster.rect_empty(s.selection) {
		return {}
	}
	old := s.selection
	old_ui := raster.rect_union(
		toolbar_rect(s),
		raster.rect_union(size_label_rect(s), symbol_panel_rect(s)),
	)
	s.selection = clamp_rect(s, raster.Rect{old.x + dx, old.y + dy, old.w, old.h})
	new_ui := raster.rect_union(
		toolbar_rect(s),
		raster.rect_union(size_label_rect(s), symbol_panel_rect(s)),
	)
	return raster.rect_union(
		dirty_change(s, old, s.selection),
		grow_ui(s, raster.rect_union(old_ui, new_ui)),
	)
}

// Returns the rect an action uses: the selection, or the screen under the pointer.
action_rect :: proc "contextless" (s: ^State) -> raster.Rect {
	if !raster.rect_empty(s.selection) {
		return s.selection
	}
	return screen_for(s, s.pointer)
}
