# Odin Complex Scenarios — Reference Patterns

**Mandate:** When solving hard systems, memory, Wayland/Linux I/O, FFI, concurrency, error-handling or core/backend problems, follow these patterns instead of improvising C/Go/Rust idioms.

- Patterns 1–12 come from opaste and are verified against local **Odin `dev-2026-12`** (`/usr/local/Odin/core/`).
- Patterns 13–17 show Oshot's core/backend shape. They use only language features; type and procedure names are illustrative, so follow `docs/ARCHITECTURE.md` and the current plan for real names.

---

## Memory & Lifetimes

### 1. Scoped Virtual Arena & Physical RSS Trim (`core:mem/virtual`)
**Use when:** Editor memory must go back to the OS when a capture closes, while the process keeps serving the clipboard.
```odin
import vmem "core:mem/virtual"

render_toolbar :: proc(ui_arena: ^vmem.Arena) {
	scratch := vmem.arena_temp_begin(ui_arena)
	defer vmem.arena_temp_end(scratch)

	alloc := vmem.arena_allocator(ui_arena)
	labels := make([]string, 32, alloc)
	_ = labels
}

on_editor_close :: proc(ui_arena: ^vmem.Arena) {
	vmem.arena_free_all(ui_arena)
	_ = vmem.arena_trim(ui_arena, 0) // Decommit pages back to OS.
}
```

### 2. Self-Bootstrapping Arena Subsystem (`core:mem/virtual`)
**Use when:** A transient subsystem (the editor session) owns its own arena, so creation and destruction take a single call.
```odin
import vmem "core:mem/virtual"

Editor_Session :: struct {
	arena:  vmem.Arena,
	width:  i32,
	height: i32,
}

@(require_results)
session_create :: proc() -> (s: ^Editor_Session, err: vmem.Allocator_Error) {
	s = vmem.arena_growing_bootstrap_new_by_name(Editor_Session, "arena") or_return
	return s, nil
}

session_destroy :: proc(s: ^Editor_Session) {
	if s == nil {
		return
	}
	arena := s.arena // Copy before destroying backing memory.
	vmem.arena_destroy(&arena)
}
```

### 3. Zero-Leak Verification in Tests (`core:mem` + `core:testing`)
**Use when:** Every test must guarantee zero leaks and zero bad frees.
```odin
import "core:mem"
import "core:testing"

@(test)
test_shapes_no_leaks :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	context.allocator = mem.tracking_allocator(&track)

	buf := make([]byte, 128)
	delete(buf)

	testing.expect_value(t, len(track.allocation_map), 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
}
```

---

## Data-Oriented Containers

### 4. Generational Handles for Shapes (`core:container/handle_map`)
**Use when:** The selected shape, undo records or text caches refer to shapes whose storage grows or recycles slots. Keep drawing order in a separate list, because slot order is not drawing order.
```odin
import hm "core:container/handle_map"

Shape_Handle :: distinct hm.Handle32

Arrow :: struct {
	from, to: [2]f32,
	color:    u32,
	width:    f32,
}
Box :: struct {
	rect:  [4]f32,
	color: u32,
	width: f32,
}
Shape_Kind :: union {
	Arrow,
	Box,
}

Shape :: struct {
	handle: Shape_Handle,
	kind:   Shape_Kind,
}

use_shapes :: proc(allocator := context.allocator) {
	shapes: hm.Dynamic_Handle_Map(Shape, Shape_Handle)
	hm.dynamic_init(&shapes, allocator)
	defer hm.dynamic_destroy(&shapes)

	h, err := hm.add(&shapes, Shape{kind = Arrow{from = {10, 10}, to = {200, 120}, color = 0xFFE5_3935, width = 4}})
	if err != nil {
		return
	}
	if s, ok := hm.get(&shapes, h); ok {
		switch &k in s.kind {
		case Arrow:
			k.width = 6
		case Box:
		}
	}
}
```

