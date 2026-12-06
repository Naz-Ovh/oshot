package editor

import "../raster"
import "core:math"

// Returns the current logical size of a kind.
logical_size :: proc "contextless" (s: ^State, kind: Size_Kind) -> f32 {
	return s.sizes[kind]
}

// Returns a kind's logical size in capture pixels.
kind_size_px :: proc "contextless" (s: ^State, kind: Size_Kind) -> f32 {
	return s.sizes[kind] * s.ui_scale
}

// Selects a palette color index and returns the dirty rect (restyling the selection if any).
select_color :: proc(s: ^State, index: int) -> raster.Rect {
	if index < 0 || index >= len(PALETTE) {
		return {}
	}
	return apply_color(s, PALETTE[index])
}

// Applies a color as current, restyling the picked shapes or the text being typed.
apply_color :: proc(s: ^State, color: u32) -> raster.Rect {
	s.style.color = color
	if s.typed.active {
		index := int(u32(s.typed.shape))
		if index < len(s.shapes) {
			if ts, is_text := s.shapes[index].kind.(Text_Shape); is_text {
				before := shape_bounds_value(s, &s.shapes[index])
				set_run_style(s, ts.run, s.sizes[.Text] * s.ui_scale, color)
				after := shape_bounds_value(s, &s.shapes[index])
				dirty := raster.rect_union(before, after)
				rebuild_layer(s, dirty)
				return grow_ui(s, dirty)
			}
		}
		return {}
	}
	return restyle_picked(s, Style{color = color, width = s.style.width})
}

// set_color applies a picked color as one undo step: the text being typed, or the picked shapes.
set_color :: proc(s: ^State, color: u32) -> raster.Rect {
	return apply_color(s, color)
}

// restyle_picked applies a style to every picked shape as one undo step.
restyle_picked :: proc(s: ^State, style: Style) -> raster.Rect {
	if len(s.picked) == 0 {
		return {}
	}
	dirty: raster.Rect
	members := 0
	// Collect the ids first; array iteration must not observe edits to the picked set.
	for id in s.picked {
		shape := shape_mut(s, id)
		if shape == nil || !shape.alive {
			continue
		}
		old := shape.style
		if old == style {
			continue
		}
		before := shape_bounds(s, id)
		shape.style = style
		push_edit_direct(s, Edit_Style{id = id, before = old, after = style})
		members += 1
		sync_shape_run(s, shape)
		if is_effect(shape) {
			effect_recompute(s, id)
		}
		after := shape_bounds(s, id)
		d := raster.rect_union(before, after)
		rebuild_layer(s, d)
		dirty = raster.rect_union(dirty, d)
	}
	if members == 0 {
		return {}
	}
	if members > 1 {
		append(&s.undo_stack, Edit_Group{count = u32(members)})
	}
	return grow_ui(s, dirty)
}

// Applies a full style as current, and to the picked shapes if any (recorded in history).
@(private)
apply_style :: proc(s: ^State, style: Style) -> raster.Rect {
	s.style = style
	return restyle_picked(s, style)
}

// Restyles one shape and records an Edit_Style; returns the dirty rect.
restyle_shape :: proc(s: ^State, id: Shape_Id, style: Style) -> raster.Rect {
	shape := shape_mut(s, id)
	if shape == nil || !shape.alive {
		return {}
	}
	before := shape_bounds(s, id)
	old := shape.style
	shape.style = style
	push_edit(s, Edit_Style{id = id, before = old, after = style})
	sync_shape_run(s, shape)
	if is_effect(shape) {
		effect_recompute(s, id)
	}
	after := shape_bounds(s, id)
	dirty := raster.rect_union(before, after)
	rebuild_layer(s, dirty)
	return grow_ui(s, dirty)
}

// Sets a shape's run size and color to match its current style.
sync_shape_run :: proc(s: ^State, shape: ^Shape) {
	switch k in shape.kind {
	case Text_Shape:
		set_run_style(s, k.run, shape.style.width, shape.style.color)
	case Badge_Shape:
		set_run_style(s, k.run, shape.style.width * 0.55, badge_number_color(shape.style.color))
	case Rect_Shape,
	     Ellipse_Shape,
	     Line_Shape,
	     Arrow_Shape,
	     Pen_Shape,
	     Marker_Shape,
	     Blur_Shape,
	     Pixelate_Shape:
	}
}

// Reports whether a shape is a blur or pixelate effect.
@(private)
is_effect :: proc(shape: ^Shape) -> bool {
	switch _ in shape.kind {
	case Blur_Shape, Pixelate_Shape:
		return true
	case Rect_Shape,
	     Ellipse_Shape,
	     Line_Shape,
	     Arrow_Shape,
	     Pen_Shape,
	     Marker_Shape,
	     Text_Shape,
	     Badge_Shape:
		return false
	}
	return false
}

