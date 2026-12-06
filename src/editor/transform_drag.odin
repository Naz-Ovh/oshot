package editor

import "../raster"
import "core:math"

// Geom_Snap captures a shape's geometry before a transform, for undo.
Geom_Snap :: struct {
	id:     Shape_Id,
	kind:   Shape_Kind,
	offset: Point,
	width:  f32,
}

// Transform_Drag tracks a transform handle drag.
Transform_Drag :: struct {
	active:                     bool,
	handle:                     Transform_Handle,
	box:                        [4]f32, // geometry box at the start
	pad_l, pad_t, pad_r, pad_b: f32,
	moved:                      bool,
}

// Transform_Point is one handle position with its kind and round flag.
Transform_Point :: struct {
	pos:    Point,
	handle: Transform_Handle,
	round:  bool,
}

// transform_handle_points fills out with the current transform handles and returns the count.
transform_handle_points :: proc(s: ^State, out: []Transform_Point) -> int {
	n := 0
	if s.typed.active || s.drawing.kind != .Select || s.tool == .Crop || s.badge_dragging {
		return 0
	}
	if len(s.picked) == 0 {
		return 0
	}
	if len(s.picked) == 1 {
		shape := shape_mut(s, s.picked[0])
		if shape != nil && shape.alive && !shape.hidden {
			switch k in shape.kind {
			case Line_Shape:
				out[n] = {k.a + shape.offset, .A, true}
				n += 1
				out[n] = {k.b + shape.offset, .B, true}
				return n + 1
			case Arrow_Shape:
				out[n] = {k.a + shape.offset, .A, true}
				n += 1
				out[n] = {k.b + shape.offset, .B, true}
				return n + 1
			case Rect_Shape,
			     Ellipse_Shape,
			     Pen_Shape,
			     Marker_Shape,
			     Text_Shape,
			     Badge_Shape,
			     Blur_Shape,
			     Pixelate_Shape:
			}
		}
	}
	box, ok := picked_visible_box(s)
	if !ok {
		return 0
	}
	fx := [8]f32{0, 0.5, 1, 1, 1, 0.5, 0, 0}
	fy := [8]f32{0, 0, 0, 0.5, 1, 1, 1, 0.5}
	hs := [8]Transform_Handle{.NW, .N, .NE, .E, .SE, .S, .SW, .W}
	for i in 0 ..< 8 {
		out[n] = {
			Point{f32(box.x) + fx[i] * f32(box.w), f32(box.y) + fy[i] * f32(box.h)},
			hs[i],
			false,
		}
		n += 1
	}
	if shape, has_tip := single_badge_with_tip(s); has_tip {
		b := shape.kind.(Badge_Shape)
		out[n] = {b.tip + shape.offset, .Tip, true}
		n += 1
	}
	return n
}

// transform_hit returns the handle under p, or .None.
transform_hit :: proc(s: ^State, p: Point) -> Transform_Handle {
	points: [12]Transform_Point
	n := transform_handle_points(s, points[:])
	hit := f32(HANDLE_HIT) * s.ui_scale
	for i := n - 1; i >= 0; i -= 1 {
		if abs(p[0] - points[i].pos[0]) <= hit && abs(p[1] - points[i].pos[1]) <= hit {
			return points[i].handle
		}
	}
	return .None
}

// transform_snapshot records every picked shape's geometry before a transform.
@(private)
transform_snapshot :: proc(s: ^State) {
	clear(&s.transform_snaps)
	for id in s.picked {
		shape := shape_mut(s, id)
		if shape == nil || !shape.alive || shape.hidden {
			continue
		}
		append(
			&s.transform_snaps,
			Geom_Snap {
				id = id,
				kind = shape.kind,
				offset = shape.offset,
				width = shape.style.width,
			},
		)
	}
}

