package settings

import "base:runtime"
import "core:os"
import "core:strings"
import "core:unicode/utf8"

// Settings holds every user setting with its value or default.
Settings :: struct {
	hotkey:   string, // Owned by the allocator passed to parse or load.
	save_dir: string, // Owned; empty means the platform default.
}

// Settings_Error names the ways parsing the settings text can fail.
Settings_Error :: enum u8 {
	None,
	Missing_Equals,
	Bad_Hotkey,
	Bad_Save_Dir,
	Not_Utf8,
}

// Error carries a settings failure, a file failure or an allocation failure.
Error :: union #shared_nil {
	Settings_Error,
	os.Error,
	runtime.Allocator_Error,
}

DEFAULT_HOTKEY :: "<Shift><Super>s"

HOTKEY_MAX_BYTES :: 64

SAVE_DIR_MAX_BYTES :: 4096

// Returns settings with every default, cloned into allocator.
@(require_results)
defaults :: proc(allocator := context.allocator) -> (s: Settings, err: runtime.Allocator_Error) {
	s.hotkey = strings.clone(DEFAULT_HOTKEY, allocator) or_return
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
			switch key {
			case "hotkey":
				if !valid_hotkey(value) {
					destroy(&s, allocator)
					return {}, number, Settings_Error.Bad_Hotkey
				}
				replacement, clone_err := strings.clone(value, allocator)
				if clone_err != nil {
					destroy(&s, allocator)
					return {}, 0, clone_err
				}
				destroy_hotkey(&s, allocator)
				s.hotkey = replacement
			case "save_dir":
				if !valid_save_dir(value) {
					destroy(&s, allocator)
					return {}, number, Settings_Error.Bad_Save_Dir
				}
				replacement, clone_err := strings.clone(value, allocator)
				if clone_err != nil {
					destroy(&s, allocator)
					return {}, 0, clone_err
				}
				destroy_save_dir(&s, allocator)
				s.save_dir = replacement
			}
		}

		if end >= len(text) {
			break
		}
		start = end + 1
	}
	return s, 0, nil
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
	strings.write_string(&b, "\n") or_return
	return strings.to_string(b), nil
}

// Frees what parse, load or defaults allocated.
destroy :: proc(s: ^Settings, allocator := context.allocator) {
	destroy_hotkey(s, allocator)
	destroy_save_dir(s, allocator)
	s^ = {}
}

// Frees the hotkey string and clears it, leaving the rest of s alone.
@(private)
destroy_hotkey :: proc(s: ^Settings, allocator: runtime.Allocator) {
	if len(s.hotkey) > 0 {
		delete(s.hotkey, allocator)
	}
	s.hotkey = ""
}

// Frees the save_dir string and clears it, leaving the rest of s alone.
@(private)
destroy_save_dir :: proc(s: ^Settings, allocator: runtime.Allocator) {
	if len(s.save_dir) > 0 {
		delete(s.save_dir, allocator)
	}
	s.save_dir = ""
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
