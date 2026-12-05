# M1: Foundation and instant freeze

First read `.agents/prompts/COMMON.md` and follow it throughout. The design is
decided: build exactly what this prompt says.

## Goal

Set up the Oshot repository and prove the most important promise: pressing the
hotkey freezes the screen instantly. At the end of M1:

- `just fmt`, `just check` and `just test` work and pass.
- `oshot gnome setup` installs and enables the GNOME extension and creates the
  settings file. `oshot gnome remove` undoes it.
- With the extension loaded, the hotkey from the settings file shows a frozen
  copy of the whole screen over all monitors at once. Esc removes it. The
  extension logs how long the freeze took.

There is no editor yet. M2 adds it.

## Read

- `docs/ARCHITECTURE.md` sections 2, 3, 4 and 9.
- opaste, read-only, at `/mnt/Projects/project/personal/clipboard-manager`:
  - `justfile`, `lefthook.yml`, `odinfmt.json`, `ols.json`, `.gitignore`
  - `gnome/package.json`, `gnome/package-lock.json`, `gnome/rolldown.config.mjs`,
    `gnome/tsconfig.json`, `gnome/gjs.d.ts`, `gnome/.gitignore`,
    `gnome/metadata.json`, `gnome/extension.ts`
  - `src/main.odin` (CLI shape and the debug leak report)
  - `src/app/paths_linux.odin`, `src/app/gnome_linux.odin`,
    `src/app/gsettings_linux.odin`, and `write_file_if_changed` (find it with
    `rg -n "write_file_if_changed ::" src`)

## Files

Create:

- `justfile`, `lefthook.yml`, `odinfmt.json`, `ols.json`, `.gitignore`
- `gnome/package.json`, `gnome/package-lock.json`, `gnome/rolldown.config.mjs`,
  `gnome/tsconfig.json`, `gnome/gjs.d.ts`, `gnome/.gitignore`,
  `gnome/metadata.json`, `gnome/extension.ts`
- `src/main.odin`, `src/main_linux.odin`
- `src/settings/settings.odin`, `src/settings/settings_test.odin`
- `src/platform/linux/paths_linux.odin`
- `src/platform/linux/files_linux.odin`
- `src/platform/linux/gsettings_linux.odin`
- `src/platform/linux/gnome_linux.odin`
- `docs/code/settings.md`

Touch no other file.

## Steps

Commit targets (see `COMMON.md` section 7): steps 1–3 together are the first
target, because `just check` needs `src/main.odin`. Then one commit each for
step 4, step 5 and step 6. Run `lefthook install` once after creating
`lefthook.yml`, so the pre-commit hook checks every commit.

### 1. Tooling

1. Copy opaste's `odinfmt.json`, `ols.json` and `gnome/.gitignore` unchanged.
2. `.gitignore`: copy opaste's, then remove the Trakit comment wording
   ("Trakit keeps its DB ...") but keep the `.env` lines.
3. `lefthook.yml`: copy opaste's, but keep only the `odin-check` and
   `odin-test` jobs. Remove the Trakit job.
4. `justfile`: copy opaste's and change:
   - title comment `# oshot — Task Runner`, `bin := "oshot"`;
   - in `gnome-extension`, the marker file is
     `gnome/node_modules/.oshot-package-lock`;
   - `release` uses `-o:speed -lto:thin -min-link-libs` and does not call
     `unlink-libm`;
   - delete the `patchelf` variable, the `unlink-libm` recipe and the `size`
     recipe;
   - `install` installs to `~/.local/bin/oshot` and prints
     `installed ~/.local/bin/oshot; run 'oshot gnome setup' and log out and in`.
   Keep `check`, `test`, `fmt`, `build`, `run`, `clean` exactly as opaste has
   them (with `src := "src"`).
