package platform_linux

import "core:io"
import "core:os"
import "core:strings"

// Atomically writes a 0644 file, creating its folder first.
@(require_results)
write_file_atomic :: proc(path, contents: string) -> os.Error {
	dir, _ := os.split_path(path)
	if dir_err := os.make_directory_all(dir); dir_err != nil && dir_err != .Exist {
		return dir_err
	}
	file, temp_err := os.create_temp_file(dir, ".oshot-*")
	if temp_err != nil {
		return temp_err
	}
	tmp, name_err := strings.clone(os.name(file), context.temp_allocator)
	if name_err != nil {
		_ = os.close(file)
		return name_err
	}
	defer _ = os.remove(tmp)
	mode_err := os.fchmod(file, os.perm(0o644))
	n, write_err := os.write(file, transmute([]byte)contents)
	close_err := os.close(file)
	if mode_err != nil {
		return mode_err
	}
	if write_err != nil {
		return write_err
	}
	if n != len(contents) {
		return io.Error.Short_Write
	}
	if close_err != nil {
		return close_err
	}
	return os.rename(tmp, path)
}

// Writes a file atomically unless it already holds these contents; reports whether it wrote.
@(require_results)
write_file_if_changed :: proc(path, contents: string) -> (changed: bool, err: os.Error) {
	current, read_err := os.read_entire_file(path, context.temp_allocator)
	if read_err == nil && string(current) == contents {
		return false, nil
	}
	return true, write_file_atomic(path, contents)
}
