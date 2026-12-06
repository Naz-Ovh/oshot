package editor

import "../raster"

// Icon drawing happens in a 20×20 logical box; helpers scale to the given rect.
// Strokes use a signed-distance capsule so every glyph is anti-aliased.

// Draws a line between two 20-box points with the given 20-box thickness.
ico_line :: proc(
	target: raster.Pixels,
	box: raster.Rect,
	a, b: [2]f32,
	thickness: f32,
	color: u32,
) {
	pa := ico_map(box, a)
	pb := ico_map(box, b)
	r := ico_scale(box, thickness) / 2
	raster.draw_capsule(target, pa, pb, r, color)
}

// Draws a polyline through 20-box points with the given 20-box thickness.
ico_polyline :: proc(
	target: raster.Pixels,
	box: raster.Rect,
	points: [][2]f32,
	thickness: f32,
	color: u32,
) {
	for i in 1 ..< len(points) {
		ico_line(target, box, points[i - 1], points[i], thickness, color)
	}
}

// Fills a polygon through 20-box points.
ico_polygon :: proc(target: raster.Pixels, box: raster.Rect, points: [][2]f32, color: u32) {
	raster.fill_polygon(target, ico_map_slice(box, points), color)
}

// Fills a circle centered at a 20-box point with a 20-box radius.
ico_disc :: proc(
	target: raster.Pixels,
	box: raster.Rect,
	center: [2]f32,
	radius: f32,
	color: u32,
) {
	raster.fill_circle(target, ico_map(box, center), ico_scale(box, radius), color)
}

// Strokes a circle centered at a 20-box point with a 20-box radius.
ico_ring :: proc(
	target: raster.Pixels,
	box: raster.Rect,
	center: [2]f32,
	radius, thickness: f32,
	color: u32,
) {
	raster.stroke_circle(
		target,
		ico_map(box, center),
		ico_scale(box, radius),
		ico_scale(box, thickness),
		color,
	)
}

// Strokes a 20-box rectangle.
ico_rect :: proc(target: raster.Pixels, box: raster.Rect, x, y, w, h, thickness: f32, color: u32) {
	r := ico_rectr(box, x, y, w, h)
	raster.draw_rect_outline(target, r, ico_scale(box, thickness), color)
}

// Fills a 20-box rectangle.
ico_rect_filled :: proc(target: raster.Pixels, box: raster.Rect, x, y, w, h: f32, color: u32) {
	raster.fill_round_rect(target, ico_rectr(box, x, y, w, h), 0, color)
}

// Strokes a 20-box rounded rectangle.
ico_round_rect :: proc(
	target: raster.Pixels,
	box: raster.Rect,
	x, y, w, h, radius, thickness: f32,
	color: u32,
) {
	r := ico_rectr(box, x, y, w, h)
	raster.stroke_round_rect(target, r, ico_scale(box, radius), ico_scale(box, thickness), color)
}

// Converts one 20-box point into target pixels.
ico_map :: proc "contextless" (box: raster.Rect, p: [2]f32) -> [2]f32 {
	s := f32(box.w) / 20.0
	return {f32(box.x) + p[0] * s, f32(box.y) + p[1] * s}
}

// Converts a 20-box length into target pixels.
ico_scale :: proc "contextless" (box: raster.Rect, v: f32) -> f32 {
	return v * f32(box.w) / 20.0
}

// Converts a 20-box rectangle into target pixels.
ico_rectr :: proc "contextless" (box: raster.Rect, x, y, w, h: f32) -> [4]f32 {
	s := f32(box.w) / 20.0
	return {
		f32(box.x) + x * s,
		f32(box.y) + y * s,
		f32(box.x) + (x + w) * s,
		f32(box.y) + (y + h) * s,
	}
}

// Copies 20-box points into target pixels on the temp allocator.
@(private)
ico_map_slice :: proc(box: raster.Rect, points: [][2]f32) -> [][2]f32 {
	out := make([][2]f32, len(points), context.temp_allocator)
	for p, i in points {
		out[i] = ico_map(box, p)
	}
	return out
}