5. `gnome/package.json`: copy opaste's, set `"name": "oshot-gnome-extension"`.
   Keep the exact dependency versions. Copy `gnome/package-lock.json` and
   change only the two `"name"` fields at the top from
   `opaste-gnome-extension` to `oshot-gnome-extension`.
6. `gnome/rolldown.config.mjs`, `gnome/tsconfig.json`, `gnome/gjs.d.ts`: copy
   unchanged.
7. `gnome/metadata.json`:
   ```json
   {
     "uuid": "oshot@oshot",
     "name": "Oshot",
     "description": "Instant screen freeze and capture for the Oshot screenshot editor.",
     "shell-version": ["51"]
   }
   ```

### 2. Settings (core package `settings`)

`src/settings/settings.odin`, `package settings`. Portable: it may import
`core:os`, `core:strings`, `core:unicode/utf8`, nothing platform-specific.

The settings file is UTF-8 text with one `key = value` per line.

Rules:
- Split lines on `\n`; drop one trailing `\r` from each line.
- Trim spaces and tabs from both ends of each line.
- Skip empty lines and lines whose first character is `#`.
- Split at the **first** `=`. Trim key and value. A line without `=` is an
  error with its 1-based line number.
- Keys are case-sensitive. Unknown keys are ignored, so newer files still load
  in older versions.
- If a key appears twice, the last one wins.
- Missing keys keep their default.

Known keys in M1:

| Key | Type | Default | Valid when |
| --- | --- | --- | --- |
| `hotkey` | GTK accelerator string | `<Shift><Super>s` | 1–64 bytes, printable ASCII (0x21–0x7E), no spaces |

API:

```odin
// Settings holds every user setting with its value or default.
Settings :: struct {
	hotkey: string, // Owned by the allocator passed to parse or load.
}

Settings_Error :: enum u8 {
	None,
	Missing_Equals,
	Bad_Hotkey,
	Not_Utf8,
}

// Error carries a settings failure, a file failure or an allocation failure.
Error :: union #shared_nil {
	Settings_Error,
	os.Error,
	runtime.Allocator_Error,
}

DEFAULT_HOTKEY :: "<Shift><Super>s"

// Returns settings with every default, cloned into allocator.
@(require_results)
defaults :: proc(allocator := context.allocator) -> (s: Settings, err: runtime.Allocator_Error)

// Parses settings text. On error, line is the 1-based line that failed (0 if none) and nothing stays allocated.
@(require_results)
parse :: proc(text: string, allocator := context.allocator) -> (s: Settings, line: int, err: Error)

// Loads the file at path; a missing file gives the defaults.
@(require_results)
load :: proc(path: string, allocator := context.allocator) -> (s: Settings, line: int, err: Error)

// Formats settings as file text with a comment line above each key.
@(require_results)
format :: proc(s: Settings, allocator := context.allocator) -> (text: string, err: runtime.Allocator_Error)

// Frees what parse, load or defaults allocated.
destroy :: proc(s: ^Settings, allocator := context.allocator)
```

- `parse` validates UTF-8 first (`Not_Utf8`), then lines.
- On any error, free what was allocated before returning (use
  `defer if err != nil`).
- `load` reads with `os.read_entire_file(path, context.temp_allocator)`; on
  `os.General_Error.Not_Exist` (check the exact error name in
  `/usr/local/Odin/core/os/`) it returns `defaults`.
- `format` output, exactly:
  ```text
  # Oshot settings. One "key = value" per line.

  # Global shortcut that starts a screenshot, as a GTK accelerator.
  hotkey = <Shift><Super>s
  ```

`src/settings/settings_test.odin`: table-driven tests with the tracking
allocator (pattern 3 in ODIN_PATTERNS) for: empty text gives defaults;
comments and blank lines; CRLF; spaces around `=`; a value containing `=`
(`hotkey = a=b` is valid and gives `a=b`); duplicate key keeps the last;
unknown key ignored; missing `=` gives `Missing_Equals` with the right line;
empty hotkey, 65-byte hotkey, hotkey with a space and a non-ASCII hotkey give
`Bad_Hotkey`; invalid UTF-8 gives `Not_Utf8`; `format` then `parse` gives the
same settings; every error path leaks nothing.

