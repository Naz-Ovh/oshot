package platform_linux

import editor "../../editor"
import "core:testing"
import "xkb"

@(test)
test_translate_key_produces_text :: proc(t: ^testing.T) {
	inp: Input
	if !testing.expect(t, input_init(&inp) == nil) {
		return
	}
	defer input_destroy(&inp)
	if !testing.expect(t, xkb.set_keymap_names(&inp.xkb, "us") == nil) {
		return
	}
	events: [MAX_EVENTS]editor.Event
	count := 0
	// evdev keycode 30 is 'a'.
	ok := translate_key(&inp, 30, &events, &count)
	testing.expect(t, ok)
	testing.expect_value(t, count, 1)
	if count == 1 {
		press, is_press := events[0].(editor.Key_Press)
		testing.expect(t, is_press)
		testing.expect_value(t, press.key, editor.Key.Char)
		testing.expect_value(t, press.text, 'a')
		testing.expect_value(t, press.char, 'a')
	}
}
