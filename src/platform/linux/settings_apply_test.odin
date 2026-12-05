package platform_linux

import editor "../../editor"
import "../../settings"
import "core:testing"

@(test)
test_parse_hex_color :: proc(t: ^testing.T) {
	color, ok := parse_hex_color("#E53935")
	testing.expect(t, ok)
	testing.expect_value(t, color, u32(0xFFE53935))

	lower, ok2 := parse_hex_color("#00ff7f")
	testing.expect(t, ok2)
	testing.expect_value(t, lower, u32(0xFF00FF7F))

	_, bad1 := parse_hex_color("E53935")
	testing.expect(t, !bad1)
	_, bad2 := parse_hex_color("#E5393")
	testing.expect(t, !bad2)
	_, bad3 := parse_hex_color("#E5393G")
	testing.expect(t, !bad3)
}

@(test)
test_tool_from_name :: proc(t: ^testing.T) {
	testing.expect_value(t, tool_from_name("select"), editor.Tool.Select)
	testing.expect_value(t, tool_from_name("rectangle"), editor.Tool.Rectangle)
	testing.expect_value(t, tool_from_name("text"), editor.Tool.Text)
	testing.expect_value(t, tool_from_name("pixelate"), editor.Tool.Pixelate)
	testing.expect_value(t, tool_from_name("nope"), editor.Tool.Select)
}

@(test)
test_apply_settings_to_state :: proc(t: ^testing.T) {
	state: editor.State
	state.ui_scale = 2
	cfg := settings.Settings {
		color = "#00ff00",
		width = 10,
		tool  = "blur",
	}
	apply_settings(&state, cfg)
	testing.expect_value(t, state.style.color, u32(0xFF00FF00))
	testing.expect_value(t, state.style.width, f32(20))
	testing.expect_value(t, state.tool, editor.Tool.Blur)
}