`docs/code/settings.md`: the file location (`$XDG_CONFIG_HOME/oshot/settings.ini`,
default `~/.config/oshot/settings.ini`), the format rules above, and the key
table. Say that the GNOME extension parses the same file for `hotkey` with the
same rules.

### 3. Entry point

`src/main.odin`, `package main`, portable:

```odin
Command :: enum u8 {
	None,
	Gnome_Setup,
	Gnome_Remove,
	Version,
}

VERSION :: "0.1.0"
```

- `parse_args(args: []string) -> Command`: `gnome setup`, `gnome remove`,
  `version`; anything else is `.None`.
- `run(args) -> int`: `.None` prints usage to stderr and returns 2;
  `.Version` prints `oshot 0.1.0`; the others call `run_platform(command)`.
- Usage text:
  ```text
  usage: oshot <command>

  commands:
    gnome setup    install and enable the GNOME extension (log out and in after)
    gnome remove   disable and remove the GNOME extension
    version        print the version
  ```
- Copy opaste's `run_with_leak_report` and `main` exactly (debug builds
  report leaks).
- `defer free_all(context.temp_allocator)` at the top of `run`.

`src/main_linux.odin`, `package main`:
- `import platform "platform/linux"`
- `run_platform :: proc(command: Command) -> int` calls
  `platform.gnome_setup()` or `platform.gnome_remove()`, prints the result
  messages (below) and returns 0, or prints `oshot: gnome: <error>` to stderr
  and returns 1.

Add `src/main_test.odin` only if you need it; `parse_args` tests are welcome
there.

### 4. Linux backend: paths, files, gsettings

All files in `src/platform/linux/` use `package platform_linux` and end in
`_linux.odin`.

`paths_linux.odin`: copy opaste's `base_dir`, `config_dir` and
`gnome_extension_dir`, with:
- `GNOME_EXTENSION_UUID :: "oshot@oshot"`
- `config_dir` → `<XDG_CONFIG_HOME or ~/.config>/oshot`
- `settings_path(allocator) -> (path: string, ok: bool)` →
  `<config_dir>/settings.ini`
- `gnome_extension_dir` → `<XDG_DATA_HOME or ~/.local/share>/gnome-shell/extensions/oshot@oshot`

`files_linux.odin`: copy opaste's `write_file_if_changed` (writes only when
the content differs, creates parent directories as opaste does).

`gsettings_linux.odin`: copy opaste's `gsettings_linux.odin` unchanged except
the package name. Keep its tests if it has a test file (copy it as
`gsettings_linux_test.odin`).

### 5. Linux backend: GNOME setup

`gnome_linux.odin`:

```odin
GNOME_METADATA :: #load("../../../build/gnome-extension/metadata.json", string)
GNOME_EXTENSION :: #load("../../../build/gnome-extension/extension.js", string)

Gnome_Setup_Result :: enum {
	Unchanged,
	Installed,
	Updated,
}

Gnome_Error :: enum u8 {
	None,
	No_Home,
	Enable_Failed,
}

Error :: union #shared_nil {
	Gnome_Error,
	settings.Error,
	os.Error,
	runtime.Allocator_Error,
}

// Installs the embedded extension, writes the settings file if missing, and enables the extension.
@(require_results)
gnome_setup :: proc() -> (result: Gnome_Setup_Result, err: Error)

// Disables and removes the extension; the settings file stays.
@(require_results)
gnome_remove :: proc() -> Error
```

`gnome_setup`, in this order:
1. Write `metadata.json` and `extension.js` into the extension directory with
   `write_file_if_changed`, tracking `Installed` / `Updated` / `Unchanged` as
   opaste's `install_extension_files` does.
