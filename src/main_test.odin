package main

import "core:testing"

@(test)
test_parse_args_known_commands :: proc(t: ^testing.T) {
	testing.expect_value(t, parse_args({"version"}), Command.Version)
	testing.expect_value(t, parse_args({"gnome", "setup"}), Command.Gnome_Setup)
	testing.expect_value(t, parse_args({"gnome", "remove"}), Command.Gnome_Remove)
	testing.expect_value(t, parse_args({"settings"}), Command.Settings)
	testing.expect_value(t, parse_args({"settings", "set", "width", "10"}), Command.Settings_Set)
}

@(test)
test_parse_args_unknown_commands :: proc(t: ^testing.T) {
	testing.expect_value(t, parse_args({}), Command.None)
	testing.expect_value(t, parse_args({"bogus"}), Command.None)
	testing.expect_value(t, parse_args({"gnome"}), Command.None)
	testing.expect_value(t, parse_args({"gnome", "maybe"}), Command.None)
	testing.expect_value(t, parse_args({"gnome", "setup", "extra"}), Command.None)
	testing.expect_value(t, parse_args({"version", "extra"}), Command.None)
	testing.expect_value(t, parse_args({"settings", "set", "width"}), Command.None)
	testing.expect_value(t, parse_args({"settings", "get", "width", "10"}), Command.None)
}

@(test)
test_run_rejects_bad_arguments :: proc(t: ^testing.T) {
	testing.expect_value(t, run({}), 2)
	testing.expect_value(t, run({"bogus"}), 2)
}
