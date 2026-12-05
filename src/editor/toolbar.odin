package editor

import "../raster"
import "core:math"

// Button names one toolbar control.
Button :: enum u8 {
	None,
	Tool_Select,
	Tool_Rect,
	Tool_Ellipse,
	Tool_Line,
	Tool_Arrow,
	Tool_Pen,
	Tool_Marker,
	Tool_Text,
	Tool_Badge,
	Tool_Blur,
	Tool_Pixelate,
	Symbols,
	Color_0,
	Color_1,
	Color_2,
	Color_3,
	Color_4,
	Color_5,
	Color_6,
	Color_7,
	Thinner,
	Thicker,
	Undo,
	Redo,
	Copy,
	Save,
}

// TOOL_COUNT is the number of drawing/selection tools shown first.
TOOL_COUNT :: 11

// Toolbar layout constants in logical pixels.
TOOLBAR_BUTTON :: 32
TOOLBAR_GAP :: 8
TOOLBAR_PADDING :: 6
TOOLBAR_GROUP_GAP :: 16

// Returns the toolbar rectangle in capture pixels, or empty when it is not shown.
toolbar_rect :: proc(s: ^State) -> raster.Rect {
	if raster.rect_empty(s.selection) || s.drag.active {
		return {}
	}
	b := i32(TOOLBAR_BUTTON * s.ui_scale)
	gap := i32(TOOLBAR_GAP * s.ui_scale)
	group := i32(TOOLBAR_GROUP_GAP * s.ui_scale)
	pad := i32(TOOLBAR_PADDING * s.ui_scale)
	// Width: tools (11), symbols (1), colors (8), thinner/thicker (2), undo/redo (2), copy/save (2).
	counts := [6]i32{TOOL_COUNT, 1, 8, 2, 2, 2}
	width := pad * 2
	for c, i in counts {
		width += c * b
		if i > 0 {
			width += group
		}
		width += (c - 1) * gap
	}
	height := b + pad * 2
	slice := screen_for(s, {f32(s.selection.x), f32(s.selection.y)})
	below := ui_size(8, s.ui_scale)
	x := s.selection.x + s.selection.w / 2 - width / 2
	y := s.selection.y + s.selection.h + below
	if y + height > slice.y + slice.h {
		y = s.selection.y - below - height // above
	}
	if y < slice.y {
		y = s.selection.y + s.selection.h - height - below // inside bottom
	}
	// Clamp horizontally to the slice.
	x = clamp(x, slice.x, max(slice.x, slice.x + slice.w - width))
	y = clamp(y, slice.y, max(slice.y, slice.y + slice.h - height))
	return raster.Rect{x, y, width, height}
}

// Returns the button under p, or Button.None.
toolbar_hit :: proc(s: ^State, p: Point) -> Button {
	r := toolbar_rect(s)
	if raster.rect_empty(r) || !point_in(r, p) {
		return .None
	}
	b := i32(TOOLBAR_BUTTON * s.ui_scale)
	gap := i32(TOOLBAR_GAP * s.ui_scale)
	group := i32(TOOLBAR_GROUP_GAP * s.ui_scale)
	pad := i32(TOOLBAR_PADDING * s.ui_scale)
	x := r.x + pad
	y := r.y + pad
	// Tools.
	for i in 0 ..< TOOL_COUNT {
		cell := raster.Rect{x, y, b, b}
		if point_in(cell, p) {
			return Button(int(Button.Tool_Select) + i)
		}
		x += b + gap
	}
	x += group - gap
	// Symbols.
	if point_in(raster.Rect{x, y, b, b}, p) {
		return .Symbols
	}
	x += b + gap
	x += group - gap
	// Colors.
	for i in 0 ..< 8 {
		cell := raster.Rect{x, y, b, b}
		if point_in(cell, p) {
			return Button(int(Button.Color_0) + i)
		}
		x += b + gap
	}
	x += group - gap
	// Thinner, thicker.
	for i in 0 ..< 2 {
		cell := raster.Rect{x, y, b, b}
		if point_in(cell, p) {
			return Button(int(Button.Thinner) + i)
		}
		x += b + gap
	}
	x += group - gap
	// Undo, redo.
	for i in 0 ..< 2 {
		cell := raster.Rect{x, y, b, b}
		if point_in(cell, p) {
			return Button(int(Button.Undo) + i)
		}
		x += b + gap
	}
	x += group - gap
	// Copy, save.
	for i in 0 ..< 2 {
		cell := raster.Rect{x, y, b, b}
		if point_in(cell, p) {
			return Button(int(Button.Copy) + i)
		}
		x += b + gap
	}
	return .None
}

