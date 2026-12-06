package editor

import "../raster"

// HIT_HANDLE is the half-size of a transform handle's hit area, in logical pixels.
HANDLE_HIT :: 8
// MIN_BOX is the smallest extent a resize may produce, in capture pixels.
MIN_BOX :: 2

// Transform_Handle names one handle of the transform box.
Transform_Handle :: enum u8 {
	None,
	NW,
	N,
	NE,
	E,
	SE,
	S,
	SW,
	W,
	A, // single line/arrow start endpoint
	B, // single line/arrow end endpoint
	Tip, // single badge pointer tip
}

// box_handle_fraction returns the handle's fractional position in the box, or false.
box_handle_fraction :: proc "contextless" (h: Transform_Handle) -> (fx, fy: f32, ok: bool) {
	switch h {
	case .NW:
		return 0, 0, true
	case .N:
		return 0.5, 0, true
	case .NE:
		return 1, 0, true
	case .E:
		return 1, 0.5, true
	case .SE:
		return 1, 1, true
	case .S:
		return 0.5, 1, true
	case .SW:
		return 0, 1, true
	case .W:
		return 0, 0.5, true
	case .None, .A, .B, .Tip:
	}
	return 0, 0, false
}

// picked_geom_box returns the union of picked shapes' geometry boxes (without stroke padding).
picked_geom_box :: proc(s: ^State) -> (box: [4]f32, ok: bool) {
	x0 := f32(1e18)
	y0 := f32(1e18)
	x1 := f32(-1e18)
	y1 := f32(-1e18)
	for id in s.picked {
		shape := shape_mut(s, id)
		if shape == nil || !shape.alive || shape.hidden {
			continue
		}
		r, has := shape_geom_box(s, shape)
		if !has {
			continue
		}
		x0 = min(x0, r[0])
		y0 = min(y0, r[1])
		x1 = max(x1, r[2])
		y1 = max(y1, r[3])
		ok = true
	}
	return {x0, y0, x1, y1}, ok
}

// shape_geom_box returns a shape's geometry box (x0, y0, x1, y1) without stroke padding.
shape_geom_box :: proc(s: ^State, shape: ^Shape) -> ([4]f32, bool) {
	ox := shape.offset[0]
	oy := shape.offset[1]
	switch k in shape.kind {
	case Rect_Shape:
		return {
				min(k.a[0], k.b[0]) + ox,
				min(k.a[1], k.b[1]) + oy,
				max(k.a[0], k.b[0]) + ox,
				max(k.a[1], k.b[1]) + oy,
			},
			true
	case Ellipse_Shape:
		return {
				min(k.a[0], k.b[0]) + ox,
				min(k.a[1], k.b[1]) + oy,
				max(k.a[0], k.b[0]) + ox,
				max(k.a[1], k.b[1]) + oy,
			},
			true
	case Line_Shape:
		return {
				min(k.a[0], k.b[0]) + ox,
				min(k.a[1], k.b[1]) + oy,
				max(k.a[0], k.b[0]) + ox,
				max(k.a[1], k.b[1]) + oy,
			},
			true
	case Arrow_Shape:
		return {
				min(k.a[0], k.b[0]) + ox,
				min(k.a[1], k.b[1]) + oy,
				max(k.a[0], k.b[0]) + ox,
				max(k.a[1], k.b[1]) + oy,
			},
			true
	case Blur_Shape:
		return {
				min(k.a[0], k.b[0]) + ox,
				min(k.a[1], k.b[1]) + oy,
				max(k.a[0], k.b[0]) + ox,
				max(k.a[1], k.b[1]) + oy,
			},
			true
	case Pixelate_Shape:
		return {
				min(k.a[0], k.b[0]) + ox,
				min(k.a[1], k.b[1]) + oy,
				max(k.a[0], k.b[0]) + ox,
				max(k.a[1], k.b[1]) + oy,
			},
			true
	case Pen_Shape:
		return points_box(s, k.first, k.count, ox, oy)
	case Marker_Shape:
		return points_box(s, k.first, k.count, ox, oy)
	case Text_Shape:
		b := text_shape_bounds(s, k.run, {k.pos[0] + ox, k.pos[1] + oy})
		return {f32(b.x), f32(b.y), f32(b.x + b.w), f32(b.y + b.h)}, true
	case Badge_Shape:
		r := badge_radius_px(shape)
		cx := k.center[0] + ox
		cy := k.center[1] + oy
		x0, y0, x1, y1 := cx - r, cy - r, cx + r, cy + r
		if k.has_tip {
			tx := k.tip[0] + ox
			ty := k.tip[1] + oy
			x0 = min(x0, tx)
			y0 = min(y0, ty)
			x1 = max(x1, tx)
			y1 = max(y1, ty)
		}
		return {x0, y0, x1, y1}, true
	}
	return {}, false
}

// points_box returns the geometry box of a point range in State.points plus an offset.
@(private)
points_box :: proc(s: ^State, first, count: u32, ox, oy: f32) -> ([4]f32, bool) {
	if count == 0 {
		return {}, false
	}
	x0, y0 := s.points[first][0] + ox, s.points[first][1] + oy
	x1, y1 := x0, y0
	for i in 1 ..< int(count) {
		p := s.points[first + u32(i)]
		x0 = min(x0, p[0] + ox)
		y0 = min(y0, p[1] + oy)
		x1 = max(x1, p[0] + ox)
		y1 = max(y1, p[1] + oy)
	}
	return {x0, y0, x1, y1}, true
}

// picked_visible_box returns the union of picked shapes' visual bounds, grown by 4 px.
picked_visible_box :: proc(s: ^State) -> (r: raster.Rect, ok: bool) {
	x0 := i32(1 << 30)
	y0 := i32(1 << 30)
	x1 := i32(-(1 << 30))
	y1 := i32(-(1 << 30))
	for id in s.picked {
		if !shape_drawable(s, id) {
			continue
		}
		b := shape_bounds(s, id)
		if raster.rect_empty(b) {
			continue
		}
		x0 = min(x0, b.x)
		y0 = min(y0, b.y)
		x1 = max(x1, b.x + b.w)
		y1 = max(y1, b.y + b.h)
		ok = true
	}
	if !ok {
		return {}, false
	}
	grow := i32(4 * s.ui_scale)
	return raster.Rect{x0 - grow, y0 - grow, x1 - x0 + 2 * grow, y1 - y0 + 2 * grow}, true
}

// single_line_like reports whether a single picked Line or Arrow shows endpoint handles.
single_line_like :: proc(s: ^State) -> (shape: ^Shape, ok: bool) {
	if len(s.picked) != 1 {
		return nil, false
	}
	sh := shape_mut(s, s.picked[0])
	if sh == nil || !sh.alive || sh.hidden {
		return nil, false
	}
	switch _ in sh.kind {
	case Line_Shape, Arrow_Shape:
		return sh, true
	case Rect_Shape,
	     Ellipse_Shape,
	     Pen_Shape,
	     Marker_Shape,
	     Text_Shape,
	     Badge_Shape,
	     Blur_Shape,
	     Pixelate_Shape:
		return nil, false
	}
	return nil, false
}

// single_badge_with_tip returns a single picked badge that has a tip, for its tip handle.
single_badge_with_tip :: proc(s: ^State) -> (shape: ^Shape, ok: bool) {
	if len(s.picked) != 1 {
		return nil, false
	}
	sh := shape_mut(s, s.picked[0])
	if sh == nil || !sh.alive || sh.hidden {
		return nil, false
	}
	if b, is_badge := sh.kind.(Badge_Shape); is_badge && b.has_tip {
		return sh, true
	}
	return nil, false
}
