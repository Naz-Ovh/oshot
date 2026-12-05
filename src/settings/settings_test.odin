package settings

import "core:mem"
import "core:strings"
import "core:testing"

// Leak_Check runs a test under mem.Tracking_Allocator and asserts a clean result.
Leak_Check :: struct {
	track: mem.Tracking_Allocator,
}

// Starts tracking allocations through the context allocator.
leak_check_begin :: proc(lc: ^Leak_Check) {
	mem.tracking_allocator_init(&lc.track, context.allocator)
	context.allocator = mem.tracking_allocator(&lc.track)
}

// Asserts nothing leaked or was freed twice, then stops tracking.
leak_check_end :: proc(t: ^testing.T, lc: ^Leak_Check) {
	testing.expect_value(t, len(lc.track.allocation_map), 0)
	testing.expect_value(t, len(lc.track.bad_free_array), 0)
	mem.tracking_allocator_destroy(&lc.track)
}

@(test)
test_parse_empty_gives_defaults :: proc(t: ^testing.T) {
	lc: Leak_Check
	leak_check_begin(&lc)
	defer leak_check_end(t, &lc)

	s, line, err := parse("")
	defer destroy(&s)

	testing.expect(t, err == nil)
	testing.expect_value(t, line, 0)
	testing.expect_value(t, s.hotkey, DEFAULT_HOTKEY)
}

@(test)
test_parse_comments_and_blank_lines :: proc(t: ^testing.T) {
	lc: Leak_Check
	leak_check_begin(&lc)
	defer leak_check_end(t, &lc)

	text := "# a comment\n\n   \n\t\n# another\nhotkey = <Super>a\n"
	s, line, err := parse(text)
	defer destroy(&s)

	testing.expect(t, err == nil)
	testing.expect_value(t, line, 0)
	testing.expect_value(t, s.hotkey, "<Super>a")
}

@(test)
test_parse_crlf :: proc(t: ^testing.T) {
	lc: Leak_Check
	leak_check_begin(&lc)
	defer leak_check_end(t, &lc)

	s, line, err := parse("# c\r\nhotkey = <Super>b\r\n")
	defer destroy(&s)

	testing.expect(t, err == nil)
	testing.expect_value(t, line, 0)
	testing.expect_value(t, s.hotkey, "<Super>b")
}

@(test)
test_parse_spaces_around_equals :: proc(t: ^testing.T) {
	lc: Leak_Check
	leak_check_begin(&lc)
	defer leak_check_end(t, &lc)

	s, line, err := parse("hotkey \t = \t <Super>c  \n")
	defer destroy(&s)

	testing.expect(t, err == nil)
	testing.expect_value(t, line, 0)
	testing.expect_value(t, s.hotkey, "<Super>c")
}

@(test)
test_parse_value_containing_equals :: proc(t: ^testing.T) {
	lc: Leak_Check
	leak_check_begin(&lc)
	defer leak_check_end(t, &lc)

	s, line, err := parse("hotkey = a=b")
	defer destroy(&s)

	testing.expect(t, err == nil)
	testing.expect_value(t, line, 0)
	testing.expect_value(t, s.hotkey, "a=b")
}

@(test)
test_parse_duplicate_key_last_wins :: proc(t: ^testing.T) {
	lc: Leak_Check
	leak_check_begin(&lc)
	defer leak_check_end(t, &lc)

	s, line, err := parse("hotkey = <Super>x\nhotkey = <Super>y\n")
	defer destroy(&s)

	testing.expect(t, err == nil)
	testing.expect_value(t, line, 0)
	testing.expect_value(t, s.hotkey, "<Super>y")
}

@(test)
test_parse_unknown_key_ignored :: proc(t: ^testing.T) {
	lc: Leak_Check
	leak_check_begin(&lc)
	defer leak_check_end(t, &lc)

	s, line, err := parse("future = whatever\nhotkey = <Super>z\n")
	defer destroy(&s)

	testing.expect(t, err == nil)
	testing.expect_value(t, line, 0)
	testing.expect_value(t, s.hotkey, "<Super>z")
}

@(test)
test_parse_missing_equals :: proc(t: ^testing.T) {
	lc: Leak_Check
	leak_check_begin(&lc)
	defer leak_check_end(t, &lc)

	s, line, err := parse("hotkey = <Super>a\nbroken line\n")
	defer destroy(&s)

	testing.expect(t, err == Settings_Error.Missing_Equals)
	testing.expect_value(t, line, 2)
	testing.expect_value(t, s.hotkey, "")
}

