package editor

import "../raster"

// Button names one toolbar control, in left-to-right order.
Button :: enum u8 {
	None,
	Crop,
	Select,
	Rect,
	Ellipse,
	Line,
	Arrow,
	Pen,
	Marker,
	Text,
	Badge,
	Symbols,
	Blur,
	Pixelate,
	Style,
	Undo,
	Redo,
	Layers,
	Copy,
	Save,
	Close,
}

// BUTTON_COUNT is the number of toolbar buttons.
BUTTON_COUNT :: 20

// Toolbar layout constants in logical pixels.
TOOLBAR_BUTTON :: 32
TOOLBAR_GAP :: 2
TOOLBAR_PADDING :: 6
TOOLBAR_RADIUS :: 12
TOOLBAR_GROUP_GAP :: 17
TOOLBAR_SEPARATOR :: 20

// BUTTON_ORDER lists the buttons left to right; a group break sits after each listed group.
BUTTON_ORDER := [20]Button {
	.Crop,
	.Select,
	.Rect,
	.Ellipse,
	.Line,
	.Arrow,
	.Pen,
	.Marker,
	.Text,
	.Badge,
	.Symbols,
	.Blur,
	.Pixelate,
	.Style,
	.Undo,
	.Redo,
	.Layers,
	.Copy,
	.Save,
	.Close,
}

// BUTTON_GROUP_END marks the last button of each group (a separator follows).
BUTTON_GROUP_END := [6]int{1, 7, 10, 12, 13, 16}

// Toolbar metrics in capture pixels.
Toolbar_Metrics :: struct {
	button:    i32,
	gap:       i32,
	group:     i32,
	pad:       i32,
	border:    i32,
	separator: i32,
	width:     i32,
	height:    i32,
}

// toolbar_metrics returns the toolbar's pixel metrics for the current ui_scale.
toolbar_metrics :: proc "contextless" (s: ^State) -> Toolbar_Metrics {
	b := i32(TOOLBAR_BUTTON * s.ui_scale + 0.5)
	gap := i32(TOOLBAR_GAP * s.ui_scale + 0.5)
	group := i32(TOOLBAR_GROUP_GAP * s.ui_scale + 0.5)
	pad := i32(TOOLBAR_PADDING * s.ui_scale + 0.5)
	border := ui_size(1, s.ui_scale)
	sep := i32(TOOLBAR_SEPARATOR * s.ui_scale + 0.5)
	group_gaps := i32(len(BUTTON_GROUP_END))
	intra_gaps := i32(BUTTON_COUNT - 1) - group_gaps
	width := 2 * border + 2 * pad + BUTTON_COUNT * b + intra_gaps * gap + group_gaps * group
	height := b + 2 * pad + 2 * border
	return Toolbar_Metrics {
		button = b,
		gap = gap,
		group = group,
		pad = pad,
		border = border,
		separator = sep,
		width = width,
		height = height,
	}
}

// toolbar_rect returns the toolbar rectangle in capture pixels, or empty when hidden.
toolbar_rect :: proc(s: ^State) -> raster.Rect {
	if raster.rect_empty(s.selection) || s.drag.active {
		return {}
	}
	m := toolbar_metrics(s)
	slice := screen_for(s, {f32(s.selection.x), f32(s.selection.y)})
	below := ui_size(8, s.ui_scale)
	x := s.selection.x + s.selection.w / 2 - m.width / 2
	y := s.selection.y + s.selection.h + below
	if y + m.height > slice.y + slice.h {
		y = s.selection.y - below - m.height // above
	}
	if y < slice.y {
		y = s.selection.y + s.selection.h - m.height - below // inside bottom
	}
	// Never place the toolbar under an open layers panel.
	left := slice.x
	if s.panel_open {
		left = max(left, slice.x + ui_size(PANEL_W, s.ui_scale) + ui_size(8, s.ui_scale))
	}
	x = clamp(x, left, max(left, slice.x + slice.w - m.width))
	y = clamp(y, slice.y, max(slice.y, slice.y + slice.h - m.height))
	return raster.Rect{x, y, m.width, m.height}
}

// toolbar_button_rect returns a button's cell rect within the toolbar, or empty.
toolbar_button_rect :: proc(s: ^State, button: Button) -> raster.Rect {
	r := toolbar_rect(s)
	if raster.rect_empty(r) || button == .None {
		return {}
	}
	index := BUTTON_ORDER_INDEX[button]
	if index < 0 {
		return {}
	}
	m := toolbar_metrics(s)
	x := r.x + m.border + m.pad
	if index > 0 {
		x += i32(BUTTON_SEPARATORS_BEFORE[index]) * (m.group - m.gap)
	}
	x += i32(index) * (m.button + m.gap)
	return raster.Rect{x, r.y + m.border + m.pad, m.button, m.button}
}

// toolbar_hit returns the button under p, or Button.None.
toolbar_hit :: proc(s: ^State, p: Point) -> Button {
	r := toolbar_rect(s)
	if raster.rect_empty(r) || !point_in(r, p) {
		return .None
	}
	for button in BUTTON_ORDER {
		if point_in(toolbar_button_rect(s, button), p) {
			return button
		}
	}
	return .None
}

// BUTTON_ORDER_INDEX maps a button to its slot in BUTTON_ORDER, or -1.
BUTTON_ORDER_INDEX := [Button]int {
	.None     = -1,
	.Crop     = 0,
	.Select   = 1,
	.Rect     = 2,
	.Ellipse  = 3,
	.Line     = 4,
	.Arrow    = 5,
	.Pen      = 6,
	.Marker   = 7,
	.Text     = 8,
	.Badge    = 9,
	.Symbols  = 10,
	.Blur     = 11,
	.Pixelate = 12,
	.Style    = 13,
	.Undo     = 14,
	.Redo     = 15,
	.Layers   = 16,
	.Copy     = 17,
	.Save     = 18,
	.Close    = 19,
}

// BUTTON_SEPARATORS_BEFORE counts the group separators before each slot.
BUTTON_SEPARATORS_BEFORE := [20]int{0, 0, 1, 1, 1, 1, 1, 1, 2, 2, 2, 3, 3, 4, 5, 5, 5, 6, 6, 6}
