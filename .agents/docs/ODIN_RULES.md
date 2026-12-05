# Odin Engineering Rules — Detailed Reference

Project targets: **instant freeze** on the hotkey, **smooth drawing** at 4K and high refresh rates, **0% idle CPU**, **small idle RSS**, **Wayland-only on Linux** (never X11), and an **OS-agnostic core** with one native backend per OS (Windows later).
Toolchain: **Odin `dev-2026-12`+** (`/usr/local/Odin`). Patterns distilled from `odin-lang/Odin` (`core/`), `odin-lang/examples`, `DanielGavin/ols`, data-oriented Odin practice, and opaste.

---

## 1. Instant Freeze & Smooth Frames
- Between the hotkey and the frozen screen, do only the capture and the frozen view. Settings loading, font loading, editor start and image transfer happen after the freeze is visible.
- The editor redraws only the damaged rectangle of each frame and reports it to the OS (`wl_surface.damage_buffer` on Wayland, the invalidated rect on Windows).
- Pace drawing with the OS frame signal (`wl_surface.frame` on Wayland). Never draw faster than the display, and never block waiting for a frame.
- Use two pixel buffers so the core never draws into a buffer the OS is still showing.
- No heap allocation per frame. Per-frame scratch goes in `context.temp_allocator`, reset with `free_all(context.temp_allocator)` at the end of each frame.
- Expensive effects (blur, pixelate, text rasterizing) are computed once when their shape changes and cached as bitmaps.

## 2. Core / Backend Isolation
- **Core packages** (shapes, tools, selection, undo, rasterizer, toolbar, layout math, shortcuts, export, settings) are 100% OS-agnostic.
- Core packages contain no `foreign` imports, no OS API calls, no `_linux.odin` / `_windows.odin` files and no `when ODIN_OS` branches.
- Core packages may use Odin's portable standard library: `core:os`, `core:time`, `core:mem`, `core:math`, `core:image/png`, `core:container/*`, and so on.
- **Backend packages** hold all OS code, one package per OS. A backend imports the core; the core never imports a backend.
- Backends never import or call each other, even when they do similar things.
- Adding an OS means adding one backend package and one entry point. The core does not change.

## 3. Zero-Cost Platform Boundary
- Select the backend at compile time: OS file suffixes (`_linux.odin`, `_windows.odin`) or top-of-file `#+build` tags in backend packages and in the entry point. A build for one OS contains no code for another.
- Never select the platform through a struct of procedure pointers or any runtime check.
- The backend owns the event loop. It translates OS events into core events, calls `core.update` once per batch, presents only the dirty rectangle, then serves the requests the core returned.
- The core never calls back into the backend. When it needs OS work (text rasterizing), it returns a request in its update result.
- Never cross the boundary per pixel, per line or per glyph. Text is requested as whole runs and cached by the core.
- Never copy pixels across the boundary. The backend hands the core a slice over the OS's own buffer (`wl_shm` memory, a Windows DIB section); the core draws into it in place.

## 4. Zero Idle Cost & No Busy Loops
- No Oshot process runs between screenshots on Linux. The GNOME extension starts `oshot edit` per capture.
- While running, block on OS event primitives (`epoll` on Linux over the Wayland fd, signal fd and clipboard send fds; the message loop on Windows). **Never** use polling loops, sleep timers or busy-waits.
- The editor's memory (pixel buffers, shapes, text caches) lives only while the editor is open. After a copy, release it before serving the clipboard.
- On close, destroy the editor arena (`vmem.arena_destroy`), unmap buffers and close fds so RSS returns to idle level.

## 5. Native Per-OS Features
- Linux: **Wayland only** (`xdg-shell`, `wl_shm`, `wl_data_device`, `wp_fractional_scale_v1`, `wp_viewporter`, and on non-GNOME compositors `ext-image-copy-capture-v1` and `zwlr-layer-shell-v1`). **Never** add X11 code, fallbacks or `vendor:x11` imports.
- Linux text and keyboard: fontconfig, HarfBuzz, FreeType and xkbcommon, loaded lazily with `core:dynlib`.
- Windows: Win32 windows and messages, `RegisterHotKey`, Windows.Graphics.Capture or DXGI Desktop Duplication, DirectWrite, the Win32 clipboard. Prefer `vendor:windows` bindings when they exist.
- Never add GTK, Qt, SDL, Electron or WebView. Never bundle one OS's libraries onto another.
- No distro assumptions: no distro packages, hard-coded distro paths or package-manager calls. Use only libraries every desktop distro ships.