@(test)
test_parse_bad_hotkey :: proc(t: ^testing.T) {
	long_hotkey := strings.repeat("a", 65, context.temp_allocator) or_else ""
	long_text := strings.concatenate({"hotkey = ", long_hotkey}, context.temp_allocator) or_else ""

	cases := []struct {
		name: string,
		text: string,
	} {
		{"empty", "hotkey = \n"},
		{"too long", long_text},
		{"space inside", "hotkey = <Super> a\n"},
		{"non ascii", "hotkey = <Super>é\n"},
	}
	for c in cases {
		lc: Leak_Check
		leak_check_begin(&lc)

		s, line, err := parse(c.text)
		defer destroy(&s)

		testing.expectf(t, err == Settings_Error.Bad_Hotkey, "%s: expected Bad_Hotkey", c.name)
		testing.expect_value(t, line, 1)
		leak_check_end(t, &lc)
	}
}

@(test)
test_parse_not_utf8 :: proc(t: ^testing.T) {
	lc: Leak_Check
	leak_check_begin(&lc)
	defer leak_check_end(t, &lc)

	s, line, err := parse("hotkey = \xff\xfe\n")
	defer destroy(&s)

	testing.expect(t, err == Settings_Error.Not_Utf8)
	testing.expect_value(t, line, 0)
}

@(test)
test_format_parse_round_trip :: proc(t: ^testing.T) {
	lc: Leak_Check
	leak_check_begin(&lc)
	defer leak_check_end(t, &lc)

	original, load_line, load_err := parse("hotkey = <Super>q\n")
	defer destroy(&original)
	testing.expect(t, load_err == nil)
	testing.expect_value(t, load_line, 0)

	text, format_err := format(original)
	defer delete(text)
	testing.expect(t, format_err == nil)

	round_tripped, rt_line, rt_err := parse(text)
	defer destroy(&round_tripped)
	testing.expect(t, rt_err == nil)
	testing.expect_value(t, rt_line, 0)
	testing.expect_value(t, round_tripped.hotkey, original.hotkey)
}

@(test)
test_format_exact_output :: proc(t: ^testing.T) {
	lc: Leak_Check
	leak_check_begin(&lc)
	defer leak_check_end(t, &lc)

	s, d_err := defaults()
	defer destroy(&s)
	testing.expect(t, d_err == nil)

	text, err := format(s)
	defer delete(text)
	testing.expect(t, err == nil)
	expected := "# Oshot settings. One \"key = value\" per line.\n\n# Global shortcut that starts a screenshot, as a GTK accelerator.\nhotkey = <Shift><Super>s\n\n# Folder for saved screenshots. Empty means ~/Pictures/Screenshots.\nsave_dir = \n\n# Annotation color as #RRGGBB.\ncolor = #E53935\n\n# Annotation stroke width in logical pixels: 2, 4, 6, 10 or 16.\nwidth = 4\n\n# Tool selected when the editor opens.\ntool = select\n"
	testing.expect_value(t, text, expected)
}

@(test)
test_parse_save_dir :: proc(t: ^testing.T) {
	lc: Leak_Check
	leak_check_begin(&lc)
	defer leak_check_end(t, &lc)

	s, line, err := parse("save_dir = /home/user/Pictures\n")
	defer destroy(&s)
	testing.expect(t, err == nil)
	testing.expect_value(t, line, 0)
	testing.expect_value(t, s.save_dir, "/home/user/Pictures")
}

@(test)
test_parse_save_dir_relative_rejected :: proc(t: ^testing.T) {
	lc: Leak_Check
	leak_check_begin(&lc)
	defer leak_check_end(t, &lc)

	s, line, err := parse("save_dir = relative/path\n")
	defer destroy(&s)
	testing.expect(t, err == Settings_Error.Bad_Save_Dir)
	testing.expect_value(t, line, 1)
	testing.expect_value(t, s.save_dir, "")
}

@(test)
test_save_dir_round_trip :: proc(t: ^testing.T) {
	lc: Leak_Check
	leak_check_begin(&lc)
	defer leak_check_end(t, &lc)

	original, _, load_err := parse("save_dir = /tmp/shots\n")
	defer destroy(&original)
	testing.expect(t, load_err == nil)

	text, format_err := format(original)
	defer delete(text)
	testing.expect(t, format_err == nil)

	round_tripped, _, rt_err := parse(text)
	defer destroy(&round_tripped)
	testing.expect(t, rt_err == nil)
	testing.expect_value(t, round_tripped.save_dir, "/tmp/shots")
}

