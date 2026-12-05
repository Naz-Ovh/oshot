package editor

import "../raster"

MAX_SCREENS :: 16

// Pointer and drag positions are in capture pixels (f32 for sub-pixel input).
Point :: [2]f32

// Pointer_Move reports a new pointer position.
Pointer_Move :: struct {
	pos: Point,
}

// Pointer_Button reports a left-button press or release.
Pointer_Button :: struct {
	pos:     Point,
	pressed: bool, // left button only
}

// Key names the logical keys the editor acts on.
Key :: enum u8 {
	None,
	Escape,
	Enter,
	Left,
	Right,
	Up,
	Down,
	Char,
	Delete,
	Backspace,
}

// Key_Press is one logical key with its modifiers.
Key_Press :: struct {
	key:   Key,
	char:  rune, // lower-case for Key.Char
	ctrl:  bool,
	shift: bool,
	alt:   bool,
}

// Event is one input event handed to the editor.
Event :: union {
	Pointer_Move,
	Pointer_Button,
	Key_Press,
}

// Finish names the action that ends the session.
Finish :: enum u8 {
	None,
	Copy,
	Save,
	Cancel,
}

// Cursor names match the cursor-shape protocol; the backend maps them.
Cursor :: enum u8 {
	Crosshair,
	Move,
	Resize_NS,
	Resize_EW,
	Resize_NWSE,
	Resize_NESW,
	Default,
}

// Update_Result reports what a batch of events changed.
Update_Result :: struct {
	dirty:  raster.Rect, // capture pixels; empty when nothing changed
	finish: Finish,
	cursor: Cursor,
}

// Handle names the part of the selection under the pointer.
Handle :: enum u8 {
	None,
	Inside,
	N,
	S,
	E,
	W,
	NE,
	NW,
	SE,
	SW,
}

// Drag tracks the pointer drag in progress.
Drag :: struct {
	active:    bool,
	handle:    Handle, // None = creating a new selection
	start:     Point,
	start_sel: raster.Rect,
}

// State holds the whole editor view; the backend owns one instance.
State :: struct {
	image:        raster.Pixels, // the capture, read-only
	screens:      [MAX_SCREENS]raster.Rect, // monitor slices in capture pixels
	screen_count: int,
	ui_scale:     f32, // capture pixels per logical pixel
	selection:    raster.Rect, // empty = none
	drag:         Drag,
	pointer:      Point,
	cursor:       Cursor,
	border:       i32,
	handle_size:  i32,
	hit_radius:   i32,
}

// Prepares a state over image; screens are the monitor slices.
init :: proc(s: ^State, image: raster.Pixels, screens: []raster.Rect, ui_scale: f32) {
	s^ = {}
	s.image = image
	s.screen_count = min(len(screens), MAX_SCREENS)
	for r, i in screens {
		if i >= MAX_SCREENS {
			break
		}
		s.screens[i] = r
	}
	s.ui_scale = ui_scale
	s.border = ui_size(1, ui_scale)
	s.handle_size = ui_size(8, ui_scale)
	s.hit_radius = ui_size(10, ui_scale)
	s.cursor = .Crosshair
}

// Rounds a logical size into capture pixels, never below 1.
ui_size :: proc "contextless" (logical: f32, ui_scale: f32) -> i32 {
	value := i32(logical * ui_scale + 0.5)
	return max(value, 1)
}
