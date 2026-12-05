/// <reference path="./gjs.d.ts" />

// Runs inside GNOME Shell: grabs the hotkey and shows the frozen screen as one actor.
import GLib from "gi://GLib";
import Gio from "gi://Gio";
import Meta from "gi://Meta";
import Shell from "gi://Shell";
import St from "gi://St";
import Clutter from "gi://Clutter";
import { Extension } from "resource:///org/gnome/shell/extensions/extension.js";
import * as Main from "resource:///org/gnome/shell/ui/main.js";

Gio._promisify(Shell.Screenshot.prototype, "screenshot_stage_to_content");

const SETTINGS_FILE = GLib.get_user_config_dir() + "/oshot/settings.ini";
const DEFAULT_HOTKEY = "<Shift><Super>s";
const HOTKEY_MAX_BYTES = 64;
// Safety net: a freeze never stays longer than this without an editor.
const FREEZE_TIMEOUT_MS = 30_000;

// The key the extension is shown on, as a GTK accelerator.
const HOTKEY_KEY = "hotkey";

// Reads the hotkey from settings text using the same rules as the Odin settings parser.
// A missing or invalid value gives the default.
function parseHotkey(text: string): {hotkey: string; warn: boolean} {
  const hotkeys: string[] = [];
  for (const rawLine of text.split("\n")) {
    const line = (rawLine.endsWith("\r") ? rawLine.slice(0, -1) : rawLine).replace(
      /^[ \t]+|[ \t]+$/g,
      "",
    );
    if (line === "" || line[0] === "#") continue;
    const equals = line.indexOf("=");
    if (equals < 0) {
      // A malformed line cannot be parsed, so fall back to the default.
      return {hotkey: DEFAULT_HOTKEY, warn: true};
    }
    const key = line.slice(0, equals).replace(/^[ \t]+|[ \t]+$/g, "");
    const value = line.slice(equals + 1).replace(/^[ \t]+|[ \t]+$/g, "");
    if (key === HOTKEY_KEY) hotkeys.push(value);
  }
  // The last occurrence wins, matching the Odin parser.
  if (hotkeys.length === 0) return {hotkey: DEFAULT_HOTKEY, warn: false};
  const value = hotkeys[hotkeys.length - 1];
  if (!validHotkey(value)) return {hotkey: DEFAULT_HOTKEY, warn: true};
  return {hotkey: value, warn: false};
}

// A hotkey is 1–64 bytes of printable non-space ASCII.
function validHotkey(value: string): boolean {
  if (value.length < 1 || value.length > HOTKEY_MAX_BYTES) return false;
  for (let i = 0; i < value.length; i++) {
    const code = value.charCodeAt(i);
    if (code < 0x21 || code > 0x7e) return false;
  }
  return true;
}

// A live frozen screen: the actor, its grab, its safety timeout and when it started.
interface Session {
  actor: St.Widget;
  grab: Clutter.Grab;
  timeout: number;
  started: number;
}

export default class Oshot extends Extension {
  declare private _cancel: Gio.Cancellable | null;
  declare private _monitor: Gio.FileMonitor | null;
  declare private _actionSignal: number | null;
  declare private _action: number;
  declare private _hotkey: string | null;
  declare private _session: Session | null;
  declare private _starting: boolean | null;
  declare private _warned: boolean | null;
  declare private _errorLogged: boolean | null;

  // Sets up the hotkey, its settings watcher and its handler.
  enable() {
    // This cancellable doubles as the identity of the current enabled session.
    this._cancel = new Gio.Cancellable();
    this._action = Meta.KeyBindingAction.NONE;
    this._hotkey = null;
    this._session = null;
    this._starting = false;
    this._warned = false;
    this._errorLogged = false;
    this._actionSignal = global.display.connect(
      "accelerator-activated",
      this._guard((_display: Meta.Display, action: number) => {
        if (action === this._action) this._freeze().catch(() => this._error());
      }),
    );
    // The CLI writes this file; watching it lets a new hotkey work without logging out.
    this._monitor = Gio.File.new_for_path(SETTINGS_FILE).monitor_file(
      Gio.FileMonitorFlags.NONE,
      this._cancel,
    );
    this._monitor.connect(
      "changed",
      this._guard((_monitor, _file, _other, event: Gio.FileMonitorEvent) => {
        if (
          event === Gio.FileMonitorEvent.CHANGES_DONE_HINT ||
          event === Gio.FileMonitorEvent.CREATED ||
          event === Gio.FileMonitorEvent.DELETED
        )
          this._loadSettings();
      }),
    );
    this._loadSettings();
  }

