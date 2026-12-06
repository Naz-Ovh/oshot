package editor

import "../raster"

// Redraws the layer inside r: clears it, then draws every alive, visible shape whose bounds touch r,
// in State.order (bottom to top).
rebuild_layer :: proc(s: ^State, r: raster.Rect) {
	clipped := raster.rect_intersect(r, raster.pixels_bounds(s.layer))
	if raster.rect_empty(clipped) {
		return
	}
	for y in clipped.y ..< clipped.y + clipped.h {
		row := s.layer.data[i64(y) * i64(s.layer.stride) + i64(clipped.x):][:clipped.w]
		for i in 0 ..< len(row) {
			row[i] = 0
		}
	}
	origin := [2]i32{0, 0}
	for id in s.order {
		if !shape_drawable(s, id) {
			continue
		}
		bounds := shape_bounds(s, id)
		if raster.rect_empty(bounds) || raster.rect_empty(raster.rect_intersect(bounds, clipped)) {
			continue
		}
		draw_shape(s, id, s.layer, origin, clipped)
	}
}

// Draws one finished shape straight into the layer (its bounds are already clean).
add_to_layer :: proc(s: ^State, id: Shape_Id) {
	origin := [2]i32{0, 0}
	draw_shape(s, id, s.layer, origin, shape_bounds(s, id))
}

// Reports whether a shape is alive and visible, so it is drawn, hit and exported.
shape_drawable :: proc "contextless" (s: ^State, id: Shape_Id) -> bool {
	index := int(u32(id))
	if index >= len(s.shapes) {
		return false
	}
	shape := &s.shapes[index]
	return shape.alive && !shape.hidden
}
