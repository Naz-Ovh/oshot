package editor

import "../raster"
import "core:testing"

@(test)
test_toolbar_text_button_starts_typing :: proc(t: ^testing.T) {
	s := test_state(1920, 1080)
	s.selection = raster.Rect{100, 100, 800, 600}
	tb := toolbar_rect(&s)
	testing.expect(t, !raster.rect_empty(tb))
	// Find a point that hits the Text tool button.
	hit: Point
	found := false
	for y := tb.y; y < tb.y + tb.h && !found; y += 2 {
		for x := tb.x; x < tb.x + tb.w; x += 2 {
			if toolbar_hit(&s, {f32(x), f32(y)}) == Button.Text {
				hit = {f32(x), f32(y)}
				found = true
				break
			}
		}
	}
	testing.expect(t, found)
	update(&s, []Event{Pointer_Button{pos = hit, pressed = true}})
	update(&s, []Event{Pointer_Button{pos = hit, pressed = false}})
	testing.expect_value(t, s.tool, Tool.Text)
	// Click the image and type.
	update(&s, []Event{Pointer_Button{pos = {300, 300}, pressed = true}})
	testing.expect(t, s.typed.active)
	update(&s, []Event{Key_Press{key = .Char, char = 'a', text = 'A'}})
	testing.expect_value(t, len(s.shapes), 1)
	ts, _ := s.shapes[0].kind.(Text_Shape)
	testing.expect_value(t, run_text(&s, s.runs[int(u32(ts.run))]), "A")
}

@(test)
test_text_ready_draws_into_target :: proc(t: ^testing.T) {
	s := test_state(64, 64)
	for &p in s.image.data {
		p = 0xFF00_0000
	}
	s.tool = .Text
	update(&s, []Event{Pointer_Button{pos = {10, 10}, pressed = true}})
	update(&s, []Event{Key_Press{key = .Char, char = 'a', text = 'A'}})
	testing.expect_value(t, len(s.shapes), 1)
	ts, _ := s.shapes[0].kind.(Text_Shape)
	run := &s.runs[int(u32(ts.run))]
	testing.expect_value(t, run_text(&s, run^), "A")

	// Feed a white 16x16 bitmap as if the backend rasterized the run.
	data, _ := make([]u32, 16 * 16, context.temp_allocator)
	for &p in data {
		p = 0xFFFF_FFFF
	}
	bitmap := raster.Pixels {
		data   = data,
		width  = 16,
		height = 16,
		stride = 16,
	}
	update(
		&s,
		[]Event{Text_Ready{run = ts.run, version = run.version, bitmap = bitmap, baseline = 12}},
	)

	target_data, _ := make([]u32, 64 * 64, context.temp_allocator)
	target := raster.Pixels {
		data   = target_data,
		width  = 64,
		height = 64,
		stride = 64,
	}
	render(&s, target, {0, 0}, {0, 0, 64, 64})
	// The text area must not stay background black.
	painted := false
	for y in 12 ..< 26 {
		for x in 10 ..< 26 {
			if target.data[y * 64 + x] != 0xFF00_0000 {
				painted = true
			}
		}
	}
	testing.expect(t, painted)
}


@(test)
test_caret_moves_by_rune :: proc(t: ^testing.T) {
	text := "aβc" // a(1) β(2) c(1)
	testing.expect_value(t, caret_right(text, 0), 1)
	testing.expect_value(t, caret_right(text, 1), 3)
	testing.expect_value(t, caret_right(text, 3), 4)
	testing.expect_value(t, caret_right(text, 4), 4)
	testing.expect_value(t, caret_left(text, 4), 3)
	testing.expect_value(t, caret_left(text, 3), 1)
	testing.expect_value(t, caret_left(text, 1), 0)
	testing.expect_value(t, caret_left(text, 0), 0)
}

@(test)
test_insert_and_delete_runes :: proc(t: ^testing.T) {
	out, caret := insert_rune("aβc", 3, 'X')
	testing.expect_value(t, out, "aβXc")
	testing.expect_value(t, caret, 4)

	back, c2 := delete_back("aβc", 3)
	testing.expect_value(t, back, "ac")
	testing.expect_value(t, c2, 1)

	fwd, c3 := delete_forward("aβc", 1)
	testing.expect_value(t, fwd, "ac")
	testing.expect_value(t, c3, 1)
}

@(test)
test_int_text :: proc(t: ^testing.T) {
	testing.expect_value(t, int_text(0), "0")
	testing.expect_value(t, int_text(7), "7")
	testing.expect_value(t, int_text(1280), "1280")
}

@(test)
test_text_size_for_width :: proc(t: ^testing.T) {
	s := test_state(100, 100)
	// The text kind now stores its own size directly; the settings width seeds only strokes.
	s.sizes[.Text] = 30
	new_text_at(&s, {10, 10})
	ts := s.shapes[0].kind.(Text_Shape)
	testing.expect_value(t, s.runs[int(u32(ts.run))].size_px, 30 * s.ui_scale)
}

@(test)
test_run_request_and_answer :: proc(t: ^testing.T) {
	s := test_state(100, 100)
	run := new_run(&s, "hi", 18, 0xFFFF_FFFF)
	requests := collect_requests(&s)
	testing.expect_value(t, len(requests), 1)
	testing.expect_value(t, requests[0].run, run)
	testing.expect_value(t, requests[0].text, "hi")
	first_version := requests[0].version
	// A collected run is not requested again until it changes.
	testing.expect_value(t, len(collect_requests(&s)), 0)

	// Changing the text re-requests it with a new version.
	set_run_text(&s, run, "bye")
	requests2 := collect_requests(&s)
	testing.expect_value(t, len(requests2), 1)
	testing.expect(t, requests2[0].version > first_version)
	testing.expect_value(t, run_text(&s, s.runs[0]), "bye")
}

