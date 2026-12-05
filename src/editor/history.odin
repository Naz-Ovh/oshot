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

// Edit is one undoable change.
Edit :: union {
	Edit_Add,
	Edit_Delete,
	Edit_Move,
	Edit_Style,
	Edit_Text,
}

// Records an edit and clears the redo stack.
push_edit :: proc(s: ^State, edit: Edit) {
	append(&s.undo_stack, edit)
	clear(&s.redo_stack)
}

// Undoes the last edit; returns the dirty rect it changed.
undo :: proc(s: ^State) -> raster.Rect {
	if len(s.undo_stack) == 0 {
		return {}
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
	edit := pop(&s.redo_stack)
	append(&s.undo_stack, edit)
	return apply_edit(s, edit, true)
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
			switch k in shape.kind {
			case Text_Shape:
				set_run_style(s, k.run, text_size_for(s, shape.style.width), shape.style.color)
			case Badge_Shape:
				set_run_style(
					s,
					k.run,
					badge_radius(s, shape.style.width) * 1.2,
					badge_number_color(shape.style.color),
				)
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
	}
	if shape := shape_mut(s, edit_id(edit));
	   shape != nil && !shape.alive && s.selected == edit_id(edit) {
		s.selected = NO_SHAPE
	}
	after := shape_bounds(s, edit_id(edit))
	dirty := raster.rect_union(before, after)
	// Effects must recompute when they become alive or change position or strength.
	if id := edit_id(edit); id != NO_SHAPE {
		effect_recompute(s, id)
	}
	rebuild_layer(s, dirty)
	return grow_ui(s, dirty)
}

// Returns the shape id of an edit.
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
	}
	return NO_SHAPE
}

// Sets a shape's alive flag.
@(private)
set_alive :: proc(s: ^State, id: Shape_Id, alive: bool) {
	if shape := shape_mut(s, id); shape != nil {
		shape.alive = alive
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
