package editor

import "../raster"
import "core:math"

// HUD_MS is how long the size readout stays after the last change.
HUD_MS :: 1200

// HUD logical sizes.
HUD_HEIGHT :: 32
HUD_RADIUS :: 8
HUD_GAP :: 8
HUD_PAD_LEFT :: 6
HUD_PAD_RIGHT :: 10
HUD_PREVIEW :: 24
HUD_VALUE_WIDTH :: 40
HUD_BAR_WIDTH :: 48
HUD_BAR_HEIGHT :: 3

// hud_show records a size change in the readout and marks it for display.
hud_show :: proc(s: ^State, kind: Size_Kind, value: f32, count: i32, limit: Hud_Limit) {
	s.hud.visible = true
	s.hud.kind = kind
	s.hud.value = value
	s.hud.count = count
	s.hud.limit = limit
	s.hud.changed = true
	hud_set_texts(s)
}

// hud_hide hides the readout and ends size coalescing.
hud_hide :: proc(s: ^State) -> raster.Rect {
	if !s.hud.visible {
		return {}
	}
	before := size_hud_rect(s)
	s.hud.visible = false
	s.coalesce = Coalesce {
		id = NO_SHAPE,
	}
	return grow_ui(s, before)
}

// hud_should_show_ring reports whether the pointer ring is visible.
hud_should_show_ring :: proc(s: ^State) -> bool {
	if !s.hud.visible {
		return false
	}
	target, ok := size_target(s)
	if !ok || target.shapes {
		return false
	}
	if !is_stroke_kind(target.kind) {
		return false
	}
	return point_in(s.selection, s.pointer)
}

// hud_set_texts refreshes the readout's text runs for the current kind and value.
@(private)
hud_set_texts :: proc(s: ^State) {
	kind := s.hud.kind
	label := SIZE_WHAT[kind]
	if s.hud.count > 1 {
		label = concat3(int_text(u32(s.hud.count)), " shapes · ", label)
	}
	s.hud.label_run = hud_run(s, s.hud.label_run, label, 12 * s.ui_scale, 0xFFA1_A1AA)
	value := concat3(int_text(u32(math.round(s.hud.value))), " px", "")
	s.hud.value_run = hud_run(s, s.hud.value_run, value, 12 * s.ui_scale, 0xFFFF_FFFF)
	switch s.hud.limit {
	case .None:
		s.hud.limit_run = NO_RUN
	case .Min:
		s.hud.limit_run = hud_run(s, s.hud.limit_run, "min", 11 * s.ui_scale, 0xFFA1_A1AA)
	case .Max:
		s.hud.limit_run = hud_run(s, s.hud.limit_run, "max", 11 * s.ui_scale, 0xFFA1_A1AA)
	}
	if kind == .Text || kind == .Symbol {
		glyph := concat3("Aa", "", "")
		s.hud.preview_run = hud_run(
			s,
			s.hud.preview_run,
			glyph,
			min(s.hud.value, 22) * s.ui_scale,
			s.style.color,
		)
	}
}

// hud_run reuses or creates a run, updating its text and style.
@(private)
hud_run :: proc(s: ^State, id: Text_Run_Id, text: string, size: f32, color: u32) -> Text_Run_Id {
	if id == NO_RUN {
		return new_run(s, text, size, color)
	}
	run := &s.runs[int(u32(id))]
	if run_text(s, run^) != text {
		set_run_text(s, id, text)
	}
	set_run_style(s, id, size, color)
	return id
}

// size_hud_rect returns the readout pill's rect, or empty when hidden.
size_hud_rect :: proc(s: ^State) -> raster.Rect {
	if !s.hud.visible {
		return {}
	}
	return capture_hud_layout(s).rect
}

// Hud_Layout holds the readout rect and each piece's x offset within it.
Hud_Layout :: struct {
	rect:                                       raster.Rect,
	icon_x, preview_x, label_x, value_x, bar_x: i32,
}

