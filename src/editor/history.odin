package editor

import "../raster"

// Edit_Add records a new shape.
Edit_Add :: struct {
	id: Shape_Id,
}

// Edit_Delete records a deletion.
Edit_Delete :: struct {
	id: Shape_Id,
}

// Edit_Move records a move by delta.
Edit_Move :: struct {
	id:    Shape_Id,
	delta: Point,
}

// Edit_Style records a restyle.
Edit_Style :: struct {
	id:     Shape_Id,
	before: Style,
	after:  Style,
}

// Edit_Text records a text-typing session's before and after byte ranges.
Edit_Text :: struct {
	id:                       Shape_Id,
	before_first, before_len: u32,
	after_first, after_len:   u32,
}

// Edit_Reorder records a shape's old and new positions in State.order.
Edit_Reorder :: struct {
	id:       Shape_Id,
	from, to: u32,
}

// Edit_Visibility records a shape's hidden flag change.
Edit_Visibility :: struct {
	id:     Shape_Id,
	hidden: bool,
}

// Edit_Geometry records a geometry change for one shape (points, offset and width).
Edit_Geometry :: struct {
	id:                          Shape_Id,
	before, after:               Shape_Kind,
	before_offset, after_offset: Point,
	before_width, after_width:   f32,
}

// Edit_Group marks that the previous count edits form one undo step.
Edit_Group :: struct {
	count: u32,
}

// Edit is one undoable change.
Edit :: union {
	Edit_Add,
	Edit_Delete,
	Edit_Move,
	Edit_Style,
	Edit_Text,
	Edit_Reorder,
	Edit_Visibility,
	Edit_Geometry,
	Edit_Group,
}

// Records an edit and clears the redo stack and any size coalescing.
push_edit :: proc(s: ^State, edit: Edit) {
	append(&s.undo_stack, edit)
	clear(&s.redo_stack)
	s.panel_synced = false
	s.coalesce = Coalesce {
		id = NO_SHAPE,
	}
}

// Undoes the last edit; returns the dirty rect it changed.
undo :: proc(s: ^State) -> raster.Rect {
	if len(s.undo_stack) == 0 {
		return {}
	}
	top := s.undo_stack[len(s.undo_stack) - 1]
	if g, is_group := top.(Edit_Group); is_group {
		return undo_group(s, g)
	}
	edit := pop(&s.undo_stack)
	append(&s.redo_stack, edit)
	return apply_edit(s, edit, false)
}

// Redoes the last undone edit; returns the dirty rect it changed.
redo :: proc(s: ^State) -> raster.Rect {
	if len(s.redo_stack) == 0 {
		return {}
	}
	top := s.redo_stack[len(s.redo_stack) - 1]
	if g, is_group := top.(Edit_Group); is_group {
		return redo_group(s, g)
	}
	edit := pop(&s.redo_stack)
	append(&s.undo_stack, edit)
	return apply_edit(s, edit, true)
}

// undo_group pops a group marker and its members, undoes the members in reverse, then moves the
// whole group to the redo stack.
undo_group :: proc(s: ^State, g: Edit_Group) -> raster.Rect {
	count := int(g.count)
	if count == 0 || count >= len(s.undo_stack) {
		return {}
	}
	_ = pop(&s.undo_stack) // the group marker
	dirty: raster.Rect
	for _ in 0 ..< count {
		edit := pop(&s.undo_stack)
		append(&s.redo_stack, edit)
		dirty = raster.rect_union(dirty, apply_edit(s, edit, false))
	}
	append(&s.redo_stack, g)
	return dirty
}

// redo_group pops a group marker and its members, redoes the members in order, then moves the
// whole group back to the undo stack.
redo_group :: proc(s: ^State, g: Edit_Group) -> raster.Rect {
	count := int(g.count)
	if count == 0 || count >= len(s.redo_stack) {
		return {}
	}
	_ = pop(&s.redo_stack) // the group marker
	dirty: raster.Rect
	// Members were pushed to redo in reverse order, so pop count and re-apply in original order.
	members := make([dynamic]Edit, 0, count, context.temp_allocator)
	defer delete(members)
	for _ in 0 ..< count {
		append(&members, pop(&s.redo_stack))
	}
	for i in 0 ..< len(members) {
		edit := members[i]
		append(&s.undo_stack, edit)
		dirty = raster.rect_union(dirty, apply_edit(s, edit, true))
	}
	append(&s.undo_stack, g)
	return dirty
}