2. Write `oshot-path` in the same directory: the absolute path of the running
   executable from `os.get_executable_path(context.temp_allocator)`, followed
   by `\n`. A changed path also counts as `Updated`.
3. If the settings file does not exist, create `config_dir` and write
   `settings.format(settings.defaults())` to it. Never overwrite an existing
   settings file.
4. Enable the extension exactly as opaste's `gnome_setup` does with
   `update_gsettings_list` on `enabled-extensions` and `disabled-extensions`,
   and turn `disable-user-extensions` off when it is on. On failure print
   `oshot: GNOME extension installed, but enabling it failed: <message>` and
   return `.Enable_Failed`.

`gnome_remove`: remove the UUID from `enabled-extensions`, then delete the
extension directory (a missing directory is fine). Do not touch the settings
file.

Messages printed by `run_platform`:
- Installed: `oshot: GNOME extension installed and enabled. Log out and back in once so GNOME Shell loads it.`
- Updated: `oshot: GNOME extension updated. Log out and back in so GNOME Shell loads the new version.`
- Unchanged: `oshot: GNOME setup is already up to date.`
- Removed: `oshot: GNOME extension removed.`

### 6. The extension (`gnome/extension.ts`)

Structure it like opaste's extension: one default-exported class extending
`Extension`, every field nulled in `disable()`, every callback wrapped so an
exception is logged once and never escapes into the Shell. Log lines start with
`oshot: `.

At module level:

```ts
Gio._promisify(Shell.Screenshot.prototype, "screenshot_stage_to_content");
```

Constants:

```ts
const SETTINGS_FILE = GLib.get_user_config_dir() + "/oshot/settings.ini";
const DEFAULT_HOTKEY = "<Shift><Super>s";
// Safety net: a freeze never stays longer than this without an editor.
const FREEZE_TIMEOUT_MS = 30_000;
```

**Hotkey.**
- `enable()` creates `this._cancel = new Gio.Cancellable()`, connects once to
  `global.display` signal `accelerator-activated`
  (`(_display, action) => ...`), starts a `Gio.FileMonitor` on
  `SETTINGS_FILE` (`monitor_file` with `this._cancel`), and loads the settings.
- Load: `Gio.File.new_for_path(SETTINGS_FILE).load_contents_async(this._cancel, cb)`.
  Decode with `new TextDecoder().decode(bytes)`. Parse with the exact rules of
  step 2, reading only `hotkey`. A missing file, a read error or an invalid
  value gives `DEFAULT_HOTKEY`; log `oshot: using the default hotkey` once in
  that case.
- Apply: if the hotkey equals the grabbed one, do nothing. Otherwise ungrab
  the old action (`global.display.ungrab_accelerator(action)`), then
  `const action = global.display.grab_accelerator(hotkey, Meta.KeyBindingFlags.IGNORE_AUTOREPEAT)`.
  If `action === Meta.KeyBindingAction.NONE`, log
  `oshot: could not grab the hotkey <hotkey>` and keep no action. Otherwise
  `Main.wm.allowKeybinding(Meta.external_binding_name_for_action(action), Shell.ActionMode.NORMAL | Shell.ActionMode.OVERVIEW)`.
  These modes keep the hotkey off the lock screen.
- File monitor `changed`: reload only on `Gio.FileMonitorEvent.CHANGES_DONE_HINT`,
  `CREATED` or `DELETED`.
- In `accelerator-activated`, call `_freeze()` only if `action` equals the
  grabbed action.

**Freeze (`_freeze`, async).**
1. If a session is active or a freeze is starting, return.
2. `const started = GLib.get_monotonic_time()`.
3. `const [content] = await new Shell.Screenshot().screenshot_stage_to_content()`.
   Wrap in try/catch: on error log `oshot: capture failed` and return.
4. If `this._cancel` changed or is cancelled (disable ran during the await),
   return without showing anything.
