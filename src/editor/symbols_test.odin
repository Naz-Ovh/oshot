package editor

import "../raster"
import "core:testing"

@(test)
test_symbols_panel_toggle :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	s.selection = raster.Rect{0, 0, 200, 200}
	testing.expect(t, !s.symbol_picker.open)
	toggle_symbols(&s)
	testing.expect(t, s.symbol_picker.open)
	testing.expect(t, !raster.rect_empty(symbol_panel_rect(&s)))
	toggle_symbols(&s)
	testing.expect(t, !s.symbol_picker.open)
}

@(test)
test_symbol_hit_indexes :: proc(t: ^testing.T) {
	s := test_state(400, 300)
	s.selection = raster.Rect{0, 0, 400, 300}
	toggle_symbols(&s)
	panel := symbol_panel_rect(&s)
	cell := i32(32 * s.ui_scale)
	gap := i32(6 * s.ui_scale)
	pad := i32(6 * s.ui_scale)
	// Center of the first cell.
	p := Point{f32(panel.x + pad + cell / 2), f32(panel.y + pad + cell / 2)}
	testing.expect_value(t, symbol_hit(&s, p), 0)
	// Center of the seventh cell (second row, first column).
	p7 := Point{f32(panel.x + pad + cell / 2), f32(panel.y + pad + cell + gap + cell / 2)}
	testing.expect_value(t, symbol_hit(&s, p7), 6)
}

@(test)
test_symbol_places_text :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	s.selection = raster.Rect{0, 0, 200, 200}
	toggle_symbols(&s)
	panel := symbol_panel_rect(&s)
	cell := i32(32 * s.ui_scale)
	pad := i32(6 * s.ui_scale)
	p := Point{f32(panel.x + pad + cell / 2), f32(panel.y + pad + cell / 2)}
	// Click the first symbol selects it and closes the panel.
	update(
		&s,
		[]Event{Pointer_Button{pos = p, pressed = true}, Pointer_Button{pos = p, pressed = false}},
	)
	testing.expect_value(t, s.symbol_index, 0)
	testing.expect(t, !s.symbol_picker.open)
	// The next click on the image places it.
	update(
		&s,
		[]Event {
			Pointer_Button{pos = {100, 100}, pressed = true},
			Pointer_Button{pos = {100, 100}, pressed = false},
		},
	)
	testing.expect_value(t, len(s.shapes), 1)
	ts, is_text := s.shapes[0].kind.(Text_Shape)
	testing.expect(t, is_text)
	testing.expect_value(t, run_text(&s, s.runs[int(u32(ts.run))]), SYMBOLS[0])
}

@(test)
test_symbol_panel_stays_in_screen :: proc(t: ^testing.T) {
	s := test_state(400, 300)
	s.selection = raster.Rect{0, 0, 400, 100}
	toggle_symbols(&s)
	panel := symbol_panel_rect(&s)
	testing.expect(t, panel.x >= 0 && panel.y >= 0)
	testing.expect(t, panel.x + panel.w <= 400 && panel.y + panel.h <= 300)
}
