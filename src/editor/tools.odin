package editor

import "../raster"
import "core:math"

// Selects a color index and returns the dirty rect (restyling a selection if any).
select_color :: proc(s: ^State, index: int) -> raster.Rect {
	if index < 0 || index >= len(PALETTE) {
		return {}
	}
	return apply_style(s, Style{color = PALETTE[index], width = s.style.width})
}

// Steps the width by +/- one and returns the dirty rect.
step_width :: proc(s: ^State, direction: i32) -> raster.Rect {
	index := current_width_index(s, s.style.width)
	index = clamp(index + int(direction), 0, len(WIDTHS) - 1)
	return apply_style(s, Style{color = s.style.color, width = WIDTHS[index] * s.ui_scale})
}

// Returns the index of the current width in WIDTHS.
@(private)
current_width_index :: proc(s: ^State, width: f32) -> int {
	best := 0
	best_dist := f32(1e18)
	for w, i in WIDTHS {
		dist := abs(w * s.ui_scale - width)
		if dist < best_dist {
			best_dist = dist
			best = i
		}
	}
	return best
}

// Applies a style as current, and to the selected shape if any (recorded in history).
@(private)
apply_style :: proc(s: ^State, style: Style) -> raster.Rect {
	s.style = style
	if s.selected == NO_SHAPE {
		return {}
	}
	shape := shape_mut(s, s.selected)
	if shape == nil || !shape.alive {
		return {}
	}
	before := shape_bounds(s, s.selected)
	old := shape.style
	if old == style {
		return {}
	}
	shape.style = style
	push_edit(s, Edit_Style{id = s.selected, before = old, after = style})
	// Text size follows the width setting; effects recompute their strength.
	switch k in shape.kind {
	case Text_Shape:
		set_run_style(s, k.run, text_size_for(s, s.style.width), style.color)
	case Badge_Shape:
		set_run_style(
			s,
			k.run,
			badge_radius(s, style.width) * 1.2,
			badge_number_color(style.color),
		)
	case Blur_Shape, Pixelate_Shape:
		effect_recompute(s, s.selected)
	case Rect_Shape, Ellipse_Shape, Line_Shape, Arrow_Shape, Pen_Shape, Marker_Shape:
	}
	after := shape_bounds(s, s.selected)
	dirty := raster.rect_union(before, after)
	rebuild_layer(s, dirty)
	return dirty
}

// Sets the active tool and clears shape selection.
set_tool :: proc(s: ^State, tool: Tool) -> raster.Rect {
	dirty: raster.Rect
	if s.typed.active {
		dirty = raster.rect_union(dirty, end_typing(s))
	}
	if s.symbol_picker.open {
		dirty = raster.rect_union(dirty, grow_ui(s, symbol_panel_rect(s)))
		s.symbol_picker.open = false
	}
	s.symbol_index = -1
	s.tool = tool
	if s.selected != NO_SHAPE {
		dirty = raster.rect_union(dirty, grow_ui(s, shape_bounds(s, s.selected)))
		s.selected = NO_SHAPE
	}
	return dirty
}

// Deletes the selected shape; returns the dirty rect.
delete_selected :: proc(s: ^State) -> raster.Rect {
	if s.selected == NO_SHAPE {
		return {}
	}
	shape := shape_mut(s, s.selected)
	if shape == nil || !shape.alive {
		s.selected = NO_SHAPE
		return {}
	}
	bounds := shape_bounds(s, s.selected)
	shape.alive = false
	push_edit(s, Edit_Delete{id = s.selected})
	s.selected = NO_SHAPE
	rebuild_layer(s, bounds)
	return grow_ui(s, bounds)
}

// Starts a shape drag for a drawing tool at p.
start_shape :: proc(s: ^State, p: Point) {
	s.drawing = Shape_Known {
		kind  = s.tool,
		a     = p,
		b     = p,
		first = u32(len(s.points)),
		count = 0,
	}
	s.point_has_last = false
	if s.tool == .Pen || s.tool == .Marker {
		append(&s.points, p)
		s.drawing.count = 1
		s.point_last = p
		s.point_has_last = true
	}
}

