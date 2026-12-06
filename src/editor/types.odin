package editor

import "../raster"
import "base:runtime"

MAX_SCREENS :: 16
// Maximum text requests returned from one update.
MAX_TEXT_REQUESTS :: 32

// Pointer and drag positions are in capture pixels (f32 for sub-pixel input).
Point :: [2]f32

// Pointer_Move reports a new pointer position.
Pointer_Move :: struct {
	pos: Point,
}

// Mouse_Button names a pointer button.
Mouse_Button :: enum u8 {
	Left,
	Right,
	Middle,
}

// Pointer_Button reports a button press or release; the zero value is the left button.
Pointer_Button :: struct {
	pos:     Point,
	pressed: bool,
	button:  Mouse_Button,
}

// Pointer_Scroll reports whole wheel notches; positive steps mean up (bigger).
Pointer_Scroll :: struct {
	pos:   Point,
	steps: i32,
}

// Ui_Timer names a UI timeout the core asks the backend to run.
Ui_Timer :: enum u8 {
	Hud,
	Tooltip,
}

// Timer_Fired reports that a UI timer elapsed.
Timer_Fired :: struct {
	timer: Ui_Timer,
}

// Timer_Action tells the backend what to do with a timer.
Timer_Action :: enum u8 {
	Keep,
	Arm,
	Cancel,
}

// Timer_Change is one timer request from an update.
Timer_Change :: struct {
	action: Timer_Action,
	ms:     u32,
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
	text:  rune, // the character with its real case, for typing
	ctrl:  bool,
	shift: bool,
	alt:   bool,
}

// Modifiers_Changed reports the current Shift, Ctrl and Alt key states.
Modifiers_Changed :: struct {
	shift: bool,
	ctrl:  bool,
	alt:   bool,
}

// Event is one input event handed to the editor.
Event :: union {
	Pointer_Move,
	Pointer_Button,
	Pointer_Scroll,
	Key_Press,
	Modifiers_Changed,
	Text_Ready,
	Timer_Fired,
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
	dirty:         raster.Rect, // capture pixels; empty when nothing changed
	finish:        Finish,
	cursor:        Cursor,
	text_requests: []Text_Request, // valid until the next update call
	timers:        [Ui_Timer]Timer_Change,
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
	image:                   raster.Pixels, // the capture, read-only
	screens:                 [MAX_SCREENS]raster.Rect, // monitor slices in capture pixels
	screen_count:            int,
	ui_scale:                f32, // capture pixels per logical pixel
	selection:               raster.Rect, // empty = none
	drag:                    Drag,
	pointer:                 Point,
	cursor:                  Cursor,
	shift_held:              bool, // Shift is down, from the last key event (for drag snapping)
	ctrl_held:               bool, // Ctrl is down, from the last key event
	border:                  i32,
	handle_size:             i32,
	hit_radius:              i32,

	// Annotation state.
	shapes:                  [dynamic]Shape, // append-only; index is Shape_Id
	points:                  [dynamic]Point, // flat pen/marker points
	mask:                    raster.Mask, // image-sized, zeroed
	layer:                   raster.Pixels, // image-sized, premultiplied, zeroed
	tool:                    Tool,
	color:                   u32, // current straight 0xAARRGGBB color
	sizes:                   [Size_Kind]f32, // logical sizes per kind
	order:                   [dynamic]Shape_Id, // draw order, bottom to top
	picked:                  [dynamic]Shape_Id, // picked shapes, no duplicates
	seq:                     [Size_Kind]u16, // per-kind sequence counter for layer names
	drawing:                 Shape_Known, // the live shape being dragged
	shape_dragging:          bool, // Select tool moving picked shapes
	shape_drag_start:        Point,
	shape_drag_start_offset: Point,
	badge_dragging:          bool, // Badge tool dragging a pointer tip
	badge_id:                Shape_Id, // the badge being dragged, or NO_SHAPE
	transform:               Transform_Drag, // active transform handle drag
	transform_snaps:         [dynamic]Geom_Snap, // geometry snapshot at a transform start
	move_ids:                [dynamic]Shape_Id, // shapes being moved with the Select tool
	move_offsets:            [dynamic]Point, // their offsets at the move start
	marquee:                 Marquee, // select-tool marquee
	hover_shape:             Shape_Id, // shape hovered in the layers panel, or NO_SHAPE
	panel_scroll:            i32, // layers list scroll offset in capture pixels
	panel_drag:              Panel_Drag, // layers row drag in progress
	panel_slider:            bool, // layers size slider is being dragged
	panel_foot_hover:        Panel_Footer, // footer button under the pointer
	panel_synced:            bool, // panel text runs match current shapes
	panel_name_runs:         [dynamic]Text_Run_Id, // per-shape name runs, indexed by Shape_Id
	panel_size_runs:         [dynamic]Text_Run_Id, // per-shape size runs, indexed by Shape_Id
	panel_title_run:         Text_Run_Id,
	panel_label_run:         Text_Run_Id,
	panel_value_run:         Text_Run_Id,
	panel_hex_run:           Text_Run_Id,
	panel_count_run:         Text_Run_Id,
	panel_head_run:          Text_Run_Id,
	panel_color_run:         Text_Run_Id,
	panel_sub_run:           Text_Run_Id,
	panel_sub_muted_run:     Text_Run_Id,
	panel_empty1_run:        Text_Run_Id,
	panel_empty2_run:        Text_Run_Id,
	handoff_previous:        raster.Rect, // previous live-shape bounds during a drag
	point_last:              Point, // last pen/marker point
	point_has_last:          bool,
	undo_stack:              [dynamic]Edit,
	redo_stack:              [dynamic]Edit,
	hud:                     Hud, // size readout state
	coalesce:                Coalesce, // in-progress size coalescing for undo
	hover:                   Button, // hovered toolbar button, or .None
	tooltip:                 Tooltip, // toolbar tooltip state
	wheel:                   Color_Wheel, // color wheel state
	panel_open:              bool, // layers panel open; the panel itself is built in T8

	// Text runs and their rasterized bitmaps.
	runs:                    [dynamic]Text_Run,
	text_bytes:              [dynamic]u8, // append-only; runs refer to ranges
	bitmap_allocator:        runtime.Allocator, // process heap for bitmaps and effect caches
	request_scratch:         [MAX_TEXT_REQUESTS]Text_Request,
	caret_run:               Text_Run_Id,
	typed:                   Text_Typing, // active text-editing session, if any
	blur_scratch:            []u32, // shared blur working buffer; grown on demand
	symbol_picker:           Symbol_Picker, // open symbols panel state
	symbol_index:            int, // chosen symbol index, or -1
	size_label:              Text_Run_Id, // size label run, or NO_RUN
}

