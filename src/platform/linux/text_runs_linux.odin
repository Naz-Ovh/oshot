package platform_linux

import editor "../../editor"
import raster "../../raster"
import text "./text"
import "base:runtime"
import "core:fmt"
import "core:strings"

// Text_Engine wraps the lazily loaded font engine for the editor session.
Text_Engine :: struct {
	engine:   text.Engine,
	loaded:   bool,
	reported: bool, // first successful run logged once
}

// ensure loads the engine on first use.
ensure_text_engine :: proc(t: ^Text_Engine) -> text.Error {
	if t.loaded {
		return nil
	}
	if err := text.load(&t.engine); err != nil {
		return err
	}
	t.loaded = true
	return nil
}

// rasterize_run rasterizes one text request into a new premultiplied bitmap.
@(require_results)
rasterize_run :: proc(
	t: ^Text_Engine,
	req: editor.Text_Request,
	allocator: runtime.Allocator,
) -> (
	ready: editor.Text_Ready,
	err: text.Error,
) {
	if e := ensure_text_engine(t); e != nil {
		return {}, e
	}
	px := i32(req.size_px)
	if px <= 0 {
		px = 1
	}
	if e := text.set_pixel_size(&t.engine, px); e != nil {
		return {}, e
	}
	ascent, descent, line_height := text.metrics(&t.engine)
	_ = descent
	if line_height <= 0 {
		line_height = px
	}
	if ascent <= 0 {
		ascent = line_height
	}

	lines := strings.split(req.text, "\n", context.temp_allocator)
	width: i32 = 1
	if len(req.text) > 0 {
		widest: i32 = 0
		for line in lines {
			w, e := text.measure(&t.engine, line)
			if e != nil {
				return {}, e
			}
			widest = max(widest, w)
		}
		width = widest + 2
	}
	height := line_height * i32(max(1, len(lines)))

	data, alloc_err := make([]u32, int(width) * int(height), allocator)
	if alloc_err != nil {
		return {}, alloc_err
	}
	for &p in data {
		p = 0
	}
	bitmap := raster.Pixels {
		data   = data,
		width  = width,
		height = height,
		stride = width,
	}

	y: i32 = 0
	for line in lines {
		baseline := y + ascent
		if _, e := text.draw_line(&t.engine, bitmap, 0, baseline, line, req.color); e != nil {
			delete(data, allocator)
			return {}, e
		}
		y += line_height
	}

	return editor.Text_Ready {
			run = req.run,
			version = req.version,
			bitmap = bitmap,
			baseline = ascent,
		},
		nil
}

// unload releases the text engine's libraries and caches.
text_engine_unload :: proc(t: ^Text_Engine) {
	if t.loaded {
		text.unload(&t.engine)
		t.loaded = false
	}
}

// apply_text_requests rasterizes every request and feeds answers back, batching by 32.
apply_text_requests :: proc(
	state: ^editor.State,
	te: ^Text_Engine,
	requests: []editor.Text_Request,
	screens: []Screen,
) {
	pending := requests
	for len(pending) > 0 {
		ready: [editor.MAX_TEXT_REQUESTS]editor.Text_Ready
		evs: [editor.MAX_TEXT_REQUESTS]editor.Event
		count := 0
		for req in pending {
			if count >= editor.MAX_TEXT_REQUESTS {
				break
			}
			r, err := rasterize_run(te, req, state.bitmap_allocator)
			if err != nil {
				fmt.eprintf("oshot: edit: text: %v\n", err)
				continue
			}
			if !te.reported {
				te.reported = true
				fmt.eprintf(
					"oshot: edit: text: %.0fpx -> %dx%d\n",
					req.size_px,
					r.bitmap.width,
					r.bitmap.height,
				)
			}
			ready[count] = r
			evs[count] = r
			count += 1
		}
		if count == 0 {
			return
		}
		result := editor.update(state, evs[:count])
		if !raster.rect_empty(result.dirty) {
			queue_damage(screens, result.dirty)
		}
		pending = result.text_requests
	}
}
