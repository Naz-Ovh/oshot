package platform_linux

import editor "../../editor"
import raster "../../raster"
import "core:testing"

@(test)
test_editor_text_flow_draws :: proc(t: ^testing.T) {
	data, _ := make([]u32, 64 * 64, context.temp_allocator)
	for &p in data {
		p = 0xFF00_0000
	}
	img := raster.Pixels {
		data   = data,
		width  = 64,
		height = 64,
		stride = 64,
	}
	state: editor.State
	err := editor.init(
		&state,
		img,
		[]raster.Rect{{0, 0, 64, 64}},
		1,
		context.temp_allocator,
		context.temp_allocator,
	)
	testing.expect(t, err == nil)

	te: Text_Engine
	defer text_engine_unload(&te)
	state.tool = .Text

	// Start typing at (10, 10).
	press := editor.Event(editor.Pointer_Button{pos = {10, 10}, pressed = true})
	r1 := editor.update(&state, []editor.Event{press})
	apply_text_requests(&state, &te, r1.text_requests, nil)

	// Type "A".
	key := editor.Event(editor.Key_Press{key = .Char, char = 'a', text = 'A'})
	r2 := editor.update(&state, []editor.Event{key})
	testing.expect(t, len(r2.text_requests) > 0)
	apply_text_requests(&state, &te, r2.text_requests, nil)

	testing.expect_value(t, len(state.shapes), 1)
	ts, _ := state.shapes[0].kind.(editor.Text_Shape)
	run := &state.runs[int(u32(ts.run))]
	testing.expect(t, len(run.bitmap.data) > 0)

	// The glyph must be in the layer, not just in its own bitmap. A glyph's
	// first row is empty, so a row-stride bug in the blit leaves this at 0.
	bx := i32(ts.pos[0])
	by := i32(ts.pos[1])
	layer_pixels := 0
	for y in by ..< by + run.bitmap.height {
		for x in bx ..< bx + run.bitmap.width {
			if state.layer.data[y * 64 + x] != 0 {
				layer_pixels += 1
			}
		}
	}
	testing.expectf(t, layer_pixels > 10, "layer glyph pixels=%d", layer_pixels)

	target_data, _ := make([]u32, 64 * 64, context.temp_allocator)
	target := raster.Pixels {
		data   = target_data,
		width  = 64,
		height = 64,
		stride = 64,
	}
	editor.render(&state, target, {0, 0}, {0, 0, 64, 64})
	painted := false
	for y in 0 ..< 40 {
		for x in 0 ..< 40 {
			if target.data[y * 64 + x] != 0xFF00_0000 {
				painted = true
			}
		}
	}
	testing.expect(t, painted)
}
