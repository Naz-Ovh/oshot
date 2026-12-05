package platform_linux

import "core:testing"

@(test)
test_clipboard_offer_without_selection_does_not_wait :: proc(t: ^testing.T) {
	clipboard: Clipboard
	display: Display
	err := clipboard_offer(&clipboard, &display, nil, 0)
	testing.expect(t, err == nil)
	testing.expect(t, clipboard.cancelled)
	testing.expect_value(t, clipboard.source, u32(0))
}
