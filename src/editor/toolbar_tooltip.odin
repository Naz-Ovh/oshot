package editor

import "../raster"

// TOOLTIP_MS is how long the pointer must settle on a button before its tooltip shows.
TOOLTIP_MS :: 500

// Tooltip layout constants in logical pixels.
TOOLTIP_GAP :: 8
TOOLTIP_RADIUS :: 6
TOOLTIP_PAD_X :: 8
TOOLTIP_PAD_Y :: 4

// tooltip_move reacts to the pointer moving onto button (or .None); returns the dirty rect.
// It hides the current tooltip and records the button whose timer should arm.
tooltip_move :: proc(s: ^State, button: Button) -> raster.Rect {
	dirty: raster.Rect
	hide_tooltip(s, &dirty)
	s.tooltip.armed = false
	if button != .None && !toolbar_button_disabled(s, button) {
		s.tooltip.for_ = button
	} else {
		s.tooltip.cancel = true
	}
	return dirty
}

// tooltip_timer_request returns the timer change the tooltip needs after this batch.
tooltip_timer_request :: proc(s: ^State) -> (change: Timer_Change, dirty: raster.Rect) {
	if s.tooltip.for_ != .None && !s.tooltip.visible {
		s.tooltip.armed = true
		s.tooltip.cancel = false
		return {action = .Arm, ms = TOOLTIP_MS}, {}
	}
	if s.tooltip.cancel {
		s.tooltip.cancel = false
		s.tooltip.armed = false
		return {action = .Cancel}, {}
	}
	return {action = .Keep}, {}
}

// tooltip_fired shows the pending tooltip when the pointer is still on its button.
tooltip_fired :: proc(s: ^State) -> raster.Rect {
	s.tooltip.armed = false
	if s.tooltip.for_ == .None || s.hover != s.tooltip.for_ {
		return {}
	}
	return tooltip_show(s)
}

// tooltip_show makes the tooltip visible for the pending button.
tooltip_show :: proc(s: ^State) -> raster.Rect {
	if s.tooltip.for_ == .None {
		return {}
	}
	s.tooltip.label_run = hud_run(
		s,
		s.tooltip.label_run,
		BUTTON_LABEL[s.tooltip.for_],
		12 * s.ui_scale,
		0xFFFF_FFFF,
	)
	key := BUTTON_KEY[s.tooltip.for_]
	if len(key) > 0 {
		s.tooltip.key_run = hud_run(s, s.tooltip.key_run, key, 11 * s.ui_scale, 0xFFA1_A1AA)
	}
	s.tooltip.visible = true
	return grow_ui(s, tooltip_rect(s))
}

// hide_tooltip hides the tooltip and clears its pending button; returns the dirty rect.
hide_tooltip :: proc(s: ^State, dirty: ^raster.Rect) {
	before := tooltip_rect(s)
	s.tooltip.visible = false
	s.tooltip.for_ = .None
	if !raster.rect_empty(before) {
		dirty^ = raster.rect_union(dirty^, grow_ui(s, before))
	}
}

// tooltip_rect returns the tooltip rect, or empty when hidden.
tooltip_rect :: proc(s: ^State) -> raster.Rect {
	if !s.tooltip.visible || s.tooltip.for_ == .None {
		return {}
	}
	button := toolbar_button_rect(s, s.tooltip.for_)
	if raster.rect_empty(button) {
		return {}
	}
	scale := s.ui_scale
	gap := i32(TOOLTIP_GAP * scale)
	pad_x := i32(TOOLTIP_PAD_X * scale)
	pad_y := i32(TOOLTIP_PAD_Y * scale)
	key_w: i32
	if s.tooltip.key_run != NO_RUN {
		key_w = run_width(s, s.tooltip.key_run) + i32(8 * scale)
	}
	label_w: i32
	if s.tooltip.label_run != NO_RUN {
		label_w = run_width(s, s.tooltip.label_run)
	}
	height := i32(16 * scale) + 2 * pad_y
	width := label_w + key_w + 2 * pad_x
	x := button.x + button.w / 2 - width / 2
	y := button.y - gap - height
	slice := screen_for(s, {f32(button.x), f32(button.y)})
	if y < slice.y {
		y = button.y + button.h + gap
	}
	x = clamp(
		x,
		slice.x + ui_size(4, scale),
		max(slice.x, slice.x + slice.w - width - ui_size(4, scale)),
	)
	return raster.Rect{x, y, width, height}
}
