package main

import "core:fmt"
import platform "platform/linux"
import "settings"

// Runs the Linux backend for a platform command and reports its result.
@(require_results)
run_platform :: proc(command: Command, args: []string) -> int {
	switch command {
	case .Gnome_Setup:
		result, err := platform.gnome_setup()
		if err != nil {
			fmt.eprintf("oshot: gnome: %v\n", err)
			return 1
		}
		switch result {
		case .Installed:
			fmt.println(
				"oshot: GNOME extension installed and enabled. Log out and back in once so GNOME Shell loads it.",
			)
		case .Updated:
			fmt.println(
				"oshot: GNOME extension updated. Log out and back in so GNOME Shell loads the new version.",
			)
		case .Unchanged:
			fmt.println("oshot: GNOME setup is already up to date.")
		}
	case .Gnome_Remove:
		if err := platform.gnome_remove(); err != nil {
			fmt.eprintf("oshot: gnome: %v\n", err)
			return 1
		}
		fmt.println("oshot: GNOME extension removed.")
	case .Edit:
		return platform.edit()
	case .Settings:
		return print_settings()
	case .Settings_Set:
		if len(args) < 4 {
			fmt.eprint(USAGE)
			return 2
		}
		return set_setting(args[2], args[3])
	case .None, .Version:
	}
	return 0
}

// Prints the settings file path and every value; returns non-zero if loading fails.
@(require_results)
print_settings :: proc() -> int {
	path, ok := platform.settings_path(context.temp_allocator)
	if !ok {
		fmt.eprintln("oshot: settings: no config directory")
		return 1
	}
	cfg, line, err := settings.load(path)
	if err != nil {
		report_settings_error(line, err)
		settings.destroy(&cfg)
		return 1
	}
	defer settings.destroy(&cfg)

	fmt.printf("path: %s\n", path)
	fmt.printf("hotkey = %s\n", cfg.hotkey)
	fmt.printf("save_dir = %s\n", cfg.save_dir)
	fmt.printf("color = %s\n", cfg.color)
	fmt.printf("width = %d\n", cfg.width)
	fmt.printf("tool = %s\n", cfg.tool)
	return 0
}

// Validates one key/value, rewrites the whole settings file, and prints the change.
@(require_results)
set_setting :: proc(key, value: string) -> int {
	path, ok := platform.settings_path(context.temp_allocator)
	if !ok {
		fmt.eprintln("oshot: settings: no config directory")
		return 1
	}
	cfg, line, err := settings.load(path, context.allocator)
	if err != nil {
		report_settings_error(line, err)
		settings.destroy(&cfg)
		return 1
	}
	defer settings.destroy(&cfg)

	if set_err := settings.set(&cfg, key, value); set_err != nil {
		if set_err == settings.Settings_Error.Unknown_Key {
			fmt.eprintf("oshot: unknown setting '%s'\n", key)
			fmt.eprintf("keys: hotkey, save_dir, color, width, tool\n")
		} else {
			fmt.eprintf("oshot: %s: %s\n", key, rule_for(set_err))
		}
		return 2
	}

	text, format_err := settings.format(cfg, context.temp_allocator)
	if format_err != nil {
		fmt.eprintf("oshot: settings: out of memory\n")
		return 1
	}
	if write_err := platform.write_file_atomic(path, text); write_err != nil {
		fmt.eprintf("oshot: settings: %v\n", write_err)
		return 1
	}
	fmt.printf("oshot: %s = %s\n", key, value)
	return 0
}

// Prints a settings load error with the line number when available.
@(private)
report_settings_error :: proc(line: int, err: settings.Error) {
	if line > 0 {
		fmt.eprintf("oshot: settings: line %d: %v\n", line, err)
	} else {
		fmt.eprintf("oshot: settings: %v\n", err)
	}
}

// rule_for explains what a rejected value must look like.
@(private)
rule_for :: proc(err: settings.Error) -> string {
	e, is_settings := err.(settings.Settings_Error)
	if !is_settings {
		return "invalid value"
	}
	switch e {
	case .Bad_Hotkey:
		return "1-64 printable ASCII characters, no spaces"
	case .Bad_Save_Dir:
		return "an absolute path, or empty for ~/Pictures/Screenshots"
	case .Bad_Color:
		return "#RRGGBB with six hex digits"
	case .Bad_Width:
		return "one of 2, 4, 6, 10, 16"
	case .Bad_Tool:
		return(
			"one of select, rectangle, ellipse, line, arrow, pen, marker, text, badge, blur, pixelate" \
		)
	case .Unknown_Key, .Missing_Equals, .Not_Utf8, .None:
		return "invalid value"
	}
	return "invalid value"
}
