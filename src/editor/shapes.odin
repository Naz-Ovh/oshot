package editor

import "../raster"
import "core:math"

// Tool names the active editor tool.
Tool :: enum u8 {
	Select,
	Rectangle,
	Ellipse,
	Line,
	Arrow,
	Pen,
	Marker,
	Text,
	Badge,
	Blur,
	Pixelate,
	Crop,
}

// Style is a shape's color and stroke width.
Style :: struct {
	color: u32, // straight 0xAARRGGBB as the user picked it
	width: f32, // capture pixels
}

// Rect_Shape is an axis-aligned rectangle dragged between a and b.
Rect_Shape :: struct {
	a, b: Point,
}

// Ellipse_Shape is an ellipse inscribed in the box between a and b.
Ellipse_Shape :: struct {
	a, b: Point,
}

// Line_Shape is a straight line from a to b.
Line_Shape :: struct {
	a, b: Point,
}

// Arrow_Shape is a line with a head at b.
Arrow_Shape :: struct {
	a, b: Point,
}

// Pen_Shape is a range in State.points drawn as one polyline.
Pen_Shape :: struct {
	first, count: u32,
}

// Marker_Shape is a translucent highlighter range in State.points.
Marker_Shape :: struct {
	first, count: u32,
}

// Text_Shape is a text run placed with its top-left at pos.
Text_Shape :: struct {
	run:    Text_Run_Id,
	pos:    Point,
	symbol: bool, // true for a placed symbol glyph, sized as Symbol
}

// Badge_Shape is a filled circle with a number and an optional pointer tip.
Badge_Shape :: struct {
	run:     Text_Run_Id,
	center:  Point,
	tip:     Point,
	has_tip: bool,
	number:  u32,
}

// Blur_Shape is a blurred copy of the capture under the rect a..b.
Blur_Shape :: struct {
	a, b:        Point,
	cache:       raster.Pixels,
	cache_valid: bool,
}

// Pixelate_Shape is a pixelated copy of the capture under the rect a..b.
Pixelate_Shape :: struct {
	a, b:        Point,
	cache:       raster.Pixels,
	cache_valid: bool,
}

// Shape_Kind is one of the shape data types.
Shape_Kind :: union {
	Rect_Shape,
	Ellipse_Shape,
	Line_Shape,
	Arrow_Shape,
	Pen_Shape,
	Marker_Shape,
	Text_Shape,
	Badge_Shape,
	Blur_Shape,
	Pixelate_Shape,
}

// Shape is one annotation, kept alive across undo by append-only storage.
Shape :: struct {
	kind:   Shape_Kind,
	style:  Style,
	offset: Point, // applied by moves; points stay as drawn
	alive:  bool, // false after delete; undo sets it back
	hidden: bool, // not drawn, hit or exported
	seq:    u16, // per-kind counter, for layer names
}

// Shape_Id is a stable index into State.shapes.
Shape_Id :: distinct u32

NO_SHAPE :: Shape_Id(0xFFFF_FFFF)

// Returns the distance from a point to a segment (editor-local copy).
@(private)
seg_dist :: proc "contextless" (x, y: f32, a, b: [2]f32) -> f32 {
	dx := b[0] - a[0]
	dy := b[1] - a[1]
	length2 := dx * dx + dy * dy
	t: f32
	if length2 > 0 {
		t = clamp(((x - a[0]) * dx + (y - a[1]) * dy) / length2, 0, 1)
	}
	cx := a[0] + t * dx
	cy := a[1] + t * dy
	return math.sqrt((x - cx) * (x - cx) + (y - cy) * (y - cy))
}

// Returns floating-point bounds of a shape including its stroke width and anti-aliasing.
shape_bounds :: proc(s: ^State, id: Shape_Id) -> raster.Rect {
	index := int(u32(id))
	if index >= len(s.shapes) {
		return {}
	}
	shape := &s.shapes[index]
	if !shape.alive {
		return {}
	}
	return shape_bounds_value(s, shape)
}

