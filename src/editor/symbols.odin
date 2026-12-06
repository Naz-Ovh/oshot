package editor

import "../raster"

// SYMBOLS are the symbols the panel offers.
SYMBOLS :: [12]string {
	"✓",
	"✗",
	"★",
	"⚠",
	"❤",
	"➜",
	"❓",
	"❗",
	"👍",
	"👎",
	"🔥",
	"💡",
}

// Symbol_Picker tracks the open symbols panel and its buttons' runs.
Symbol_Picker :: struct {
	open:  bool,
	runs:  [12]Text_Run_Id, // runs holding each symbol glyph, or NO_RUN
	built: bool,
}

// Opens or closes the symbols panel; returns the dirty rect of the change.
toggle_symbols :: proc(s: ^State) -> raster.Rect {
	previous := symbol_panel_rect(s)
	s.symbol_picker.open = !s.symbol_picker.open
	if s.symbol_picker.open && !s.symbol_picker.built {
		s.symbol_picker.built = true
		symbols := SYMBOLS
		for i in 0 ..< 12 {
			s.symbol_picker.runs[i] = new_run(s, symbols[i], 18 * s.ui_scale, 0xFFFF_FFFF)
		}
	}
	return grow_ui(s, raster.rect_union(previous, symbol_panel_rect(s)))
}

// Returns the panel rect in capture pixels, or empty when closed.
symbol_panel_rect :: proc(s: ^State) -> raster.Rect {
	if !s.symbol_picker.open {
		return {}
	}
	tb := toolbar_rect(s)
	if raster.rect_empty(tb) {
		return {}
	}
	cell := i32(32 * s.ui_scale)
	gap := i32(6 * s.ui_scale)
	pad := i32(6 * s.ui_scale)
	width := 6 * cell + 5 * gap + 2 * pad
	height := 2 * cell + gap + 2 * pad
	x := tb.x + tb.w / 2 - width / 2
	gap_below := ui_size(6, s.ui_scale)
	y := tb.y - height - gap_below
	slice := screen_for(s, {f32(s.selection.x), f32(s.selection.y)})
	if y < slice.y {
		y = tb.y + tb.h + gap_below
	}
	x = clamp(x, slice.x, max(slice.x, slice.x + slice.w - width))
	y = clamp(y, slice.y, max(slice.y, slice.y + slice.h - height))
	return raster.Rect{x, y, width, height}
}

// Returns the symbol index under p, or -1.
symbol_hit :: proc(s: ^State, p: Point) -> int {
	r := symbol_panel_rect(s)
	if raster.rect_empty(r) || !point_in(r, p) {
		return -1
	}
	cell := i32(32 * s.ui_scale)
	gap := i32(6 * s.ui_scale)
	pad := i32(6 * s.ui_scale)
	for i in 0 ..< 12 {
		col := i32(i % 6)
		row := i32(i / 6)
		box := raster.Rect {
			r.x + pad + col * (cell + gap),
			r.y + pad + row * (cell + gap),
			cell,
			cell,
		}
		if point_in(box, p) {
			return i
		}
	}
	return -1
}

// Draws the symbols panel and its glyphs.
draw_symbols :: proc(s: ^State, target: raster.Pixels, origin: [2]i32) {
	r := symbol_panel_rect(s)
	if raster.rect_empty(r) {
		return
	}
	scale := s.ui_scale
	r0 := [4]f32{f32(r.x), f32(r.y), f32(r.x + r.w), f32(r.y + r.h)}
	raster.fill_round_rect(target, origin, r0, TOOLBAR_RADIUS * scale, TOOLBAR_BG)
	raster.stroke_round_rect(
		target,
		origin,
		r0,
		TOOLBAR_RADIUS * scale,
		f32(ui_size(1, s.ui_scale)),
		TOOLBAR_EDGE,
	)
	cell := i32(32 * s.ui_scale)
	gap := i32(6 * s.ui_scale)
	pad := i32(6 * s.ui_scale)
	for i in 0 ..< 12 {
		col := i32(i % 6)
		row := i32(i / 6)
		box := raster.Rect {
			r.x + pad + col * (cell + gap),
			r.y + pad + row * (cell + gap),
			cell,
			cell,
		}
		hovered := point_in(box, s.pointer)
		if hovered {
			b0 := [4]f32{f32(box.x), f32(box.y), f32(box.x + box.w), f32(box.y + box.h)}
			raster.fill_round_rect(target, origin, b0, 8 * scale, TOOLBAR_HOVER_BG)
		}
		if i == s.symbol_index {
			b0 := [4]f32{f32(box.x), f32(box.y), f32(box.x + box.w), f32(box.y + box.h)}
			raster.fill_round_rect(target, origin, b0, 8 * scale, TOOLBAR_ACTIVE_BG)
		}
		run := s.symbol_picker.runs[i]
		if int(u32(run)) < len(s.runs) && len(s.runs[int(u32(run))].bitmap.data) > 0 {
			bm := s.runs[int(u32(run))].bitmap
			x := box.x + (box.w - bm.width) / 2 - origin[0]
			y := box.y + (box.h - bm.height) / 2 - origin[1]
			raster.blit_over(target, x, y, bm)
		}
	}
}
