package editor

import "../raster"

// TOOL_LABEL names the toolbar buttons for tooltips.
BUTTON_LABEL := [Button]string {
	.None     = "",
	.Crop     = "Crop",
	.Select   = "Select",
	.Rect     = "Rectangle",
	.Ellipse  = "Ellipse",
	.Line     = "Line",
	.Arrow    = "Arrow",
	.Pen      = "Pen",
	.Marker   = "Marker",
	.Text     = "Text",
	.Badge    = "Badge",
	.Symbols  = "Symbols",
	.Blur     = "Blur",
	.Pixelate = "Pixelate",
	.Style    = "Color",
	.Undo     = "Undo",
	.Redo     = "Redo",
	.Layers   = "Layers",
	.Copy     = "Copy",
	.Save     = "Save",
	.Close    = "Close",
}

// BUTTON_KEY names each button's shortcut for the tooltip key chip.
BUTTON_KEY := [Button]string {
	.None     = "",
	.Crop     = "C",
	.Select   = "V",
	.Rect     = "R",
	.Ellipse  = "E",
	.Line     = "L",
	.Arrow    = "A",
	.Pen      = "P",
	.Marker   = "M",
	.Text     = "T",
	.Badge    = "B",
	.Symbols  = "S",
	.Blur     = "U",
	.Pixelate = "X",
	.Style    = "Right-click",
	.Undo     = "Ctrl+Z",
	.Redo     = "Ctrl+Shift+Z",
	.Layers   = "Space",
	.Copy     = "Enter",
	.Save     = "Ctrl+S",
	.Close    = "Esc",
}

// TOOL_FOR_BUTTON maps a tool button to its tool, or .Select for non-tool buttons.
tool_button :: proc "contextless" (button: Button) -> (tool: Tool, ok: bool) {
	switch button {
	case .Crop:
		return .Crop, true
	case .Select:
		return .Select, true
	case .Rect:
		return .Rectangle, true
	case .Ellipse:
		return .Ellipse, true
	case .Line:
		return .Line, true
	case .Arrow:
		return .Arrow, true
	case .Pen:
		return .Pen, true
	case .Marker:
		return .Marker, true
	case .Text:
		return .Text, true
	case .Badge:
		return .Badge, true
	case .Blur:
		return .Blur, true
	case .Pixelate:
		return .Pixelate, true
	case .None, .Symbols, .Style, .Undo, .Redo, .Layers, .Copy, .Save, .Close:
	}
	return .Select, false
}

// button_is_tool reports whether a button selects a drawing tool.
button_is_tool :: proc "contextless" (button: Button) -> bool {
	_, ok := tool_button(button)
	return ok
}

// button_for_tool returns the toolbar button that selects a tool.
button_for_tool :: proc "contextless" (tool: Tool) -> Button {
	switch tool {
	case .Crop:
		return .Crop
	case .Select:
		return .Select
	case .Rectangle:
		return .Rect
	case .Ellipse:
		return .Ellipse
	case .Line:
		return .Line
	case .Arrow:
		return .Arrow
	case .Pen:
		return .Pen
	case .Marker:
		return .Marker
	case .Text:
		return .Text
	case .Badge:
		return .Badge
	case .Blur:
		return .Blur
	case .Pixelate:
		return .Pixelate
	}
	return .Select
}