@(test)
test_typing_session :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	s.tool = .Text
	update(&s, []Event{Pointer_Button{pos = {20, 20}, pressed = true}})
	testing.expect(t, s.typed.active)
	update(&s, []Event{Key_Press{key = .Char, char = 'h', text = 'H'}})
	update(&s, []Event{Key_Press{key = .Char, char = 'i', text = 'i'}})
	testing.expect_value(t, len(s.shapes), 1)
	ts, is_text := s.shapes[0].kind.(Text_Shape)
	testing.expect(t, is_text)
	testing.expect_value(t, run_text(&s, s.runs[int(u32(ts.run))]), "Hi")

	// Escape ends typing without cancelling the editor.
	r := update(&s, []Event{Key_Press{key = .Escape}})
	testing.expect_value(t, r.finish, Finish.None)
	testing.expect(t, !s.typed.active)

	// Undo removes a newly typed text shape.
	undo(&s)
	testing.expect(t, !s.shapes[0].alive)
}

@(test)
test_shift_enter_inserts_newline :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	s.tool = .Text
	update(&s, []Event{Pointer_Button{pos = {20, 20}, pressed = true}})
	update(&s, []Event{Key_Press{key = .Char, char = 'a', text = 'a'}})
	update(&s, []Event{Key_Press{key = .Enter, shift = true}})
	update(&s, []Event{Key_Press{key = .Char, char = 'b', text = 'b'}})
	ts, _ := s.shapes[0].kind.(Text_Shape)
	testing.expect_value(t, run_text(&s, s.runs[int(u32(ts.run))]), "a\nb")
}

@(test)
test_delete_word_back :: proc(t: ^testing.T) {
	text := "hello brave world"
	out, caret := delete_word_back(text, len(text))
	testing.expect_value(t, out, "hello brave ")
	testing.expect_value(t, caret, len("hello brave "))

	out2, caret2 := delete_word_back("hello brave   ", len("hello brave   "))
	testing.expect_value(t, out2, "hello ")
	testing.expect_value(t, caret2, len("hello "))

	out3, caret3 := delete_word_back("abc", 0)
	testing.expect_value(t, out3, "abc")
	testing.expect_value(t, caret3, 0)
}

@(test)
test_ctrl_backspace_deletes_word :: proc(t: ^testing.T) {
	s := test_state(300, 200)
	s.tool = .Text
	update(&s, []Event{Pointer_Button{pos = {20, 20}, pressed = true}})
	for ch in "hello brave world" {
		update(&s, []Event{Key_Press{key = .Char, char = ch, text = ch}})
	}
	update(&s, []Event{Key_Press{key = .Backspace, ctrl = true}})
	ts, _ := s.shapes[0].kind.(Text_Shape)
	testing.expect_value(t, run_text(&s, s.runs[int(u32(ts.run))]), "hello brave ")
}

@(test)
test_enter_semantics :: proc(t: ^testing.T) {
	s := test_state(300, 200)
	s.tool = .Text
	update(&s, []Event{Pointer_Button{pos = {20, 20}, pressed = true}})
	update(&s, []Event{Key_Press{key = .Char, char = 'a', text = 'a'}})
	update(&s, []Event{Key_Press{key = .Enter, shift = true}})
	testing.expect(t, s.typed.active)
	update(&s, []Event{Key_Press{key = .Char, char = 'b', text = 'b'}})
	ts, _ := s.shapes[0].kind.(Text_Shape)
	testing.expect_value(t, run_text(&s, s.runs[int(u32(ts.run))]), "a\nb")
	update(&s, []Event{Key_Press{key = .Enter}})
	testing.expect(t, !s.typed.active)
}

@(test)
test_caret_clamps_out_of_range :: proc(t: ^testing.T) {
	testing.expect_value(t, caret_left("abc", 99), 2)
	testing.expect_value(t, caret_right("abc", -1), 1)
}

@(test)
test_typing_reuses_caret_run :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	new_text_at(&s, {20, 20})
	first := s.caret_run
	end_typing(&s)
	new_text_at(&s, {40, 40})
	testing.expect_value(t, s.caret_run, first)
	testing.expect_value(t, s.typed.caret_run, first)
}

@(test)
test_text_ready_redraws_old_and_new_bounds :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	new_text_at(&s, {20, 20})
	ts := s.shapes[0].kind.(Text_Shape)
	version := s.runs[int(u32(ts.run))].version
	old_data, _ := make([]u32, 80 * 10, context.temp_allocator)
	new_data, _ := make([]u32, 10 * 10, context.temp_allocator)
	update(
		&s,
		[]Event {
			Text_Ready {
				run = ts.run,
				version = version,
				bitmap = raster.Pixels{old_data, 80, 10, 80},
			},
		},
	)
	result := update(
		&s,
		[]Event {
			Text_Ready {
				run = ts.run,
				version = version,
				bitmap = raster.Pixels{new_data, 10, 10, 10},
			},
		},
	)
	testing.expect(t, result.dirty.x + result.dirty.w >= 100)
}