### 5. Zero-Heap Bounded Containers (`core:container/small_array` & `core:container/queue`)
**Use when:** Storing bounded lists (pressed modifiers, events of one frame, recent colors) inside a struct with no heap allocation.
```odin
import sa "core:container/small_array"
import "core:container/queue"

Recent_Colors :: sa.Small_Array(8, u32)

remember_color :: proc(list: ^Recent_Colors, color: u32) {
	if sa.len(list^) == sa.cap(list^) {
		_ = sa.pop_front(list)
	}
	sa.push_back(list, color)
}

ring_example :: proc() {
	backing: [64]u32
	q: queue.Queue(u32)
	queue.init_from_slice(&q, backing[:])
	_, _ = queue.push_back(&q, 10)
	if v, ok := queue.pop_front_safe(&q); ok {
		_ = v
	}
}
```

---

## Linux Backend I/O & FFI

### 6. Zero-Idle-CPU `epoll` Multiplexing (`core:sys/linux`)
**Use when:** Blocking the Linux editor on the Wayland fd, signal fd and clipboard send fds with 0% CPU and clean `EINTR` handling.
```odin
import "core:sys/linux"

wait_for_events :: proc(wl_fd, signal_fd: linux.Fd) -> linux.Errno {
	epfd, err := linux.epoll_create1({.FDCLOEXEC})
	if err != .NONE {
		return err
	}
	defer _ = linux.close(epfd)

	ev := linux.EPoll_Event{events = {.IN}, data = {fd = wl_fd}}
	if ctl_err := linux.epoll_ctl(epfd, .ADD, wl_fd, &ev); ctl_err != .NONE {
		return ctl_err
	}
	ev = linux.EPoll_Event{events = {.IN}, data = {fd = signal_fd}}
	if ctl_err := linux.epoll_ctl(epfd, .ADD, signal_fd, &ev); ctl_err != .NONE {
		return ctl_err
	}

	ready: [8]linux.EPoll_Event
	for {
		n, wait_err := linux.epoll_wait(epfd, raw_data(ready[:]), i32(len(ready)), -1)
		if wait_err == .EINTR {
			continue
		}
		if wait_err != .NONE {
			return wait_err
		}
		for i in 0 ..< n {
			_ = ready[i].data.fd // Dispatch Wayland or signal wakeup.
		}
	}
}
```

### 7. Zero-Copy Wayland SHM Buffer (`core:sys/linux`)
**Use when:** Creating the pixel buffers the core draws into, as anonymous shared memory for `wl_shm_pool`, without touching disk.
```odin
import "core:sys/linux"

Shm_Buffer :: struct {
	fd:     linux.Fd,
	pixels: []u8,
}

@(require_results)
shm_buffer_create :: proc(size: int) -> (buf: Shm_Buffer, err: linux.Errno) {
	fd := linux.memfd_create("oshot-frame", {.CLOEXEC}) or_return
	defer if err != .NONE {
		_ = linux.close(fd)
	}
	linux.ftruncate(fd, i64(size)) or_return
	ptr := linux.mmap(0, uint(size), {.READ, .WRITE}, {.SHARED}, fd, 0) or_return
	return Shm_Buffer{fd = fd, pixels = ([^]u8)(ptr)[:size]}, .NONE
}

shm_buffer_destroy :: proc(buf: ^Shm_Buffer) {
	if len(buf.pixels) > 0 {
		_ = linux.munmap(raw_data(buf.pixels), uint(len(buf.pixels)))
	}
	if buf.fd >= 0 {
		_ = linux.close(buf.fd)
	}
	buf^ = {}
}
```

### 8. Strict C Callback Boundary (`proc "c"` & `proc "contextless"`)
**Use when:** A C library calls back into Odin (Windows window procedure, FreeType or HarfBuzz callbacks) without corrupting Odin's `context` or leaking `cstring` pointers.
```odin
import "base:runtime"

Backend_State :: struct {
	ctx: runtime.Context,
}

// Pure callback: no Odin context needed.
on_ping_pure :: proc "contextless" (data: rawptr, serial: u32) {
	_ = data
	_ = serial
}

// Allocating or logging callback: restore the stored Odin context explicitly.
on_name :: proc "c" (data: rawptr, name_cstr: cstring) {
	state := (^Backend_State)(data)
	context = state.ctx
	name := string(name_cstr) // Convert immediately at the FFI boundary.
	_ = name
}
```

