package editor

import "../raster"

// Icon drawing happens in a 20×20 logical box; helpers scale to the given rect.
// Strokes use a signed-distance capsule so every glyph is anti-aliased.

// Draws a line between two 20-box points with the given 20-box thickness.
ico_line :: proc(
	target: raster.Pixels,
	origin: [2]i32,
	box: raster.Rect,
	a, b: [2]f32,
	thickness: f32,
	color: u32,
) {
	pa := ico_map(box, a)
	pb := ico_map(box, b)
	r := ico_scale(box, thickness) / 2
	raster.draw_capsule(target, origin, pa, pb, r, color)
}

// Draws a polyline through 20-box points with the given 20-box thickness.
ico_polyline :: proc(
	target: raster.Pixels,
	origin: [2]i32,
	box: raster.Rect,
	points: [][2]f32,
	thickness: f32,
	color: u32,
) {
	for i in 1 ..< len(points) {
		ico_line(target, origin, box, points[i - 1], points[i], thickness, color)
	}
}

// Fills a polygon through 20-box points.
ico_polygon :: proc(
	target: raster.Pixels,
	origin: [2]i32,
	box: raster.Rect,
	points: [][2]f32,
	color: u32,
) {
	raster.fill_polygon(target, origin, ico_map_slice(box, points), color)
}

// Fills a circle centered at a 20-box point with a 20-box radius.
ico_disc :: proc(
	target: raster.Pixels,
	origin: [2]i32,
	box: raster.Rect,
	center: [2]f32,
	radius: f32,
	color: u32,
) {
	raster.fill_circle(target, origin, ico_map(box, center), ico_scale(box, radius), color)
}

// Strokes a circle centered at a 20-box point with a 20-box radius.
ico_ring :: proc(
	target: raster.Pixels,
	origin: [2]i32,
	box: raster.Rect,
	center: [2]f32,
	radius, thickness: f32,
	color: u32,
) {
	raster.stroke_circle(
		target,
		origin,
		ico_map(box, center),
		ico_scale(box, radius),
		ico_scale(box, thickness),
		color,
	)
}

// Strokes an axis-aligned ellipse centered at a 20-box point with 20-box radii.
ico_ellipse_ring :: proc(
	target: raster.Pixels,
	origin: [2]i32,
	box: raster.Rect,
	center, radii: [2]f32,
	thickness: f32,
	color: u32,
) {
	c := ico_map(box, center)
	rx := ico_scale(box, radii[0])
	ry := ico_scale(box, radii[1])
	half_w := ico_scale(box, thickness) / 2
	pad := i32(half_w + 2)
	local_box := raster.Rect {
		box.x - origin[0] - pad,
		box.y - origin[1] - pad,
		box.w + 2 * pad,
		box.h + 2 * pad,
	}
	clip := raster.rect_intersect(local_box, raster.pixels_bounds(target))
	if raster.rect_empty(clip) {
		return
	}
	needed := int(clip.w) * int(clip.h)
	stack_buf: [4096]u8
	buf: []u8
	if needed <= len(stack_buf) {
		buf = stack_buf[:needed]
	} else {
		buf = make([]u8, needed, context.temp_allocator)
	}
	m := raster.Mask {
		data   = buf,
		width  = clip.w,
		height = clip.h,
		stride = clip.w,
	}
	sub_center := [2]f32{c[0] - f32(origin[0]) - f32(clip.x), c[1] - f32(origin[1]) - f32(clip.y)}
	dirty := raster.mask_ellipse(m, sub_center, {rx, ry}, half_w)
	sub_dst := raster.Pixels {
		data   = target.data[i64(clip.y) * i64(target.stride) + i64(clip.x):],
		width  = clip.w,
		height = clip.h,
		stride = target.stride,
	}
	raster.blend_mask(sub_dst, m, dirty, raster.premultiply(color))
}

// Scales the alpha channel of a straight-alpha ARGB color by opacity (0..1).
scale_alpha :: proc "contextless" (color: u32, opacity: f32) -> u32 {
	a := f32((color >> 24) & 0xFF)
	scaled := u32(clamp(i32(a * opacity + 0.5), 0, 255))
	return (color & 0x00FF_FFFF) | (scaled << 24)
}

