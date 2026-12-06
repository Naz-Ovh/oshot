package editor

import "../raster"
import "core:math"

// Wheel colors used in drawing.
WHEEL_CURRENT_DOT_DARK :: u32(0xFF18_181B)
WHEEL_OUTLINE :: u32(0xFFFF_FFFF)

// The rainbow's color stops for the custom block.
WHEEL_RAINBOW_STOP := [6]f32{0.0, 0.2, 0.4, 0.6, 0.8, 1.0}
WHEEL_RAINBOW_HEX := [6]u32 {
	0xFF_FF3B30,
	0xFF_FFCC00,
	0xFF34_C759,
	0xFF00_C7FF,
	0xFF58_56D6,
	0xFFFF_2D92,
}

// rainbow_color returns the interpolated rainbow color at fraction t.
rainbow_color :: proc "contextless" (t: f32) -> u32 {
	for i in 0 ..< 5 {
		if t <= WHEEL_RAINBOW_STOP[i + 1] {
			span := WHEEL_RAINBOW_STOP[i + 1] - WHEEL_RAINBOW_STOP[i]
			f := 0.0 if span <= 0 else (t - WHEEL_RAINBOW_STOP[i]) / span
			return lerp_color(WHEEL_RAINBOW_HEX[i], WHEEL_RAINBOW_HEX[i + 1], clamp(f, 0, 1))
		}
	}
	return WHEEL_RAINBOW_HEX[5]
}

// lerp_color blends two straight colors by f, 0..1.
@(private)
lerp_color :: proc "contextless" (a, b: u32, f: f32) -> u32 {
	ar := f32((a >> 16) & 0xFF)
	ag := f32((a >> 8) & 0xFF)
	ab := f32(a & 0xFF)
	br := f32((b >> 16) & 0xFF)
	bg := f32((b >> 8) & 0xFF)
	bb := f32(b & 0xFF)
	r := u32(ar + (br - ar) * f)
	g := u32(ag + (bg - ag) * f)
	bl := u32(ab + (bb - ab) * f)
	return 0xFF00_0000 | r << 16 | g << 8 | bl
}

// Draws the whole color wheel (backdrop, blocks, preview) and its label into target.
draw_color_wheel :: proc(s: ^State, target: raster.Pixels, origin: [2]i32) {
	if !s.wheel.open {
		return
	}
	scale := s.ui_scale
	cx := s.wheel.center[0]
	cy := s.wheel.center[1]
	r_bg := WHEEL_R_BG * scale
	raster.fill_circle(target, origin, {cx, cy}, r_bg, WHEEL_BACKDROP)
	raster.stroke_circle(target, origin, {cx, cy}, r_bg, 1 * scale, WHEEL_EDGE)
	draw_wheel_ring(s, target, origin, false)
	draw_wheel_ring(s, target, origin, true)
	draw_wheel_hover(s, target, origin)
	draw_wheel_center(s, target, origin)
	draw_wheel_label(s, target, origin)
}

// draw_wheel_ring draws one ring's blocks, colors, current dots and the custom plus.
@(private)
draw_wheel_ring :: proc(s: ^State, target: raster.Pixels, origin: [2]i32, outer: bool) {
	scale := s.ui_scale
	cx := s.wheel.center[0]
	cy := s.wheel.center[1]
	r0 := f32(WHEEL_R_MID if outer else WHEEL_R_HOLE) * scale
	r1 := f32(WHEEL_R_OUT if outer else WHEEL_R_MID) * scale
	step := 2 * f32(math.PI) / f32(WHEEL_SLOTS)
	base := -f32(math.PI) / 2
	for i in 0 ..< WHEEL_SLOTS {
		custom := wheel_is_custom(outer, i)
		if custom && i != 6 {
			continue
		}
		span := 2 if custom else 1
		a0 := base + f32(i) * step
		a1 := base + f32(i + span) * step
		if custom {
			raster.fill_sector_gradient(
				target,
				origin,
				{cx, cy},
				r0 + WHEEL_GAP * scale,
				r1,
				a0,
				a1,
				rainbow_color,
			)
		} else {
			raster.fill_sector(
				target,
				origin,
				{cx, cy},
				r0 + WHEEL_GAP * scale,
				r1,
				a0,
				a1,
				wheel_slot(outer, i).hex,
			)
		}
		mid := (a0 + a1) / 2
		rm := (r0 + r1) / 2 + WHEEL_GAP * scale / 2
		mx := cx + math.cos(mid) * rm
		my := cy + math.sin(mid) * rm
		if custom {
			draw_wheel_plus(s, target, origin, {mx, my})
		} else if wheel_slot(outer, i).hex == s.style.color {
			dot := WHEEL_CURRENT_DOT_DARK if luminance(s.style.color) > 0.5 else 0xFFFF_FFFF
			draw_wheel_dot(s, target, origin, {mx, my}, dot)
		}
	}
}