### 9. Lazy System Library Binding (`core:dynlib`)
**Use when:** Loading fontconfig, FreeType, HarfBuzz or xkbcommon only when a tool needs them, never at start-up. The field names are the C symbol names; `__handle` holds the library.
```odin
import "core:dynlib"

Fontconfig :: struct {
	__handle:                 dynlib.Library,
	FcInitLoadConfigAndFonts: proc "c" () -> rawptr,
	FcConfigDestroy:          proc "c" (_: rawptr),
}

@(require_results)
load_fontconfig :: proc(fc: ^Fontconfig) -> bool {
	count, ok := dynlib.initialize_symbols(fc, "libfontconfig.so.1")
	return ok && count > 0
}
```

---

## Errors, Persistence, Streams & Concurrency

### 10. Unified Union Error & Rollback `defer` (`or_return` / `#shared_nil`)
**Use when:** A procedure spans OS I/O, allocation and validation and must roll back partial state on failure.
```odin
import "base:runtime"
import "core:os"

Settings_Error :: enum {
	None,
	Corrupt_File,
}

Error :: union #shared_nil {
	Settings_Error,
	os.Error,
	runtime.Allocator_Error,
}

@(require_results)
load_settings_bytes :: proc(path: string, allocator := context.allocator) -> (buf: []byte, err: Error) {
	raw := os.read_entire_file(path, allocator) or_return
	defer if err != nil {
		delete(raw, allocator)
	}
	if len(raw) < 2 {
		return nil, Settings_Error.Corrupt_File
	}
	return raw, nil
}
```

### 11. Crash-Safe Atomic Save (`core:os` 2026 API)
**Use when:** Writing the settings file or a saved screenshot so a crash never leaves a half-written file.
```odin
import "core:os"

@(require_results)
save_atomic :: proc(dir, final_path: string, payload: []byte) -> (err: os.Error) {
	tmp := os.create_temp_file(dir, ".oshot-tmp-*") or_return
	tmp_path := os.name(tmp)
	closed := false
	defer {
		if !closed {
			_ = os.close(tmp)
		}
		if err != nil {
			_ = os.remove(tmp_path)
		}
	}

	_, err = os.write(tmp, payload)
	if err != nil {
		return err
	}
	os.close(tmp) or_return
	closed = true
	return os.rename(tmp_path, final_path)
}
```

### 12. Bounded Stream Copy (`core:io`)
**Use when:** Receiving the captured image from the extension over the socket with a fixed buffer and a hard size limit.
```odin
import "core:io"

copy_bounded :: proc(dst: io.Writer, src: io.Reader, max_bytes: i64) -> (total: i64, err: io.Error) {
	buf: [16 * 1024]byte
	for total < max_bytes {
		want := min(i64(len(buf)), max_bytes - total)
		n, rerr := io.read(src, buf[:want])
		if n > 0 {
			_, werr := io.write_full(dst, buf[:n])
			if werr != nil {
				return total, werr
			}
			total += i64(n)
		}
		if rerr == .EOF {
			return total, nil
		}
		if rerr != nil {
			return total, rerr
		}
	}
	return total, nil
}
```

### 13. Scoped Guards & `-vet-atomic-access` Clean Concurrency (`core:sync`)
**Use when:** A background thread (PNG encoding on save) shares state with the event loop while passing `-vet-atomic-access`.
```odin
import "core:sync"

Shared_State :: struct {
	mu:      sync.Mutex,
	running: bool, // Accessed only via sync.atomic_* everywhere.
	count:   int,
}

increment_safe :: proc(s: ^Shared_State) {
	if sync.mutex_guard(&s.mu) { // Unlocks on scope exit.
		s.count += 1
	}
}

request_stop :: proc "contextless" (s: ^Shared_State) {
	sync.atomic_store_explicit(&s.running, false, .Release)
}

is_running :: proc "contextless" (s: ^Shared_State) -> bool {
	return sync.atomic_load_explicit(&s.running, .Acquire)
}
```