  // Reads the settings file and applies its hotkey.
  private _loadSettings() {
    const cancel = this._cancel;
    const file = Gio.File.new_for_path(SETTINGS_FILE);
    file.load_contents_async(cancel, (source, result) => {
      if (this._cancel !== cancel) return;
      let text = "";
      try {
        const [, bytes] = (source ?? file).load_contents_finish(result);
        text = new TextDecoder().decode(bytes);
      } catch (e) {
        // A missing or unreadable file means the defaults.
      }
      const {hotkey, warn} = parseHotkey(text);
      if ((warn || text === "") && !this._warned) {
        this._warned = true;
        console.warn("oshot: using the default hotkey");
      }
      this._applyHotkey(hotkey);
    });
  }

  // Grabs a new hotkey, releasing the old one first; a repeated hotkey is a no-op.
  private _applyHotkey(hotkey: string) {
    if (hotkey === this._hotkey) return;
    if (this._action !== Meta.KeyBindingAction.NONE) {
      global.display.ungrab_accelerator(this._action);
      this._action = Meta.KeyBindingAction.NONE;
    }
    const action = global.display.grab_accelerator(
      hotkey,
      Meta.KeyBindingFlags.IGNORE_AUTOREPEAT,
    );
    if (action === Meta.KeyBindingAction.NONE) {
      console.warn(`oshot: could not grab the hotkey ${hotkey}`);
      this._hotkey = null;
      return;
    }
    // Only NORMAL and OVERVIEW keep the hotkey off the lock screen.
    Main.wm.allowKeybinding(Meta.external_binding_name_for_action(action), Shell.ActionMode.NORMAL | Shell.ActionMode.OVERVIEW);
    this._action = action;
    this._hotkey = hotkey;
  }

  // Captures the screen and shows it frozen above everything.
  private async _freeze() {
    if (this._session || this._starting || !this._cancel) return;
    this._starting = true;
    const cancel = this._cancel;
    const started = GLib.get_monotonic_time();
    let content: Clutter.Content;
    try {
      [content] = await new Shell.Screenshot().screenshot_stage_to_content();
    } catch (e) {
      console.warn("oshot: capture failed");
      this._starting = false;
      return;
    }
    // disable() or a second hotkey may have run while the capture was in flight.
    if (this._cancel !== cancel || cancel.is_cancelled()) {
      this._starting = false;
      return;
    }
    this._starting = false;

    const actor = new St.Widget({reactive: true, can_focus: true});
    actor.set_content(content);
    actor.add_constraint(
      new Clutter.BindConstraint({
        source: global.stage,
        coordinate: Clutter.BindCoordinate.ALL,
      }),
    );
    global.stage.add_child(actor);
    const grab = Main.pushModal(actor);

    actor.connect(
      "key-press-event",
      this._guard((_actor, event: Clutter.Event) => {
        if (event.get_key_symbol() === Clutter.KEY_Escape) this._endSession("cancelled");
        return Clutter.EVENT_STOP;
      }),
    );
    actor.connect("button-press-event", this._guard(() => Clutter.EVENT_STOP));

    const elapsed = (GLib.get_monotonic_time() - started) / 1000;
    console.log(`oshot: frozen in ${elapsed.toFixed(1)} ms`);

    const timeout = GLib.timeout_add(GLib.PRIORITY_DEFAULT, FREEZE_TIMEOUT_MS, () => {
      this._endSession("timeout");
      return GLib.SOURCE_REMOVE;
    });
    this._session = {actor, grab, timeout, started};
  }

  // Ends the frozen session; safe to call more than once.
  private _endSession(reason: string) {
    const session = this._session;
    if (!session) return;
    this._session = null;
    if (session.timeout) GLib.Source.remove(session.timeout);
    Main.popModal(session.grab);
    session.actor.destroy();
    const elapsed = (GLib.get_monotonic_time() - session.started) / 1000;
    console.log(`oshot: session ended (${reason}) after ${elapsed.toFixed(1)} ms`);
  }

  // Catch errors from shell event callbacks.
  private _guard<Args extends unknown[], Result>(callback: (...args: Args) => Result) {
    return (...args: Args) => {
      try {
        return callback(...args);
      } catch (e) {
        this._error();
      }
    };
  }

  // Log an unexpected error once per enable.
  private _error() {
    if (this._cancel && !this._cancel.is_cancelled() && !this._errorLogged) {
      this._errorLogged = true;
      console.warn("oshot: unexpected error");
    }
  }

  // Ends the session and restores the Shell exactly as before enable().
  disable() {
    this._endSession("disabled");
    this._cancel?.cancel();
    this._monitor?.cancel();
    if (this._actionSignal !== null) global.display.disconnect(this._actionSignal);
    if (this._action !== Meta.KeyBindingAction.NONE) global.display.ungrab_accelerator(this._action);
    this._cancel = null;
    this._monitor = null;
    this._actionSignal = null;
    this._action = Meta.KeyBindingAction.NONE;
    this._hotkey = null;
    this._session = null;
    this._starting = null;
    this._warned = null;
    this._errorLogged = null;
  }
}
