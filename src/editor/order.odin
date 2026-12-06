package editor

// push_order appends a new shape id to the top of the draw order.
push_order :: proc(s: ^State, id: Shape_Id) {
	append(&s.order, id)
}

// returns whether id is picked.
is_picked :: proc(s: ^State, id: Shape_Id) -> bool {
	for p in s.picked {
		if p == id {
			return true
		}
	}
	return false
}

// pick_one replaces the picked set with a single shape (or clears it for NO_SHAPE).
pick_one :: proc(s: ^State, id: Shape_Id) {
	clear(&s.picked)
	if id != NO_SHAPE {
		append(&s.picked, id)
	}
}

// pick_clear empties the picked set.
pick_clear :: proc(s: ^State) {
	clear(&s.picked)
}

// toggle_pick adds a shape to the picked set or removes it.
toggle_pick :: proc(s: ^State, id: Shape_Id) {
	for i in 0 ..< len(s.picked) {
		if s.picked[i] == id {
			ordered_remove(&s.picked, i)
			return
		}
	}
	append(&s.picked, id)
}

// picked_count returns how many shapes are picked.
picked_count :: proc "contextless" (s: ^State) -> int {
	return len(s.picked)
}

// picked_first returns the first picked shape, or NO_SHAPE.
picked_first :: proc(s: ^State) -> Shape_Id {
	if len(s.picked) == 0 {
		return NO_SHAPE
	}
	return s.picked[0]
}

// topmost_pickable returns the topmost visible shape under p, scanning order from the top.
topmost_pickable :: proc(s: ^State, p: Point) -> Shape_Id {
	for i := len(s.order) - 1; i >= 0; i -= 1 {
		id := s.order[i]
		if !shape_drawable(s, id) {
			continue
		}
		if shape_hit(s, id, p) {
			return id
		}
	}
	return NO_SHAPE
}

// order_index returns a shape's index in State.order, or -1.
order_index :: proc(s: ^State, id: Shape_Id) -> int {
	for v, i in s.order {
		if v == id {
			return i
		}
	}
	return -1
}
