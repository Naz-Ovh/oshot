package platform_linux

import "base:runtime"
import "core:fmt"
import "core:os"
import "core:strings"

// Edits a GVariant string array without changing the input.
@(require_results)
edit_gsettings_list :: proc(
	input, uuid: string,
	present: bool,
	allocator := context.allocator,
) -> (
	value: string,
	changed, ok: bool,
) {
	text := strings.trim_space(input)
	if strings.has_prefix(text, "@as ") {
		text = strings.trim_space(text[4:])
	}
	if len(text) < 2 || text[0] != '[' || text[len(text) - 1] != ']' {
		return "", false, false
	}
	body := strings.trim_space(text[1:len(text) - 1])
	kept: [dynamic]string
	kept.allocator = allocator
	defer delete(kept)
	found := false
	if body != "" {
		items, err := strings.split(body, ",", allocator)
		if err != nil {
			return "", false, false
		}
		defer delete(items, allocator)
		for raw in items {
			item := strings.trim_space(raw)
			if len(item) < 2 || item[0] != '\'' || item[len(item) - 1] != '\'' {
				return "", false, false
			}
			item = item[1:len(item) - 1]
			if strings.contains(item, "'") ||
			   strings.contains(item, "[") ||
			   strings.contains(item, "]") {
				return "", false, false
			}
			if item == uuid {
				found = true
				if !present {
					continue
				}
			}
			if _, append_err := append(&kept, item); append_err != nil {
				return "", false, false
			}
		}
	}
	if present && !found {
		if _, err := append(&kept, uuid); err != nil {
			return "", false, false
		}
	}
	changed = found != present
	if len(kept) == 0 {
		empty, err := strings.clone("@as []", allocator)
		return empty, changed, err == nil
	}
	builder, err := strings.builder_make(allocator)
	if err != nil {
		return "", false, false
	}
	_, _ = strings.write_string(&builder, "[")
	for item, i in kept {
		if i > 0 {
			_, _ = strings.write_string(&builder, ", ")
		}
		_ = fmt.sbprintf(&builder, "'%s'", item)
	}
	_, _ = strings.write_string(&builder, "]")
	return strings.to_string(builder), changed, true
}

// Runs gsettings and returns its output or a diagnostic.
@(require_results)
gsettings :: proc(action, schema, key: string, value: string = "") -> (output: string, ok: bool) {
	args := [5]string{"gsettings", action, schema, key, value}
	argc := 5 if action == "set" else 4
	state, stdout, stderr, err := os.process_exec({command = args[:argc]}, context.temp_allocator)
	if err != nil {
		return fmt.tprintf("%v", err), false
	}
	if !state.exited || state.exit_code != 0 {
		message := strings.trim_space(string(stderr))
		if message == "" {
			message = fmt.tprintf("gsettings %s failed (exit code %d)", action, state.exit_code)
		}
		return message, false
	}
	return string(stdout), true
}

// Updates one GSettings list only when necessary.
@(require_results)
update_gsettings_list :: proc(
	schema, key, item: string,
	present: bool,
) -> (
	message: string,
	ok: bool,
) {
	current, success := gsettings("get", schema, key)
	if !success {
		return current, false
	}
	value, changed, valid := edit_gsettings_list(current, item, present, context.temp_allocator)
	if !valid {
		return "invalid GSettings list", false
	}
	if changed {
		return gsettings("set", schema, key, value)
	}
	return "", true
}

// Encodes a string as a GVariant string literal.
@(require_results)
gvariant_string :: proc(
	s: string,
	allocator := context.allocator,
) -> (
	value: string,
	err: runtime.Allocator_Error,
) {
	size := len(s) + 2
	for c in s {
		if c == '\\' || c == '\'' {
			size += 1
		}
	}
	buf := make([]byte, size, allocator) or_return
	buf[0] = '\''
	i := 1
	for c in transmute([]byte)s {
		if c == '\\' || c == '\'' {
			buf[i] = '\\'
			i += 1
		}
		buf[i] = c
		i += 1
	}
	buf[i] = '\''
	return string(buf), nil
}

// Parses an unescaped GVariant string literal as a slice of its input.
@(require_results)
parse_gvariant_string :: proc(text: string) -> (value: string, ok: bool) {
	trimmed := strings.trim_space(text)
	if len(trimmed) < 2 || trimmed[0] != '\'' || trimmed[len(trimmed) - 1] != '\'' {
		return "", false
	}
	value = trimmed[1:len(trimmed) - 1]
	if strings.contains(value, "\\") || strings.contains(value, "'") {
		return "", false
	}
	return value, true
}