// transform_begin starts a transform drag from handle h.
transform_begin :: proc(s: ^State, h: Transform_Handle) {
	geom, gok := picked_geom_box(s)
	vis, vok := picked_visible_box(s)
	if !gok || !vok {
		return
	}
	s.transform = Transform_Drag {
		active = true,
		handle = h,
		box    = geom,
		pad_l  = geom[0] - f32(vis.x),
		pad_t  = geom[1] - f32(vis.y),
		pad_r  = f32(vis.x + vis.w) - geom[2],
		pad_b  = f32(vis.y + vis.h) - geom[3],
	}
	transform_snapshot(s)
}

// transform_update applies the active drag at p; returns the dirty rect.
transform_update :: proc(s: ^State, p: Point, shift: bool) -> raster.Rect {
	d := &s.transform
	if !d.active {
		return {}
	}
	dirty: raster.Rect
	switch d.handle {
	case .A, .B:
		dirty = transform_move_endpoint(s, d.handle, p, shift)
	case .Tip:
		dirty = transform_move_tip(s, p, shift)
	case .None:
	case .NW, .N, .NE, .E, .SE, .S, .SW, .W:
		dirty = transform_resize(s, p, shift)
	}
	d.moved = true
	return dirty
}

// transform_finish records the transform as geometry edits (one group) and clears the drag.
transform_finish :: proc(s: ^State) -> raster.Rect {
	if !s.transform.active {
		return {}
	}
	moved := s.transform.moved
	s.transform.active = false
	dirty: raster.Rect
	members := 0
	if moved {
		for snap in s.transform_snaps {
			shape := shape_mut(s, snap.id)
			if shape == nil {
				continue
			}
			push_edit_direct(
				s,
				Edit_Geometry {
					id = snap.id,
					before = snap.kind,
					after = shape.kind,
					before_offset = snap.offset,
					after_offset = shape.offset,
					before_width = snap.width,
					after_width = shape.style.width,
				},
			)
			members += 1
		}
	}
	clear(&s.transform_snaps)
	if members > 1 {
		append(&s.undo_stack, Edit_Group{count = u32(members)})
	}
	for id in s.picked {
		effect_recompute(s, id)
	}
	if vis, ok := picked_visible_box(s); ok {
		dirty = raster.rect_union(dirty, grow_ui(s, vis))
		rebuild_layer(s, vis)
	}
	return dirty
}

// transform_move_endpoint drags one end of a single line or arrow.
@(private)
transform_move_endpoint :: proc(
	s: ^State,
	h: Transform_Handle,
	p: Point,
	shift: bool,
) -> raster.Rect {
	if len(s.picked) != 1 {
		return {}
	}
	id := s.picked[0]
	shape := shape_mut(s, id)
	if shape == nil {
		return {}
	}
	before := shape_bounds(s, id)
	local := Point{p[0] - shape.offset[0], p[1] - shape.offset[1]}
	switch &k in shape.kind {
	case Line_Shape:
		if h == .A {
			k.a = snap_endpoint(k.b, local, shift)
		} else {
			k.b = snap_endpoint(k.a, local, shift)
		}
	case Arrow_Shape:
		if h == .A {
			k.a = snap_endpoint(k.b, local, shift)
		} else {
			k.b = snap_endpoint(k.a, local, shift)
		}
	case Rect_Shape,
	     Ellipse_Shape,
	     Pen_Shape,
	     Marker_Shape,
	     Text_Shape,
	     Badge_Shape,
	     Blur_Shape,
	     Pixelate_Shape:
		return {}
	}
	after := shape_bounds(s, id)
	dirty := raster.rect_union(before, after)
	rebuild_layer(s, dirty)
	return grow_ui(s, dirty)
}

// snap_endpoint returns p, snapped to 45° from anchor when shift is held.
@(private)
snap_endpoint :: proc "contextless" (anchor, p: Point, shift: bool) -> Point {
	if !shift {
		return p
	}
	return constrain_line(anchor, p)
}

