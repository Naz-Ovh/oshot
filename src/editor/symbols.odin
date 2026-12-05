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

// Closes the panel without cancelling the editor.
close_symbols :: proc(s: ^State) {
	s.symbol_picker.open = false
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
	local := raster.Rect{r.x - origin[0], r.y - origin[1], r.w, r.h}
	raster.fill_rect(target, local, 0xF020_2124)
	cell := i32(32 * s.ui_scale)
	gap := i32(6 * s.ui_scale)
	pad := i32(6 * s.ui_scale)
	for i in 0 ..< 12 {
		col := i32(i % 6)
		row := i32(i / 6)
		box := raster.Rect {
			local.x + pad + col * (cell + gap),
			local.y + pad + row * (cell + gap),
			cell,
			cell,
		}
		if i == s.symbol_index {
			raster.stroke_rect(target, box, max(2, i32(2 * s.ui_scale)), 0xFFFF_FFFF)
		}
		run := s.symbol_picker.runs[i]
		if int(u32(run)) < len(s.runs) && len(s.runs[int(u32(run))].bitmap.data) > 0 {
			bm := s.runs[int(u32(run))].bitmap
			x := box.x + (box.w - bm.width) / 2
			y := box.y + (box.h - bm.height) / 2
			raster.blit_over(target, x, y, bm)
		}
	}
}
