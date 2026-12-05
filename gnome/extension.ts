/// <reference path="./gjs.d.ts" />

// Runs inside GNOME Shell: grabs the hotkey, freezes the screen, and hands off to the oshot editor.
import GLib from "gi://GLib";
import Gio from "gi://Gio";
import GdkPixbuf from "gi://GdkPixbuf";
import Cogl from "gi://Cogl";
import Meta from "gi://Meta";
import Shell from "gi://Shell";
import St from "gi://St";
import Clutter from "gi://Clutter";
import {
  Extension,
  InjectionManager,
} from "resource:///org/gnome/shell/extensions/extension.js";
import * as Main from "resource:///org/gnome/shell/ui/main.js";

Gio._promisify(Shell.Screenshot.prototype, "screenshot_stage_to_content");
Gio._promisify(Shell.Screenshot, "composite_to_stream");

const SETTINGS_FILE = GLib.get_user_config_dir() + "/oshot/settings.ini";
const DEFAULT_HOTKEY = "<Shift><Super>s";
const HOTKEY_MAX_BYTES = 64;
// The editor must show all its windows within this time, or the freeze ends.
const HANDOFF_TIMEOUT_MS = 3_000;

// The key the extension reads from the settings file.
const HOTKEY_KEY = "hotkey";
// The application id the editor windows use.
const EDITOR_APP_ID = "oshot";

// The Shell window manager hook that decides whether a window animates in.
interface WindowManagerHooks {
  _shouldAnimateActor(actor: Meta.WindowActor, types: Meta.WindowType[]): boolean;
}

// The screenshot content object exposes its texture beyond Clutter.Content.
interface ScreenshotContent {
  get_texture(): Cogl.Texture;
}

// A monitor's logical rectangle from the Shell layout.
interface MonitorInfo {
  x: number;
  y: number;
  width: number;
  height: number;
}

// A first-frame handler bound to one editor window actor.
interface WindowSignal {
  actor: Meta.WindowActor;
  id: number;
}

// A live handoff from the frozen actor to the editor.
interface Session {
  actor: St.Widget;
  grab: Clutter.Grab;
  timeout: number;
  started: number;
  cancel: Gio.Cancellable;
  proc: Gio.Subprocess | null;
  pid: number;
  monitors: MonitorInfo[];
  scale: number;
  windows: Meta.Window[];
  firstFrames: number;
  mapSignal: number;
  windowSignals: WindowSignal[];
  handedOff: boolean;
  cleaned: boolean;
}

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

export default class Oshot extends Extension {
  declare private _cancel: Gio.Cancellable | null;
  declare private _monitor: Gio.FileMonitor | null;
  declare private _monitorSignal: number | null;
  declare private _settingsSequence: number;
  declare private _actionSignal: number | null;
  declare private _action: number;
  declare private _hotkey: string | null;
  declare private _editorPath: string | null;
  declare private _pathWarned: boolean | null;
  declare private _session: Session | null;
  declare private _starting: boolean | null;
  declare private _warned: boolean | null;
  declare private _errorLogged: boolean | null;
  declare private _motion: InjectionManager | null;

  // Sets up the hotkey, its settings watcher, the editor path and the animation override.
  enable() {
    // This cancellable doubles as the identity of the current enabled session.
    this._cancel = new Gio.Cancellable();
    this._settingsSequence = 0;
    this._monitorSignal = null;
    this._action = Meta.KeyBindingAction.NONE;
    this._hotkey = null;
    this._editorPath = null;
    this._pathWarned = false;
    this._session = null;
    this._starting = false;
    this._warned = false;
    this._errorLogged = false;
    this._actionSignal = global.display.connect(
      "accelerator-activated",
      this._guard((_display: Meta.Display, action: number) => {
        if (this._action !== Meta.KeyBindingAction.NONE && action === this._action) this._freeze().catch(() => this._error());
      }),
    );
    // The CLI writes this file; watching it lets a new hotkey work without logging out.
    this._monitor = Gio.File.new_for_path(SETTINGS_FILE).monitor_file(
      Gio.FileMonitorFlags.NONE,
      this._cancel,
    );
    this._monitorSignal = this._monitor.connect(
      "changed",
      this._guard(() => this._loadSettings()),
    );
    this._loadSettings();
    this._loadEditorPath();
    this._disableOpenAnimation();
  }