// transform_move_tip drags a badge pointer tip.
@(private)
transform_move_tip :: proc(s: ^State, p: Point, shift: bool) -> raster.Rect {
	if len(s.picked) != 1 {
		return {}
	}
	id := s.picked[0]
	shape := shape_mut(s, id)
	if shape == nil {
		return {}
	}
	b, is_badge := shape.kind.(Badge_Shape)
	if !is_badge {
		return {}
	}
	before := shape_bounds(s, id)
	local := Point{p[0] - shape.offset[0], p[1] - shape.offset[1]}
	q := snap_endpoint(b.center, local, shift)
	r := badge_radius_px(shape)
	dx := q[0] - b.center[0]
	dy := q[1] - b.center[1]
	if dx * dx + dy * dy > (r + 4 * s.ui_scale) * (r + 4 * s.ui_scale) {
		b.tip = q
		b.has_tip = true
	} else {
		b.has_tip = false
	}
	shape.kind = b
	after := shape_bounds(s, id)
	dirty := raster.rect_union(before, after)
	rebuild_layer(s, dirty)
	return grow_ui(s, dirty)
}

// is_west reports whether a handle moves the left edge.
is_west :: proc "contextless" (h: Transform_Handle) -> bool {
	return h == .W || h == .NW || h == .SW
}

// is_east reports whether a handle moves the right edge.
is_east :: proc "contextless" (h: Transform_Handle) -> bool {
	return h == .E || h == .NE || h == .SE
}

// is_north reports whether a handle moves the top edge.
is_north :: proc "contextless" (h: Transform_Handle) -> bool {
	return h == .N || h == .NE || h == .NW
}

// is_south reports whether a handle moves the bottom edge.
is_south :: proc "contextless" (h: Transform_Handle) -> bool {
	return h == .S || h == .SE || h == .SW
}

// is_corner reports whether a handle is a corner.
is_corner :: proc "contextless" (h: Transform_Handle) -> bool {
	return h == .NW || h == .NE || h == .SE || h == .SW
}

// map_pt maps a point from the drag's start box into the new box.
@(private)
map_pt :: proc "contextless" (q: Point, bx0, by0, x0, y0, sx, sy: f32) -> Point {
	return {x0 + (q[0] - bx0) * sx, y0 + (q[1] - by0) * sy}
}

// transform_resize maps the picked geometry box to the new box; handles anchor the opposite edge.
transform_resize :: proc(s: ^State, p: Point, shift: bool) -> raster.Rect {
	d := &s.transform
	b := d.box
	bw := max(b[2] - b[0], 1)
	bh := max(b[3] - b[1], 1)
	x0, y0 := b[0], b[1]
	x1, y1 := b[2], b[3]
	h := d.handle
	min_box := f32(MIN_BOX) * s.ui_scale
	has_w := b[2] - b[0] >= 1
	has_h := b[3] - b[1] >= 1
	if is_west(h) && has_w {
		x0 = min(p[0] + d.pad_l, x1 - min_box)
	}
	if is_east(h) && has_w {
		x1 = max(p[0] - d.pad_r, x0 + min_box)
	}
	if is_north(h) && has_h {
		y0 = min(p[1] + d.pad_t, y1 - min_box)
	}
	if is_south(h) && has_h {
		y1 = max(p[1] - d.pad_b, y0 + min_box)
	}
	sx := ((x1 - x0) / bw) if has_w else f32(1)
	sy := ((y1 - y0) / bh) if has_h else f32(1)
	if shift && is_corner(h) {
		k := max(sx, sy)
		sx = k
		sy = k
		if is_west(h) {
			x0 = x1 - bw * k
		} else {
			x1 = x0 + bw * k
		}
		if is_north(h) {
			y0 = y1 - bh * k
		} else {
			y1 = y0 + bh * k
		}
	}
	factor := sy
	if is_corner(h) {
		factor = math.sqrt(sx * sy)
	} else if h == .E || h == .W {
		factor = sx
	}
	dirty: raster.Rect
	for snap in s.transform_snaps {
		shape := shape_mut(s, snap.id)
		if shape == nil {
			continue
		}
		before := shape_bounds(s, snap.id)
		scale_shape_kind(s, shape, snap, b[0], b[1], x0, y0, sx, sy, factor)
		after := shape_bounds(s, snap.id)
		dd := raster.rect_union(before, after)
		rebuild_layer(s, dd)
		dirty = raster.rect_union(dirty, dd)
	}
	return grow_ui(s, dirty)
}