// Draws a 20×20 stroked icon by name into box.
draw_icon :: proc(target: raster.Pixels, box: raster.Rect, name: string, color: u32) {
	switch name {
	case "select":
		ico_polyline(target, box, SELECT_POINTS[:], 1.6, color)
		ico_line(target, box, SELECT_POINTS[5], SELECT_POINTS[0], 1.6, color)
	case "rect":
		ico_round_rect(target, box, 3.5, 5, 13, 10, 1, 1.6, color)
	case "ellipse":
		ico_ring(target, box, {10, 10}, 6.75, 1.6, color)
	case "line":
		ico_line(target, box, {4, 16}, {16, 4}, 1.6, color)
	case "arrow":
		ico_line(target, box, {4, 16}, {15.5, 4.5}, 1.6, color)
		ico_line(target, box, {9, 4.5}, {15.5, 4.5}, 1.6, color)
		ico_line(target, box, {15.5, 4.5}, {15.5, 11}, 1.6, color)
	case "pen":
		ico_polyline(target, box, PEN_POINTS[:], 1.6, color)
		ico_line(target, box, PEN_POINTS[4], PEN_POINTS[0], 1.6, color)
		ico_line(target, box, {11, 6.4}, {13.6, 9}, 1.6, color)
	case "marker":
		ico_line(target, box, {3, 17}, {17, 17}, 3, color & 0x80FF_FFFF)
		ico_polyline(target, box, MARKER_POINTS[:], 1.6, color)
		ico_line(target, box, MARKER_POINTS[4], MARKER_POINTS[0], 1.6, color)
	case "text":
		ico_line(target, box, {4.5, 5}, {15.5, 5}, 1.6, color)
		ico_line(target, box, {10, 5}, {10, 16}, 1.6, color)
		ico_line(target, box, {7.5, 16}, {12.5, 16}, 1.6, color)
	case "badge":
		ico_ring(target, box, {10, 10}, 6.75, 1.6, color)
		ico_line(target, box, {8.5, 8.2}, {10.3, 6.8}, 1.6, color)
		ico_line(target, box, {10.3, 6.8}, {10.3, 13.4}, 1.6, color)
	case "symbols", "symbol":
		ico_polyline(target, box, STAR_POINTS[:], 1.6, color)
		ico_line(target, box, STAR_POINTS[9], STAR_POINTS[0], 1.6, color)
	case "blur":
		ico_disc(target, box, {5, 5}, 1.6, color)
		ico_disc(target, box, {10, 5}, 1.2, color & 0x99FF_FFFF)
		ico_disc(target, box, {15, 5}, 1.6, color)
		ico_disc(target, box, {5, 10}, 1.2, color & 0x99FF_FFFF)
		ico_disc(target, box, {10, 10}, 2, color)
		ico_disc(target, box, {15, 10}, 1.2, color & 0x99FF_FFFF)
		ico_disc(target, box, {5, 15}, 1.6, color)
		ico_disc(target, box, {10, 15}, 1.2, color & 0x99FF_FFFF)
		ico_disc(target, box, {15, 15}, 1.6, color)
	case "pixelate":
		ico_round_rect(target, box, 3.5, 3.5, 13, 13, 1, 1.6, color)
		ico_rect_filled(target, box, 3.5, 3.5, 4.33, 4.33, color)
		ico_rect_filled(target, box, 12.17, 3.5, 4.33, 4.33, color)
		ico_rect_filled(target, box, 7.83, 7.83, 4.33, 4.33, color)
		ico_rect_filled(target, box, 3.5, 12.17, 4.33, 4.33, color)
		ico_rect_filled(target, box, 12.17, 12.17, 4.33, 4.33, color)
	case "undo":
		ico_line(target, box, {7.5, 4.5}, {4, 8}, 1.6, color)
		ico_line(target, box, {4, 8}, {7.5, 11.5}, 1.6, color)
		ico_polyline(target, box, UNDO_POINTS[:], 1.6, color)
	case "redo":
		ico_line(target, box, {12.5, 4.5}, {16, 8}, 1.6, color)
		ico_line(target, box, {16, 8}, {12.5, 11.5}, 1.6, color)
		ico_polyline(target, box, REDO_POINTS[:], 1.6, color)
	case "layers":
		ico_polyline(target, box, LAYERS_TOP[:], 1.6, color)
		ico_line(target, box, LAYERS_TOP[3], LAYERS_TOP[0], 1.6, color)
		ico_line(target, box, {3, 10.5}, {10, 14.25}, 1.6, color)
		ico_line(target, box, {10, 14.25}, {17, 10.5}, 1.6, color)
		ico_line(target, box, {3, 13.75}, {10, 17.5}, 1.6, color)
		ico_line(target, box, {10, 17.5}, {17, 13.75}, 1.6, color)
	case "copy":
		ico_line(target, box, {13, 7}, {13, 3.5}, 1.6, color)
		ico_line(target, box, {13, 3.5}, {3.5, 3.5}, 1.6, color)
		ico_line(target, box, {3.5, 3.5}, {3.5, 13}, 1.6, color)
		ico_line(target, box, {3.5, 13}, {7, 13}, 1.6, color)
		ico_round_rect(target, box, 7, 7, 9.5, 9.5, 1.5, 1.6, color)
	case "save":
		ico_line(target, box, {10, 3.5}, {10, 12}, 1.6, color)
		ico_line(target, box, {6.5, 8.5}, {10, 12}, 1.6, color)
		ico_line(target, box, {13.5, 8.5}, {10, 12}, 1.6, color)
		ico_line(target, box, {4, 14}, {4, 16.5}, 1.6, color)
		ico_line(target, box, {4, 16.5}, {16, 16.5}, 1.6, color)
		ico_line(target, box, {16, 16.5}, {16, 14}, 1.6, color)
	case "close":
		ico_line(target, box, {5, 5}, {15, 15}, 1.6, color)
		ico_line(target, box, {15, 5}, {5, 15}, 1.6, color)
	case:
	}
}