// draw_wheel_hover redraws the hovered block popped out with a white outline.
@(private)
draw_wheel_hover :: proc(s: ^State, target: raster.Pixels, origin: [2]i32) {
	if !s.wheel.hover_ok || s.wheel.hover.center {
		return
	}
	scale := s.ui_scale
	cx := s.wheel.center[0]
	cy := s.wheel.center[1]
	outer := s.wheel.hover.ring
	i := s.wheel.hover.index
	r0 := f32(WHEEL_R_MID if outer else WHEEL_R_HOLE) * scale
	r1 := f32(WHEEL_R_OUT if outer else WHEEL_R_MID) * scale
	step := 2 * f32(math.PI) / f32(WHEEL_SLOTS)
	base := -f32(math.PI) / 2
	span := 2 if s.wheel.hover.custom else 1
	a0 := base + f32(i) * step
	a1 := base + f32(i + span) * step
	rr := r1 + WHEEL_POP * scale
	if s.wheel.hover.custom {
		raster.fill_sector_gradient(
			target,
			origin,
			{cx, cy},
			r0 + WHEEL_GAP * scale,
			rr,
			a0,
			a1,
			rainbow_color,
		)
		draw_sector_outline(s, target, origin, {cx, cy}, r0 + WHEEL_GAP * scale, rr, a0, a1)
		mid := (a0 + a1) / 2
		rm := (r0 + r1) / 2
		draw_wheel_plus(s, target, origin, {cx + math.cos(mid) * rm, cy + math.sin(mid) * rm})
		return
	}
	raster.fill_sector(
		target,
		origin,
		{cx, cy},
		r0 + WHEEL_GAP * scale,
		rr,
		a0,
		a1,
		wheel_slot(outer, i).hex,
	)
	draw_sector_outline(s, target, origin, {cx, cy}, r0 + WHEEL_GAP * scale, rr, a0, a1)
	mid := (a0 + a1) / 2
	rm := (r0 + r1) / 2
	if wheel_slot(outer, i).hex == s.style.color {
		dot := WHEEL_CURRENT_DOT_DARK if luminance(s.style.color) > 0.5 else 0xFFFF_FFFF
		draw_wheel_dot(s, target, origin, {cx + math.cos(mid) * rm, cy + math.sin(mid) * rm}, dot)
	}
}

// draw_sector_outline strokes a 2 px white outline around a sector.
@(private)
draw_sector_outline :: proc(
	s: ^State,
	target: raster.Pixels,
	origin: [2]i32,
	center: [2]f32,
	r0, r1, a0, a1: f32,
) {
	raster.stroke_sector(target, origin, center, r0, r1, a0, a1, 2 * s.ui_scale, WHEEL_OUTLINE)
}

// draw_wheel_dot draws the current-color dot at p.
@(private)
draw_wheel_dot :: proc(s: ^State, target: raster.Pixels, origin: [2]i32, p: [2]f32, color: u32) {
	raster.fill_circle(target, origin, p, 3.5 * s.ui_scale, color)
}

// draw_wheel_plus draws the white "+" over a dark shadow at p.
@(private)
draw_wheel_plus :: proc(s: ^State, target: raster.Pixels, origin: [2]i32, p: [2]f32) {
	scale := s.ui_scale
	long := 6 * scale
	shadow := [2]f32{p[0], p[1]}
	raster.draw_capsule(
		target,
		origin,
		{p[0] - long, p[1]},
		{p[0] + long, p[1]},
		2 * scale,
		0x7300_0000,
	)
	raster.draw_capsule(
		target,
		origin,
		{p[0], p[1] - long},
		{p[0], p[1] + long},
		2 * scale,
		0x7300_0000,
	)
	raster.draw_capsule(
		target,
		origin,
		{p[0] - long, p[1]},
		{p[0] + long, p[1]},
		scale,
		0xFFFF_FFFF,
	)
	raster.draw_capsule(
		target,
		origin,
		{p[0], p[1] - long},
		{p[0], p[1] + long},
		scale,
		0xFFFF_FFFF,
	)
	_ = shadow
}

// draw_wheel_center draws the center preview disc in the hovered (or current) color.
@(private)
draw_wheel_center :: proc(s: ^State, target: raster.Pixels, origin: [2]i32) {
	scale := s.ui_scale
	cx := s.wheel.center[0]
	cy := s.wheel.center[1]
	color := s.style.color
	if s.wheel.hover_ok && !s.wheel.hover.center && !s.wheel.hover.custom {
		color = wheel_slot(s.wheel.hover.ring, s.wheel.hover.index).hex
	}
	r_preview := WHEEL_R_PREVIEW * scale
	raster.fill_circle(target, origin, {cx, cy}, r_preview, color)
	raster.stroke_circle(target, origin, {cx, cy}, r_preview, 1 * scale, 0x80FF_FFFF)
}

// draw_wheel_label draws the label pill.
@(private)
draw_wheel_label :: proc(s: ^State, target: raster.Pixels, origin: [2]i32) {
	r := wheel_label_rect(s)
	if raster.rect_empty(r) {
		return
	}
	scale := s.ui_scale
	r0 := [4]f32{f32(r.x), f32(r.y), f32(r.x + r.w), f32(r.y + r.h)}
	raster.fill_round_rect(target, origin, r0, 6 * scale, 0xF7_18181B)
	run := &s.runs[int(u32(s.wheel.label_run))]
	if len(run.bitmap.data) > 0 {
		x := r.x + (r.w - run.bitmap.width) / 2 - origin[0]
		y := r.y + (r.h - run.bitmap.height) / 2 - origin[1]
		raster.blit_over(target, x, y, run.bitmap)
	}
}
