package editor

import "../raster"
import "core:math"

// Draws a shape into a premultiplied layer through the shared mask, clipped to clip.
draw_shape :: proc(
	s: ^State,
	id: Shape_Id,
	dst: raster.Pixels,
	origin: [2]i32,
	clip: raster.Rect,
) {
	index := int(u32(id))
	if index >= len(s.shapes) {
		return
	}
	shape := &s.shapes[index]
	if !shape.alive || shape.hidden {
		return
	}
	draw_shape_value(s, shape, dst, origin, clip)
}

// Draws a shape value into dst through the shared mask (used for the live shape too).
draw_shape_value :: proc(
	s: ^State,
	shape: ^Shape,
	dst: raster.Pixels,
	origin: [2]i32,
	clip: raster.Rect,
) {
	color := raster.premultiply(shape.style.color)
	half := shape.style.width / 2
	ox := shape.offset[0]
	oy := shape.offset[1]
	local_offset := Point{ox - f32(origin[0]), oy - f32(origin[1])}
	mask := s.mask
	bounds: raster.Rect
	switch k in shape.kind {
	case Rect_Shape:
		x0 := min(k.a[0], k.b[0]) + ox
		y0 := min(k.a[1], k.b[1]) + oy
		x1 := max(k.a[0], k.b[0]) + ox
		y1 := max(k.a[1], k.b[1]) + oy
		bounds = raster.mask_rect(mask, {x0, y0, x1, y1}, half)
	case Ellipse_Shape:
		x0 := min(k.a[0], k.b[0]) + ox
		y0 := min(k.a[1], k.b[1]) + oy
		x1 := max(k.a[0], k.b[0]) + ox
		y1 := max(k.a[1], k.b[1]) + oy
		center := [2]f32{(x0 + x1) / 2, (y0 + y1) / 2}
		radii := [2]f32{abs(x1 - x0) / 2, abs(y1 - y0) / 2}
		bounds = raster.mask_ellipse(mask, center, radii, half)
	case Line_Shape:
		bounds = raster.mask_capsule(
			mask,
			{k.a[0] + ox, k.a[1] + oy},
			{k.b[0] + ox, k.b[1] + oy},
			half,
		)
	case Arrow_Shape:
		bounds = draw_arrow(s, shape, mask, ox, oy, half)
	case Pen_Shape:
		draw_polyline_clipped(s, k.first, k.count, dst, origin, clip, ox, oy, half, color)
		return
	case Marker_Shape:
		marker_color := raster.premultiply((shape.style.color & 0x00FF_FFFF) | 0x6600_0000)
		draw_polyline_clipped(s, k.first, k.count, dst, origin, clip, ox, oy, half, marker_color)
		return
	case Text_Shape:
		draw_text_shape(s, k, dst, local_offset, clip)
		return
	case Badge_Shape:
		draw_badge_shape(s, shape, k, dst, local_offset, clip)
		return
	case Blur_Shape:
		if !k.cache_valid {
			draw_effect_outline(s, dst, rect_of(k.a, k.b, local_offset), clip)
			return
		}
		draw_effect_cache(
			dst,
			k.cache,
			rect_of(k.a, k.b, local_offset),
			origin,
			raster.pixels_bounds(s.image),
			clip,
		)
		return
	case Pixelate_Shape:
		if !k.cache_valid {
			draw_effect_outline(s, dst, rect_of(k.a, k.b, local_offset), clip)
			return
		}
		draw_effect_cache(
			dst,
			k.cache,
			rect_of(k.a, k.b, local_offset),
			origin,
			raster.pixels_bounds(s.image),
			clip,
		)
		return
	}
	if origin[0] >= 0 && origin[1] >= 0 && origin[0] < mask.width && origin[1] < mask.height {
		start := int(origin[1]) * int(mask.stride) + int(origin[0])
		view := raster.Mask {
			data   = mask.data[start:],
			width  = min(dst.width, mask.width - origin[0]),
			height = min(dst.height, mask.height - origin[1]),
			stride = mask.stride,
		}
		local_bounds := raster.Rect{bounds.x - origin[0], bounds.y - origin[1], bounds.w, bounds.h}
		raster.blend_mask(dst, view, raster.rect_intersect(local_bounds, clip), color)
	}
	raster.mask_clear(mask, bounds)
}