// Applies an edit forward or backward and rebuilds the affected layer region.
@(private)
apply_edit :: proc(s: ^State, edit: Edit, forward: bool) -> raster.Rect {
	before := shape_bounds(s, edit_id(edit))
	switch e in edit {
	case Edit_Add:
		set_alive(s, e.id, forward)
	case Edit_Delete:
		set_alive(s, e.id, !forward)
	case Edit_Move:
		if shape := shape_mut(s, e.id); shape != nil {
			sign := f32(1) if forward else f32(-1)
			shape.offset[0] += e.delta[0] * sign
			shape.offset[1] += e.delta[1] * sign
		}
	case Edit_Style:
		if shape := shape_mut(s, e.id); shape != nil {
			shape.style = e.after if forward else e.before
			sync_shape_run(s, shape)
		}
	case Edit_Text:
		if shape := shape_mut(s, e.id); shape != nil {
			if ts, is_text := shape.kind.(Text_Shape); is_text {
				first, length := e.after_first, e.after_len
				if !forward {
					first, length = e.before_first, e.before_len
				}
				run := &s.runs[int(u32(ts.run))]
				run.text_first = first
				run.text_len = length
				run.version += 1
				run.requested = false
			}
		}
	case Edit_Reorder:
		apply_reorder(s, e, forward)
	case Edit_Visibility:
		if shape := shape_mut(s, e.id); shape != nil {
			shape.hidden = e.hidden if forward else !e.hidden
			if shape.hidden {
				remove_pick(s, e.id)
			}
		}
	case Edit_Geometry:
		if shape := shape_mut(s, e.id); shape != nil {
			shape.kind = e.after if forward else e.before
			shape.offset = e.after_offset if forward else e.before_offset
			shape.style.width = e.after_width if forward else e.before_width
			sync_shape_run(s, shape)
		}
	case Edit_Group:
	}
	drop_pick_if_dead(s, edit_id(edit))
	after := shape_bounds(s, edit_id(edit))
	dirty := raster.rect_union(before, after)
	if id := edit_id(edit); id != NO_SHAPE {
		effect_recompute(s, id)
	}
	rebuild_layer(s, dirty)
	return grow_ui(s, dirty)
}

// Applies a reorder edit by moving a shape within State.order.
@(private)
apply_reorder :: proc(s: ^State, e: Edit_Reorder, forward: bool) {
	idx := order_index(s, e.id)
	if idx < 0 {
		return
	}
	to := int(e.to) if forward else int(e.from)
	move_in_order(s, idx, to)
}

// Moves the entry at from to position to within State.order.
move_in_order :: proc(s: ^State, from, to: int) {
	if from < 0 || from >= len(s.order) || to < 0 || to >= len(s.order) || from == to {
		return
	}
	id := s.order[from]
	ordered_remove(&s.order, from)
	insert_at(&s.order, to, id)
}

// Inserts a value at index into a dynamic array.
insert_at :: proc(arr: ^[dynamic]Shape_Id, index: int, value: Shape_Id) {
	append(arr, value)
	for i := len(arr^) - 1; i > index; i -= 1 {
		arr[i] = arr[i - 1]
	}
	arr[index] = value
}

// Returns the shape id of an edit, or NO_SHAPE.
@(private)
edit_id :: proc(edit: Edit) -> Shape_Id {
	switch e in edit {
	case Edit_Add:
		return e.id
	case Edit_Delete:
		return e.id
	case Edit_Move:
		return e.id
	case Edit_Style:
		return e.id
	case Edit_Text:
		return e.id
	case Edit_Reorder:
		return e.id
	case Edit_Visibility:
		return e.id
	case Edit_Geometry:
		return e.id
	case Edit_Group:
		return NO_SHAPE
	}
	return NO_SHAPE
}

// Sets a shape's alive flag.
@(private)
set_alive :: proc(s: ^State, id: Shape_Id, alive: bool) {
	if shape := shape_mut(s, id); shape != nil {
		shape.alive = alive
		if !alive {
			remove_pick(s, id)
		}
	}
}

// remove_pick drops a shape from the picked set.
remove_pick :: proc(s: ^State, id: Shape_Id) {
	for i in 0 ..< len(s.picked) {
		if s.picked[i] == id {
			ordered_remove(&s.picked, i)
			return
		}
	}
}

// drop_pick_if_dead removes a hidden or dead shape from the picked set.
@(private)
drop_pick_if_dead :: proc(s: ^State, id: Shape_Id) {
	shape := shape_mut(s, id)
	if shape == nil {
		return
	}
	if !shape.alive || shape.hidden {
		remove_pick(s, id)
	}
}

// Returns a mutable pointer to a shape, or nil when the id is invalid.
@(private)
shape_mut :: proc(s: ^State, id: Shape_Id) -> ^Shape {
	index := int(u32(id))
	if index >= len(s.shapes) {
		return nil
	}
	return &s.shapes[index]
}
