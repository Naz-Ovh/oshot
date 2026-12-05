package editor

import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strings"
import "core:time"
import "core:time/datetime"
import "core:time/timezone"

// Writes png_bytes to dir/Screenshot_YYYY-MM-DD_HH-MM-SS.png in local time, atomically, never overwriting.
@(require_results)
save_png :: proc(
	dir: string,
	png_bytes: []byte,
	now: time.Time,
	allocator := context.allocator,
) -> (
	path: string,
	err: Error,
) {
	if os_err := os.make_directory_all(dir); os_err != nil && os_err != .Exist {
		return "", os_err
	}

	stamp, utc := timestamp(now)
	suffix := "Z" if utc else ""
	for attempt in 1 ..= 99 {
		numbered := stamp
		if attempt > 1 {
			numbered = strings.concatenate(
				{stamp, "_", fmt.tprintf("%d", attempt)},
				context.temp_allocator,
			) or_return
		}
		filename := strings.concatenate(
			{"Screenshot_", numbered, suffix, ".png"},
			context.temp_allocator,
		) or_return
		full := filepath.join({dir, filename}, context.temp_allocator) or_return
		if write_err := write_atomic(full, png_bytes); write_err != nil {
			if write_err == .Exist {
				continue
			}
			return "", write_err
		}
		return strings.clone(full, allocator)
	}
	return "", Save_Error.Name_Taken
}

// Returns the file timestamp in local time, or UTC with utc=true when the region cannot load.
@(private)
timestamp :: proc(now: time.Time) -> (stamp: string, utc: bool) {
	dt, ok := time.time_to_datetime(now)
	if !ok {
		return "1970-01-01_00-00-00", true
	}
	local := dt
	region, loaded := timezone.region_load("local", context.temp_allocator)
	if loaded {
		if converted, conv_ok := timezone.datetime_to_tz(dt, region); conv_ok {
			local = converted
		} else {
			loaded = false
		}
		timezone.region_destroy(region, context.temp_allocator)
	}
	if !loaded {
		return format_stamp(dt), true
	}
	return format_stamp(local), false
}

// Formats a datetime as YYYY-MM-DD_HH-MM-SS into the temp allocator.
@(private)
format_stamp :: proc(dt: datetime.DateTime) -> string {
	return fmt.tprintf(
		"%04d-%02d-%02d_%02d-%02d-%02d",
		dt.year,
		dt.month,
		dt.day,
		dt.hour,
		dt.minute,
		dt.second,
	)
}

// Writes bytes atomically into path: a temp file in the same directory, then a rename.
@(private)
write_atomic :: proc(path: string, bytes: []byte) -> os.Error {
	dir, _ := filepath.split(path)
	if dir == "" {
		dir = "."
	}
	file, temp_err := os.create_temp_file(dir, ".oshot-*")
	if temp_err != nil {
		return temp_err
	}
	tmp, name_err := strings.clone(os.name(file), context.temp_allocator)
	if name_err != nil {
		_ = os.remove(os.name(file))
		_ = os.close(file)
		return name_err
	}
	closed := false
	defer if !closed {
		_ = os.close(file)
	}
	n, write_err := os.write(file, bytes)
	close_err := os.close(file)
	closed = true
	if write_err != nil {
		_ = os.remove(tmp)
		return write_err
	}
	if n != len(bytes) {
		_ = os.remove(tmp)
		return os.General_Error.Invalid_File
	}
	if close_err != nil {
		_ = os.remove(tmp)
		return close_err
	}
	link_err := os.link(tmp, path)
	_ = os.remove(tmp)
	return link_err
}