// Draws an arrow shaft and head into the mask, returning the union bounds.
@(private)
draw_arrow :: proc(s: ^State, shape: ^Shape, mask: raster.Mask, ox, oy, half: f32) -> raster.Rect {
	k := shape.kind.(Arrow_Shape)
	a := [2]f32{k.a[0] + ox, k.a[1] + oy}
	b := [2]f32{k.b[0] + ox, k.b[1] + oy}
	head := arrow_head_length(s, shape)
	dx := b[0] - a[0]
	dy := b[1] - a[1]
	length := math.sqrt(dx * dx + dy * dy)
	bounds: raster.Rect
	if length > head && length > 0 {
		// Shaft ends at the head base.
		dirx := dx / length
		diry := dy / length
		base := [2]f32{b[0] - dirx * head, b[1] - diry * head}
		bounds = raster.mask_capsule(mask, a, base, half)
		// Triangle head: apex at b, base corners perpendicular at the head base.
		half_head := head / 2
		perp := [2]f32{-diry, dirx}
		c1 := [2]f32{base[0] + perp[0] * half_head, base[1] + perp[1] * half_head}
		c2 := [2]f32{base[0] - perp[0] * half_head, base[1] - perp[1] * half_head}
		tri := raster.mask_triangle(mask, b, c1, c2)
		bounds = raster.rect_union(bounds, tri)
	} else {
		// Shaft shorter than the head: draw only a head triangle at b.
		half_head := head / 2
		var_dir := [2]f32{1, 0}
		if length > 0 {
			var_dir = {dx / length, dy / length}
		}
		perp := [2]f32{-var_dir[1], var_dir[0]}
		c1 := [2]f32 {
			b[0] - var_dir[0] * head + perp[0] * half_head,
			b[1] - var_dir[1] * head + perp[1] * half_head,
		}
		c2 := [2]f32 {
			b[0] - var_dir[0] * head - perp[0] * half_head,
			b[1] - var_dir[1] * head - perp[1] * half_head,
		}
		bounds = raster.mask_triangle(mask, b, c1, c2)
	}
	return bounds
}

// Draws a polyline clipped to clip using a view of s.mask, so segments outside clip skip pixel work.
@(private)
draw_polyline_clipped :: proc(
	s: ^State,
	first, count: u32,
	dst: raster.Pixels,
	origin: [2]i32,
	clip: raster.Rect,
	ox, oy, radius: f32,
	color: u32,
) {
	local_clip := raster.rect_intersect(clip, raster.pixels_bounds(dst))
	if raster.rect_empty(local_clip) {
		return
	}
	mask_area := raster.rect_intersect(
		raster.Rect {
			origin[0] + local_clip.x,
			origin[1] + local_clip.y,
			local_clip.w,
			local_clip.h,
		},
		raster.Rect{0, 0, s.mask.width, s.mask.height},
	)
	if raster.rect_empty(mask_area) {
		return
	}
	start := int(mask_area.y) * int(s.mask.stride) + int(mask_area.x)
	view := raster.Mask {
		data   = s.mask.data[start:],
		width  = mask_area.w,
		height = mask_area.h,
		stride = s.mask.stride,
	}
	bounds := draw_polyline(
		s,
		first,
		count,
		view,
		ox - f32(mask_area.x),
		oy - f32(mask_area.y),
		radius,
	)
	if raster.rect_empty(bounds) {
		return
	}
	sub_local := raster.Rect {
		mask_area.x - origin[0],
		mask_area.y - origin[1],
		mask_area.w,
		mask_area.h,
	}
	sub_dst := raster.sub_pixels(dst, sub_local)
	raster.blend_mask(sub_dst, view, bounds, color)
}

// Draws a polyline of points into the mask, returning the union bounds.
@(private)
draw_polyline :: proc(
	s: ^State,
	first, count: u32,
	mask: raster.Mask,
	ox, oy, radius: f32,
) -> raster.Rect {
	bounds: raster.Rect
	if count == 0 {
		return bounds
	}
	if count == 1 {
		p := s.points[first]
		return raster.mask_capsule(mask, {p[0] + ox, p[1] + oy}, {p[0] + ox, p[1] + oy}, radius)
	}
	for i in 1 ..< int(count) {
		a := s.points[first + u32(i - 1)]
		b := s.points[first + u32(i)]
		r := raster.mask_capsule(mask, {a[0] + ox, a[1] + oy}, {b[0] + ox, b[1] + oy}, radius)
		bounds = raster.rect_union(bounds, r)
	}
	return bounds
}
