package editor

import "../settings"

// Applies the settings color, width and starting tool to the editor state.
// The settings width seeds only the stroke tools (Rectangle, Ellipse, Line, Arrow, Pen).
apply_settings :: proc(state: ^State, cfg: settings.Settings) {
	if color, ok := parse_hex_color(cfg.color); ok {
		state.style.color = color
	}
	width := clamp(f32(cfg.width), SIZE_MIN[.Rect], SIZE_MAX[.Rect])
	state.sizes[.Rect] = width
	state.sizes[.Ellipse] = width
	state.sizes[.Line] = width
	state.sizes[.Arrow] = width
	state.sizes[.Pen] = width
	state.style.width = width * state.ui_scale
	state.tool = tool_from_name(cfg.tool)
}

// Converts "#RRGGBB" into an opaque 0xAARRGGBB color.
@(private)
parse_hex_color :: proc(value: string) -> (color: u32, ok: bool) {
	if len(value) != 7 || value[0] != '#' {
		return 0, false
	}
	digits: u32
	for i in 1 ..< 7 {
		nibble, nibble_ok := hex_digit(value[i])
		if !nibble_ok {
			return 0, false
		}
		digits = digits << 4 | u32(nibble)
	}
	return 0xFF00_0000 | digits, true
}

// Returns the value of one hexadecimal digit.
@(private)
hex_digit :: proc(c: u8) -> (u8, bool) {
	switch {
	case c >= '0' && c <= '9':
		return c - '0', true
	case c >= 'a' && c <= 'f':
		return c - 'a' + 10, true
	case c >= 'A' && c <= 'F':
		return c - 'A' + 10, true
	}
	return 0, false
}

// Maps a settings tool name to an editor tool; unknown names fall back to Select.
@(private)
tool_from_name :: proc(name: string) -> Tool {
	switch name {
	case "crop":
		return .Crop
	case "rectangle":
		return .Rectangle
	case "ellipse":
		return .Ellipse
	case "line":
		return .Line
	case "arrow":
		return .Arrow
	case "pen":
		return .Pen
	case "marker":
		return .Marker
	case "text":
		return .Text
	case "badge":
		return .Badge
	case "blur":
		return .Blur
	case "pixelate":
		return .Pixelate
	}
	return .Select
}
