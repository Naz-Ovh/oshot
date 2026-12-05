package editor

import "../raster"

// Redraws the layer inside r: clears it, then draws every alive shape whose bounds touch r, in order.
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
	for i in 0 ..< len(s.shapes) {
		id := Shape_Id(u32(i))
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
