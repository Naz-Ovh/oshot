package main

import "core:fmt"
import "core:mem"
import "core:os"

// Subcommands of the single oshot binary; the zero value means "unknown".
Command :: enum u8 {
	None,
	Gnome_Setup,
	Gnome_Remove,
	Version,
	Edit,
	Settings,
	Settings_Set,
}

VERSION: string : #config(OSHOT_VERSION, "0.1.0")

USAGE :: `usage: oshot <command>

commands:
  gnome setup                 install and enable the GNOME extension (log out and in after)
  gnome remove                disable and remove the GNOME extension
  version                     print the version
  edit                        open the editor on a capture from stdin (started by the GNOME extension)
  settings                    print the settings file path and every value
  settings set <key> <value>  change one setting
`

// Parses the complete command line without the program name.
@(require_results)
parse_args :: proc(args: []string) -> Command {
	if len(args) == 1 {
		switch args[0] {
		case "version":
			return .Version
		case "edit":
			return .Edit
		case "settings":
			return .Settings
		}
	}
	if len(args) == 2 && args[0] == "gnome" {
		switch args[1] {
		case "setup":
			return .Gnome_Setup
		case "remove":
			return .Gnome_Remove
		}
	}
	if len(args) == 4 && args[0] == "settings" && args[1] == "set" {
		return .Settings_Set
	}
	return .None
}

// Dispatches CLI arguments (without the program name) and returns the exit code.
@(require_results)
run :: proc(args: []string) -> int {
	defer free_all(context.temp_allocator)
	command := parse_args(args)
	switch command {
	case .None:
		fmt.eprint(USAGE)
		return 2
	case .Version:
		fmt.println("oshot", VERSION)
	case .Gnome_Setup, .Gnome_Remove, .Edit, .Settings, .Settings_Set:
		return run_platform(command, args)
	}
	return 0
}

// Runs the CLI under mem.Tracking_Allocator and reports leaks and bad frees before returning.
@(require_results)
run_with_leak_report :: proc(args: []string) -> int {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	context.allocator = mem.tracking_allocator(&track)
	defer {
		for _, leak in track.allocation_map {
			fmt.eprintf("%v leaked %m\n", leak.location, leak.size)
		}
		for bad in track.bad_free_array {
			fmt.eprintf("%v bad free\n", bad.location)
		}
	}
	return run(args)
}

main :: proc() {
	when ODIN_DEBUG {
		exit_code := run_with_leak_report(os.args[1:])
	} else {
		exit_code := run(os.args[1:])
	}
	if exit_code != 0 {
		os.exit(exit_code)
	}
}