// scale_shape_kind applies a box resize to one shape from its snapshot.
@(private)
scale_shape_kind :: proc(
	s: ^State,
	shape: ^Shape,
	snap: Geom_Snap,
	bx0, by0, x0, y0, sx, sy, factor: f32,
) {
	switch &k in shape.kind {
	case Rect_Shape:
		old := snap.kind.(Rect_Shape)
		k.a = map_pt(old.a, bx0, by0, x0, y0, sx, sy)
		k.b = map_pt(old.b, bx0, by0, x0, y0, sx, sy)
	case Ellipse_Shape:
		old := snap.kind.(Ellipse_Shape)
		k.a = map_pt(old.a, bx0, by0, x0, y0, sx, sy)
		k.b = map_pt(old.b, bx0, by0, x0, y0, sx, sy)
	case Line_Shape:
		old := snap.kind.(Line_Shape)
		k.a = map_pt(old.a, bx0, by0, x0, y0, sx, sy)
		k.b = map_pt(old.b, bx0, by0, x0, y0, sx, sy)
	case Arrow_Shape:
		old := snap.kind.(Arrow_Shape)
		k.a = map_pt(old.a, bx0, by0, x0, y0, sx, sy)
		k.b = map_pt(old.b, bx0, by0, x0, y0, sx, sy)
	case Blur_Shape:
		old := snap.kind.(Blur_Shape)
		k.a = map_pt(old.a, bx0, by0, x0, y0, sx, sy)
		k.b = map_pt(old.b, bx0, by0, x0, y0, sx, sy)
		k.cache_valid = false
	case Pixelate_Shape:
		old := snap.kind.(Pixelate_Shape)
		k.a = map_pt(old.a, bx0, by0, x0, y0, sx, sy)
		k.b = map_pt(old.b, bx0, by0, x0, y0, sx, sy)
		k.cache_valid = false
	case Pen_Shape:
		old := snap.kind.(Pen_Shape)
		first, count := append_transformed_points(
			s,
			old.first,
			old.count,
			bx0,
			by0,
			x0,
			y0,
			sx,
			sy,
		)
		k.first, k.count = first, count
	case Marker_Shape:
		old := snap.kind.(Marker_Shape)
		first, count := append_transformed_points(
			s,
			old.first,
			old.count,
			bx0,
			by0,
			x0,
			y0,
			sx,
			sy,
		)
		k.first, k.count = first, count
	case Text_Shape:
		old := snap.kind.(Text_Shape)
		k.pos = map_pt(old.pos, bx0, by0, x0, y0, sx, sy)
		size_kind := size_kind_for_shape(snap.kind)
		lo := SIZE_MIN[size_kind] * s.ui_scale
		hi := SIZE_MAX[size_kind] * s.ui_scale
		shape.style.width = clamp(snap.width * factor, lo, hi)
		set_run_style(s, k.run, shape.style.width, shape.style.color)
	case Badge_Shape:
		old := snap.kind.(Badge_Shape)
		k.center = map_pt(old.center, bx0, by0, x0, y0, sx, sy)
		if old.has_tip {
			k.tip = map_pt(old.tip, bx0, by0, x0, y0, sx, sy)
		}
		lo := SIZE_MIN[.Badge] * s.ui_scale
		hi := SIZE_MAX[.Badge] * s.ui_scale
		shape.style.width = clamp(snap.width * factor, lo, hi)
		set_run_style(s, k.run, shape.style.width * 0.55, badge_number_color(shape.style.color))
	}
}

// append_transformed_points appends a mapped copy of a point range and returns its new range.
@(private)
append_transformed_points :: proc(
	s: ^State,
	first, count: u32,
	bx0, by0, x0, y0, sx, sy: f32,
) -> (
	u32,
	u32,
) {
	new_first := u32(len(s.points))
	for i in 0 ..< int(count) {
		p := s.points[first + u32(i)]
		append(&s.points, map_pt(p, bx0, by0, x0, y0, sx, sy))
	}
	return new_first, count
}