  // Overrides the Shell window manager so the editor windows appear without animation.
  private _disableOpenAnimation() {
    const wm = Main.wm as typeof Main.wm & WindowManagerHooks;
    if (typeof wm?._shouldAnimateActor !== "function") return;
    this._motion = new InjectionManager();
    this._motion.overrideMethod(
      wm,
      "_shouldAnimateActor",
      (original: (actor: Meta.WindowActor, types: Meta.WindowType[]) => boolean) =>
        function (this: unknown, actor: Meta.WindowActor, types: Meta.WindowType[]) {
          const window = actor.get_meta_window?.();
          const ours =
            window?.get_client_type() === Meta.WindowClientType.WAYLAND &&
            window.get_wm_class() === EDITOR_APP_ID;
          return ours ? false : original.call(this, actor, types);
        },
    );
  }

  // Reads the editor executable path written by `oshot gnome setup`.
  private _loadEditorPath() {
    const cancel = this._cancel;
    if (!cancel) return;
    const file = Gio.File.new_for_path(this.path + "/oshot-path");
    file.load_contents_async(cancel, (source, result) => {
      if (this._cancel !== cancel) return;
      try {
        const [, bytes] = (source ?? file).load_contents_finish(result);
        this._editorPath = new TextDecoder().decode(bytes).trim() || null;
      } catch (e) {
        this._editorPath = null;
      }
      if (!this._editorPath && !this._pathWarned) {
        this._pathWarned = true;
        console.warn("oshot: oshot-path missing, run 'oshot gnome setup'");
      }
    });
  }

