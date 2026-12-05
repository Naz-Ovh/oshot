package platform_linux

import "core:os"
import "core:strings"

GNOME_EXTENSION_UUID :: "oshot@oshot"

// Resolves an XDG base directory or its home-directory fallback.
@(require_results)
base_dir :: proc(
	variable, fallback: string,
	allocator := context.allocator,
) -> (
	dir: string,
	ok: bool,
) {
	xdg, _ := os.lookup_env(variable, context.temp_allocator)
	if len(xdg) > 0 && xdg[0] == '/' {
		result, err := strings.clone(xdg, allocator)
		return result, err == nil
	}
	home, _ := os.lookup_env("HOME", context.temp_allocator)
	if home == "" {
		return "", false
	}
	result, err := strings.concatenate({home, fallback}, allocator)
	return result, err == nil
}

// Resolves the user's configuration directory.
@(require_results)
config_dir :: proc(allocator := context.allocator) -> (dir: string, ok: bool) {
	base, found := base_dir("XDG_CONFIG_HOME", "/.config", context.temp_allocator)
	if !found {
		return "", false
	}
	result, err := strings.concatenate({base, "/oshot"}, allocator)
	return result, err == nil
}

// Resolves the settings file path inside the configuration directory.
@(require_results)
settings_path :: proc(allocator := context.allocator) -> (path: string, ok: bool) {
	base, found := config_dir(context.temp_allocator)
	if !found {
		return "", false
	}
	result, err := strings.concatenate({base, "/settings.ini"}, allocator)
	return result, err == nil
}

// Resolves the GNOME Shell extension directory.
@(require_results)
gnome_extension_dir :: proc(allocator := context.allocator) -> (dir: string, ok: bool) {
	base, found := base_dir("XDG_DATA_HOME", "/.local/share", context.temp_allocator)
	if !found {
		return "", false
	}
	result, err := strings.concatenate(
		{base, "/gnome-shell/extensions/", GNOME_EXTENSION_UUID},
		allocator,
	)
	return result, err == nil
}