// Activates a toolbar button; returns the dirty rect and any finish.
press_button :: proc(s: ^State, button: Button) -> (dirty: raster.Rect, finish: Finish) {
	invalidate := grow_ui(s, toolbar_rect(s))
	switch button {
	case .None:
		return {}, .None
	case .Tool_Select,
	     .Tool_Rect,
	     .Tool_Ellipse,
	     .Tool_Line,
	     .Tool_Arrow,
	     .Tool_Pen,
	     .Tool_Marker,
	     .Tool_Text,
	     .Tool_Badge,
	     .Tool_Blur,
	     .Tool_Pixelate:
		tool := Tool(int(button) - int(Button.Tool_Select))
		d := set_tool(s, tool)
		return raster.rect_union(invalidate, d), .None
	case .Symbols:
		return raster.rect_union(invalidate, toggle_symbols(s)), .None
	case .Color_0, .Color_1, .Color_2, .Color_3, .Color_4, .Color_5, .Color_6, .Color_7:
		index := int(button) - int(Button.Color_0)
		d := select_color(s, index)
		return raster.rect_union(invalidate, d), .None
	case .Thinner:
		d := step_width(s, -1)
		return raster.rect_union(invalidate, d), .None
	case .Thicker:
		d := step_width(s, 1)
		return raster.rect_union(invalidate, d), .None
	case .Undo:
		d := undo(s)
		return raster.rect_union(invalidate, d), .None
	case .Redo:
		d := redo(s)
		return raster.rect_union(invalidate, d), .None
	case .Copy:
		return invalidate, .Copy
	case .Save:
		return invalidate, .Save
	}
	return {}, .None
}

// Draws the toolbar panel, buttons, active highlights and icons into target.
draw_toolbar :: proc(s: ^State, target: raster.Pixels, origin: [2]i32) {
	r := toolbar_rect(s)
	if raster.rect_empty(r) {
		return
	}
	local := raster.Rect{r.x - origin[0], r.y - origin[1], r.w, r.h}
	raster.fill_rect(target, local, 0xF020_2124)

	b := i32(TOOLBAR_BUTTON * s.ui_scale)
	gap := i32(TOOLBAR_GAP * s.ui_scale)
	group := i32(TOOLBAR_GROUP_GAP * s.ui_scale)
	pad := i32(TOOLBAR_PADDING * s.ui_scale)
	x := local.x + pad
	y := local.y + pad

	// Active tool highlight.
	active_tool := i32(int(s.tool))
	for i in 0 ..< TOOL_COUNT {
		cell := raster.Rect{x, y, b, b}
		if i32(i) == active_tool {
			raster.stroke_rect(target, cell, max(2, i32(2 * s.ui_scale)), 0xFFFF_FFFF)
		}
		draw_tool_icon(target, cell, Tool(i))
		x += b + gap
	}
	x += group - gap
	// Symbols button.
	sym_cell := raster.Rect{x, y, b, b}
	if s.symbol_picker.open {
		raster.stroke_rect(target, sym_cell, max(2, i32(2 * s.ui_scale)), 0xFFFF_FFFF)
	}
	draw_icon_symbols(target, sym_cell)
	x += b + gap
	x += group - gap
	for i in 0 ..< 8 {
		cell := raster.Rect{x, y, b, b}
		inset := max(4, i32(6 * s.ui_scale))
		raster.fill_rect(
			target,
			raster.Rect{cell.x + inset, cell.y + inset, cell.w - inset * 2, cell.h - inset * 2},
			PALETTE[i],
		)
		if s.style.color == PALETTE[i] {
			raster.stroke_rect(target, cell, max(2, i32(2 * s.ui_scale)), 0xFFFF_FFFF)
		}
		x += b + gap
	}
	x += group - gap
	draw_icon_line(target, raster.Rect{x, y, b, b}, max(2, i32(2 * s.ui_scale)))
	x += b + gap
	draw_icon_line(target, raster.Rect{x, y, b, b}, max(4, i32(6 * s.ui_scale)))
	x += b + gap
	x += group - gap
	draw_icon_arrow(target, raster.Rect{x, y, b, b}, false)
	x += b + gap
	draw_icon_arrow(target, raster.Rect{x, y, b, b}, true)
	x += b + gap
	x += group - gap
	draw_icon_copy(target, raster.Rect{x, y, b, b})
	x += b + gap
	draw_icon_save(target, raster.Rect{x, y, b, b})
}

