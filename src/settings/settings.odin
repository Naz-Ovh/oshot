package settings

import "base:runtime"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:unicode/utf8"

// Settings holds every user setting with its value or default.
Settings :: struct {
	hotkey:   string, // Owned by the allocator passed to parse or load.
	save_dir: string, // Owned; empty means the platform default.
	color:    string, // Owned; "#RRGGBB".
	width:    int, // One of WIDTHS.
	tool:     string, // Owned; one of TOOL_NAMES.
}

// Settings_Error names the ways parsing or setting a value can fail.
Settings_Error :: enum u8 {
	None,
	Missing_Equals,
	Bad_Hotkey,
	Bad_Save_Dir,
	Bad_Color,
	Bad_Width,
	Bad_Tool,
	Unknown_Key,
	Not_Utf8,
}

// Error carries a settings failure, a file failure or an allocation failure.
Error :: union #shared_nil {
	Settings_Error,
	os.Error,
	runtime.Allocator_Error,
}

DEFAULT_HOTKEY :: "<Shift><Super>s"

DEFAULT_COLOR :: "#E53935"

DEFAULT_WIDTH :: 4

DEFAULT_TOOL :: "crop"

HOTKEY_MAX_BYTES :: 64

SAVE_DIR_MAX_BYTES :: 4096

// WIDTHS lists the valid stroke widths in logical pixels.
WIDTHS :: [5]int{2, 4, 6, 10, 16}

// TOOL_NAMES lists the valid starting tools.
TOOL_NAMES :: [12]string {
	"crop",
	"select",
	"rectangle",
	"ellipse",
	"line",
	"arrow",
	"pen",
	"marker",
	"text",
	"badge",
	"blur",
	"pixelate",
}

// Returns settings with every default, cloned into allocator.
@(require_results)
defaults :: proc(allocator := context.allocator) -> (s: Settings, err: runtime.Allocator_Error) {
	defer if err != nil {
		destroy(&s, allocator)
	}
	s.hotkey = strings.clone(DEFAULT_HOTKEY, allocator) or_return
	s.color = strings.clone(DEFAULT_COLOR, allocator) or_return
	s.width = DEFAULT_WIDTH
	s.tool = strings.clone(DEFAULT_TOOL, allocator) or_return
	return s, nil
}

// Parses settings text. On error, line is the 1-based line that failed (0 if none) and nothing stays allocated.
@(require_results)
parse :: proc(
	text: string,
	allocator := context.allocator,
) -> (
	s: Settings,
	line: int,
	err: Error,
) {
	if !utf8.valid_string(text) {
		return {}, 0, Settings_Error.Not_Utf8
	}
	s = defaults(allocator) or_return

	start := 0
	number := 0
	for start <= len(text) {
		number += 1
		end := start
		for end < len(text) && text[end] != '\n' {
			end += 1
		}
		line_text := text[start:end]
		if len(line_text) > 0 && line_text[len(line_text) - 1] == '\r' {
			line_text = line_text[:len(line_text) - 1]
		}
		line_text = strings.trim(line_text, " \t")

		if len(line_text) > 0 && line_text[0] != '#' {
			equals := strings.index_byte(line_text, '=')
			if equals < 0 {
				destroy(&s, allocator)
				return {}, number, Settings_Error.Missing_Equals
			}
			key := strings.trim(line_text[:equals], " \t")
			value := strings.trim(line_text[equals + 1:], " \t")
			if set_err := set(&s, key, value, allocator); set_err != nil {
				if !is_unknown_key(set_err) {
					destroy(&s, allocator)
					return {}, number, set_err
				}
			}
		}

		if end >= len(text) {
			break
		}
		start = end + 1
	}
	return s, 0, nil
}

// Validates one key/value and applies it; unknown keys are ignored by parse and rejected by the CLI.
@(require_results)
set :: proc(s: ^Settings, key, value: string, allocator := context.allocator) -> Error {
	switch key {
	case "hotkey":
		if !valid_hotkey(value) {
			return Settings_Error.Bad_Hotkey
		}
		return replace(&s.hotkey, value, allocator)
	case "save_dir":
		if !valid_save_dir(value) {
			return Settings_Error.Bad_Save_Dir
		}
		return replace(&s.save_dir, value, allocator)
	case "color":
		if !valid_color(value) {
			return Settings_Error.Bad_Color
		}
		return replace(&s.color, value, allocator)
	case "width":
		width, ok := parse_width(value)
		if !ok {
			return Settings_Error.Bad_Width
		}
		s.width = width
		return nil
	case "tool":
		if !valid_tool(value) {
			return Settings_Error.Bad_Tool
		}
		return replace(&s.tool, value, allocator)
	case:
		return Settings_Error.Unknown_Key
	}
}

// Loads the file at path; a missing file gives the defaults.
@(require_results)
load :: proc(
	path: string,
	allocator := context.allocator,
) -> (
	s: Settings,
	line: int,
	err: Error,
) {
	data, read_err := os.read_entire_file(path, context.temp_allocator)
	if read_err != nil {
		if read_err == .Not_Exist {
			s = defaults(allocator) or_return
			return s, 0, nil
		}
		return {}, 0, read_err
	}
	return parse(string(data), allocator)
}

