package editor

import "../raster"
import "core:math"

// badge_move updates the dragged badge's tip from the pointer; returns the dirty rect.
badge_move :: proc(s: ^State, p: Point, shift: bool) -> raster.Rect {
	index := int(u32(s.badge_id))
	if index >= len(s.shapes) || !s.shapes[index].alive {
		return {}
	}
	shape := &s.shapes[index]
	badge, is_badge := shape.kind.(Badge_Shape)
	if !is_badge {
		return {}
	}
	before := shape_bounds(s, s.badge_id)
	center := badge.center
	radius := badge_radius_px(shape)
	q := p
	if shift {
		q = constrain_line(center, p)
	}
	dx := q[0] - center[0]
	dy := q[1] - center[1]
	if dx * dx + dy * dy > (radius + 4 * s.ui_scale) * (radius + 4 * s.ui_scale) {
		badge.tip = q
		badge.has_tip = true
	} else {
		badge.has_tip = false
	}
	shape.kind = badge
	after := shape_bounds(s, s.badge_id)
	dirty := raster.rect_union(before, after)
	rebuild_layer(s, dirty)
	return grow_ui(s, dirty)
}

// badge_finish ends the badge drag and records one Edit_Add; returns the dirty rect.
badge_finish :: proc(s: ^State) -> raster.Rect {
	if !s.badge_dragging {
		return {}
	}
	s.badge_dragging = false
	id := s.badge_id
	s.badge_id = NO_SHAPE
	index := int(u32(id))
	if index >= len(s.shapes) {
		return {}
	}
	bounds := shape_bounds(s, id)
	rebuild_layer(s, bounds)
	push_edit(s, Edit_Add{id = id})
	pick_one(s, id)
	return grow_ui(s, bounds)
}

// constrain_line snaps b to the nearest 45° direction from a, keeping the length.
constrain_line :: proc "contextless" (a, b: Point) -> Point {
	dx := b[0] - a[0]
	dy := b[1] - a[1]
	quarter := f32(math.PI) / 4
	angle := math.round(math.atan2(dy, dx) / quarter) * quarter
	length := math.sqrt(dx * dx + dy * dy)
	return {a[0] + math.cos(angle) * length, a[1] + math.sin(angle) * length}
}