// Draws a small tool glyph inside a button.
@(private)
draw_tool_icon :: proc(target: raster.Pixels, cell: raster.Rect, tool: Tool) {
	inset := max(6, cell.w / 4)
	inner := raster.Rect{cell.x + inset, cell.y + inset, cell.w - inset * 2, cell.h - inset * 2}
	stroke := max(1, cell.w / 16)
	// f32 corners for the line helpers.
	x0 := f32(inner.x)
	y0 := f32(inner.y)
	x1 := f32(inner.x + inner.w)
	y1 := f32(inner.y + inner.h)
	cx := (x0 + x1) / 2
	cy := (y0 + y1) / 2
	switch tool {
	case .Select:
		dashed_rect(target, inner, stroke, 0xFFFF_FFFF)
	case .Rectangle:
		raster.stroke_rect(target, inner, stroke, 0xFFFF_FFFF)
	case .Ellipse:
		stroke_ellipse(target, inner, stroke, 0xFFFF_FFFF)
	case .Line:
		stroke_line(target, {x0, y1}, {x1, y0}, stroke, 0xFFFF_FFFF)
	case .Arrow:
		stroke_line(target, {x0, y1}, {x1, y0}, stroke, 0xFFFF_FFFF)
		stroke_line(target, {x1, y0}, {cx, y0}, stroke, 0xFFFF_FFFF)
		stroke_line(target, {x1, y0}, {x1, cy}, stroke, 0xFFFF_FFFF)
	case .Pen:
		stroke_line(target, {x0, y1}, {x0 + (x1 - x0) / 3, y0}, stroke, 0xFFFF_FFFF)
		stroke_line(
			target,
			{x0 + (x1 - x0) / 3, y0},
			{x0 + 2 * (x1 - x0) / 3, y1},
			stroke,
			0xFFFF_FFFF,
		)
		stroke_line(target, {x0 + 2 * (x1 - x0) / 3, y1}, {x1, y0}, stroke, 0xFFFF_FFFF)
	case .Marker:
		raster.fill_rect(
			target,
			raster.Rect{inner.x, inner.y + inner.h / 3, inner.w, inner.h / 3},
			0x80FF_FFFF,
		)
	case .Text:
		// A capital T.
		stroke_line(target, {x0, y0}, {x1, y0}, stroke, 0xFFFF_FFFF)
		stroke_line(target, {cx, y0}, {cx, y1}, stroke, 0xFFFF_FFFF)
	case .Badge:
		// A filled circle with a ring.
		stroke_ellipse(target, inner, stroke, 0xFFFF_FFFF)
		raster.fill_rect(
			target,
			raster.Rect{i32(cx) - stroke, i32(cy) - stroke, stroke * 2, stroke * 2},
			0xFFFF_FFFF,
		)
	case .Blur:
		// Three short horizontal lines of different lengths.
		stroke_line(
			target,
			{x0, y0 + (y1 - y0) / 4},
			{x1, y0 + (y1 - y0) / 4},
			stroke,
			0xFFFF_FFFF,
		)
		stroke_line(target, {x0, cy}, {x0 + (x1 - x0) * 2 / 3, cy}, stroke, 0xFFFF_FFFF)
		stroke_line(
			target,
			{x0, y1 - (y1 - y0) / 4},
			{x0 + (x1 - x0) / 2, y1 - (y1 - y0) / 4},
			stroke,
			0xFFFF_FFFF,
		)
	case .Pixelate:
		// A 3x3 grid of small squares.
		cellw := inner.w / 3
		cellh := inner.h / 3
		pad_px := max(1, cellw / 6)
		for gy in 0 ..< 3 {
			for gx in 0 ..< 3 {
				raster.fill_rect(
					target,
					raster.Rect {
						inner.x + i32(gx) * cellw + pad_px,
						inner.y + i32(gy) * cellh + pad_px,
						cellw - pad_px * 2,
						cellh - pad_px * 2,
					},
					0xFFFF_FFFF,
				)
			}
		}
	}
}