5. Create the frozen actor:
   ```ts
   const actor = new St.Widget({ reactive: true, can_focus: true });
   actor.set_content(content);
   actor.add_constraint(new Clutter.BindConstraint({
     source: global.stage,
     coordinate: Clutter.BindCoordinate.ALL,
   }));
   global.stage.add_child(actor);
   const grab = Main.pushModal(actor);
   ```
6. Connect `key-press-event` on the actor: Escape
   (`event.get_key_symbol() === Clutter.KEY_Escape`) ends the session with
   reason `cancelled`. Every key press returns `Clutter.EVENT_STOP`. Connect
   `button-press-event` to return `Clutter.EVENT_STOP`.
7. Log `oshot: frozen in <ms> ms` with
   `(GLib.get_monotonic_time() - started) / 1000` rounded to one decimal.
8. Add `GLib.timeout_add(GLib.PRIORITY_DEFAULT, FREEZE_TIMEOUT_MS, ...)` that
   ends the session with reason `timeout` and returns `GLib.SOURCE_REMOVE`.
9. Store `{actor, grab, timeout, started}` as the session.

**End session (`_endSession(reason)`).** Idempotent. Remove the timeout if it
is still set, `Main.popModal(grab)`, `actor.destroy()`, clear the session,
log `oshot: session ended (<reason>) after <ms> ms`.

**`disable()`.** End the session with reason `disabled`, cancel
`this._cancel`, cancel the file monitor, disconnect the
`accelerator-activated` handler, ungrab the action if any, and null every
field. After `disable()` the Shell must be exactly as before `enable()`.

## Avoid

- Do not bind the hotkey with `Main.wm.addKeybinding`: it needs a compiled
  GSettings schema. Use `grab_accelerator` as written.
- Do not use `Shell.Screenshot.screenshot()` or `composite_to_stream` in M1:
  they encode a PNG and are slow. M1 shows the GPU texture directly.
- Do not read or loop over pixels in JavaScript.
- Do not use synchronous Gio calls (`load_contents`, `replace_contents`) in the
  extension; they block the Shell.
- Do not forget `Main.popModal`: a leaked modal grab locks the desktop.
- Do not hard-code `~/.config`; use `XDG_CONFIG_HOME` in Odin and
  `GLib.get_user_config_dir()` in the extension.
- Do not let `#load` paths drift: `src/platform/linux/gnome_linux.odin` is
  three directories below the repo root, so the path starts with `../../../`.
- Do not create a `settings` value with string literals pointing into static
  memory; `destroy` must be able to free every string.
- Do not use `core:os/old`, `do`, or `using` on parameters.

## Check

- `just fmt`, `just check`, `just test`: all pass.
- `just build && ./build/oshot version` prints `oshot 0.1.0`.
- `./build/oshot` with no arguments prints the usage and exits with code 2.
- Manual (describe what you saw in the report):
  1. `just install && oshot gnome setup` prints the "installed" message.
     `~/.config/oshot/settings.ini` exists with the default text, and
     `~/.local/share/gnome-shell/extensions/oshot@oshot/` holds
     `metadata.json`, `extension.js` and `oshot-path`.
  2. Running `oshot gnome setup` again prints "already up to date".
  3. After logging out and in: Shift+Super+S freezes the whole screen at once,
     on every monitor. The mouse still moves; clicks and keys do nothing
     except Esc, which removes the freeze.
  4. The log shows `oshot: frozen in <ms> ms` and
     `oshot: session ended (cancelled) ...`. Report the frozen time.
  5. Change `hotkey` in the settings file to `<Shift><Super>x` and save: the
     new key freezes, the old one does not, without logging out.
  6. `oshot gnome remove` removes the extension directory and keeps the
     settings file.

If you cannot log out and in from your environment, do steps 1, 2 and 6, and
say in the report that steps 3–5 need the user.