---

## Oshot Core / Backend Shape

### 14. Compile-Time Backend Selection
**Use when:** Wiring the entry point to one OS backend with zero run-time cost. Only one of these files is compiled per build.
```odin
// src/main.odin
package main

import "core:os"

main :: proc() {
	os.exit(run(os.args[1:]))
}
```
```odin
// src/main_linux.odin (compiled only on Linux)
package main

import platform "platform/linux"

run :: proc(args: []string) -> int {
	return platform.run(args)
}
```
```odin
// src/main_windows.odin (compiled only on Windows)
package main

import platform "platform/windows"

run :: proc(args: []string) -> int {
	return platform.run(args)
}
```

### 15. Core Update Contract (backend drives, core never calls back)
**Use when:** Defining what crosses the boundary. Events go in as one batch; the core draws into the slice it is given and returns the dirty area and its requests.
```odin
package editor // core: no OS imports

// 0xAARRGGBB in a u32: the memory layout of wl_shm ARGB8888 and of a 32-bit Windows DIB on little-endian.
Pixels :: struct {
	data:   []u32,
	width:  i32,
	height: i32,
	stride: i32, // In pixels.
}

Rect :: struct {
	x, y, w, h: i32,
}

Pointer_Move :: struct {
	x, y: f32,
}
Pointer_Button :: struct {
	x, y:    f32,
	pressed: bool,
}
Key :: struct {
	action:  Action,
	pressed: bool,
}
Action :: enum u8 {
	None,
	Undo,
	Redo,
	Copy,
	Save,
	Cancel,
}
Event :: union {
	Pointer_Move,
	Pointer_Button,
	Key,
	Text_Run_Ready,
}

Update_Result :: struct {
	dirty:         Rect,
	text_requests: []Text_Request, // Valid until the next update.
	finish:        Action,          // Copy, Save or Cancel ends the session.
}

update :: proc(state: ^State, events: []Event, target: Pixels) -> Update_Result {
	result: Update_Result
	for ev in events {
		switch e in ev {
		case Pointer_Move:
			result.dirty = rect_union(result.dirty, tool_pointer_move(state, e))
		case Pointer_Button:
		case Key:
		case Text_Run_Ready:
		}
	}
	redraw(state, target, result.dirty)
	return result
}
```

### 16. Dirty Rectangle Accumulation
**Use when:** Merging everything that changed in one frame into a single area to redraw and report to the OS.
```odin
rect_union :: proc "contextless" (a, b: Rect) -> Rect {
	if a.w <= 0 || a.h <= 0 {
		return b
	}
	if b.w <= 0 || b.h <= 0 {
		return a
	}
	x0 := min(a.x, b.x)
	y0 := min(a.y, b.y)
	x1 := max(a.x + a.w, b.x + b.w)
	y1 := max(a.y + a.h, b.y + b.h)
	return Rect{x0, y0, x1 - x0, y1 - y0}
}
```

### 17. Text Run Requests & Cache
**Use when:** The core needs text drawn by the OS text engine. It asks for a whole run once, keeps the bitmap, and asks again only when the text or its style changes.
```odin
Text_Request :: struct {
	shape:   Shape_Handle,
	version: u32, // Bumped on every edit; stale answers are ignored.
	text:    string,
	size_px: f32,
	color:   u32,
}

// Filled by the backend, sent back as an event on the next update.
Text_Run_Ready :: struct {
	shape:   Shape_Handle,
	version: u32,
	bitmap:  Pixels, // Premultiplied 0xAARRGGBB, owned by the editor session arena.
}

Text_Cache_Entry :: struct {
	shape:   Shape_Handle,
	version: u32,
	bitmap:  Pixels,
}
```
