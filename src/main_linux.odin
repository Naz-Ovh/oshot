package main

import "core:fmt"
import platform "platform/linux"

// Runs the Linux backend for a platform command and reports its result.
@(require_results)
run_platform :: proc(command: Command) -> int {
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
	case .None, .Version:
	}
	return 0
}