// Draws a star glyph for the symbols button.
@(private)
draw_icon_symbols :: proc(target: raster.Pixels, cell: raster.Rect) {
	inset := max(6, cell.w / 4)
	cx := f32(cell.x) + f32(cell.w) / 2
	cy := f32(cell.y) + f32(cell.h) / 2
	r := f32(cell.w - inset * 2) / 2
	stroke := max(1, cell.w / 16)
	prev: [2]f32
	for i in 0 ..= 10 {
		angle := f32(math.PI / 2) + f32(i) * f32(math.PI) / 5
		rr := r if i % 2 == 0 else r / 2
		p := [2]f32{cx + math.cos(angle) * rr, cy - math.sin(angle) * rr}
		if i > 0 {
			stroke_line(target, prev, p, stroke, 0xFFFF_FFFF)
		}
		prev = p
	}
}

// Draws a dashed rectangle outline (4 on, 4 off) for the select tool icon.
@(private)
dashed_rect :: proc(target: raster.Pixels, r: raster.Rect, thickness: i32, color: u32) {
	period := i32(8)
	for x := r.x; x < r.x + r.w; x += period {
		w := min(period / 2, r.x + r.w - x)
		raster.fill_rect(target, raster.Rect{x, r.y, w, thickness}, color)
		raster.fill_rect(target, raster.Rect{x, r.y + r.h - thickness, w, thickness}, color)
	}
	for y := r.y; y < r.y + r.h; y += period {
		h := min(period / 2, r.y + r.h - y)
		raster.fill_rect(target, raster.Rect{r.x, y, thickness, h}, color)
		raster.fill_rect(target, raster.Rect{r.x + r.w - thickness, y, thickness, h}, color)
	}
}

// Draws an ellipse outline with a thin stroke primitive.
@(private)
stroke_ellipse :: proc(target: raster.Pixels, r: raster.Rect, thickness: i32, color: u32) {
	cx := f32(r.x) + f32(r.w) / 2
	cy := f32(r.y) + f32(r.h) / 2
	// Approximate with 32 capsule segments around the perimeter.
	segments := 32
	prev: [2]f32
	for i in 0 ..= segments {
		t := f32(i) / f32(segments) * 2 * f32(math.PI)
		p := [2]f32{cx + f32(r.w) / 2 * math.cos(t), cy + f32(r.h) / 2 * math.sin(t)}
		if i > 0 {
			stroke_line(target, prev, p, thickness, color)
		}
		prev = p
	}
}

