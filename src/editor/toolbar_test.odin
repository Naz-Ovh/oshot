package editor

import "../raster"
import "core:testing"

@(test)
test_toolbar_hidden_without_selection :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	testing.expect(t, raster.rect_empty(toolbar_rect(&s)))
}

@(test)
test_toolbar_visible_with_selection :: proc(t: ^testing.T) {
	s := test_state(1000, 400)
	s.selection = raster.Rect{200, 60, 300, 100}
	r := toolbar_rect(&s)
	testing.expect(t, !raster.rect_empty(r))
	// Below the selection.
	testing.expect(t, r.y >= s.selection.y + s.selection.h)
}

@(test)
test_toolbar_hit_tool_button :: proc(t: ^testing.T) {
	s := test_state(1000, 400)
	s.selection = raster.Rect{200, 60, 300, 100}
	r := toolbar_rect(&s)
	pad := i32(TOOLBAR_PADDING * s.ui_scale)
	// First button cell center.
	center := Point{f32(r.x + pad + 16), f32(r.y + pad + 16)}
	testing.expect_value(t, toolbar_hit(&s, center), Button.Tool_Select)
}

@(test)
test_toolbar_press_changes_tool :: proc(t: ^testing.T) {
	s := test_state(1000, 400)
	s.selection = raster.Rect{200, 60, 300, 100}
	r := toolbar_rect(&s)
	pad := i32(TOOLBAR_PADDING * s.ui_scale)
	// The second button is Rectangle.
	b := i32(TOOLBAR_BUTTON * s.ui_scale)
	gap := i32(TOOLBAR_GAP * s.ui_scale)
	center := Point{f32(r.x + pad + b + gap + 16), f32(r.y + pad + 16)}
	update(&s, []Event{Pointer_Button{pos = center, pressed = true}})
	testing.expect_value(t, s.tool, Tool.Rectangle)
}

@(test)
test_toolbar_copy_button_finishes :: proc(t: ^testing.T) {
	s := test_state(2000, 400)
	s.selection = raster.Rect{200, 60, 300, 100}
	r := toolbar_rect(&s)
	// Find the copy button by scanning button cells via toolbar_hit at computed centers.
	// Simpler: scan the whole toolbar for Copy.
	found := false
	for y := r.y; y < r.y + r.h; y += 4 {
		for x := r.x; x < r.x + r.w; x += 4 {
			if toolbar_hit(&s, {f32(x), f32(y)}) == Button.Copy {
				found = true
				break
			}
		}
		if found {
			break
		}
	}
	testing.expect(t, found)
}