// press_button activates a toolbar button; returns the dirty rect and any finish.
press_button :: proc(s: ^State, button: Button) -> (dirty: raster.Rect, finish: Finish) {
	invalidate := grow_ui(s, toolbar_rect(s))
	hide_tooltip(s, &dirty)
	// A press on a disabled button does nothing.
	if toolbar_button_disabled(s, button) {
		return invalidate, .None
	}
	if tool, is_tool := tool_button(button); is_tool {
		return raster.rect_union(invalidate, set_tool(s, tool)), .None
	}
	switch button {
	case .None:
		return {}, .None
	case .Crop,
	     .Select,
	     .Rect,
	     .Ellipse,
	     .Line,
	     .Arrow,
	     .Pen,
	     .Marker,
	     .Text,
	     .Badge,
	     .Blur,
	     .Pixelate:
		// Tool buttons were handled above; this keeps the switch exhaustive.
		return invalidate, .None
	case .Symbols:
		return raster.rect_union(invalidate, toggle_symbols(s)), .None
	case .Style:
		chip := toolbar_button_rect(s, .Style)
		center := Point{f32(chip.x) + f32(chip.w) / 2, f32(chip.y) + f32(chip.h) / 2}
		return raster.rect_union(invalidate, wheel_open_state(s, center)), .None
	case .Undo:
		return raster.rect_union(invalidate, undo(s)), .None
	case .Redo:
		return raster.rect_union(invalidate, redo(s)), .None
	case .Layers:
		return raster.rect_union(invalidate, toggle_panel(s)), .None
	case .Copy:
		return invalidate, .Copy
	case .Save:
		return invalidate, .Save
	case .Close:
		return invalidate, .Cancel
	}
	return invalidate, .None
}

// toolbar_button_disabled reports whether a button is disabled in the current state.
toolbar_button_disabled :: proc "contextless" (s: ^State, button: Button) -> bool {
	switch button {
	case .Undo:
		return len(s.undo_stack) == 0
	case .Redo:
		return len(s.redo_stack) == 0
	case .None,
	     .Crop,
	     .Select,
	     .Rect,
	     .Ellipse,
	     .Line,
	     .Arrow,
	     .Pen,
	     .Marker,
	     .Text,
	     .Badge,
	     .Symbols,
	     .Blur,
	     .Pixelate,
	     .Style,
	     .Layers,
	     .Copy,
	     .Save,
	     .Close:
		return false
	}
	return false
}

// toolbar_icon_color returns the icon color for a button given its state.
toolbar_icon_color :: proc(s: ^State, button: Button) -> u32 {
	if toolbar_button_disabled(s, button) {
		return 0x59D4_D4D8
	}
	if button_active(s, button) || s.hover == button {
		return 0xFFFF_FFFF
	}
	return 0xFFD4_D4D8
}

// button_active reports whether a button shows the active highlight.
button_active :: proc(s: ^State, button: Button) -> bool {
	if tool, is_tool := tool_button(button); is_tool {
		return s.tool == tool
	}
	switch button {
	case .Symbols:
		return s.symbol_picker.open || s.symbol_index >= 0
	case .Layers:
		return s.panel_open
	case .None,
	     .Crop,
	     .Select,
	     .Rect,
	     .Ellipse,
	     .Line,
	     .Arrow,
	     .Pen,
	     .Marker,
	     .Text,
	     .Badge,
	     .Blur,
	     .Pixelate,
	     .Style,
	     .Undo,
	     .Redo,
	     .Copy,
	     .Save,
	     .Close:
		return false
	}
	return false
}

// toggle_panel toggles the layers panel, dirtying its old and new rects and the toolbar's.
toggle_panel :: proc(s: ^State) -> raster.Rect {
	before_panel := panel_rect(s)
	before_toolbar := toolbar_rect(s)
	before_outline := hover_outline_rect(s)
	s.panel_open = !s.panel_open
	s.panel_synced = false
	s.hover = .None
	s.hover_shape = NO_SHAPE
	s.panel_foot_hover = .None
	s.panel_drag = {}
	s.panel_slider = false
	dirty := raster.rect_union(before_outline, grow_ui(s, before_panel))
	dirty = raster.rect_union(dirty, grow_ui(s, panel_rect(s)))
	dirty = raster.rect_union(dirty, grow_ui(s, before_toolbar))
	dirty = raster.rect_union(dirty, grow_ui(s, toolbar_rect(s)))
	return dirty
}