// Draws a thin line into the target by filling small rectangles along it.
@(private)
stroke_line :: proc(target: raster.Pixels, a, b: [2]f32, thickness: i32, color: u32) {
	dx := b[0] - a[0]
	dy := b[1] - a[1]
	length := int(max(abs(dx), abs(dy))) + 1
	for i in 0 ..= length {
		t := f32(i) / f32(max(length, 1))
		x := i32(math.floor(a[0] + dx * t)) - thickness / 2
		y := i32(math.floor(a[1] + dy * t)) - thickness / 2
		raster.fill_rect(target, raster.Rect{x, y, thickness, thickness}, color)
	}
}

// Draws a short horizontal line of the given thickness for the width buttons.
@(private)
draw_icon_line :: proc(target: raster.Pixels, cell: raster.Rect, thickness: i32) {
	y := cell.y + cell.h / 2 - thickness / 2
	x0 := cell.x + max(6, cell.w / 4)
	x1 := cell.x + cell.w - max(6, cell.w / 4)
	raster.fill_rect(target, raster.Rect{x0, y, x1 - x0, thickness}, 0xFFFF_FFFF)
}

// Draws a polyline arrow for undo (left) and redo (right).
@(private)
draw_icon_arrow :: proc(target: raster.Pixels, cell: raster.Rect, right: bool) {
	y := cell.y + cell.h / 2
	x0 := cell.x + max(6, cell.w / 4)
	x1 := cell.x + cell.w - max(6, cell.w / 4)
	stroke := max(1, cell.w / 16)
	stroke_line(target, {f32(x0), f32(y)}, {f32(x1), f32(y)}, stroke, 0xFFFF_FFFF)
	tip_x := x0 if !right else x1
	dir := f32(1) if !right else f32(-1)
	stroke_line(
		target,
		{f32(tip_x), f32(y)},
		{f32(tip_x) + dir * 6, f32(y) - 6},
		stroke,
		0xFFFF_FFFF,
	)
	stroke_line(
		target,
		{f32(tip_x), f32(y)},
		{f32(tip_x) + dir * 6, f32(y) + 6},
		stroke,
		0xFFFF_FFFF,
	)
}

// Draws two overlapping squares for the copy button.
@(private)
draw_icon_copy :: proc(target: raster.Pixels, cell: raster.Rect) {
	inset := max(6, cell.w / 4)
	s := cell.w - inset * 2
	stroke := max(1, cell.w / 16)
	raster.stroke_rect(
		target,
		raster.Rect{cell.x + inset, cell.y + inset, s - s / 4, s - s / 4},
		stroke,
		0xFFFF_FFFF,
	)
	raster.stroke_rect(
		target,
		raster.Rect{cell.x + inset + s / 4, cell.y + inset + s / 4, s - s / 4, s - s / 4},
		stroke,
		0xFFFF_FFFF,
	)
}

// Draws a down arrow over a short line for the save button.
@(private)
draw_icon_save :: proc(target: raster.Pixels, cell: raster.Rect) {
	stroke := max(1, cell.w / 16)
	cx := f32(cell.x) + f32(cell.w) / 2
	top := f32(cell.y) + f32(cell.w) / 4
	mid := f32(cell.y) + f32(cell.w) * 3 / 5
	stroke_line(target, {cx, top}, {cx, mid}, stroke, 0xFFFF_FFFF)
	stroke_line(target, {cx, mid}, {cx - 6, mid - 6}, stroke, 0xFFFF_FFFF)
	stroke_line(target, {cx, mid}, {cx + 6, mid - 6}, stroke, 0xFFFF_FFFF)
	bottom := f32(cell.y) + f32(cell.w) * 3 / 4
	stroke_line(target, {cx - 10, bottom}, {cx + 10, bottom}, stroke, 0xFFFF_FFFF)
}

// Reports whether p is inside r.
@(private)
point_in :: proc(r: raster.Rect, p: Point) -> bool {
	return p[0] >= f32(r.x) && p[0] < f32(r.x + r.w) && p[1] >= f32(r.y) && p[1] < f32(r.y + r.h)
}