  // Reads the settings file and applies its hotkey.
  private _loadSettings() {
    const cancel = this._cancel;
    if (!cancel) return;
    const sequence = ++this._settingsSequence;
    const file = Gio.File.new_for_path(SETTINGS_FILE);
    file.load_contents_async(cancel, (source, result) => {
      if (this._cancel !== cancel || this._settingsSequence !== sequence) return;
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
    const action = global.display.grab_accelerator(hotkey, Meta.KeyBindingFlags.IGNORE_AUTOREPEAT);
    if (action === Meta.KeyBindingAction.NONE) {
      console.warn(`oshot: could not grab the hotkey ${hotkey}`);
      this._hotkey = null;
      return;
    }
    // Only NORMAL and OVERVIEW keep the hotkey off the lock screen.
    Main.wm.allowKeybinding(
      Meta.external_binding_name_for_action(action),
      Shell.ActionMode.NORMAL | Shell.ActionMode.OVERVIEW,
    );
    this._action = action;
    this._hotkey = hotkey;
  }

  // Captures the screen, shows it frozen, and starts the editor to take over.
  private async _freeze() {
    if (this._session || this._starting || !this._cancel) return;
    this._starting = true;
    const cancel = this._cancel;
    const started = GLib.get_monotonic_time();
    let content: Clutter.Content;
    let scale: number;
    try {
      [content, scale] = await new Shell.Screenshot().screenshot_stage_to_content();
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
    let grab: Clutter.Grab;
    try {
      global.stage.add_child(actor);
      grab = Main.pushModal(actor);
      if (!grab) throw new Error("modal grab failed");
    } catch (e) {
      actor.destroy();
      throw e;
    }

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

    const monitors: MonitorInfo[] = Main.layoutManager.monitors.map((m) => ({
      x: m.x,
      y: m.y,
      width: m.width,
      height: m.height,
    }));
    const session: Session = {
      actor,
      grab,
      timeout: 0,
      started,
      cancel: new Gio.Cancellable(),
      proc: null,
      pid: 0,
      monitors,
      scale,
      windows: [],
      firstFrames: 0,
      mapSignal: 0,
      windowSignals: [],
      handedOff: false,
      cleaned: false,
    };
    this._session = session;

    const path = this._editorPath;
    // Without the editor path the hotkey only freezes; Esc ends it.
    if (!path) return;

    try {
      await this._startHandoff(session, content, path);
    } catch (e) {
      if (this._session === session) this._endSession("freeze-failed");
    }
  }

  // Starts the editor, sends the capture, and starts the handoff timer.
  private async _startHandoff(session: Session, content: Clutter.Content, path: string) {
    // The map handler watches for the editor's own windows before they can appear.
    session.mapSignal = global.window_manager.connect(
      "map",
      this._guard((_wm, windowActor: Meta.WindowActor) => {
        const window = windowActor.get_meta_window?.();
        if (!window || Number(window.get_pid?.()) !== session.pid) return;
        session.windows.push(window);
        const id = windowActor.connect(
          "first-frame",
          this._guard(() => {
            session.firstFrames += 1;
            if (session.firstFrames >= session.monitors.length) this._handoff();
          }),
        );
        session.windowSignals.push({actor: windowActor, id});
      }),
    );

    const launcher = new Gio.SubprocessLauncher({flags: Gio.SubprocessFlags.STDIN_PIPE});
    launcher.setenv("WAYLAND_DISPLAY", GLib.getenv("WAYLAND_DISPLAY") ?? "wayland-0", true);
    const proc = launcher.spawnv([path, "edit"]);
    session.proc = proc;
    session.pid = Number(proc.get_identifier());

    proc.wait_async(
      session.cancel,
      this._guard((_p, result) => {
        try {
          proc.wait_finish(result);
        } catch (e) {
          // The wait was cancelled during teardown.
        }
        // Handoff or teardown already cleared the session; only report a real exit.
        if (this._session !== session) return;
        const status = proc.get_if_exited() ? `exit ${proc.get_exit_status()}` : "signal";
        console.warn(`oshot: editor exited before handoff (${status})`);
        this._endSession("editor-exited");
      }),
    );

    let pixbuf: GdkPixbuf.Pixbuf | null;
    try {
      const texture = (content as unknown as ScreenshotContent).get_texture();
      const png = Gio.MemoryOutputStream.new_resizable();
      // Call through the class so the promisified wrapper keeps its `this`.
      const Screenshot = Shell.Screenshot as unknown as {
        composite_to_stream(
          texture: Cogl.Texture,
          x: number,
          y: number,
          width: number,
          height: number,
          scale: number,
          cursor: Cogl.Texture | null,
          cursorX: number,
          cursorY: number,
          cursorScale: number,
          stream: Gio.OutputStream,
        ): Promise<GdkPixbuf.Pixbuf | null>;
      };
      pixbuf = await Screenshot.composite_to_stream(
        texture,
        0,
        0,
        -1,
        -1,
        session.scale,
        null,
        0,
        0,
        1,
        png,
      );
      png.close(null);
    } catch (e) {
      if (this._session !== session) return;
      console.warn(`oshot: capture stream failed: ${e}`);
      this._endSession("capture-stream-failed");
      return;
    }
    if (this._session !== session) return;

    if (
      !pixbuf ||
      pixbuf.get_n_channels() !== 4 ||
      pixbuf.get_bits_per_sample() !== 8 ||
      !pixbuf.get_has_alpha()
    ) {
      this._endSession("bad-pixbuf");
      return;
    }

    const pixels = pixbuf.read_pixel_bytes();
    const header = new ArrayBuffer(28 + session.monitors.length * 20 + 4);
    const view = new DataView(header);
    const magic = new Uint8Array(header);
    magic[0] = 0x4f; // O
    magic[1] = 0x53; // S
    magic[2] = 0x48; // H
    magic[3] = 0x54; // T
    view.setUint32(4, 1, true);
    view.setUint32(8, pixbuf.get_width(), true);
    view.setUint32(12, pixbuf.get_height(), true);
    view.setUint32(16, pixbuf.get_rowstride(), true);
    view.setFloat32(20, session.scale, true);
    view.setUint32(24, session.monitors.length, true);
    let offset = 28;
    for (let i = 0; i < session.monitors.length; i++) {
      const m = session.monitors[i];
      view.setInt32(offset, m.x, true);
      view.setInt32(offset + 4, m.y, true);
      view.setInt32(offset + 8, m.width, true);
      view.setInt32(offset + 12, m.height, true);
      view.setUint32(offset + 16, i === Main.layoutManager.primaryIndex ? 1 : 0, true);
      offset += 20;
    }
    view.setUint32(offset, pixels.get_size(), true);

    const input = Gio.MemoryInputStream.new_from_bytes(new GLib.Bytes(magic));
    input.add_bytes(pixels);
    const pipe = proc.get_stdin_pipe();
    if (!pipe) {
      this._endSession("write-failed");
      return;
    }
    pipe.splice_async(
      input,
      Gio.OutputStreamSpliceFlags.CLOSE_SOURCE | Gio.OutputStreamSpliceFlags.CLOSE_TARGET,
      GLib.PRIORITY_DEFAULT,
      session.cancel,
      this._guard((_stream, result) => {
        try {
          pipe.splice_finish(result);
        } catch (e) {
          if (this._session === session) this._endSession("write-failed");
        }
      }),
    );

    session.timeout = GLib.timeout_add(GLib.PRIORITY_DEFAULT, HANDOFF_TIMEOUT_MS, () => {
      session.timeout = 0;
      if (session.windows.length >= session.monitors.length) {
        console.log("oshot: handoff without first-frame");
        this._handoff();
      } else {
        this._endSession("handoff-timeout");
      }
      return GLib.SOURCE_REMOVE;
    });
  }

  // Removes the frozen actor once the editor has drawn, and focuses the editor.
  private _handoff() {
    const session = this._session;
    if (!session) return;
    this._session = null;
    this._teardown(session);
    session.cancel.cancel();
    session.handedOff = true;

    const monitor = global.display.get_current_monitor();
    let target: Meta.Window | null = null;
    for (const window of session.windows) {
      if (window.get_monitor() === monitor) {
        target = window;
        break;
      }
    }
    if (!target && session.windows.length > 0) target = session.windows[0];
    if (target) {
      try {
        target.activate(global.get_current_time());
      } catch (e) {
        // Activation is best effort.
      }
    }
    const elapsed = (GLib.get_monotonic_time() - session.started) / 1000;
    console.log(`oshot: handoff in ${elapsed.toFixed(1)} ms`);
  }

  // Ends the frozen session; safe to call more than once.
  private _endSession(reason: string) {
    const session = this._session;
    if (!session) return;
    this._session = null;
    this._teardown(session);
    session.cancel.cancel();
    if (session.proc && !session.handedOff) {
      try {
        session.proc.send_signal(15);
      } catch (e) {
        // The editor already exited.
      }
    }
    const elapsed = (GLib.get_monotonic_time() - session.started) / 1000;
    console.log(`oshot: session ended (${reason}) after ${elapsed.toFixed(1)} ms`);
  }

  // Removes the actor, modal grab, timeout and signal handlers once.
  private _teardown(session: Session) {
    if (session.cleaned) return;
    session.cleaned = true;
    if (session.timeout) {
      GLib.Source.remove(session.timeout);
      session.timeout = 0;
    }
    if (session.mapSignal !== 0) {
      global.window_manager.disconnect(session.mapSignal);
      session.mapSignal = 0;
    }
    for (const signal of session.windowSignals) {
      try {
        signal.actor.disconnect(signal.id);
      } catch (e) {
        // The actor may already be gone.
      }
    }
    session.windowSignals.length = 0;
    try {
      Main.popModal(session.grab);
    } catch (e) {
      // The grab may already be released.
    }
    try {
      session.actor.destroy();
    } catch (e) {
      // The actor may already be destroyed.
    }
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
    this._motion?.clear();
    this._cancel?.cancel();
    if (this._monitor && this._monitorSignal !== null) this._monitor.disconnect(this._monitorSignal);
    this._monitor?.cancel();
    if (this._actionSignal !== null) global.display.disconnect(this._actionSignal);
    if (this._action !== Meta.KeyBindingAction.NONE) global.display.ungrab_accelerator(this._action);
    this._cancel = null;
    this._monitor = null;
    this._monitorSignal = null;
    this._actionSignal = null;
    this._action = Meta.KeyBindingAction.NONE;
    this._hotkey = null;
    this._editorPath = null;
    this._pathWarned = null;
    this._session = null;
    this._starting = null;
    this._warned = null;
    this._errorLogged = null;
    this._motion = null;
  }
}
