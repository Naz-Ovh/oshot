package editor

import "../raster"

// Toolbar colors, 0xAARRGGBB.
TOOLBAR_BG :: u32(0xF718_181B)
TOOLBAR_EDGE :: u32(0x1AFF_FFFF)
TOOLBAR_HOVER_BG :: u32(0x14FF_FFFF)
TOOLBAR_ACTIVE_BG :: u32(0x29FF_FFFF)
TOOLBAR_SEP_COLOR :: u32(0x1AFF_FFFF)

// Draws the toolbar panel, buttons, separators, icons and the style chip into target.
draw_toolbar :: proc(s: ^State, target: raster.Pixels, origin: [2]i32) {
	r := toolbar_rect(s)
	if raster.rect_empty(r) {
		return
	}
	scale := s.ui_scale
	r0 := [4]f32{f32(r.x), f32(r.y), f32(r.x + r.w), f32(r.y + r.h)}
	border := f32(ui_size(1, s.ui_scale))
	raster.fill_round_rect(target, origin, r0, TOOLBAR_RADIUS * scale, TOOLBAR_BG)
	raster.stroke_round_rect(target, origin, r0, TOOLBAR_RADIUS * scale, border, TOOLBAR_EDGE)

	m := toolbar_metrics(s)
	for button in BUTTON_ORDER {
		cell := toolbar_button_rect(s, button)
		draw_toolbar_button(s, target, origin, button, cell, m)
	}
	for slot in 1 ..< BUTTON_COUNT {
		if !is_group_break(slot) {
			continue
		}
		prev := toolbar_button_rect(s, BUTTON_ORDER[slot - 1])
		next := toolbar_button_rect(s, BUTTON_ORDER[slot])
		ax := (prev.x + prev.w + next.x) / 2
		ay := r.y + (r.h - m.separator) / 2
		raster.blend_rect(
			target,
			raster.Rect{ax - origin[0], ay - origin[1], ui_size(1, s.ui_scale), m.separator},
			TOOLBAR_SEP_COLOR,
		)
	}
}

// is_group_break reports whether a separator follows the button at slot.
@(private)
is_group_break :: proc "contextless" (slot: int) -> bool {
	for end in BUTTON_GROUP_END {
		if slot == end + 1 {
			return true
		}
	}
	return false
}

// draw_toolbar_button draws one button's background, icon, and style chip.
@(private)
draw_toolbar_button :: proc(
	s: ^State,
	target: raster.Pixels,
	origin: [2]i32,
	button: Button,
	cell: raster.Rect,
	m: Toolbar_Metrics,
) {
	scale := s.ui_scale
	radius := 8 * scale
	r0 := [4]f32{f32(cell.x), f32(cell.y), f32(cell.x + cell.w), f32(cell.y + cell.h)}
	if button_active(s, button) {
		raster.fill_round_rect(target, origin, r0, radius, TOOLBAR_ACTIVE_BG)
	} else if s.hover == button && !toolbar_button_disabled(s, button) {
		raster.fill_round_rect(target, origin, r0, radius, TOOLBAR_HOVER_BG)
	}
	if button == .Style {
		draw_style_chip(s, target, origin, cell)
		return
	}
	icon_box := centered_box(cell, i32(20 * scale))
	color := toolbar_icon_color(s, button)
	draw_icon(target, origin, icon_box, button_icon_name(button), color)
}

// centered_box returns a side×side box centered in cell.
@(private)
centered_box :: proc "contextless" (cell: raster.Rect, side: i32) -> raster.Rect {
	return raster.Rect{cell.x + (cell.w - side) / 2, cell.y + (cell.h - side) / 2, side, side}
}

// button_icon_name returns the icon table name for a button.
@(private)
button_icon_name :: proc "contextless" (button: Button) -> string {
	switch button {
	case .Crop:
		return "crop"
	case .Select:
		return "select"
	case .Rect:
		return "rect"
	case .Ellipse:
		return "ellipse"
	case .Line:
		return "line"
	case .Arrow:
		return "arrow"
	case .Pen:
		return "pen"
	case .Marker:
		return "marker"
	case .Text:
		return "text"
	case .Badge:
		return "badge"
	case .Symbols:
		return "symbols"
	case .Blur:
		return "blur"
	case .Pixelate:
		return "pixelate"
	case .Undo:
		return "undo"
	case .Redo:
		return "redo"
	case .Layers:
		return "layers"
	case .Copy:
		return "copy"
	case .Save:
		return "save"
	case .Close:
		return "close"
	case .None, .Style:
	}
	return ""
}

// style_chip_diameter returns the style chip disc's diameter from the current size target.
style_chip_diameter :: proc(s: ^State) -> i32 {
	size := f32(4)
	if target, ok := size_target(s); ok {
		size = target.size
	}
	return i32(clamp(6 + size * 0.5, 8, 20) * s.ui_scale + 0.5)
}

// draw_style_chip draws the current-color disc with its ring centered in the button.
@(private)
draw_style_chip :: proc(s: ^State, target: raster.Pixels, origin: [2]i32, cell: raster.Rect) {
	d := style_chip_diameter(s)
	cx := f32(cell.x) + f32(cell.w) / 2
	cy := f32(cell.y) + f32(cell.h) / 2
	scale := s.ui_scale
	ring := max(f32(1.5), 1.5 * scale)
	raster.fill_circle(target, origin, {cx, cy}, f32(d) / 2, s.style.color)
	raster.stroke_circle(target, origin, {cx, cy}, f32(d) / 2, ring, 0x66FF_FFFF)
}

// draw_tooltip draws the toolbar tooltip into target.
draw_tooltip :: proc(s: ^State, target: raster.Pixels, origin: [2]i32) {
	r := tooltip_rect(s)
	if raster.rect_empty(r) {
		return
	}
	scale := s.ui_scale
	r0 := [4]f32{f32(r.x), f32(r.y), f32(r.x + r.w), f32(r.y + r.h)}
	raster.fill_round_rect(target, origin, r0, TOOLTIP_RADIUS * scale, 0xE600_0000)
	cx := r.x + i32(TOOLTIP_PAD_X * scale) - origin[0]
	mid_y := r.y + r.h / 2 - origin[1]
	if s.tooltip.label_run != NO_RUN {
		h := run_height(s, s.tooltip.label_run)
		draw_run_bitmap(s, s.tooltip.label_run, target, cx, mid_y - h / 2)
		cx += run_width(s, s.tooltip.label_run) + i32(8 * scale)
	}
	if s.tooltip.key_run != NO_RUN {
		h := run_height(s, s.tooltip.key_run)
		draw_run_bitmap(s, s.tooltip.key_run, target, cx, mid_y - h / 2)
	}
}
