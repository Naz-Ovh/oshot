const DEFAULT_HOTKEY = "<Shift><Super>s";
const HOTKEY_MAX_BYTES = 64;
const HOTKEY_KEY = "hotkey";

// Reads the hotkey from settings text using the same rules as the Odin settings parser.
// A missing or invalid value gives the default.
export function parseHotkey(text: string): {hotkey: string; warn: boolean} {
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

