# M9: Windows backend

First read `.agents/prompts/COMMON.md` and follow it throughout. The design is
decided: build exactly what this prompt says. This milestone must be built and
tested on Windows 10 or 11 with Odin and the MSVC linker installed.

## Goal

The same Oshot editor on Windows, using only Windows' own features: a small
resident process owns the hotkey, captures all monitors, shows topmost
fullscreen windows with the captured pixels (the freeze), runs the shared
editor core, and copies or saves. The core (`settings`, `raster`, `editor`)
does not change, except the accelerator parser in step 2.

## Contracts from M1–M8 you rely on

- Core: `settings` (`load`, `format`, `set`, keys), `editor.init(s, image,
  screens, ui_scale, allocator, bitmap_allocator)`, `update` → `Update_Result`
  (`dirty`, `finish`, `cursor`, `text_requests`), `render(s, target, origin,
  area)`, `export_png`, `save_png`, `Event` (`Pointer_Move`,
  `Pointer_Button`, `Key_Press` with `key`, `char`, `text`, `ctrl`, `shift`,
  `alt`, `Text_Ready`), `Cursor`, `destroy`.
- `src/main.odin` portable CLI with `Command` and usage.

If any of these differ in the code, stop and report.

## Read

- `docs/ARCHITECTURE.md` section 6 ("Platform split", "Keeping the boundary
  free", "Built-in features per OS").
- `/usr/local/Odin/core/sys/windows/` (or the Odin install on Windows):
  `user32.odin`, `gdi32.odin`, `kernel32.odin`, `shell32.odin`,
  `advapi32.odin`, `ole32.odin`. Use these bindings; add only what is missing.
- `src/platform/linux/edit_linux.odin`: the order of the editor session.

## Files

Create (every file ends in `_windows.odin`, `package platform_windows`):
- `src/main_windows.odin` (`package main`)
- `src/platform/windows/daemon_windows.odin` — single instance, hotkey, message loop
- `src/platform/windows/capture_windows.odin` — monitors and screen capture
- `src/platform/windows/screen_windows.odin` — frozen windows, painting
- `src/platform/windows/input_windows.odin` — mouse, keyboard, cursor
- `src/platform/windows/clipboard_windows.odin`
- `src/platform/windows/text_windows.odin` — DirectWrite + Direct2D text runs
- `src/platform/windows/com_windows.odin` — minimal COM bindings
- `src/platform/windows/setup_windows.odin` — `windows setup` / `remove`
- `src/platform/windows/paths_windows.odin`
- `src/settings/accelerator.odin`, `src/settings/accelerator_test.odin`
- `docs/feature/windows.md`

Change:
- `src/main.odin` (commands and usage), `justfile` (a `build-windows`
  recipe), `docs/ARCHITECTURE.md` section 6 table rows for Windows capture
  and present, to match what is built.

Touch no other file. Do not change any `_linux.odin` file.

## Steps

1. **Commands.** On Windows: `daemon` (the resident process), `windows setup`
   (start at login and start now), `windows remove`, plus the portable
   `settings` and `version`. Usage text lists only the commands of the OS it
   runs on.
2. **Accelerator parser (core).** `settings.parse_accelerator(text) ->
   (a: Accelerator, ok: bool)` with `Accelerator :: struct { ctrl, shift,
   alt, super: bool, key: string }`, for GTK syntax: any number of
   `<Ctrl>`/`<Control>`, `<Shift>`, `<Alt>`, `<Super>` (case-insensitive),
   then one key name (`a`–`z`, `0`–`9`, `F1`–`F24`, `Print`, `Space`). Tests
   for every modifier spelling and invalid inputs. Windows maps it to
   `MOD_CONTROL|MOD_SHIFT|MOD_ALT|MOD_WIN|MOD_NOREPEAT` and a virtual key.
3. **Daemon.** `SetProcessDpiAwarenessContext(PER_MONITOR_AWARE_V2)` first.
   Single instance with a named mutex `Local\oshot-daemon`; a second start
   exits 0. A message-only window (`HWND_MESSAGE`) receives `WM_HOTKEY`.
   Watch the settings folder with `FindFirstChangeNotificationW` and wait with
   `MsgWaitForMultipleObjects` (no polling); on change reload the hotkey and
   re-register it. If `RegisterHotKey` fails, show one `MessageBoxW`:
   `Oshot could not register the hotkey <hotkey>. Another app uses it. Change it with: oshot settings set hotkey "<Ctrl>Print"`.
4. **Capture.** On the hotkey: `EnumDisplayMonitors` for the monitor rects
   (physical pixels), one top-down 32-bit DIB section covering the virtual
   screen (`SM_XVIRTUALSCREEN`, …), `BitBlt` from `GetDC(nil)` with
   `SRCCOPY | CAPTUREBLT`, release the DC. Force alpha to 0xFF. Monitor slices
   are the monitor rects minus the virtual screen origin. `ui_scale` is the
   DPI of the monitor under the cursor / 96 (`GetDpiForMonitor` from
   shcore; add the binding if missing). Log the capture time with
   `OutputDebugStringW`.
5. **Freeze windows.** Per monitor: `WS_POPUP`, `WS_EX_TOPMOST |
   WS_EX_TOOLWINDOW`, exactly the monitor rect, its own top-down DIB section
   of the slice size (the core draws into it; this is the `raster.Pixels`
   target). First paint copies the slice. `ShowWindow` all, then
   `SetForegroundWindow` on the window under the cursor (allowed right after
   `WM_HOTKEY`). `WM_PAINT` `BitBlt`s only the invalid rect from the DIB.
6. **Editor loop.** On each input message, build events, call `update`,
   serve text requests (step 8), `render` the dirty rect into each affected
   window's DIB, `InvalidateRect` that rect. One buffer per window is enough
   (GDI copies on paint), so no pending-damage pair is needed.
7. **Input.** `WM_MOUSEMOVE`, `WM_LBUTTONDOWN` / `UP` (with `SetCapture` /
   `ReleaseCapture`), positions mapped to capture pixels by adding the
   window's slice origin. `WM_KEYDOWN` → `Key` for Escape, Enter, arrows,
   Delete, Backspace, letters for shortcuts (`char` lower-case, modifiers
   from `GetKeyState`); `WM_CHAR` → `text` runes (UTF-16 surrogate pairs
   joined). `WM_SETCURSOR` sets `IDC_CROSS`, `IDC_SIZEALL`, `IDC_SIZENS`,
   `IDC_SIZEWE`, `IDC_SIZENWSE`, `IDC_SIZENESW` or `IDC_ARROW` from the last
   `Update_Result.cursor`.
8. **Text (DirectWrite + Direct2D on a WIC bitmap).** In
   `com_windows.odin`, declare only the interfaces and methods used, with
   vtables in the exact order of the Windows SDK headers (`dwrite.h`,
   `d2d1.h`, `wincodec.h`); every unused slot is a `rawptr` placeholder so
   the order stays right. Factories: `DWriteCreateFactory(SHARED)`,
   `D2D1CreateFactory(SINGLE_THREADED)`, `CoCreateInstance(CLSID_WICImagingFactory)`.
   Per run: `IDWriteTextLayout` for size, a WIC bitmap
   `GUID_WICPixelFormat32bppPBGRA` of that size, `CreateWicBitmapRenderTarget`,
   `DrawTextLayout` with `D2D1_DRAW_TEXT_OPTIONS_ENABLE_COLOR_FONT`, then
   `Lock` and copy the premultiplied pixels into a `raster.Pixels` bitmap
   allocated with the bitmap allocator. Release every COM object you create,
   in reverse order. Font: `Segoe UI`, falling back through DirectWrite's
   system fallback (emoji come from `Segoe UI Emoji` automatically).
9. **Copy.** `export_png`; `OpenClipboard(window)`, `EmptyClipboard`, set
   the registered format `PNG` (the PNG bytes in a `GMEM_MOVEABLE`
   `HGLOBAL`) and `CF_DIBV5` (BGRA, `BI_BITFIELDS`, alpha mask) for apps that
   do not read PNG; `CloseClipboard`. Windows keeps the data, so the session
   ends right away: destroy the windows and free all session memory; the
   daemon keeps running.
10. **Save.** Empty `save_dir` → `SHGetKnownFolderPath(FOLDERID_Screenshots)`
    (free it with `CoTaskMemFree`); then `save_png`.
11. **Setup.** `windows setup`: write the settings file if missing with
    `hotkey = <Ctrl>Print` (Win+Shift+S belongs to the Snipping Tool),
    add `HKCU\Software\Microsoft\Windows\CurrentVersion\Run\Oshot` =
    `"<exe>" daemon`, and start the daemon detached. `windows remove`:
    delete the Run value and signal the running daemon to exit (post
    `WM_CLOSE` to its message window, found by class name `OshotDaemon`).
12. **Paths.** Settings: `%APPDATA%\oshot\settings.ini`.
13. **Build.** `just build-windows` runs `odin build src -out:build/oshot.exe
    -subsystem:windows` with the vet flags; the `daemon` must not open a
    console window. Change `just check` and `just test` so they skip
    `src/platform/windows` on Linux and `src/platform/linux` on Windows (use
    just's `os()` function); every other package is checked on both. On
    Windows, run `just` from Git Bash so the recipes' bash scripts work.
14. **Docs.** `docs/feature/windows.md`: install, setup, the default hotkey
    and why it differs, keys, where files go, uninstall.

## Avoid

- Do not use any Linux file, Wayland type or GNOME idea here; this backend is
  written fresh.
- Do not poll in the daemon; wait on messages and the change notification.
- Do not keep the capture, DIBs or text factories alive between sessions;
  only the message window, the mutex and the hotkey live in the daemon.
- Do not guess COM vtable order; copy it from the SDK headers and say which
  header version you used in the report.
- Do not leak GDI objects or COM references: every `Create*`, `Get*DC` and
  `AddRef` has its matching release on every path.
- Do not block the message loop with PNG encoding longer than needed; it runs
  once per copy.

## Check

- On Windows: `just fmt`, `just check`, `just test`, `just build-windows`.
- Manual on Windows: `oshot windows setup`; the hotkey freezes all monitors
  instantly (report the capture time); select, draw, text with an emoji,
  blur; copy and paste into Paint and into a chat app; save; Esc. Task
  Manager shows one small `oshot.exe` between screenshots; its memory returns
  to the same value after each session (report the numbers).
- On Linux, `just check` and `just test` still pass (no Linux file changed).
