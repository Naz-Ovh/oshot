# Agent Rules

Oshot is a screenshot and annotation tool written in Odin. Linux (Wayland,
GNOME first) now, Windows later. Read [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md)
before any work.

## Important Rules — Must Follow

- **Coding Style:** Avoid unnecessary complexity. Never take the short, easy path over a proper implementation. Avoid tricks; implement things properly using structural abstractions rather than random helper functions.
- **Code File Size:** Sweet spot is 300–500 lines; hard cap is 800 lines. When a file exceeds the sweet spot, find logical seams to split it.
- **Feature Implementation:** Focus on what you were asked to build. If a simpler, better, or more modern approach exists, tell the user and ask for permission before switching.
- **Code Documentation:** Prefer one-line comments for functions, methods, classes, and types. Multi-line comments are acceptable for complex items, capped at 5 lines in code files. Put detailed documentation in `docs/code/*.md` and `docs/feature/*.md`.
- **Docs Describe, Never Decide:** Docs say how things work and how they are built. Never write decisions, approvals, rejected options or their history in docs.
- **English Clarity:** Write unambiguous English in docs and chat responses. Keep paragraphs short with proper punctuation, sentence breaks, and formatting for an enjoyable reading experience.
- **Refactoring:** Only change what you were asked to change. Never silently modify vulnerabilities, security loopholes, outdated code, or unused code—flag them and ask first.
- **Dependencies:** Never add or install a dependency silently; ask first. Prefer modern toolchains and the latest dependencies over older or slower ones (bleeding-edge or less-stable dependencies are acceptable).
- **Separate From opaste:** Oshot may copy code from opaste (`../clipboard-manager`), but never imports it, links it, or depends on it at run time.

# ODIN coding rules - Must follow
- **Instant Freeze & Smooth Frames:** Nothing slow runs between the hotkey and the frozen screen. The editor redraws only damaged rectangles, paces frames with the OS frame callback, never copies pixels, and does no heap allocation per frame (reset `context.temp_allocator` per frame).
- **Core / Backend Isolation:** Core packages are OS-agnostic: no `foreign` imports, no OS APIs, no `_linux.odin` / `_windows.odin` files; Odin's portable stdlib (`core:os`, `core:time`, `core:mem`) is allowed. OS code lives only in one backend package per OS. Backends import and drive the core; the core never imports or calls a backend. Backends never share code.
- **Zero-Cost Platform Boundary:** Select the backend at compile time with file suffixes or `#+build` tags, never through procedure-pointer tables. Cross the boundary with big pieces of work: one `update` per event batch, one present per frame, whole text runs. The core draws straight into the OS pixel buffer it is handed.
- **Zero Idle Cost & No Busy Loops:** No Oshot process runs between screenshots on Linux. While running, block on OS events (`epoll` on Linux, the message loop on Windows); never poll or sleep-loop. The editor allocates its memory per capture and releases it on close (`vmem.arena_destroy`).
- **Native Per-OS Features:** Linux is Wayland only—never add X11 code or bindings. Windows uses its built-in APIs (Win32, Windows.Graphics.Capture or DXGI, DirectWrite). Never add GTK, Qt, SDL, Electron or WebView, and never bundle one OS's libraries onto another.
- **No Distro Assumptions:** Load only libraries every desktop distro ships (with `core:dynlib`, lazily); never rely on distro packages, paths or package managers.
- **Explicit Allocators & Arenas:** Group lifetimes with `core:mem/virtual` arenas and `context.temp_allocator`. Allocating procs accept `allocator := context.allocator` and pair resources with immediate `defer`. Enable `mem.Tracking_Allocator` under `when ODIN_DEBUG`.
- **Modern 2026 Odin Only:** Target `odin dev-2026-12+`. Use new `core:os` (explicit allocator, returns `os.Error`; never `core:os/old` or `(data, bool)`). Use `#+build`/`#+private`/`#+vet` tags, never `//+`. Ban `do` and `using` statements/params (`using` on struct fields only).
- **Data-Oriented Flat Layouts:** Use flat contiguous storage (`[]T`, `[dynamic]T`, `#soa`, `core:container/small_array`) and generational index handles—never raw pointers into resized arrays or linked lists. Shapes are a tagged `union` in a flat list; use `switch`, not OOP/vtables.
- **Explicit Errors & Valid Zero-Init:** Make `T{}` a valid initial state. Return named `(value, Error)` or `(value, bool)` and propagate with `or_return`, `or_else`, `or_break`, `or_continue`. Mark fallible/allocating procs `@(require_results)`. Zero hidden control flow or allocations.
- **Idiomatic Style & Exhaustive Switches:** Use `Ada_Case` types, `snake_case` procs/vars/fields/packages, `SCREAMING_SNAKE_CASE` constants, hard tabs, trailing commas on multiline literals, no unnecessary semicolons. Keep `switch` exhaustive on enums/unions (`#partial switch` only when intentional).
- **Mandatory Vet & Test Gate:** Every change must pass `just check` (`odin check` on `src` and on every package below it with `-no-entry-point`, flags `-vet -vet-style -vet-semicolon -vet-tabs -vet-using-param -vet-nil-deref -vet-uninitialized -vet-atomic-access -disallow-do -warnings-as-errors`) and `just test` (`odin test` on every package that has a `*_test.odin` file, same flags plus `-define:ODIN_TEST_FAIL_ON_BAD_MEMORY=true`). Release builds use `-o:speed` `-lto:thin -min-link-libs`.
- **Strict C FFI:** Isolate `foreign` bindings in dedicated backend files, convert `cstring`/`[^]T` to Odin `string`/`[]T` at the boundary, prefer `proc "contextless"` callbacks.
- **GNOME Extension Stays Small:** The TypeScript extension (built with Rolldown) only binds the hotkey, captures, shows the frozen view, sends the image and hands off. No annotation logic. Never block the Shell main loop; do slow work asynchronously.
- **Verify Local Stdlib & Stay Flat:** Never guess `core:`/`vendor:` signatures—check `/usr/local/Odin/core/` and `/usr/local/Odin/vendor/`. Never guess GNOME Shell APIs—check the Shell source for the running version. Keep packages flat and single-purpose; implement strictly what the plan specifies without speculative abstractions.

> **Detailed Reference:** Read [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) for system design, [`.agents/docs/ODIN_RULES.md`](.agents/docs/ODIN_RULES.md) on any confusion or major decisions, and [`.agents/docs/ODIN_PATTERNS.md`](.agents/docs/ODIN_PATTERNS.md) for hard-scenario standards. Run `just check` and `just test` as the verification gate.
