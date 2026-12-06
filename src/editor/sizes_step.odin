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
	if first := picked_first(s); first != NO_SHAPE && int(u32(first)) < len(s.shapes) {
		shape := &s.shapes[int(u32(first))]
		if shape.alive {
			kind := size_kind_for_shape(shape.kind)
			return Size_Target {
					kind = kind,
					size = shape.style.width / s.ui_scale,
					count = i32(len(s.picked)),
					shapes = true,
					shape = first,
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
	if target.shapes && len(s.picked) > 1 && !s.typed.active {
		// Every picked shape steps on its own kind's slice, as one group.
		picked_dirty, first_kind, first_next, changed, limit_hit := step_picked_sizes(s, steps)
		if changed == 0 {
			return {}
		}
		s.sizes[first_kind] = first_next
		hud_limit := Hud_Limit.None
		if limit_hit {
			hud_limit = .Max if steps > 0 else .Min
		}
		hud_show(s, first_kind, first_next, i32(changed), hud_limit)
		return picked_dirty
	}
	if target.shapes {
		dirty = step_shape_size(s, target.shape, steps, target.kind)
	}
	live_drawing := s.drawing.kind != .Select
	before_live := live_bounds(s) if live_drawing else raster.Rect{}
	// The resized kind also updates that kind's tool size.
	s.sizes[target.kind] = next
	if live_drawing {
		dirty = raster.rect_union(dirty, raster.rect_union(before_live, live_bounds(s)))
	}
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

// step_picked_sizes steps every picked shape on its own kind's slice as one group; consecutive
// ticks while the readout shows update that group's members instead of pushing a new one.
@(private)
step_picked_sizes :: proc(
	s: ^State,
	steps: i32,
) -> (
	dirty: raster.Rect,
	first_kind: Size_Kind,
	first_next: f32,
	changed: int,
	limit_hit: bool,
) {
	ids := make([dynamic]Shape_Id, 0, len(s.picked), context.temp_allocator)
	defer delete(ids)
	styles := make([dynamic]Style, 0, len(s.picked), context.temp_allocator)
	defer delete(styles)
	olds := make([dynamic]Style, 0, len(s.picked), context.temp_allocator)
	defer delete(olds)
	first := true
	for id in s.picked {
		shape := shape_mut(s, id)
		if shape == nil || !shape_drawable(s, id) {
			continue
		}
		kind := size_kind_for_shape(shape.kind)
		logical := shape.style.width / s.ui_scale
		next := size_step(logical, steps, SIZE_MIN[kind], SIZE_MAX[kind])
		if first {
			first_kind = kind
			first_next = next
			first = false
		}
		new_width := next * s.ui_scale
		if new_width == shape.style.width {
			continue
		}
		if (steps > 0 && next >= SIZE_MAX[kind]) || (steps < 0 && next <= SIZE_MIN[kind]) {
			limit_hit = true
		}
		style := shape.style
		style.width = new_width
		append(&ids, id)
		append(&styles, style)
		append(&olds, shape.style)
	}
	changed = len(ids)
	if changed == 0 {
		return {}, first_kind, first_next, 0, limit_hit
	}
	// Coalesce into the top group when every changed shape already belongs to it.
	coalescing := false
	group_count := 0
	if s.coalesce.active && s.coalesce.shapes && len(s.undo_stack) > 0 {
		if g, is_group := s.undo_stack[len(s.undo_stack) - 1].(Edit_Group); is_group {
			group_count = int(g.count)
			if group_count > 0 && group_count < len(s.undo_stack) {
				coalescing = true
				start := len(s.undo_stack) - 1 - group_count
				for id in ids {
					found := false
					for i in start ..< len(s.undo_stack) - 1 {
						if e, is_style := s.undo_stack[i].(Edit_Style); is_style && e.id == id {
							found = true
						}
					}
					if !found {
						coalescing = false
					}
				}
			}
		}
	}
	for id, i in ids {
		before := shape_bounds(s, id)
		apply_width(s, id, styles[i])
		if coalescing {
			start := len(s.undo_stack) - 1 - group_count
			for j in start ..< len(s.undo_stack) - 1 {
				if e, is_style := s.undo_stack[j].(Edit_Style); is_style && e.id == id {
					s.undo_stack[j] = Edit_Style {
						id     = id,
						before = e.before,
						after  = styles[i],
					}
				}
			}
		} else {
			push_edit_direct(s, Edit_Style{id = id, before = olds[i], after = styles[i]})
		}
		dirty = raster.rect_union(dirty, raster.rect_union(before, shape_bounds(s, id)))
	}
	if !coalescing && changed > 1 {
		append(&s.undo_stack, Edit_Group{count = u32(changed)})
	}
	if !coalescing {
		s.coalesce = Coalesce {
			active = true,
			kind   = first_kind,
			shapes = true,
			id     = NO_SHAPE,
		}
	}
	rebuild_layer(s, dirty)
	return grow_ui(s, dirty), first_kind, first_next, changed, limit_hit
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
	s.panel_synced = false
}