// Formats settings as file text with a comment line above each key.
@(require_results)
format :: proc(
	s: Settings,
	allocator := context.allocator,
) -> (
	text: string,
	err: runtime.Allocator_Error,
) {
	b := strings.builder_make(allocator) or_return
	defer if err != nil {
		strings.builder_destroy(&b)
	}
	strings.write_string(&b, "# Oshot settings. One \"key = value\" per line.\n\n") or_return
	strings.write_string(
		&b,
		"# Global shortcut that starts a screenshot, as a GTK accelerator.\n",
	) or_return
	strings.write_string(&b, "hotkey = ") or_return
	strings.write_string(&b, s.hotkey) or_return
	strings.write_string(&b, "\n\n") or_return
	strings.write_string(
		&b,
		"# Folder for saved screenshots. Empty means ~/Pictures/Screenshots.\n",
	) or_return
	strings.write_string(&b, "save_dir = ") or_return
	strings.write_string(&b, s.save_dir) or_return
	strings.write_string(&b, "\n\n") or_return
	strings.write_string(&b, "# Annotation color as #RRGGBB.\n") or_return
	strings.write_string(&b, "color = ") or_return
	strings.write_string(&b, s.color) or_return
	strings.write_string(&b, "\n\n") or_return
	strings.write_string(
		&b,
		"# Annotation stroke width in logical pixels: 2, 4, 6, 10 or 16.\n",
	) or_return
	strings.write_string(&b, "width = ") or_return
	strings.write_int(&b, s.width) or_return
	strings.write_string(&b, "\n\n") or_return
	strings.write_string(&b, "# Tool selected when the editor opens.\n") or_return
	strings.write_string(&b, "tool = ") or_return
	strings.write_string(&b, s.tool) or_return
	strings.write_string(&b, "\n") or_return
	return strings.to_string(b), nil
}

// Frees what parse, load or defaults allocated.
destroy :: proc(s: ^Settings, allocator := context.allocator) {
	free_field(&s.hotkey, allocator)
	free_field(&s.save_dir, allocator)
	free_field(&s.color, allocator)
	free_field(&s.tool, allocator)
	s^ = {}
}

// is_unknown_key reports whether err is Unknown_Key.
@(private)
is_unknown_key :: proc(err: Error) -> bool {
	value, ok := err.(Settings_Error)
	return ok && value == .Unknown_Key
}

// replace validates nothing and swaps a cloned value into field.
@(private, require_results)
replace :: proc(field: ^string, value: string, allocator: runtime.Allocator) -> Error {
	clone, clone_err := strings.clone(value, allocator)
	if clone_err != nil {
		return clone_err
	}
	free_field(field, allocator)
	field^ = clone
	return nil
}

// free_field frees a string field and clears it.
@(private)
free_field :: proc(field: ^string, allocator: runtime.Allocator) {
	if len(field^) > 0 {
		delete(field^, allocator)
	}
	field^ = ""
}

// Reports whether value is 1–64 bytes of printable non-space ASCII.
@(private)
valid_hotkey :: proc(value: string) -> bool {
	if len(value) < 1 || len(value) > HOTKEY_MAX_BYTES {
		return false
	}
	for i in 0 ..< len(value) {
		c := value[i]
		if c < 0x21 || c > 0x7E {
			return false
		}
	}
	return true
}

// Reports whether value is empty or an absolute path of at most 4096 bytes without NUL or newline.
@(private)
valid_save_dir :: proc(value: string) -> bool {
	if len(value) == 0 {
		return true
	}
	if len(value) > SAVE_DIR_MAX_BYTES || value[0] != '/' {
		return false
	}
	for i in 0 ..< len(value) {
		if value[i] == 0 || value[i] == '\n' {
			return false
		}
	}
	return true
}

// Reports whether value is exactly "#RRGGBB" with hex digits.
@(private)
valid_color :: proc(value: string) -> bool {
	if len(value) != 7 || value[0] != '#' {
		return false
	}
	for i in 1 ..< 7 {
		if !is_hex(value[i]) {
			return false
		}
	}
	return true
}

// Reports whether c is a hexadecimal digit.
@(private)
is_hex :: proc(c: u8) -> bool {
	return (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F')
}

// Parses a width and reports whether it is one of WIDTHS.
@(private)
parse_width :: proc(value: string) -> (width: int, ok: bool) {
	parsed, parse_ok := strconv.parse_int(value, 10)
	if !parse_ok {
		return 0, false
	}
	for w in WIDTHS {
		if w == parsed {
			return parsed, true
		}
	}
	return 0, false
}

// Reports whether value is one of TOOL_NAMES.
@(private)
valid_tool :: proc(value: string) -> bool {
	for name in TOOL_NAMES {
		if name == value {
			return true
		}
	}
	return false
}