// Updates the live shape to the pointer, constraining with shift when requested.
@(private)
live_bounds :: proc(s: ^State) -> raster.Rect {
	k := s.drawing
	if k.kind == .Pen || k.kind == .Marker {
		return points_bounds_of(s, k.first, k.count)
	}
	pad := s.style.width / 2 + 1
	x0 := min(k.a[0], k.b[0]) - pad
	y0 := min(k.a[1], k.b[1]) - pad
	x1 := max(k.a[0], k.b[0]) + pad
	y1 := max(k.a[1], k.b[1]) + pad
	return raster.Rect {
		i32(math.floor(x0)),
		i32(math.floor(y0)),
		i32(math.ceil(x1)) - i32(math.floor(x0)),
		i32(math.ceil(y1)) - i32(math.floor(y0)),
	}
}

// Returns the bounds of the live drawing (including a temporary shape view).
live_shape_bounds :: proc(s: ^State) -> raster.Rect {
	if s.drawing.kind == .Select {
		return {}
	}
	value := live_shape(s)
	return shape_bounds_value(s, &value)
}

// Returns integer bounds of a point range.
@(private)
points_bounds_of :: proc(s: ^State, first, count: u32) -> raster.Rect {
	if count == 0 {
		return {}
	}
	x0, y0 := s.points[first][0], s.points[first][1]
	x1, y1 := x0, y0
	for i in 1 ..< int(count) {
		p := s.points[first + u32(i)]
		x0 = min(x0, p[0])
		y0 = min(y0, p[1])
		x1 = max(x1, p[0])
		y1 = max(y1, p[1])
	}
	pad := s.style.width + 2
	return raster.Rect {
		i32(math.floor(x0 - pad)),
		i32(math.floor(y0 - pad)),
		i32(math.ceil(x1 + pad)) - i32(math.floor(x0 - pad)),
		i32(math.ceil(y1 + pad)) - i32(math.floor(y0 - pad)),
	}
}

// Moves the live shape's end point, snapping when shift is held.
update_shape :: proc(s: ^State, p: Point, shift: bool) {
	previous := live_bounds(s)
	a := s.drawing.a
	s.drawing.b = constrain(s, a, p, shift)
	s.handoff_previous = previous
}

// Adds a point to a pen/marker drag when it moved at least one pixel.
append_point :: proc(s: ^State, p: Point) -> raster.Rect {
	if !s.point_has_last {
		return {}
	}
	dx := p[0] - s.point_last[0]
	dy := p[1] - s.point_last[1]
	if dx * dx + dy * dy < 1 {
		return {}
	}
	previous := live_bounds(s)
	append(&s.points, p)
	s.drawing.count += 1
	s.point_last = p
	s.handoff_previous = previous
	return previous
}

// Applies shift constraints to a two-corner shape.
@(private)
constrain :: proc(s: ^State, a, b: Point, shift: bool) -> Point {
	if !shift {
		return b
	}
	switch s.drawing.kind {
	case .Line, .Arrow:
		dx := b[0] - a[0]
		dy := b[1] - a[1]
		angle := math.atan2(dy, dx)
		step := f32(math.PI / 4)
		snapped := f32(math.round(f64(angle / step))) * step
		length := math.sqrt(dx * dx + dy * dy)
		return {a[0] + math.cos(snapped) * length, a[1] + math.sin(snapped) * length}
	case .Rectangle, .Ellipse:
		dx := b[0] - a[0]
		dy := b[1] - a[1]
		size := max(abs(dx), abs(dy))
		return {a[0] + math.copy_sign(size, dx), a[1] + math.copy_sign(size, dy)}
	case .Select, .Pen, .Marker, .Text, .Badge, .Blur, .Pixelate:
		return b
	}
	return b
}