// Returns bounds of a shape value (used for the live shape too).
shape_bounds_value :: proc(s: ^State, shape: ^Shape) -> raster.Rect {
	pad := shape.style.width / 2 + 1
	ox, oy := shape.offset[0], shape.offset[1]
	x0, y0, x1, y1: f32
	switch k in shape.kind {
	case Rect_Shape:
		x0 = min(k.a[0], k.b[0]) + ox
		y0 = min(k.a[1], k.b[1]) + oy
		x1 = max(k.a[0], k.b[0]) + ox
		y1 = max(k.a[1], k.b[1]) + oy
	case Ellipse_Shape:
		x0 = min(k.a[0], k.b[0]) + ox
		y0 = min(k.a[1], k.b[1]) + oy
		x1 = max(k.a[0], k.b[0]) + ox
		y1 = max(k.a[1], k.b[1]) + oy
	case Line_Shape:
		x0 = min(k.a[0], k.b[0]) + ox
		y0 = min(k.a[1], k.b[1]) + oy
		x1 = max(k.a[0], k.b[0]) + ox
		y1 = max(k.a[1], k.b[1]) + oy
	case Arrow_Shape:
		x0 = min(k.a[0], k.b[0]) + ox
		y0 = min(k.a[1], k.b[1]) + oy
		x1 = max(k.a[0], k.b[0]) + ox
		y1 = max(k.a[1], k.b[1]) + oy
		pad = max(pad, arrow_head_length(s, shape))
	case Pen_Shape:
		if k.count == 0 {
			return {}
		}
		x0, y0 = s.points[k.first][0] + ox, s.points[k.first][1] + oy
		x1, y1 = x0, y0
		for i in 1 ..< int(k.count) {
			p := s.points[k.first + u32(i)]
			x0 = min(x0, p[0] + ox)
			y0 = min(y0, p[1] + oy)
			x1 = max(x1, p[0] + ox)
			y1 = max(y1, p[1] + oy)
		}
	case Marker_Shape:
		if k.count == 0 {
			return {}
		}
		x0, y0 = s.points[k.first][0] + ox, s.points[k.first][1] + oy
		x1, y1 = x0, y0
		for i in 1 ..< int(k.count) {
			p := s.points[k.first + u32(i)]
			x0 = min(x0, p[0] + ox)
			y0 = min(y0, p[1] + oy)
			x1 = max(x1, p[0] + ox)
			y1 = max(y1, p[1] + oy)
		}
		pad = max(pad, shape.style.width / 2)
	case Text_Shape:
		return text_shape_bounds(s, k.run, {k.pos[0] + ox, k.pos[1] + oy})
	case Badge_Shape:
		r := badge_radius_px(shape)
		cx := k.center[0] + ox
		cy := k.center[1] + oy
		x0, y0, x1, y1 = cx - r, cy - r, cx + r, cy + r
		if k.has_tip {
			tx := k.tip[0] + ox
			ty := k.tip[1] + oy
			x0 = min(x0, tx)
			y0 = min(y0, ty)
			x1 = max(x1, tx)
			y1 = max(y1, ty)
		}
		pad = max(pad, 2)
	case Blur_Shape:
		x0 = min(k.a[0], k.b[0]) + ox
		y0 = min(k.a[1], k.b[1]) + oy
		x1 = max(k.a[0], k.b[0]) + ox
		y1 = max(k.a[1], k.b[1]) + oy
	case Pixelate_Shape:
		x0 = min(k.a[0], k.b[0]) + ox
		y0 = min(k.a[1], k.b[1]) + oy
		x1 = max(k.a[0], k.b[0]) + ox
		y1 = max(k.a[1], k.b[1]) + oy
	}
	return raster.Rect {
		i32(math.floor(x0 - pad)),
		i32(math.floor(y0 - pad)),
		i32(math.ceil(x1 + pad)) - i32(math.floor(x0 - pad)),
		i32(math.ceil(y1 + pad)) - i32(math.floor(y0 - pad)),
	}
}

// Returns the arrow head length for a shape.
@(private)
arrow_head_length :: proc(s: ^State, shape: ^Shape) -> f32 {
	return max(4 * shape.style.width, 12 * s.ui_scale)
}

