package platform_linux

import "../../settings"
import "base:runtime"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:sys/linux"
import "wayland"
import "xkb"

GNOME_METADATA :: #load("../../../build/gnome-extension/metadata.json", string)
GNOME_EXTENSION :: #load("../../../build/gnome-extension/extension.js", string)

// Name of the file the extension reads to find the oshot executable.
GNOME_PATH_FILE :: "oshot-path"

// What GNOME setup did to the extension files; GNOME Shell loads new files only at login.
Gnome_Setup_Result :: enum {
	Unchanged,
	Installed,
	Updated,
}

// Gnome_Error names setup or teardown failures of the GNOME extension.
Gnome_Error :: enum u8 {
	None,
	No_Home,
	Enable_Failed,
}

// Error carries every backend failure: GNOME setup, capture, display, screen, files and allocation.
Error :: union #shared_nil {
	Gnome_Error,
	Capture_Error,
	Display_Error,
	Screen_Error,
	settings.Error,
	wayland.Error,
	xkb.Error,
	linux.Errno,
	os.Error,
	runtime.Allocator_Error,
}

// Installs the embedded extension, writes the settings file if missing, and enables the extension.
@(require_results)
gnome_setup :: proc() -> (result: Gnome_Setup_Result, err: Error) {
	dir, dir_ok := gnome_extension_dir(context.temp_allocator)
	if !dir_ok {
		return .Unchanged, Gnome_Error.No_Home
	}
	result = install_extension_files(dir) or_return
	result = install_extension_path(dir, result) or_return
	if settings_err := ensure_settings_file(); settings_err != nil {
		return result, settings_err
	}
	if enable_err := enable_extension(); enable_err != nil {
		return result, enable_err
	}
	return result, nil
}

// Disables and removes the extension; the settings file stays.
@(require_results)
gnome_remove :: proc() -> Error {
	// A missing gsettings binary or schema should not block removing the files.
	_, _ = update_gsettings_list(
		"org.gnome.shell",
		"enabled-extensions",
		GNOME_EXTENSION_UUID,
		false,
	)
	dir, dir_ok := gnome_extension_dir(context.temp_allocator)
	if !dir_ok {
		return Gnome_Error.No_Home
	}
	remove_err := os.remove_all(dir)
	if remove_err != nil && remove_err != .Not_Exist {
		return remove_err
	}
	return nil
}

// Writes metadata.json and extension.js into ext_dir, rewriting only those that differ.
@(private)
@(require_results)
install_extension_files :: proc(ext_dir: string) -> (result: Gnome_Setup_Result, err: os.Error) {
	names := [2]string{"metadata.json", "extension.js"}
	contents := [2]string{GNOME_METADATA, GNOME_EXTENSION}
	for name, i in names {
		path, join_err := os.join_path({ext_dir, name}, context.temp_allocator)
		if join_err != nil {
			return result, join_err
		}
		existed := os.exists(path)
		changed, write_err := write_file_if_changed(path, contents[i])
		if write_err != nil {
			return result, write_err
		}
		if !changed {
			continue
		}
		if !existed {
			result = .Installed
		} else if result != .Installed {
			result = .Updated
		}
	}
	return result, nil
}

// Writes the oshot-path file beside the extension; a changed path counts as an update.
@(private)
@(require_results)
install_extension_path :: proc(
	ext_dir: string,
	result: Gnome_Setup_Result,
) -> (
	Gnome_Setup_Result,
	os.Error,
) {
	exe, exe_err := os.get_executable_path(context.temp_allocator)
	if exe_err != nil {
		return result, exe_err
	}
	path, join_err := os.join_path({ext_dir, GNOME_PATH_FILE}, context.temp_allocator)
	if join_err != nil {
		return result, join_err
	}
	contents, concat_err := strings.concatenate({exe, "\n"}, context.temp_allocator)
	if concat_err != nil {
		return result, concat_err
	}
	existed := os.exists(path)
	changed, write_err := write_file_if_changed(path, contents)
	if write_err != nil {
		return result, write_err
	}
	if !changed {
		return result, nil
	}
	if !existed {
		return .Installed, nil
	}
	if result == .Installed {
		return result, nil
	}
	return .Updated, nil
}

// Creates the settings file with the default text when it is missing; never overwrites.
@(private)
@(require_results)
ensure_settings_file :: proc() -> Error {
	path, path_ok := settings_path(context.temp_allocator)
	if !path_ok {
		return Gnome_Error.No_Home
	}
	if os.exists(path) {
		return nil
	}
	config, config_ok := config_dir(context.temp_allocator)
	if !config_ok {
		return Gnome_Error.No_Home
	}
	if dir_err := os.make_directory_all(config); dir_err != nil && dir_err != .Exist {
		return dir_err
	}
	value, defaults_err := settings.defaults(context.temp_allocator)
	if defaults_err != nil {
		return defaults_err
	}
	text, format_err := settings.format(value, context.temp_allocator)
	if format_err != nil {
		return format_err
	}
	return write_file_atomic(path, text)
}

// Adds the extension to enabled-extensions, removes it from disabled-extensions, and turns user extensions on.
@(private)
@(require_results)
enable_extension :: proc() -> Error {
	message, enabled := update_gsettings_list(
		"org.gnome.shell",
		"enabled-extensions",
		GNOME_EXTENSION_UUID,
		true,
	)
	if enabled {
		message, enabled = update_gsettings_list(
			"org.gnome.shell",
			"disabled-extensions",
			GNOME_EXTENSION_UUID,
			false,
		)
	}
	if enabled {
		message, enabled = gsettings("get", "org.gnome.shell", "disable-user-extensions")
		if enabled && strings.trim_space(message) == "true" {
			message, enabled = gsettings(
				"set",
				"org.gnome.shell",
				"disable-user-extensions",
				"false",
			)
		}
	}
	if !enabled {
		fmt.eprintfln("oshot: GNOME extension installed, but enabling it failed: %s", message)
		return Gnome_Error.Enable_Failed
	}
	return nil
}
