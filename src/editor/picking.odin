package editor

import "../raster"

// rects_touch reports whether two rects overlap with positive area.
rects_touch :: proc "contextless" (a, b: raster.Rect) -> bool {
	return a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h
}

// marquee_begin starts a marquee drag at p, keeping the current picks when shift is held.
marquee_begin :: proc(s: ^State, p: Point, shift: bool) {
	s.marquee.active = true
	s.marquee.start = p
	s.marquee.rect = {i32(p[0]), i32(p[1]), 0, 0}
	clear(&s.marquee.base)
	if shift {
		for id in s.picked {
			append(&s.marquee.base, id)
		}
	}
}

// marquee_update extends the marquee to p and repicks; returns the dirty rect.
marquee_update :: proc(s: ^State, p: Point) -> raster.Rect {
	if !s.marquee.active {
		return {}
	}
	before := marquee_dirty(s)
	s.marquee.rect = normalize(
		raster.Rect {
			i32(s.marquee.start[0]),
			i32(s.marquee.start[1]),
			i32(p[0]) - i32(s.marquee.start[0]),
			i32(p[1]) - i32(s.marquee.start[1]),
		},
	)
	// Start from the base picks, then add every visible shape touching the marquee.
	pick_clear(s)
	for id in s.marquee.base {
		if shape_drawable(s, id) {
			append(&s.picked, id)
		}
	}
	for id in s.order {
		if !shape_drawable(s, id) {
			continue
		}
		if raster.rect_empty(shape_bounds(s, id)) {
			continue
		}
		if rects_touch(shape_bounds(s, id), s.marquee.rect) && !is_picked(s, id) {
			append(&s.picked, id)
		}
	}
	return raster.rect_union(before, marquee_dirty(s))
}

// marquee_end finishes the marquee drag; returns the dirty rect.
marquee_end :: proc(s: ^State) -> raster.Rect {
	if !s.marquee.active {
		return {}
	}
	before := marquee_dirty(s)
	s.marquee.active = false
	clear(&s.marquee.base)
	return before
}

// marquee_dirty returns the rect covering the marquee.
marquee_dirty :: proc "contextless" (s: ^State) -> raster.Rect {
	if !s.marquee.active || raster.rect_empty(s.marquee.rect) {
		return {}
	}
	m := i32(4 * s.ui_scale)
	r := s.marquee.rect
	return raster.Rect{r.x - m, r.y - m, r.w + 2 * m, r.h + 2 * m}
}

// Restack_How names a restack operation.
Restack_How :: enum u8 {
	Front,
	Forward,
	Backward,
	Back,
}

// restack_targets computes the new order for a restack of the picked shapes.
restack_targets :: proc(s: ^State, how: Restack_How) -> [dynamic]Shape_Id {
	out := make([dynamic]Shape_Id, 0, len(s.order), context.temp_allocator)
	for id in s.order {
		append(&out, id)
	}
	switch how {
	case .Front:
		clear(&out)
		for id in s.order {
			if !is_operable_pick(s, id) {
				append(&out, id)
			}
		}
		for id in s.order {
			if is_operable_pick(s, id) {
				append(&out, id)
			}
		}
	case .Back:
		clear(&out)
		for id in s.order {
			if is_operable_pick(s, id) {
				append(&out, id)
			}
		}
		for id in s.order {
			if !is_operable_pick(s, id) {
				append(&out, id)
			}
		}
	case .Forward:
		for i := len(out) - 2; i >= 0; i -= 1 {
			if is_operable_pick(s, out[i]) && !is_operable_pick(s, out[i + 1]) {
				out[i], out[i + 1] = out[i + 1], out[i]
			}
		}
	case .Backward:
		for i := 1; i < len(out); i += 1 {
			if is_operable_pick(s, out[i]) && !is_operable_pick(s, out[i - 1]) {
				out[i], out[i - 1] = out[i - 1], out[i]
			}
		}
	}
	return out
}

// is_operable_pick reports whether a shape is picked and can be restacked.
@(private)
is_operable_pick :: proc(s: ^State, id: Shape_Id) -> bool {
	return is_picked(s, id) && shape_drawable(s, id)
}

// can_restack reports whether a restack would change the order.
can_restack :: proc(s: ^State, how: Restack_How) -> bool {
	if len(s.picked) == 0 {
		return false
	}
	target := restack_targets(s, how)
	defer delete(target)
	for id, i in target {
		if s.order[i] != id {
			return true
		}
	}
	return false
}

// reorder_picked restacks the picked shapes as one undo step; returns the dirty rect.
reorder_picked :: proc(s: ^State, how: Restack_How) -> raster.Rect {
	if !can_restack(s, how) {
		return {}
	}
	target := restack_targets(s, how)
	defer delete(target)
	members := 0
	for id, i in target {
		old := order_index(s, id)
		if old < 0 || old == i {
			continue
		}
		move_in_order(s, old, i)
		push_edit_direct(s, Edit_Reorder{id = id, from = u32(old), to = u32(i)})
		members += 1
	}
	if members == 0 {
		return {}
	}
	if members > 1 {
		append(&s.undo_stack, Edit_Group{count = u32(members)})
	}
	dirty := raster.pixels_bounds(s.layer)
	rebuild_layer(s, dirty)
	return dirty
}

// pick_all_visible picks every visible shape and returns the dirty rect.
pick_all_visible :: proc(s: ^State) -> raster.Rect {
	pick_clear(s)
	for id in s.order {
		if shape_drawable(s, id) {
			append(&s.picked, id)
		}
	}
	if vis, ok := picked_visible_box(s); ok {
		return grow_ui(s, vis)
	}
	return {}
}
