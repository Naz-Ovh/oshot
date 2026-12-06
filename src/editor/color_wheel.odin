package editor

import "../raster"
import "core:math"

// Wheel geometry in logical pixels (from WG in the prototype).
WHEEL_SLOTS :: 14
WHEEL_R_BG :: 116
WHEEL_R_HOLE :: 36
WHEEL_R_MID :: 72
WHEEL_R_OUT :: 110
WHEEL_R_PREVIEW :: 26
WHEEL_GAP :: 2
WHEEL_POP :: 4
WHEEL_SLACK :: 4
WHEEL_DRAG :: 6
WHEEL_BACKDROP :: u32(0xFF18_181B)
WHEEL_EDGE :: u32(0x1AFF_FFFF)

// Wheel_Slot is one wheel block's name and color.
Wheel_Slot :: struct {
	name: string,
	hex:  u32,
}

// Wheel slot names and colors, clockwise from 12 o'clock. Custom outer slots 6 and 7 hold the
// rainbow block; inner slots 6 and 7 are White and Black.
WHEEL_OUTER := [14]Wheel_Slot {
	{"Red", 0xFFE5_3935},
	{"Orange", 0xFFFB_8C00},
	{"Amber", 0xFFFF_B300},
	{"Yellow", 0xFFFD_D835},
	{"Lime", 0xFFC0_CA33},
	{"Green", 0xFF43_A047},
	{"Custom color", 0},
	{"Custom color", 0},
	{"Teal", 0xFF00_897B},
	{"Cyan", 0xFF00_ACC1},
	{"Blue", 0xFF1E_88E5},
	{"Indigo", 0xFF39_49AB},
	{"Purple", 0xFF8E_24AA},
	{"Pink", 0xFFD8_1B60},
}

WHEEL_INNER := [14]Wheel_Slot {
	{"Light red", 0xFFE5_7373},
	{"Light orange", 0xFFFF_B74D},
	{"Light amber", 0xFFFF_D54F},
	{"Light yellow", 0xFFFF_F176},
	{"Light lime", 0xFFDC_E775},
	{"Light green", 0xFF81_C784},
	{"White", 0xFFFF_FFFF},
	{"Black", 0xFF00_0000},
	{"Light teal", 0xFF4D_B6AC},
	{"Light cyan", 0xFF4D_D0E1},
	{"Light blue", 0xFF64_B5F6},
	{"Light indigo", 0xFF79_86CB},
	{"Light purple", 0xFFBA_68C8},
	{"Light pink", 0xFFF0_6292},
}

// wheel_slot returns the slot at index in the outer or inner table.
wheel_slot :: proc "contextless" (outer: bool, i: int) -> Wheel_Slot {
	if outer {
		return WHEEL_OUTER[i]
	}
	return WHEEL_INNER[i]
}

// Wheel_Hit is the result of a wheel hit test.
Wheel_Hit :: struct {
	ring:   bool, // true = outer ring, false = inner ring
	index:  int, // slot 0..13
	custom: bool, // the custom color block
	center: bool, // the center hole
}

// wheel_is_custom reports whether an outer slot index is part of the custom block.
@(private)
wheel_is_custom :: proc "contextless" (ring_outer: bool, i: int) -> bool {
	return ring_outer && (i == 6 || i == 7)
}

// wheel_hit tests the wheel at absolute p; the caller checks open first.
wheel_hit :: proc(s: ^State, p: Point) -> (hit: Wheel_Hit, ok: bool) {
	dx := p[0] - s.wheel.center[0]
	dy := p[1] - s.wheel.center[1]
	d := math.sqrt(dx * dx + dy * dy)
	scale := s.ui_scale
	if d < WHEEL_R_HOLE * scale {
		return Wheel_Hit{center = true}, true
	}
	if d > (WHEEL_R_OUT + WHEEL_SLACK) * scale {
		return {}, false
	}
	ring_outer := d >= WHEEL_R_MID * scale
	deg := math.mod(math.atan2(f32(dy), f32(dx)) * 180 / f32(math.PI) + 90, 360)
	if deg < 0 {
		deg += 360
	}
	index := int(deg / (360.0 / WHEEL_SLOTS)) % WHEEL_SLOTS
	if wheel_is_custom(ring_outer, index) {
		return Wheel_Hit{ring = true, index = 6, custom = true}, true
	}
	return Wheel_Hit{ring = ring_outer, index = index}, true
}

// wheel_open_state opens the wheel centered on p, clamped so the disc stays on its monitor slice.
wheel_open_state :: proc(s: ^State, p: Point) -> raster.Rect {
	before := wheel_dirty_rect(s)
	margin := (WHEEL_R_BG + 8) * s.ui_scale
	slice := screen_for(s, p)
	cx := clamp(
		p[0],
		f32(slice.x) + margin,
		max(f32(slice.x) + margin, f32(slice.x + slice.w) - margin),
	)
	cy := clamp(
		p[1],
		f32(slice.y) + margin,
		max(f32(slice.y) + margin, f32(slice.y + slice.h) - margin),
	)
	s.wheel.open = true
	s.wheel.center = {cx, cy}
	s.wheel.start = p
	s.wheel.moved = false
	s.wheel.hover_ok = false
	s.wheel.right_down = true
	wheel_build_names(s)
	wheel_update_label(s)
	return raster.rect_union(before, wheel_dirty_rect(s))
}

