package platform_linux

import editor "../../editor"
import "core:testing"

@(test)
test_rasterize_run_draws_text :: proc(t: ^testing.T) {
	te: Text_Engine
	defer text_engine_unload(&te)
	for size in ([]f32{18, 36, 64, 96}) {
		ready, err := rasterize_run(
			&te,
			editor.Text_Request {
				run = editor.Text_Run_Id(0),
				version = 1,
				text = "Hi",
				size_px = size,
				color = 0xFFFF_FFFF,
			},
			context.allocator,
		)
		if err != nil {
			testing.fail_now(t)
		}
		defer delete(ready.bitmap.data, context.allocator)
		testing.expect(t, ready.bitmap.width > 0)
		testing.expect(t, ready.bitmap.height > 0)
		testing.expect(t, ready.baseline > 0)
		painted := false
		for p in ready.bitmap.data {
			if p != 0 {
				painted = true
				break
			}
		}
		testing.expect(t, painted)
	}
}

@(test)
test_rasterize_empty_text :: proc(t: ^testing.T) {
	te: Text_Engine
	defer text_engine_unload(&te)
	ready, err := rasterize_run(
		&te,
		editor.Text_Request {
			run = editor.Text_Run_Id(0),
			version = 1,
			text = "",
			size_px = 18,
			color = 0xFFFF_FFFF,
		},
		context.allocator,
	)
	if err != nil {
		testing.fail_now(t)
	}
	defer delete(ready.bitmap.data, context.allocator)
	testing.expect_value(t, ready.bitmap.width, i32(1))
	testing.expect(t, ready.bitmap.height > 0)
}
