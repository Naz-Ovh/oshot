package platform_linux

import editor "../../editor"
import "core:encoding/endian"
import "core:testing"
import "wayland"
import "xkb"

@(test)
test_translate_modifier_keys_emit_nothing :: proc(t: ^testing.T) {
	inp: Input
	if !testing.expect(t, input_init(&inp) == nil) {
		return
	}
	defer input_destroy(&inp)
	if !testing.expect(t, xkb.set_keymap_names(&inp.xkb, "us") == nil) {
		return
	}
	events: [MAX_EVENTS]editor.Event
	// Shift_L (keycode 42) and Control_L (29) have no UTF-8 text and must not
	// emit a Char event (previously they produced U+FFFD, shown as '?').
	for code in ([2]u32{42, 29}) {
		count := 0
		ok := translate_key(&inp, code, &events, &count)
		testing.expectf(t, !ok && count == 0, "keycode %d emitted %d events", code, count)
	}
}

@(test)
test_translate_shifted_letter_is_uppercase :: proc(t: ^testing.T) {
	inp: Input
	if !testing.expect(t, input_init(&inp) == nil) {
		return
	}
	defer input_destroy(&inp)
	if !testing.expect(t, xkb.set_keymap_names(&inp.xkb, "us") == nil) {
		return
	}
	shift := xkb.mod_mask(&inp.xkb, "Shift")
	xkb.update_mods(&inp.xkb, shift, 0, 0, 0)
	events: [MAX_EVENTS]editor.Event
	count := 0
	ok := translate_key(&inp, 30, &events, &count)
	testing.expect(t, ok)
	testing.expect_value(t, count, 1)
	press, is_press := events[0].(editor.Key_Press)
	testing.expect(t, is_press)
	testing.expect_value(t, press.text, 'A')
	testing.expect_value(t, press.char, 'a')
}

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

@(test)
test_translate_control_shortcut :: proc(t: ^testing.T) {
	inp: Input
	if !testing.expect(t, input_init(&inp) == nil) {return}
	defer input_destroy(&inp)
	if !testing.expect(t, xkb.set_keymap_names(&inp.xkb, "us") == nil) {return}
	ctrl := xkb.mod_mask(&inp.xkb, "Control")
	xkb.update_mods(&inp.xkb, ctrl, 0, 0, 0)
	events: [MAX_EVENTS]editor.Event
	count := 0
	testing.expect(t, translate_key(&inp, 31, &events, &count))
	press, ok := events[0].(editor.Key_Press)
	testing.expect(t, ok && press.ctrl)
	testing.expect_value(t, press.char, 's')
}

@(test)
test_pointer_motion_coalesces_before_button :: proc(t: ^testing.T) {
	events: [MAX_EVENTS]editor.Event
	count := 0
	push_event(&events, &count, editor.Pointer_Move{pos = {1, 2}})
	push_event(&events, &count, editor.Pointer_Move{pos = {3, 4}})
	push_event(&events, &count, editor.Pointer_Button{pos = {3, 4}, pressed = true})
	testing.expect_value(t, count, 2)
	motion, ok := events[0].(editor.Pointer_Move)
	testing.expect(t, ok)
	testing.expect_value(t, motion.pos, editor.Point{3, 4})
}

@(test)
test_full_batch_preserves_button_by_discarding_motion :: proc(t: ^testing.T) {
	events: [MAX_EVENTS]editor.Event
	count := 0
	push_event(&events, &count, editor.Pointer_Move{pos = {3, 4}})
	for _ in 1 ..< MAX_EVENTS {push_event(&events, &count, editor.Key_Press{key = .Left})}
	push_event(&events, &count, editor.Pointer_Button{pos = {3, 4}, pressed = false})
	testing.expect_value(t, count, MAX_EVENTS)
	_, ok := events[MAX_EVENTS - 1].(editor.Pointer_Button)
	testing.expect(t, ok)
}

@(test)
test_full_batch_preserves_keyboard_shortcut :: proc(t: ^testing.T) {
	inp: Input
	if !testing.expect(t, input_init(&inp) == nil) {return}
	defer input_destroy(&inp)
	if !testing.expect(t, xkb.set_keymap_names(&inp.xkb, "us") == nil) {return}
	events: [MAX_EVENTS]editor.Event
	count := 0
	push_event(&events, &count, editor.Pointer_Move{pos = {3, 4}})
	for _ in 1 ..< MAX_EVENTS {push_event(&events, &count, editor.Key_Press{key = .Left})}
	testing.expect(t, translate_key(&inp, 31, &events, &count))
	press, ok := events[MAX_EVENTS - 1].(editor.Key_Press)
	testing.expect(t, ok)
	testing.expect_value(t, press.char, 's')
}

@(test)
test_keyboard_modifiers_and_leave_emit_modifiers_changed :: proc(t: ^testing.T) {
	inp: Input
	if !testing.expect(t, input_init(&inp) == nil) {return}
	defer input_destroy(&inp)
	if !testing.expect(t, xkb.set_keymap_names(&inp.xkb, "us") == nil) {return}
	d: Display
	events: [MAX_EVENTS]editor.Event
	count := 0

	shift := xkb.mod_mask(&inp.xkb, "Shift")
	body: [20]byte
	endian.unchecked_put_u32le(body[0:4], 1)
	endian.unchecked_put_u32le(body[4:8], shift)
	ev := wayland.Event {
		opcode = WL_KEYBOARD_EVENT_MODIFIERS,
		args   = {body = body[:]},
	}
	stop, err := keyboard_event(&d, &inp, &ev, &events, &count)
	testing.expect(t, !stop && err == nil)
	testing.expect_value(t, count, 1)
	mods, ok := events[0].(editor.Modifiers_Changed)
	testing.expect(t, ok)
	testing.expect(t, mods.shift && !mods.ctrl && !mods.alt)

	leave_ev := wayland.Event {
		opcode = WL_KEYBOARD_EVENT_LEAVE,
	}
	stop, err = keyboard_event(&d, &inp, &leave_ev, &events, &count)
	testing.expect(t, !stop && err == nil)
	testing.expect_value(t, count, 2)
	cleared, ok_leave := events[1].(editor.Modifiers_Changed)
	testing.expect(t, ok_leave)
	testing.expect(t, !cleared.shift && !cleared.ctrl && !cleared.alt)
}