@(test)
test_error_paths_leak_nothing :: proc(t: ^testing.T) {
	texts := []string{"hotkey = <Super>a\nbroken\n", "hotkey = \n", "hotkey = \xff\xfe\n"}
	for text in texts {
		lc: Leak_Check
		leak_check_begin(&lc)

		s, _, err := parse(text)
		destroy(&s)
		testing.expect(t, err != nil)

		leak_check_end(t, &lc)
	}
}

@(test)
test_parse_color_width_tool :: proc(t: ^testing.T) {
	lc: Leak_Check
	leak_check_begin(&lc)
	defer leak_check_end(t, &lc)

	s, line, err := parse("color = #00ff7F\nwidth = 10\ntool = text\n")
	defer destroy(&s)
	testing.expect(t, err == nil)
	testing.expect_value(t, line, 0)
	testing.expect_value(t, s.color, "#00ff7F")
	testing.expect_value(t, s.width, 10)
	testing.expect_value(t, s.tool, "text")
}

@(test)
test_parse_new_key_defaults :: proc(t: ^testing.T) {
	lc: Leak_Check
	leak_check_begin(&lc)
	defer leak_check_end(t, &lc)

	s, _, err := parse("")
	defer destroy(&s)
	testing.expect(t, err == nil)
	testing.expect_value(t, s.color, DEFAULT_COLOR)
	testing.expect_value(t, s.width, DEFAULT_WIDTH)
	testing.expect_value(t, s.tool, DEFAULT_TOOL)
}

@(test)
test_parse_invalid_new_values :: proc(t: ^testing.T) {
	cases := []struct {
		text: string,
		want: Settings_Error,
	} {
		{"color = #12345\n", .Bad_Color},
		{"color = #1234567\n", .Bad_Color},
		{"color = 1234567\n", .Bad_Color},
		{"color = #12345g\n", .Bad_Color},
		{"width = 3\n", .Bad_Width},
		{"width = abc\n", .Bad_Width},
		{"width = \n", .Bad_Width},
		{"tool = spray\n", .Bad_Tool},
	}
	for c in cases {
		lc: Leak_Check
		leak_check_begin(&lc)
		s, line, err := parse(c.text)
		destroy(&s)
		testing.expectf(t, err == c.want, "%q: err=%v want=%v", c.text, err, c.want)
		testing.expect_value(t, line, 1)
		leak_check_end(t, &lc)
	}
}

@(test)
test_set_validates_and_applies :: proc(t: ^testing.T) {
	lc: Leak_Check
	leak_check_begin(&lc)
	defer leak_check_end(t, &lc)

	s, _ := defaults()
	defer destroy(&s)

	testing.expect(t, set(&s, "width", "16") == nil)
	testing.expect_value(t, s.width, 16)
	testing.expect(t, set(&s, "color", "#abcdef") == nil)
	testing.expect_value(t, s.color, "#abcdef")
	testing.expect(t, set(&s, "tool", "pixelate") == nil)
	testing.expect_value(t, s.tool, "pixelate")
	testing.expect(t, set(&s, "hotkey", "<Super>p") == nil)
	testing.expect_value(t, s.hotkey, "<Super>p")
	testing.expect(t, set(&s, "save_dir", "/tmp/x") == nil)
	testing.expect_value(t, s.save_dir, "/tmp/x")

	testing.expect(t, set(&s, "width", "7") == Settings_Error.Bad_Width)
	testing.expect(t, set(&s, "color", "red") == Settings_Error.Bad_Color)
	testing.expect(t, set(&s, "tool", "nope") == Settings_Error.Bad_Tool)
	testing.expect(t, set(&s, "nope", "x") == Settings_Error.Unknown_Key)
}

@(test)
test_all_keys_round_trip :: proc(t: ^testing.T) {
	lc: Leak_Check
	leak_check_begin(&lc)
	defer leak_check_end(t, &lc)

	original, _ := defaults()
	defer destroy(&original)
	original.width = 6
	text, format_err := format(original)
	defer delete(text)
	testing.expect(t, format_err == nil)

	round_tripped, _, rt_err := parse(text)
	defer destroy(&round_tripped)
	testing.expect(t, rt_err == nil)
	testing.expect_value(t, round_tripped.hotkey, original.hotkey)
	testing.expect_value(t, round_tripped.color, original.color)
	testing.expect_value(t, round_tripped.width, original.width)
	testing.expect_value(t, round_tripped.tool, original.tool)
}
