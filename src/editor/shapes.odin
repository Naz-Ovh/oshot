package editor

import "../raster"
import "base:runtime"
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
	run: Text_Run_Id,
	pos: Point,
}

// Badge_Shape is a filled circle with a white number at center.
Badge_Shape :: struct {
	run:    Text_Run_Id,
	center: Point,
	number: u32,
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
		pad = max(pad, shape.style.width * 2)
	case Text_Shape:
		return text_shape_bounds(s, k.run, {k.pos[0] + ox, k.pos[1] + oy})
	case Badge_Shape:
		r := badge_radius(s, shape.style.width)
		return raster.Rect {
			i32(math.floor(k.center[0] + ox - r)),
			i32(math.floor(k.center[1] + oy - r)),
			i32(math.ceil(2 * r)) + 2,
			i32(math.ceil(2 * r)) + 2,
		}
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
	if !shape.alive {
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
			max(shape.style.width * 2, f32(s.hit_radius)),
		)
	case Text_Shape:
		b := text_shape_bounds(s, k.run, {k.pos[0] + shape.offset[0], k.pos[1] + shape.offset[1]})
		return point_in(b, p)
	case Badge_Shape:
		cx := k.center[0] + shape.offset[0]
		cy := k.center[1] + shape.offset[1]
		r := badge_radius(s, shape.style.width)
		return seg_dist(p[0], p[1], {cx, cy}, {cx, cy}) <= r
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

// Draws a shape into a premultiplied layer through the shared mask, clipped to clip.
draw_shape :: proc(
	s: ^State,
	id: Shape_Id,
	dst: raster.Pixels,
	origin: [2]i32,
	clip: raster.Rect,
) {
	index := int(u32(id))
	if index >= len(s.shapes) {
		return
	}
	shape := &s.shapes[index]
	if !shape.alive {
		return
	}
	draw_shape_value(s, shape, dst, origin, clip)
}

// Draws a shape value into dst through the shared mask (used for the live shape too).
draw_shape_value :: proc(
	s: ^State,
	shape: ^Shape,
	dst: raster.Pixels,
	origin: [2]i32,
	clip: raster.Rect,
) {
	color := raster.premultiply(shape.style.color)
	half := shape.style.width / 2
	ox := shape.offset[0] - f32(origin[0])
	oy := shape.offset[1] - f32(origin[1])
	mask := s.mask
	bounds: raster.Rect
	switch k in shape.kind {
	case Rect_Shape:
		x0 := min(k.a[0], k.b[0]) + ox
		y0 := min(k.a[1], k.b[1]) + oy
		x1 := max(k.a[0], k.b[0]) + ox
		y1 := max(k.a[1], k.b[1]) + oy
		bounds = raster.mask_rect(mask, {x0, y0, x1, y1}, half)
	case Ellipse_Shape:
		x0 := min(k.a[0], k.b[0]) + ox
		y0 := min(k.a[1], k.b[1]) + oy
		x1 := max(k.a[0], k.b[0]) + ox
		y1 := max(k.a[1], k.b[1]) + oy
		center := [2]f32{(x0 + x1) / 2, (y0 + y1) / 2}
		radii := [2]f32{abs(x1 - x0) / 2, abs(y1 - y0) / 2}
		bounds = raster.mask_ellipse(mask, center, radii, half)
	case Line_Shape:
		bounds = raster.mask_capsule(
			mask,
			{k.a[0] + ox, k.a[1] + oy},
			{k.b[0] + ox, k.b[1] + oy},
			half,
		)
	case Arrow_Shape:
		bounds = draw_arrow(s, shape, mask, ox, oy, half)
	case Pen_Shape:
		bounds = draw_polyline(s, k.first, k.count, mask, ox, oy, half)
	case Marker_Shape:
		bounds = draw_polyline(s, k.first, k.count, mask, ox, oy, shape.style.width * 2)
		color = raster.premultiply((shape.style.color & 0x00FF_FFFF) | 0x6600_0000)
	case Text_Shape:
		draw_text_shape(s, k, dst, {ox, oy}, clip)
		return
	case Badge_Shape:
		draw_badge_shape(s, shape, k, dst, {ox, oy}, clip)
		return
	case Blur_Shape:
		if !k.cache_valid {
			draw_effect_outline(s, dst, rect_of(k.a, k.b, {ox, oy}), clip)
			return
		}
		draw_effect_cache(
			dst,
			k.cache,
			rect_of(k.a, k.b, {ox, oy}),
			origin,
			raster.pixels_bounds(s.image),
			clip,
		)
		return
	case Pixelate_Shape:
		if !k.cache_valid {
			draw_effect_outline(s, dst, rect_of(k.a, k.b, {ox, oy}), clip)
			return
		}
		draw_effect_cache(
			dst,
			k.cache,
			rect_of(k.a, k.b, {ox, oy}),
			origin,
			raster.pixels_bounds(s.image),
			clip,
		)
		return
	}
	raster.blend_mask(dst, mask, raster.rect_intersect(bounds, clip), color)
	raster.mask_clear(mask, bounds)
}

// Draws an arrow shaft and head into the mask, returning the union bounds.
@(private)
draw_arrow :: proc(s: ^State, shape: ^Shape, mask: raster.Mask, ox, oy, half: f32) -> raster.Rect {
	k := shape.kind.(Arrow_Shape)
	a := [2]f32{k.a[0] + ox, k.a[1] + oy}
	b := [2]f32{k.b[0] + ox, k.b[1] + oy}
	head := arrow_head_length(s, shape)
	dx := b[0] - a[0]
	dy := b[1] - a[1]
	length := math.sqrt(dx * dx + dy * dy)
	bounds: raster.Rect
	if length > head && length > 0 {
		// Shaft ends at the head base.
		dirx := dx / length
		diry := dy / length
		base := [2]f32{b[0] - dirx * head, b[1] - diry * head}
		bounds = raster.mask_capsule(mask, a, base, half)
		// Triangle head: apex at b, base corners perpendicular at the head base.
		half_head := head / 2
		perp := [2]f32{-diry, dirx}
		c1 := [2]f32{base[0] + perp[0] * half_head, base[1] + perp[1] * half_head}
		c2 := [2]f32{base[0] - perp[0] * half_head, base[1] - perp[1] * half_head}
		tri := raster.mask_triangle(mask, b, c1, c2)
		bounds = raster.rect_union(bounds, tri)
	} else {
		// Shaft shorter than the head: draw only a head triangle at b.
		half_head := head / 2
		var_dir := [2]f32{1, 0}
		if length > 0 {
			var_dir = {dx / length, dy / length}
		}
		perp := [2]f32{-var_dir[1], var_dir[0]}
		c1 := [2]f32 {
			b[0] - var_dir[0] * head + perp[0] * half_head,
			b[1] - var_dir[1] * head + perp[1] * half_head,
		}
		c2 := [2]f32 {
			b[0] - var_dir[0] * head - perp[0] * half_head,
			b[1] - var_dir[1] * head - perp[1] * half_head,
		}
		bounds = raster.mask_triangle(mask, b, c1, c2)
	}
	return bounds
}

// Draws a polyline of points into the mask, returning the union bounds.
@(private)
draw_polyline :: proc(
	s: ^State,
	first, count: u32,
	mask: raster.Mask,
	ox, oy, radius: f32,
) -> raster.Rect {
	bounds: raster.Rect
	if count == 0 {
		return bounds
	}
	if count == 1 {
		p := s.points[first]
		return raster.mask_capsule(mask, {p[0] + ox, p[1] + oy}, {p[0] + ox, p[1] + oy}, radius)
	}
	for i in 1 ..< int(count) {
		a := s.points[first + u32(i - 1)]
		b := s.points[first + u32(i)]
		r := raster.mask_capsule(mask, {a[0] + ox, a[1] + oy}, {b[0] + ox, b[1] + oy}, radius)
		bounds = raster.rect_union(bounds, r)
	}
	return bounds
}

// Ensures the shapes/points/mask/layer slices exist, allocated from init's allocator.
@(private, require_results)
shapes_init :: proc(s: ^State, allocator: runtime.Allocator) -> runtime.Allocator_Error {
	s.shapes = make([dynamic]Shape, 0, 256, allocator) or_return
	s.points = make([dynamic]Point, 0, 8192, allocator) or_return
	mask_data := make([]u8, int(s.image.width) * int(s.image.height), allocator) or_return
	s.mask = raster.Mask{mask_data, s.image.width, s.image.height, s.image.width}
	layer_data := make([]u32, int(s.image.width) * int(s.image.height), allocator) or_return
	s.layer = raster.Pixels{layer_data, s.image.width, s.image.height, s.image.width}
	s.selected = NO_SHAPE
	s.style = Style {
		color = PALETTE[0],
		width = WIDTHS[DEFAULT_WIDTH_INDEX] * s.ui_scale,
	}
	s.undo_stack = make([dynamic]Edit, 0, 128, allocator) or_return
	s.redo_stack = make([dynamic]Edit, 0, 128, allocator) or_return
	return nil
}

// Frees the heap-owned bitmaps and caches; leaves session-arena buffers alone.
destroy_heap :: proc(s: ^State) {
	runs_destroy(s)
	if len(s.blur_scratch) > 0 {
		delete(s.blur_scratch, s.bitmap_allocator)
		s.blur_scratch = nil
	}
	for &shape in s.shapes {
		switch k in shape.kind {
		case Blur_Shape:
			if len(k.cache.data) > 0 {
				delete(k.cache.data, s.bitmap_allocator)
			}
			shape.kind = Blur_Shape {
				a = k.a,
				b = k.b,
			}
		case Pixelate_Shape:
			if len(k.cache.data) > 0 {
				delete(k.cache.data, s.bitmap_allocator)
			}
			shape.kind = Pixelate_Shape {
				a = k.a,
				b = k.b,
			}
		case Rect_Shape,
		     Ellipse_Shape,
		     Line_Shape,
		     Arrow_Shape,
		     Pen_Shape,
		     Marker_Shape,
		     Text_Shape,
		     Badge_Shape:
		}
	}
}

// Frees the state's annotation buffers, allocated by init with the same allocator.
destroy :: proc(s: ^State, allocator := context.allocator) {
	destroy_heap(s)
	delete(s.shapes)
	delete(s.points)
	delete(s.mask.data, allocator)
	delete(s.layer.data, allocator)
	delete(s.undo_stack)
	delete(s.redo_stack)
	delete(s.runs)
	delete(s.text_bytes)
	s^ = {}
}