// capture_hud_layout computes the readout geometry, placed at the selection's top-right.
capture_hud_layout :: proc(s: ^State) -> (layout: Hud_Layout) {
	icon := i32(16 * s.ui_scale)
	preview := i32(HUD_PREVIEW * s.ui_scale)
	value_w := i32(HUD_VALUE_WIDTH * s.ui_scale)
	bar := i32(HUD_BAR_WIDTH * s.ui_scale)
	limit_w: i32
	if s.hud.limit != .None {
		limit_w = run_width(s, s.hud.limit_run) + i32(HUD_GAP * s.ui_scale)
	}
	label_w := run_width(s, s.hud.label_run)
	height := i32(HUD_HEIGHT * s.ui_scale)
	pad_left := i32(HUD_PAD_LEFT * s.ui_scale)
	pad_right := i32(HUD_PAD_RIGHT * s.ui_scale)
	gap := i32(HUD_GAP * s.ui_scale)
	inset := i32(8 * s.ui_scale)
	width :=
		pad_left +
		icon +
		gap +
		preview +
		gap +
		label_w +
		gap +
		value_w +
		gap +
		bar +
		limit_w +
		pad_right
	// Base is the selection, or the pointer's screen when there is none.
	base := s.selection
	if raster.rect_empty(base) {
		base = screen_for(s, s.pointer)
	}
	slice := screen_for(s, {f32(base.x), f32(base.y)})
	x := base.x + base.w - width
	y := base.y - inset - height
	if y < slice.y {
		// No room above; go inside the top-right with an 8 px inset.
		x = base.x + base.w - width - inset
		y = base.y + inset
	}
	// Stack one row away from the size label when they would collide.
	label := size_label_rect(s)
	if !raster.rect_empty(label) {
		label_right := label.x + label.w
		if x < label_right + gap && abs(y - label.y) < height {
			if y == base.y + inset {
				y = label.y + label.h + 4
			} else {
				y = label.y - height - 4
			}
		}
	}
	x = clamp(x, slice.x, max(slice.x, slice.x + slice.w - width))
	y = clamp(y, slice.y, max(slice.y, slice.y + slice.h - height))
	layout.rect = raster.Rect{x, y, width, height}
	cursor := x + pad_left
	layout.icon_x = cursor
	cursor += icon + gap
	layout.preview_x = cursor
	cursor += preview + gap
	layout.label_x = cursor
	cursor += label_w + gap
	layout.value_x = cursor
	cursor += value_w + gap
	layout.bar_x = cursor
	return
}

// hud_dirty_rect returns the rect to dirty when the readout changes.
hud_dirty_rect :: proc(s: ^State) -> raster.Rect {
	return grow_ui(s, size_hud_rect(s))
}

// pointer_ring_geom computes the center, radii, and stroke widths of the brush-size ring.
@(private)
pointer_ring_geom :: proc(
	s: ^State,
) -> (
	center: Point,
	outer_r, outer_w, inner_r, inner_w: f32,
	ok: bool,
) {
	if !hud_should_show_ring(s) {
		return
	}
	target, _ := size_target(s)
	d := max(target.size * s.ui_scale, 2) + 2 * s.ui_scale
	radius := d / 2
	scale := s.ui_scale
	return s.pointer, radius - 0.5, 2 * scale, radius - 0.5 - scale, scale, true
}

// pointer_ring_rect returns the brush-size ring's full painted rect, or empty when hidden.
pointer_ring_rect :: proc(s: ^State) -> raster.Rect {
	center, outer_r, outer_w, _, _, ok := pointer_ring_geom(s)
	if !ok {
		return {}
	}
	extent := outer_r + outer_w / 2 + 1
	x0 := i32(math.floor(center[0] - extent))
	y0 := i32(math.floor(center[1] - extent))
	x1 := i32(math.ceil(center[0] + extent))
	y1 := i32(math.ceil(center[1] + extent))
	return raster.Rect{x0, y0, x1 - x0, y1 - y0}
}
