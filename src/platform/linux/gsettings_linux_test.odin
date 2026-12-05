package platform_linux

import "core:testing"

// Checks list editing and GVariant string encoding for the GNOME settings keys.
@(test)
test_edit_gsettings_list :: proc(t: ^testing.T) {
	cases := []struct {
		input:    string,
		present:  bool,
		expected: string,
		changed:  bool,
	} {
		{"@as []", true, "['oshot@oshot']", true},
		{"['a', 'b']", true, "['a', 'b', 'oshot@oshot']", true},
		{"['a', 'oshot@oshot']", true, "['a', 'oshot@oshot']", false},
		{"['a', 'oshot@oshot', 'b']", false, "['a', 'b']", true},
		{"['oshot@oshot']", false, "@as []", true},
		{"['a']", false, "['a']", false},
		{" \n [ 'a' , 'b' ] \n", true, "['a', 'b', 'oshot@oshot']", true},
		{"['oshot@oshot', 'oshot@oshot']", false, "@as []", true},
	}
	for c in cases {
		value, changed, ok := edit_gsettings_list(
			c.input,
			GNOME_EXTENSION_UUID,
			c.present,
			context.allocator,
		)
		testing.expect(t, ok)
		testing.expect_value(t, value, c.expected)
		testing.expect_value(t, changed, c.changed)
		if value != "@as []" {
			delete(value)
		}
	}
	for input in ([4]string{"invalid", "['a',]", "[a]", "['a'] trailing"}) {
		_, _, ok := edit_gsettings_list(input, GNOME_EXTENSION_UUID, true, context.allocator)
		testing.expect(t, !ok)
	}
}

@(test)
test_gvariant_string :: proc(t: ^testing.T) {
	cases := [3]struct {
		input, expected: string,
	}{{"plain", "'plain'"}, {"a'b", "'a\\'b'"}, {"a\\b", "'a\\\\b'"}}
	for c in cases {
		value, err := gvariant_string(c.input, context.allocator)
		if testing.expect(t, err == nil) {
			defer delete(value)
			testing.expect_value(t, value, c.expected)
		}
	}
	parsed, ok := parse_gvariant_string("'<Super>v'\n")
	testing.expect(t, ok && parsed == "<Super>v")
	parsed, ok = parse_gvariant_string("''")
	testing.expect(t, ok && parsed == "")
	_, ok = parse_gvariant_string("'missing")
	testing.expect(t, !ok)
	_, ok = parse_gvariant_string("'a\\b'")
	testing.expect(t, !ok)
}
