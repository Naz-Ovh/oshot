package editor

import "core:testing"

@(test)
test_badge_numbers_increment :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	s.tool = .Badge
	update(
		&s,
		[]Event {
			Pointer_Button{pos = {30, 30}, pressed = true},
			Pointer_Button{pos = {30, 30}, pressed = false},
		},
	)
	update(
		&s,
		[]Event {
			Pointer_Button{pos = {60, 30}, pressed = true},
			Pointer_Button{pos = {60, 30}, pressed = false},
		},
	)
	update(
		&s,
		[]Event {
			Pointer_Button{pos = {90, 30}, pressed = true},
			Pointer_Button{pos = {90, 30}, pressed = false},
		},
	)
	testing.expect_value(t, len(s.shapes), 3)
	for i in 0 ..< 3 {
		b, is_badge := s.shapes[i].kind.(Badge_Shape)
		testing.expect(t, is_badge)
		testing.expect_value(t, b.number, u32(i + 1))
	}
	// Undo the third; the next number is 3 again.
	undo(&s)
	testing.expect_value(t, next_badge_number(&s), u32(3))
}

@(test)
test_badge_number_color :: proc(t: ^testing.T) {
	// Light fills get a black number; dark fills get white.
	testing.expect_value(t, badge_number_color(0xFFFF_FFFF), u32(0xFF00_0000))
	testing.expect_value(t, badge_number_color(0xFFFD_D835), u32(0xFF00_0000))
	testing.expect_value(t, badge_number_color(0xFFE5_3935), u32(0xFFFF_FFFF))
	testing.expect_value(t, badge_number_color(0xFF00_0000), u32(0xFFFF_FFFF))
}

@(test)
test_badge_undo_redo :: proc(t: ^testing.T) {
	s := test_state(200, 200)
	s.tool = .Badge
	update(
		&s,
		[]Event {
			Pointer_Button{pos = {30, 30}, pressed = true},
			Pointer_Button{pos = {30, 30}, pressed = false},
		},
	)
	undo(&s)
	testing.expect(t, !s.shapes[0].alive)
	redo(&s)
	testing.expect(t, s.shapes[0].alive)
}
