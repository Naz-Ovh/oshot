package editor

import "../raster"

// Size_Target names what a wheel notch or `[`/`]` resizes.
Size_Target :: struct {
	kind:   Size_Kind,
	size:   f32, // current logical size
	count:  i32, // shapes being resized; 0 means the tool size
	shapes: bool, // true when resizing picked shapes
	shape:  Shape_Id, // the single shape resized when shapes is set, or NO_SHAPE
}

// size_target returns what a wheel notch resizes, in priority order:
// the text being typed, the armed symbol, the selected shape, then the active tool.
size_target :: proc(s: ^State) -> (target: Size_Target, ok: bool) {
	if s.typed.active {
		index := int(u32(s.typed.shape))
		if index < len(s.shapes) {
			return Size_Target {
					kind = .Text,
					size = s.sizes[.Text],
					count = 1,
					shapes = true,
					shape = s.typed.shape,
				},
				true
		}
	}
	if s.symbol_index >= 0 {
		return Size_Target{kind = .Symbol, size = s.sizes[.Symbol]}, true
	}
	if s.selected != NO_SHAPE && int(u32(s.selected)) < len(s.shapes) {
		shape := &s.shapes[int(u32(s.selected))]
		if shape.alive {
			kind := size_kind_for_shape(shape.kind)
			return Size_Target {
					kind = kind,
					size = shape.style.width / s.ui_scale,
					count = 1,
					shapes = true,
					shape = s.selected,
				},
				true
		}
	}
	if kind, has := size_kind_for_tool(s.tool); has {
		return Size_Target{kind = kind, size = s.sizes[kind]}, true
	}
	return {}, false
}

// step_size changes the active size by steps rungs and shows the HUD; returns the dirty rect.
step_size :: proc(s: ^State, steps: i32) -> raster.Rect {
	if steps == 0 {
		return {}
	}
	target, ok := size_target(s)
	if !ok {
		return {}
	}
	lo := SIZE_MIN[target.kind]
	hi := SIZE_MAX[target.kind]
	next := size_step(target.size, steps, lo, hi)
	limit := Hud_Limit.None
	if next >= hi && steps > 0 {
		limit = .Max
	} else if next <= lo && steps < 0 {
		limit = .Min
	}
	dirty: raster.Rect
	if target.shapes {
		dirty = step_shape_size(s, target.shape, steps, target.kind)
	}
	// The resized kind also updates that kind's tool size.
	s.sizes[target.kind] = next
	s.style.width = next * s.ui_scale
	hud_show(s, target.kind, next, target.count, limit)
	return dirty
}

// step_shape_size resizes one shape's captured-pixel width by steps rungs of its own slice.
@(private)
step_shape_size :: proc(s: ^State, id: Shape_Id, steps: i32, kind: Size_Kind) -> raster.Rect {
	shape := shape_mut(s, id)
	if shape == nil || !shape.alive {
		return {}
	}
	logical := shape.style.width / s.ui_scale
	next := size_step(logical, steps, SIZE_MIN[kind], SIZE_MAX[kind])
	new_width := next * s.ui_scale
	if new_width == shape.style.width {
		return {}
	}
	return restyle_coalesced(s, id, new_width)
}

// restyle_coalesced applies a width change and merges it into the current undo step.
@(private)
restyle_coalesced :: proc(s: ^State, id: Shape_Id, width: f32) -> raster.Rect {
	shape := shape_mut(s, id)
	if shape == nil {
		return {}
	}
	style := shape.style
	style.width = width
	before := shape_bounds(s, id)
	coalescing := s.coalesce.active && s.coalesce.shapes && s.coalesce.id == id
	if coalescing && len(s.undo_stack) > 0 {
		if top, is_style := s.undo_stack[len(s.undo_stack) - 1].(Edit_Style);
		   is_style && top.id == id {
			apply_width(s, id, style)
			s.undo_stack[len(s.undo_stack) - 1] = Edit_Style {
				id     = id,
				before = top.before,
				after  = style,
			}
			return finish_width(s, id, before)
		}
	}
	old := shape.style
	apply_width(s, id, style)
	push_edit_direct(s, Edit_Style{id = id, before = old, after = style})
	s.coalesce = Coalesce {
		active = true,
		kind   = size_kind_for_shape(shape.kind),
		shapes = true,
		id     = id,
	}
	return finish_width(s, id, before)
}

// finish_width rebuilds the layer over a width change and returns the dirty rect.
@(private)
finish_width :: proc(s: ^State, id: Shape_Id, before: raster.Rect) -> raster.Rect {
	after := shape_bounds(s, id)
	dirty := raster.rect_union(before, after)
	rebuild_layer(s, dirty)
	return grow_ui(s, dirty)
}

// apply_width sets a shape's width and syncs its run and effect.
@(private)
apply_width :: proc(s: ^State, id: Shape_Id, style: Style) {
	shape := shape_mut(s, id)
	if shape == nil {
		return
	}
	shape.style = style
	sync_shape_run(s, shape)
	if is_effect(shape) {
		effect_recompute(s, id)
	}
}

// Records an edit without resetting coalescing (coalesced size steps use it).
@(private)
push_edit_direct :: proc(s: ^State, edit: Edit) {
	append(&s.undo_stack, edit)
	clear(&s.redo_stack)
}