// Hud_Limit marks whether the last size step reached a slice edge.
Hud_Limit :: enum u8 {
	None,
	Min,
	Max,
}

// Hud is the size readout shown after a size change.
Hud :: struct {
	visible:     bool,
	kind:        Size_Kind,
	value:       f32, // logical size
	count:       i32, // shapes resized; more than one adds a prefix
	limit:       Hud_Limit,
	changed:     bool, // a change happened this update (arms the timer)
	label_run:   Text_Run_Id,
	value_run:   Text_Run_Id,
	limit_run:   Text_Run_Id,
	preview_run: Text_Run_Id,
}

// Coalesce tracks consecutive size edits that merge into one undo step.
Coalesce :: struct {
	active: bool,
	kind:   Size_Kind,
	shapes: bool, // true when coalescing a shape restyle
	id:     Shape_Id, // the restyled shape, or NO_SHAPE for the tool size
}

// Marquee tracks a selection-rectangle drag with the Select tool.
Marquee :: struct {
	active: bool,
	start:  Point,
	rect:   raster.Rect,
	base:   [dynamic]Shape_Id, // picks kept when Shift started the drag
}

// Panel_Drag tracks a layers row press and possible reorder drag.
Panel_Drag :: struct {
	active:   bool,
	dragging: bool, // pointer moved at least 4 logical pixels from the press
	id:       Shape_Id,
	start_y:  f32,
	gap:      int, // display gapindex for the drop line while dragging
	add:      bool, // Shift or Ctrl was held at the press (toggle on click)
}

// Panel_Footer names a layers panel footer button.
Panel_Footer :: enum u8 {
	None,
	Front,
	Forward,
	Backward,
	Back,
	Delete,
}

// Tooltip tracks the toolbar tooltip and its pending timer.
Tooltip :: struct {
	visible:   bool,
	armed:     bool, // an Arm request was sent for for_
	cancel:    bool, // a Cancel request is pending
	for_:      Button, // the button the tooltip describes
	label_run: Text_Run_Id,
	key_run:   Text_Run_Id,
}

// Color_Wheel tracks the right-click color wheel and its open drag.
Color_Wheel :: struct {
	open:       bool,
	center:     Point, // wheel center in capture pixels
	start:      Point, // where the right press began
	moved:      bool, // the pointer left the drag threshold while held
	hover:      Wheel_Hit, // block under the pointer
	hover_ok:   bool,
	right_down: bool, // the right button is held (drag-pick mode)
	label_run:  Text_Run_Id, // the "Name · #HEX" pill run
	built:      bool,
}

// Shape_Known is the in-progress drawing: a kind plus the points captured so far.
Shape_Known :: struct {
	kind:  Tool, // Rectangle..Marker, never Select
	a:     Point,
	b:     Point,
	first: u32, // first point index for pen/marker
	count: u32,
}

// Prepares a state over image; screens are the monitor slices.
@(require_results)
init :: proc(
	s: ^State,
	image: raster.Pixels,
	screens: []raster.Rect,
	ui_scale: f32,
	allocator := context.allocator,
	bitmap_allocator := context.allocator,
) -> (
	err: runtime.Allocator_Error,
) {
	s^ = {}
	defer if err != nil {
		destroy(s, allocator)
	}
	s.image = image
	s.screen_count = min(len(screens), MAX_SCREENS)
	for r, i in screens {
		if i >= MAX_SCREENS {
			break
		}
		s.screens[i] = r
	}
	s.ui_scale = ui_scale
	s.bitmap_allocator = bitmap_allocator
	s.border = ui_size(1, ui_scale)
	s.handle_size = ui_size(8, ui_scale)
	s.hit_radius = ui_size(10, ui_scale)
	s.cursor = .Crosshair
	s.symbol_index = -1
	s.size_label = NO_RUN
	s.caret_run = NO_RUN
	shapes_init(s, allocator) or_return
	runs_init(s, allocator) or_return
	return nil
}

// Rounds a logical size into capture pixels, never below 1.
ui_size :: proc "contextless" (logical: f32, ui_scale: f32) -> i32 {
	value := i32(logical * ui_scale + 0.5)
	return max(value, 1)
}

// PALETTE lists the toolbar colors in order; the first is the default.
PALETTE := [8]u32 {
	0xFFE5_3935, // red
	0xFFFB_8C00, // orange
	0xFFFD_D835, // yellow
	0xFF43_A047, // green
	0xFF1E_88E5, // blue
	0xFF8E_24AA, // purple
	0xFF00_0000, // black
	0xFFFF_FFFF, // white
}