// Draws the icon that represents a size kind (used by the HUD, the toolbar and layers rows).
draw_kind_icon :: proc(target: raster.Pixels, box: raster.Rect, kind: Size_Kind, color: u32) {
	switch kind {
	case .Rect:
		draw_icon(target, box, "rect", color)
	case .Ellipse:
		draw_icon(target, box, "ellipse", color)
	case .Line:
		draw_icon(target, box, "line", color)
	case .Arrow:
		draw_icon(target, box, "arrow", color)
	case .Pen:
		draw_icon(target, box, "pen", color)
	case .Marker:
		draw_icon(target, box, "marker", color)
	case .Text:
		draw_icon(target, box, "text", color)
	case .Badge:
		draw_icon(target, box, "badge", color)
	case .Symbol:
		draw_icon(target, box, "symbols", color)
	case .Blur:
		draw_icon(target, box, "blur", color)
	case .Pixelate:
		draw_icon(target, box, "pixelate", color)
	}
}

// 20-box point tables for polyline icons.
SELECT_POINTS := [6][2]f32{{5, 3}, {5, 16}, {8.6, 12.6}, {11, 17.6}, {13.2, 16.6}, {10.8, 11.6}}
PEN_POINTS := [5][2]f32{{4, 16}, {4.8, 12.6}, {12.8, 4.6}, {15.4, 7.2}, {7.4, 15.2}}
MARKER_POINTS := [5][2]f32{{6, 13.5}, {6.6, 10.6}, {12.6, 4.6}, {15.4, 7.4}, {9.4, 13.4}}
STAR_POINTS := [10][2]f32 {
	{10, 3.2},
	{12, 7.6},
	{16.8, 8.1},
	{13.2, 11.3},
	{14.2, 16},
	{10, 13.6},
	{5.8, 16},
	{6.8, 11.3},
	{3.2, 8.1},
	{8, 7.6},
}
UNDO_POINTS := [4][2]f32{{4, 8}, {12, 8}, {13.8, 8.6}, {15.2, 10}}
REDO_POINTS := [4][2]f32{{16, 8}, {8, 8}, {6.2, 8.6}, {4.8, 10}}
LAYERS_TOP := [4][2]f32{{10, 3.5}, {17, 7.25}, {10, 11}, {3, 7.25}}