// wheel_close closes the wheel without changing anything; returns the dirty rect.
wheel_close :: proc(s: ^State) -> raster.Rect {
	if !s.wheel.open {
		return {}
	}
	before := wheel_dirty_rect(s)
	s.wheel.open = false
	s.wheel.hover_ok = false
	s.wheel.right_down = false
	return before
}

// wheel_pick applies the block under p: a color is picked, the custom block does nothing.
wheel_pick :: proc(s: ^State, p: Point) -> raster.Rect {
	hit, ok := wheel_hit(s, p)
	if !ok || hit.center || hit.custom {
		return {}
	}
	slot := wheel_slot(hit.ring, hit.index)
	if slot.hex == 0 {
		return {}
	}
	return set_color(s, slot.hex)
}

// wheel_pointer_move updates hover state during a drag; returns the dirty rect.
wheel_pointer_move :: proc(s: ^State, p: Point) -> raster.Rect {
	before := wheel_dirty_rect(s)
	s.pointer = p
	if s.wheel.right_down && !s.wheel.moved {
		dx := p[0] - s.wheel.start[0]
		dy := p[1] - s.wheel.start[1]
		if dx * dx + dy * dy > WHEEL_DRAG * WHEEL_DRAG * s.ui_scale * s.ui_scale {
			s.wheel.moved = true
		}
	}
	hit, ok := wheel_hit(s, p)
	s.wheel.hover = hit
	s.wheel.hover_ok = ok
	wheel_update_label(s)
	return raster.rect_union(before, wheel_dirty_rect(s))
}

// wheel_update_label refreshes the "Name · #HEX" pill for the hovered or current color.
wheel_update_label :: proc(s: ^State) {
	if !s.wheel.open || s.wheel.label_run == NO_RUN {
		return
	}
	name: string
	hex := s.style.color
	if s.wheel.hover_ok && !s.wheel.hover.center {
		if s.wheel.hover.custom {
			name = "Custom color"
		} else {
			slot := wheel_slot(s.wheel.hover.ring, s.wheel.hover.index)
			name = slot.name
			hex = slot.hex
		}
	} else {
		name = wheel_color_name(s.style.color)
	}
	text := concat3(name, " · ", hex_text(hex))
	run := &s.runs[int(u32(s.wheel.label_run))]
	if run_text(s, run^) != text {
		set_run_text(s, s.wheel.label_run, text)
	}
}

// Returns the wheel name of a color, or "Custom".
@(private)
wheel_color_name :: proc "contextless" (color: u32) -> string {
	for i in 0 ..< WHEEL_SLOTS {
		if WHEEL_INNER[i].hex == color {
			return WHEEL_INNER[i].name
		}
		if WHEEL_OUTER[i].hex == color {
			return WHEEL_OUTER[i].name
		}
	}
	return "Custom"
}

// Formats a straight color as "#RRGGBB".
hex_text :: proc(color: u32) -> string {
	out, _ := make([]u8, 7, context.temp_allocator)
	out[0] = '#'
	digits := "0123456789ABCDEF"
	out[1] = digits[(color >> 20) & 0xF]
	out[2] = digits[(color >> 16) & 0xF]
	out[3] = digits[(color >> 12) & 0xF]
	out[4] = digits[(color >> 8) & 0xF]
	out[5] = digits[(color >> 4) & 0xF]
	out[6] = digits[color & 0xF]
	return string(out)
}

// wheel_build_names creates the label run the first time the wheel opens.
@(private)
wheel_build_names :: proc(s: ^State) {
	if s.wheel.built {
		return
	}
	s.wheel.built = true
	s.wheel.label_run = new_run(s, "", 12 * s.ui_scale, 0xFFFF_FFFF)
}

// wheel_dirty_rect returns the rect covering the backdrop and label pill.
wheel_dirty_rect :: proc(s: ^State) -> raster.Rect {
	if !s.wheel.open {
		return {}
	}
	r := wheel_backdrop_rect(s)
	return raster.rect_union(r, wheel_label_rect(s))
}

// wheel_backdrop_rect returns the disc's bounding rect.
wheel_backdrop_rect :: proc "contextless" (s: ^State) -> raster.Rect {
	if !s.wheel.open {
		return {}
	}
	r := i32(WHEEL_R_BG * s.ui_scale)
	cx := i32(s.wheel.center[0])
	cy := i32(s.wheel.center[1])
	return raster.Rect{cx - r, cy - r, 2 * r, 2 * r}
}

// wheel_label_rect returns the label pill rect, below the disc or above when there is no room.
wheel_label_rect :: proc(s: ^State) -> raster.Rect {
	if !s.wheel.open || s.wheel.label_run == NO_RUN {
		return {}
	}
	run := &s.runs[int(u32(s.wheel.label_run))]
	if len(run.bitmap.data) == 0 {
		return {}
	}
	scale := s.ui_scale
	pad_x := i32(8 * scale)
	pad_y := i32(3 * scale)
	w := run.bitmap.width + 2 * pad_x
	h := run.bitmap.height + 2 * pad_y
	cx := i32(s.wheel.center[0])
	cy := i32(s.wheel.center[1])
	slice := screen_for(s, s.wheel.center)
	y := cy + i32(WHEEL_R_BG * scale) + i32(6 * scale)
	if y + h > slice.y + slice.h {
		y = cy - i32(WHEEL_R_BG * scale) - i32(6 * scale) - h
	}
	x := cx - w / 2
	return raster.Rect{x, y, w, h}
}