// Fills a 20-box rectangle.
ico_rect_filled :: proc(
	target: raster.Pixels,
	origin: [2]i32,
	box: raster.Rect,
	x, y, w, h: f32,
	color: u32,
) {
	raster.fill_round_rect(target, origin, ico_rectr(box, x, y, w, h), 0, color)
}

// Strokes a 20-box rounded rectangle.
ico_round_rect :: proc(
	target: raster.Pixels,
	origin: [2]i32,
	box: raster.Rect,
	x, y, w, h, radius, thickness: f32,
	color: u32,
) {
	r := ico_rectr(box, x, y, w, h)
	raster.stroke_round_rect(
		target,
		origin,
		r,
		ico_scale(box, radius),
		ico_scale(box, thickness),
		color,
	)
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
draw_icon :: proc(
	target: raster.Pixels,
	origin: [2]i32,
	box: raster.Rect,
	name: string,
	color: u32,
) {
	switch name {
	case "crop":
		ico_line(target, origin, box, {6, 2.5}, {6, 14}, 1.6, color)
		ico_line(target, origin, box, {6, 14}, {17.5, 14}, 1.6, color)
		ico_line(target, origin, box, {2.5, 6}, {14, 6}, 1.6, color)
		ico_line(target, origin, box, {14, 6}, {14, 17.5}, 1.6, color)
	case "select":
		ico_polyline(target, origin, box, SELECT_POINTS[:], 1.6, color)
		ico_line(target, origin, box, SELECT_POINTS[6], SELECT_POINTS[0], 1.6, color)
	case "rect":
		ico_round_rect(target, origin, box, 3.5, 5, 13, 10, 1, 1.6, color)
	case "ellipse":
		ico_ellipse_ring(target, origin, box, {10, 10}, {6.75, 5.5}, 1.6, color)
	case "line":
		ico_line(target, origin, box, {4, 16}, {16, 4}, 1.6, color)
	case "arrow":
		ico_line(target, origin, box, {4, 16}, {15.5, 4.5}, 1.6, color)
		ico_line(target, origin, box, {9, 4.5}, {15.5, 4.5}, 1.6, color)
		ico_line(target, origin, box, {15.5, 4.5}, {15.5, 11}, 1.6, color)
	case "pen":
		ico_polyline(target, origin, box, PEN_POINTS[:], 1.6, color)
		ico_line(target, origin, box, PEN_POINTS[4], PEN_POINTS[0], 1.6, color)
		ico_line(target, origin, box, {11, 6.4}, {13.6, 9}, 1.6, color)
	case "marker":
		ico_line(target, origin, box, {3, 17}, {17, 17}, 3, scale_alpha(color, 0.5))
		ico_polyline(target, origin, box, MARKER_POINTS[:], 1.6, color)
		ico_line(target, origin, box, MARKER_POINTS[4], MARKER_POINTS[0], 1.6, color)
	case "text":
		ico_line(target, origin, box, {4.5, 5}, {15.5, 5}, 1.6, color)
		ico_line(target, origin, box, {10, 5}, {10, 16}, 1.6, color)
		ico_line(target, origin, box, {7.5, 16}, {12.5, 16}, 1.6, color)
	case "badge":
		ico_ring(target, origin, box, {10, 10}, 6.75, 1.6, color)
		ico_line(target, origin, box, {8.5, 8.2}, {10.3, 6.8}, 1.6, color)
		ico_line(target, origin, box, {10.3, 6.8}, {10.3, 13.4}, 1.6, color)
	case "symbols", "symbol":
		ico_polyline(target, origin, box, STAR_POINTS[:], 1.6, color)
		ico_line(target, origin, box, STAR_POINTS[9], STAR_POINTS[0], 1.6, color)
	case "blur":
		dim := scale_alpha(color, 0.7)
		ico_disc(target, origin, box, {5, 5}, 1.6, color)
		ico_disc(target, origin, box, {10, 5}, 1.2, dim)
		ico_disc(target, origin, box, {15, 5}, 1.6, color)
		ico_disc(target, origin, box, {5, 10}, 1.2, dim)
		ico_disc(target, origin, box, {10, 10}, 2, color)
		ico_disc(target, origin, box, {15, 10}, 1.2, dim)
		ico_disc(target, origin, box, {5, 15}, 1.6, color)
		ico_disc(target, origin, box, {10, 15}, 1.2, dim)
		ico_disc(target, origin, box, {15, 15}, 1.6, color)
	case "pixelate":
		ico_round_rect(target, origin, box, 3.5, 3.5, 13, 13, 1, 1.6, color)
		ico_rect_filled(target, origin, box, 3.5, 3.5, 4.33, 4.33, color)
		ico_rect_filled(target, origin, box, 12.17, 3.5, 4.33, 4.33, color)
		ico_rect_filled(target, origin, box, 7.83, 7.83, 4.33, 4.33, color)
		ico_rect_filled(target, origin, box, 3.5, 12.17, 4.33, 4.33, color)
		ico_rect_filled(target, origin, box, 12.17, 12.17, 4.33, 4.33, color)
	case "undo":
		ico_line(target, origin, box, {7.5, 4.5}, {4, 8}, 1.6, color)
		ico_line(target, origin, box, {4, 8}, {7.5, 11.5}, 1.6, color)
		ico_polyline(target, origin, box, UNDO_POINTS[:], 1.6, color)
	case "redo":
		ico_line(target, origin, box, {12.5, 4.5}, {16, 8}, 1.6, color)
		ico_line(target, origin, box, {16, 8}, {12.5, 11.5}, 1.6, color)
		ico_polyline(target, origin, box, REDO_POINTS[:], 1.6, color)
	case "layers":
		ico_polyline(target, origin, box, LAYERS_TOP[:], 1.6, color)
		ico_line(target, origin, box, LAYERS_TOP[3], LAYERS_TOP[0], 1.6, color)
		ico_line(target, origin, box, {3, 10.5}, {10, 14.25}, 1.6, color)
		ico_line(target, origin, box, {10, 14.25}, {17, 10.5}, 1.6, color)
		ico_line(target, origin, box, {3, 13.75}, {10, 17.5}, 1.6, color)
		ico_line(target, origin, box, {10, 17.5}, {17, 13.75}, 1.6, color)
	case "copy":
		ico_line(target, origin, box, {13, 7}, {13, 3.5}, 1.6, color)
		ico_line(target, origin, box, {13, 3.5}, {3.5, 3.5}, 1.6, color)
		ico_line(target, origin, box, {3.5, 3.5}, {3.5, 13}, 1.6, color)
		ico_line(target, origin, box, {3.5, 13}, {7, 13}, 1.6, color)
		ico_round_rect(target, origin, box, 7, 7, 9.5, 9.5, 1.5, 1.6, color)
	case "save":
		ico_line(target, origin, box, {10, 3.5}, {10, 12}, 1.6, color)
		ico_line(target, origin, box, {6.5, 8.5}, {10, 12}, 1.6, color)
		ico_line(target, origin, box, {13.5, 8.5}, {10, 12}, 1.6, color)
		ico_line(target, origin, box, {4, 14}, {4, 16.5}, 1.6, color)
		ico_line(target, origin, box, {4, 16.5}, {16, 16.5}, 1.6, color)
		ico_line(target, origin, box, {16, 16.5}, {16, 14}, 1.6, color)
	case "close":
		ico_line(target, origin, box, {5, 5}, {15, 15}, 1.6, color)
		ico_line(target, origin, box, {15, 5}, {5, 15}, 1.6, color)
	case "eye":
		ico_polyline(target, origin, box, EYE_POINTS[:], 1.6, color)
		ico_line(target, origin, box, EYE_POINTS[9], EYE_POINTS[0], 1.6, color)
		ico_ring(target, origin, box, {10, 10}, 2.4, 1.6, color)
	case "eyeoff":
		faded := scale_alpha(color, 0.45)
		ico_polyline(target, origin, box, EYE_POINTS[:], 1.6, faded)
		ico_line(target, origin, box, EYE_POINTS[9], EYE_POINTS[0], 1.6, faded)
		ico_line(target, origin, box, {4, 16}, {16, 4}, 1.6, color)
	case "trash":
		ico_line(target, origin, box, {4, 6}, {16, 6}, 1.6, color)
		ico_polyline(target, origin, box, TRASH_HANDLE[:], 1.6, color)
		ico_line(target, origin, box, {12, 3.8}, {12, 6}, 1.6, color)
		ico_polyline(target, origin, box, TRASH_BODY[:], 1.6, color)
	case "front":
		ico_line(target, origin, box, {4.5, 3.5}, {15.5, 3.5}, 1.6, color)
		ico_line(target, origin, box, {10, 17}, {10, 7}, 1.6, color)
		ico_polyline(target, origin, box, FRONT_HEAD[:], 1.6, color)
	case "forward":
		ico_line(target, origin, box, {10, 16}, {10, 5}, 1.6, color)
		ico_polyline(target, origin, box, FORWARD_HEAD[:], 1.6, color)
	case "backward":
		ico_line(target, origin, box, {10, 4}, {10, 15}, 1.6, color)
		ico_polyline(target, origin, box, BACKWARD_HEAD[:], 1.6, color)
	case "back":
		ico_line(target, origin, box, {4.5, 16.5}, {15.5, 16.5}, 1.6, color)
		ico_line(target, origin, box, {10, 3}, {10, 13}, 1.6, color)
		ico_polyline(target, origin, box, BACK_HEAD[:], 1.6, color)
	case:
	}
}

// Draws the icon that represents a size kind (used by the HUD, the toolbar and layers rows).
draw_kind_icon :: proc(
	target: raster.Pixels,
	origin: [2]i32,
	box: raster.Rect,
	kind: Size_Kind,
	color: u32,
) {
	switch kind {
	case .Rect:
		draw_icon(target, origin, box, "rect", color)
	case .Ellipse:
		draw_icon(target, origin, box, "ellipse", color)
	case .Line:
		draw_icon(target, origin, box, "line", color)
	case .Arrow:
		draw_icon(target, origin, box, "arrow", color)
	case .Pen:
		draw_icon(target, origin, box, "pen", color)
	case .Marker:
		draw_icon(target, origin, box, "marker", color)
	case .Text:
		draw_icon(target, origin, box, "text", color)
	case .Badge:
		draw_icon(target, origin, box, "badge", color)
	case .Symbol:
		draw_icon(target, origin, box, "symbols", color)
	case .Blur:
		draw_icon(target, origin, box, "blur", color)
	case .Pixelate:
		draw_icon(target, origin, box, "pixelate", color)
	}
}

// 20-box point tables for polyline icons.
SELECT_POINTS := [7][2]f32 {
	{5, 3},
	{5, 16},
	{8.6, 12.6},
	{11, 17.6},
	{13.2, 16.6},
	{10.8, 11.6},
	{15.4, 11.6},
}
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
UNDO_POINTS := [9][2]f32 {
	{4, 8},
	{12, 8},
	{13.8, 8.6},
	{15.2, 10},
	{15.8, 11.8},
	{15.2, 13.6},
	{13.8, 15},
	{12, 15.6},
	{9, 15.6},
}
REDO_POINTS := [9][2]f32 {
	{16, 8},
	{8, 8},
	{6.2, 8.6},
	{4.8, 10},
	{4.2, 11.8},
	{4.8, 13.6},
	{6.2, 15},
	{8, 15.6},
	{11, 15.6},
}
LAYERS_TOP := [4][2]f32{{10, 3.5}, {17, 7.25}, {10, 11}, {3, 7.25}}
TRASH_HANDLE := [3][2]f32{{8, 6}, {8, 3.8}, {12, 3.8}}
TRASH_BODY := [4][2]f32{{5.5, 6}, {6.4, 16.5}, {13.6, 16.5}, {14.5, 6}}
FRONT_HEAD := [3][2]f32{{6, 11}, {10, 7}, {14, 11}}
FORWARD_HEAD := [3][2]f32{{6, 9}, {10, 5}, {14, 9}}
BACKWARD_HEAD := [3][2]f32{{6, 11}, {10, 15}, {14, 11}}
BACK_HEAD := [3][2]f32{{6, 9}, {10, 13}, {14, 9}}
EYE_POINTS := [10][2]f32 {
	{2.5, 10},
	{5, 6.8},
	{8, 5.3},
	{12, 5.3},
	{15, 6.8},
	{17.5, 10},
	{15, 13.2},
	{12, 14.7},
	{8, 14.7},
	{5, 13.2},
}