// Sets the active tool and clears the picked set.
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
	if len(s.picked) > 0 {
		dirty = raster.rect_union(dirty, transform_dirty_rect(s))
	}
	for id in s.picked {
		dirty = raster.rect_union(dirty, grow_ui(s, shape_bounds(s, id)))
	}
	pick_clear(s)
	return dirty
}

// delete_selected deletes the picked shapes as one undo step; returns the dirty rect.
delete_selected :: proc(s: ^State) -> raster.Rect {
	if len(s.picked) == 0 {
		return {}
	}
	dirty: raster.Rect
	members := 0
	for id in s.picked {
		shape := shape_mut(s, id)
		if shape == nil || !shape.alive {
			continue
		}
		bounds := shape_bounds(s, id)
		shape.alive = false
		push_edit_direct(s, Edit_Delete{id = id})
		members += 1
		dirty = raster.rect_union(dirty, bounds)
	}
	if members == 0 {
		return {}
	}
	if members > 1 {
		append(&s.undo_stack, Edit_Group{count = u32(members)})
	}
	pick_clear(s)
	rebuild_layer(s, dirty)
	return grow_ui(s, dirty)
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

// Returns the bounds of the live drawing.
@(private)
live_bounds :: proc(s: ^State) -> raster.Rect {
	return live_shape_bounds(s)
}

// Returns the bounds of the live drawing (including a temporary shape view).
live_shape_bounds :: proc(s: ^State) -> raster.Rect {
	if s.drawing.kind == .Select {
		return {}
	}
	value := live_shape(s)
	return shape_bounds_value(s, &value)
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
	return raster.rect_union(previous, live_bounds(s))
}

// Returns the capture-pixel size for a tool from the state's sizes.
@(private)
tool_size_px :: proc "contextless" (s: ^State, tool: Tool) -> f32 {
	kind, ok := size_kind_for_tool(tool)
	if !ok {
		return s.style.width
	}
	return s.sizes[kind] * s.ui_scale
}

// Finishes the live shape: commits it if big enough, else drops it. Returns the dirty rect.
finish_shape :: proc(s: ^State) -> raster.Rect {
	k := s.drawing
	s.drawing = Shape_Known{}
	previous := s.handoff_previous
	s.handoff_previous = {}
	if k.kind == .Pen || k.kind == .Marker {
		if k.count < 2 {
			dirty := points_bounds_of_recovered(s, k.kind, k.first, k.count)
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
	case .Crop, .Select, .Pen, .Marker, .Text, .Badge:
		return previous
	}
	r := commit_shape(s, kind)
	// Compute the effect cache for the just-committed shape.
	index := len(s.shapes) - 1
	if index >= 0 && (k.kind == .Blur || k.kind == .Pixelate) {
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
points_bounds_of_recovered :: proc(s: ^State, kind: Tool, first, count: u32) -> raster.Rect {
	if count == 0 {
		return {}
	}
	width := tool_size_px(s, kind)
	pad := (width * 2 if kind == .Marker else width) + 2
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
	size_kind := size_kind_for_shape(kind)
	shape := Shape {
		kind = kind,
		style = Style{color = s.style.color, width = s.sizes[size_kind] * s.ui_scale},
		alive = true,
		seq = next_seq(s, size_kind),
	}
	append(&s.shapes, shape)
	id := Shape_Id(u32(len(s.shapes) - 1))
	push_order(s, id)
	sync_shape_run(s, &s.shapes[len(s.shapes) - 1])
	add_to_layer(s, id)
	push_edit(s, Edit_Add{id = id})
	pick_one(s, id)
	return grow_ui(s, shape_bounds(s, id))
}

// Returns the next per-kind sequence number, incrementing the counter.
next_seq :: proc(s: ^State, kind: Size_Kind) -> u16 {
	s.seq[kind] += 1
	return s.seq[kind]
}

// Returns the topmost visible shape under p, or NO_SHAPE.
topmost_hit :: proc(s: ^State, p: Point) -> Shape_Id {
	return topmost_pickable(s, p)
}

// Grows a rect by the UI margin so toolbars and dashed boxes repaint cleanly.
grow_ui :: proc(s: ^State, r: raster.Rect) -> raster.Rect {
	if raster.rect_empty(r) {
		return {}
	}
	m := s.handle_size + s.border + s.hit_radius
	return raster.Rect{r.x - m, r.y - m, r.w + 2 * m, r.h + 2 * m}
}
