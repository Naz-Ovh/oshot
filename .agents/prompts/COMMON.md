# Rules for every Oshot milestone

You are the worker on one Oshot milestone. Your milestone prompt says what to
build. This file says how to work. Read it fully before you start, and follow
it in every step.

## 1. Read before you write

1. `AGENTS.md` — project rules. They are binding.
2. `.agents/docs/ODIN_RULES.md` — detailed Odin rules.
3. `.agents/docs/ODIN_PATTERNS.md` — patterns to copy for hard problems.
4. `docs/ARCHITECTURE.md` — the design. Do not change the design.
5. Every file your milestone prompt names under "Read".
6. The code that earlier milestones built. Your prompt names the contracts it
   relies on. If the real code differs from what the prompt says, stop and
   report the difference. Do not adapt the design on your own.

## 2. Facts you must check, never guess

- **Odin APIs:** before calling any `core:` or `vendor:` procedure you have not
  used in this repo, open its source under `/usr/local/Odin/core/` or
  `/usr/local/Odin/vendor/` and read its signature. Odin changes often; your
  memory of it is out of date. The new `core:os` returns `os.Error` and takes
  an explicit allocator. Never use `core:os/old`.
- **Wayland protocols:** take opcodes and argument order from the protocol XML
  (`wayland.xml`, `xdg-shell.xml`, `viewporter.xml`, `xdg-output-unstable-v1.xml`,
  `cursor-shape-v1.xml`) on gitlab.freedesktop.org, or from opaste's
  `src/gui/protocol_linux.odin`. Never invent an opcode.
- **GNOME Shell APIs:** use only the calls listed in `docs/ARCHITECTURE.md`
  section 9 or named in your prompt. If you need another, read the GNOME Shell
  51 source first.
- **opaste** (`/mnt/Projects/project/personal/clipboard-manager`) is a
  read-only reference. Copy from it when your prompt says so. Never edit it,
  import it or link to it.

## 3. Quality bar

You are writing production code for a tool people use all day. Correct and
clean beats fast to write, every time.

- **No leaks.** Every allocation has an owner and a matching free or arena
  destroy. Every fd is closed, every `mmap` unmapped, every Wayland object
  destroyed. Tests run with `ODIN_TEST_FAIL_ON_BAD_MEMORY=true`, and debug
  builds report leaks; both must be clean.
- **No slow shortcuts.** No per-pixel procedure calls through a boundary, no
  full-screen redraw when a rectangle changed, no allocation inside a frame or
  inside a pixel loop, no O(n²) where a single pass works, no sleeping or
  polling loops. Hot loops work on slices with bounds you computed once.
- **No silent failures.** Every error is returned or handled on purpose.
  `_ =` is allowed only for cleanup calls whose failure cannot be acted on
  (closing an fd during teardown), never for work results.
- **Validate input from outside the process** (stdin, files, the compositor)
  before using it: sizes, counts, overflow in `width * height * 4`, and
  lengths that must match.
- **Never block the GNOME Shell main loop.** In the extension, all I/O is
  asynchronous, every async operation has a `Gio.Cancellable`, and every
  timeout is removed in `disable()`. The extension never loops over pixel data
  in JavaScript.
- **Privacy:** never log screenshot content, clipboard content
  or file contents. Log sizes and timings only.
- **Small files:** 300–500 lines is the sweet spot, 800 is the hard cap. Split
  by responsibility when a file grows.
- **Comments:** one line above each procedure and type saying what it is for.
  Longer explanations go to `docs/code/<topic>.md`.
- **Tests:** every core procedure with logic gets `@(test)` cases beside it
  (`*_test.odin`), covering edges: empty input, zero sizes, maximum sizes,
  clipping at the image border, and bad input.
- **Exactly what the prompt asks.** No extra features, no speculative
  abstractions, no renames of existing code, no new dependencies. If you see a
  better way, finish the task as written and put the idea in your report.

## 4. Layout

```text
src/
  main.odin              package main: CLI parsing, portable
  main_linux.odin        Linux entry: calls the Linux backend
  settings/              core: settings parse and format
  raster/                core: Pixels, Rect, drawing, conversion
  editor/                core: editor state, events, tools, update
  platform/linux/        Linux backend (all files end in _linux.odin)
    wayland/             Wayland wire protocol (copied from opaste)
gnome/                   GNOME extension source (TypeScript)
build/                   build output (git-ignored)
docs/                    ARCHITECTURE.md, docs/code/, docs/feature/
```

Core packages (`settings`, `raster`, `editor`) never import `platform/*`, never
use `foreign`, and have no `_linux.odin` / `_windows.odin` files. They may use
Odin's portable standard library.

## 5. Checks

Run these before you report. All must pass with no warnings:

```bash
just fmt
just check
just test
```

`just check` builds the extension too. If your milestone has a manual check,
describe exactly what you saw.

If a check fails because of your change, fix the cause. If it still fails
after two honest tries, stop and report it. Never weaken a test, a type, a vet
flag or a limit to make a check pass.

## 6. Rules

- Work only in this repository. Keep any uncommitted changes you find, and
  never include them in your commits.
- Do not push, and do not start other agents.

## 7. Commit after every finished target

A target is one numbered step of your prompt, or one feature inside it that
works on its own (for example "settings parser with tests", "extension
freeze", "pen tool"). Commit each target as soon as it is done:

1. `just fmt`, `just check` and `just test` pass.
2. `git status` and `git diff`: review your own changes.
3. Stage only the files of this target by name (`git add <paths>`). Never
   `git add -A` or `git add .`.
4. Commit with a Conventional Commits message:
   `<type>(<scope>): <summary in the imperative, under 72 characters>`.
   Types: `feat`, `fix`, `refactor`, `test`, `docs`, `build`, `chore`.
   Scopes: `core`, `settings`, `raster`, `editor`, `linux`, `windows`,
   `gnome`, `repo`. Add a short body when the summary is not enough.
   Example: `feat(gnome): freeze the screen on the hotkey`.
5. No `Co-Authored-By` lines and no "generated by" lines naming any AI.
6. Never commit with failing checks, and never use `--no-verify`. If the
   pre-commit hook fails, fix the cause and commit again.

Never amend or rewrite a commit you already made; fix forward with a new
commit.
- Do not install system packages. `npm ci` inside `gnome/` is allowed because
  `just check` runs it.
- Leave no extra files: no notes, logs, backups or test scripts in the repo.
- Write docs in short, plain English. Docs describe how things work, never
  decisions or history.

## 8. Report

When you finish or get stuck, reply with only this block, filled in, in one
code block:

```text
=== WORKER REPORT <milestone> ===
Status: done | partial | blocked
Summary: <one or two sentences>
Commits:
- <short hash> <message>
Files:
- <path>: <what changed>
Checks:
- just fmt: <pass or fail>
- just check: <pass or fail, last lines of output if it failed>
- just test: <pass or fail, last lines of output if it failed>
- manual: <what you did and saw, or not applicable>
Differences from the prompt: <each one and why, or none>
Problems: <anything wrong, unexpected or unfinished, or none>
Ideas: <better approaches you noticed but did not build, or none>
Questions: <what you need answered, or none>
=== END REPORT ===
```
