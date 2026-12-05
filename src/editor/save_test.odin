package editor

import "core:os"
import "core:strings"
import "core:testing"
import "core:time"

@(test)
test_save_twice_same_second :: proc(t: ^testing.T) {
	dir, dir_err := os.make_directory_temp("", "oshot-save-", context.temp_allocator)
	testing.expect(t, dir_err == nil)
	defer os.remove_all(dir)

	bytes := []byte{1, 2, 3, 4}
	now := time.Time {
		_nsec = i64(1_600_000_000) * 1_000_000_000,
	}
	first, err1 := save_png(dir, bytes, now, context.temp_allocator)
	testing.expect(t, err1 == nil)
	second, err2 := save_png(dir, bytes, now, context.temp_allocator)
	testing.expect(t, err2 == nil)

	testing.expect(t, first != second)
	testing.expect(t, strings.contains(second, "_2") || strings.contains(first, "_2"))

	on_disk, read_err := os.read_entire_file(first, context.temp_allocator)
	testing.expect(t, read_err == nil)
	testing.expect_value(t, string(on_disk), string(bytes))
}