// Finishes the live shape: commits it if big enough, else drops it. Returns the dirty rect.
finish_shape :: proc(s: ^State) -> raster.Rect {
	k := s.drawing
	s.drawing = Shape_Known{}
	previous := s.handoff_previous
	if k.kind == .Pen || k.kind == .Marker {
		if k.count < 2 {
			dirty := points_bounds_of_recovered(s, k.first, k.count)
			// Drop the single stored point.
			if k.count == 1 {
				resize(&s.points, int(k.first))
			}
			return dirty
		}
		kind: Shape_Kind = Pen_Shape {
			first = k.first,
			count = k.count,
		}
		if k.kind == .Marker {
			kind = Marker_Shape {
				first = k.first,
				count = k.count,
			}
		}
		return commit_shape(s, kind)
	}
	dx := k.b[0] - k.a[0]
	dy := k.b[1] - k.a[1]
	if dx * dx + dy * dy < 4 {
		return previous
	}
	kind: Shape_Kind
	switch k.kind {
	case .Rectangle:
		kind = Rect_Shape {
			a = k.a,
			b = k.b,
		}
	case .Ellipse:
		kind = Ellipse_Shape {
			a = k.a,
			b = k.b,
		}
	case .Line:
		kind = Line_Shape {
			a = k.a,
			b = k.b,
		}
	case .Arrow:
		kind = Arrow_Shape {
			a = k.a,
			b = k.b,
		}
	case .Blur:
		kind = Blur_Shape {
			a = k.a,
			b = k.b,
		}
	case .Pixelate:
		kind = Pixelate_Shape {
			a = k.a,
			b = k.b,
		}
	case .Select, .Pen, .Marker, .Text, .Badge:
		return previous
	}
	r := commit_shape(s, kind)
	// Compute the effect cache for the just-committed shape.
	index := len(s.shapes) - 1
	if index >= 0 {
		effect_recompute(s, Shape_Id(u32(index)))
		// Redraw the layer region so the cache shows immediately.
		bounds := shape_bounds(s, Shape_Id(u32(index)))
		rebuild_layer(s, bounds)
		return raster.rect_union(r, bounds)
	}
	return r
}

// Returns bounds using the still-stored points before a drop resizes them.
@(private)
points_bounds_of_recovered :: proc(s: ^State, first, count: u32) -> raster.Rect {
	if count == 0 {
		return {}
	}
	pad := s.style.width + 2
	p := s.points[first]
	return raster.Rect {
		i32(math.floor(p[0] - pad)),
		i32(math.floor(p[1] - pad)),
		i32(math.ceil(p[0] + pad)) - i32(math.floor(p[0] - pad)),
		i32(math.ceil(p[1] + pad)) - i32(math.floor(p[1] - pad)),
	}
}

// Appends a shape, draws it into the layer, and records history; returns its dirty bounds.
@(private)
commit_shape :: proc(s: ^State, kind: Shape_Kind) -> raster.Rect {
	shape := Shape {
		kind  = kind,
		style = s.style,
		alive = true,
	}
	append(&s.shapes, shape)
	id := Shape_Id(u32(len(s.shapes) - 1))
	add_to_layer(s, id)
	push_edit(s, Edit_Add{id = id})
	return grow_ui(s, shape_bounds(s, id))
}

// Returns the topmost alive shape under p, or NO_SHAPE.
topmost_hit :: proc(s: ^State, p: Point) -> Shape_Id {
	for i := len(s.shapes) - 1; i >= 0; i -= 1 {
		id := Shape_Id(u32(i))
		if shape_hit(s, id, p) {
			return id
		}
	}
	return NO_SHAPE
}

// Grows a rect by the UI margin so toolbars and dashed boxes repaint cleanly.
grow_ui :: proc(s: ^State, r: raster.Rect) -> raster.Rect {
	if raster.rect_empty(r) {
		return {}
	}
	m := s.handle_size + s.border + s.hit_radius
	return raster.Rect{r.x - m, r.y - m, r.w + 2 * m, r.h + 2 * m}
}