// Returns whether p is within the stroke hit radius of a shape.
shape_hit :: proc(s: ^State, id: Shape_Id, p: Point) -> bool {
	index := int(u32(id))
	if index >= len(s.shapes) {
		return false
	}
	shape := &s.shapes[index]
	if !shape.alive || shape.hidden {
		return false
	}
	threshold := max(shape.style.width / 2, f32(s.hit_radius))
	switch k in shape.kind {
	case Rect_Shape:
		x0 := min(k.a[0], k.b[0]) + shape.offset[0]
		y0 := min(k.a[1], k.b[1]) + shape.offset[1]
		x1 := max(k.a[0], k.b[0]) + shape.offset[0]
		y1 := max(k.a[1], k.b[1]) + shape.offset[1]
		d := f32(1e9)
		d = min(d, seg_dist(p[0], p[1], {x0, y0}, {x1, y0}))
		d = min(d, seg_dist(p[0], p[1], {x1, y0}, {x1, y1}))
		d = min(d, seg_dist(p[0], p[1], {x1, y1}, {x0, y1}))
		d = min(d, seg_dist(p[0], p[1], {x0, y1}, {x0, y0}))
		return d <= threshold
	case Ellipse_Shape:
		cx := (k.a[0] + k.b[0]) / 2 + shape.offset[0]
		cy := (k.a[1] + k.b[1]) / 2 + shape.offset[1]
		rx := abs(k.b[0] - k.a[0]) / 2
		ry := abs(k.b[1] - k.a[1]) / 2
		if rx <= 0 || ry <= 0 {
			return false
		}
		px := (p[0] - cx) / rx
		py := (p[1] - cy) / ry
		norm := math.sqrt(px * px + py * py)
		d := abs(norm - 1) * min(rx, ry)
		return d <= threshold
	case Line_Shape:
		return(
			seg_dist(
				p[0],
				p[1],
				{k.a[0] + shape.offset[0], k.a[1] + shape.offset[1]},
				{k.b[0] + shape.offset[0], k.b[1] + shape.offset[1]},
			) <=
			threshold \
		)
	case Arrow_Shape:
		a := k.a + shape.offset
		b := k.b + shape.offset
		delta := b - a
		length := math.sqrt(delta[0] * delta[0] + delta[1] * delta[1])
		dir := Point{1, 0}
		if length > 0 {dir = delta / length}
		head := arrow_head_length(s, shape)
		base := b - dir * head
		perp := Point{-dir[1], dir[0]} * (head / 2)
		c1, c2 := base + perp, base - perp
		if seg_dist(p[0], p[1], a, base) <= threshold {return true}
		vertices := [3]Point{b, c1, c2}
		positive, negative := false, false
		for i in 0 ..< 3 {
			v, w := vertices[i], vertices[(i + 1) % 3]
			cross := (w[0] - v[0]) * (p[1] - v[1]) - (w[1] - v[1]) * (p[0] - v[0])
			positive = positive || cross > 0
			negative = negative || cross < 0
			if seg_dist(p[0], p[1], v, w) <= threshold {return true}
		}
		return !(positive && negative)

	case Pen_Shape:
		return polyline_hit(s, k.first, k.count, shape.offset, p, threshold)
	case Marker_Shape:
		return polyline_hit(
			s,
			k.first,
			k.count,
			shape.offset,
			p,
			max(shape.style.width / 2, f32(s.hit_radius)),
		)
	case Text_Shape:
		b := text_shape_bounds(s, k.run, {k.pos[0] + shape.offset[0], k.pos[1] + shape.offset[1]})
		return point_in(b, p)
	case Badge_Shape:
		cx := k.center[0] + shape.offset[0]
		cy := k.center[1] + shape.offset[1]
		r := badge_radius_px(shape)
		if seg_dist(p[0], p[1], {cx, cy}, {cx, cy}) <= r + f32(s.hit_radius) {
			return true
		}
		if k.has_tip {
			tx := k.tip[0] + shape.offset[0]
			ty := k.tip[1] + shape.offset[1]
			if seg_dist(p[0], p[1], {cx, cy}, {tx, ty}) <= shape.style.width / 4 {
				return true
			}
		}
		return false
	case Blur_Shape:
		return point_in(rect_of(k.a, k.b, shape.offset), p)
	case Pixelate_Shape:
		return point_in(rect_of(k.a, k.b, shape.offset), p)
	}
	return false
}

// Returns the integer rect of two corners plus an offset.
@(private)
rect_of :: proc(a, b: Point, offset: Point) -> raster.Rect {
	x0 := min(a[0], b[0]) + offset[0]
	y0 := min(a[1], b[1]) + offset[1]
	x1 := max(a[0], b[0]) + offset[0]
	y1 := max(a[1], b[1]) + offset[1]
	return raster.Rect {
		i32(math.floor(x0)),
		i32(math.floor(y0)),
		i32(math.ceil(x1 - x0)),
		i32(math.ceil(y1 - y0)),
	}
}

// Returns whether p is near a polyline of points starting at first.
@(private)
polyline_hit :: proc(
	s: ^State,
	first, count: u32,
	offset: Point,
	p: Point,
	threshold: f32,
) -> bool {
	if count == 0 {
		return false
	}
	if count == 1 {
		q := s.points[first]
		return(
			seg_dist(
				p[0],
				p[1],
				{q[0] + offset[0], q[1] + offset[1]},
				{q[0] + offset[0], q[1] + offset[1]},
			) <=
			threshold \
		)
	}
	for i in 1 ..< int(count) {
		a := s.points[first + u32(i - 1)]
		b := s.points[first + u32(i)]
		d := seg_dist(
			p[0],
			p[1],
			{a[0] + offset[0], a[1] + offset[1]},
			{b[0] + offset[0], b[1] + offset[1]},
		)
		if d <= threshold {
			return true
		}
	}
	return false
}