## 6. Lifetime-Grouped Memory & Explicit Allocators
- Group allocations by lifetime using `core:mem/virtual` arenas (`vmem.Arena`) and `context.temp_allocator` rather than scattered per-item `new`/`free`.
- Typical lifetimes: process (CLI and clipboard serving), editor session (one capture), frame (temp allocator).
- Every allocating procedure accepts an explicit `allocator := context.allocator` (or `^vmem.Arena`) and pairs resource acquisition with an immediate `defer`.
- In debug builds (`when ODIN_DEBUG`), run under `mem.Tracking_Allocator` and report leaks and bad frees on shutdown. Keep the tracking in its own always-compiled procedure: if `core:mem` is used only inside a `when ODIN_DEBUG` block, non-debug builds fail the vet gate with "'mem' declared but not used".
  ```odin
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
  		os.exit(exit_code) // os.exit skips defers, so call it only after the report ran.
  	}
  }
  ```

## 7. Modern 2026 Odin Only (No Legacy Idioms)
- Use the modernized `core:os` API where allocating calls take an explicit allocator and return `os.Error`:
  ```odin
  data := os.read_entire_file(path, context.temp_allocator) or_return
  ```
  **Never** import `core:os/old` or assume legacy `(data, bool)` signatures.
- Use `#+build`, `#+private` and `#+vet` file tags at the top of files; never use deprecated `//+` tags.
- Never use `using` as a statement or procedure parameter modifier (`using` is allowed only for deliberate struct field embedding). Never use the `do` keyword.

## 8. Data-Oriented Flat Layouts & Handles
- Favor contiguous, cache-friendly storage (`[]T`, `[dynamic]T`, `#soa`, fixed arrays, `core:container/small_array`) over pointer graphs or linked lists.
- Shapes are a tagged `union` stored in one flat list in drawing order. Refer to a shape by a generational handle, never by a raw pointer into a growing array.
- Undo and redo store compact edit records (add, remove, change), not full copies of the shape list.
- Model polymorphism with tagged `union` and `enum` + `switch`, not class hierarchies or vtables.

## 9. Explicit Error Flow & Valid Zero-Initialization
- Design structs so zero-initialization (`T{}`) is a valid, safe initial state whenever possible.
- Return `(value, Error)` or `(value, bool)` with named return values and propagate failures with `or_return`, `or_else`, `or_break` and `or_continue`.
- Mark allocating or fallible procedures `@(require_results)` when discarding the result causes leaks or silent failures. Keep control flow transparent—no hidden work or implicit heap allocations.

## 10. Official Odin Style & Exhaustive Matching
- Naming: `Ada_Case` for types, structs, enums and unions; `snake_case` for procedures, variables, fields and packages; `SCREAMING_SNAKE_CASE` for constants.
- Formatting: indent strictly with hard tabs (`\t`), use trailing commas on multiline literals and parameter lists, and omit unnecessary semicolons.
- Keep `switch` statements exhaustive on enums and unions; use `#partial switch` only when intentionally matching a subset.

## 11. Mandatory Strict Vetting & Build Gate
- Every code change must pass strict compiler vetting with zero warnings:
  ```bash
  just check   # odin check src, then each package below it with -no-entry-point, using -vet -vet-style -vet-semicolon -vet-tabs -vet-using-param -vet-nil-deref -vet-uninitialized -vet-atomic-access -disallow-do -warnings-as-errors
  ```
- Cover core logic with focused `@(test)` procedures passing `just test` (`odin test` per package with the same flags and `-define:ODIN_TEST_FAIL_ON_BAD_MEMORY=true`, so leaks fail tests).
- The core is tested without any OS: feed it events and a plain pixel slice, then check shapes, dirty rectangles and pixels.
- Build release binaries with `-o:speed`, `-lto:thin` and `-min-link-libs`. Drawing speed matters more than binary size here.

## 12. Strict C FFI Boundaries
- Isolate `foreign` C bindings and `core:dynlib` symbol tables in dedicated backend files. Convert `cstring`, `[^]T` and `rawptr` to Odin `string` and `[]T` immediately at the boundary.
- In `proc "c"` callbacks, prefer `proc "contextless"` when Odin context features are not needed; otherwise restore an explicit context (`context = runtime.default_context()` or a stored context).

## 13. GNOME Extension
- The extension is TypeScript built with Rolldown into one GJS module. It binds the hotkey, captures, shows the frozen view, starts `oshot edit`, writes the capture to its stdin and removes the frozen view at handoff. It holds no annotation logic.
- Never block the GNOME Shell main loop: use asynchronous I/O and cancellables, and give every capture a timeout.
- Disable window open animations only for the `oshot` app ID, and restore every hook on `disable()`.

## 14. Verify Before Using, Keep Packages Flat & Follow the Plan
- Never guess `core:` or `vendor:` signatures from training data—read `/usr/local/Odin/core/` or `/usr/local/Odin/vendor/` before calling unfamiliar procedures.
- Never guess GNOME Shell, Mutter or Wayland protocol APIs—read the source or protocol XML for the version in use.
- Keep packages flat, small and single-purpose. Implement strictly what the current plan specifies without unrequested abstractions or speculative boilerplate.

---

> **Hard & Complex Scenarios:** Follow the reference patterns in [`ODIN_PATTERNS.md`](ODIN_PATTERNS.md).
