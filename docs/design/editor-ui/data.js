"use strict";
// Constants shared by the prototype. Every size is in logical pixels.

// Size ladder: one mouse-wheel notch moves one rung. Each tool uses a slice of it.
const LADDER = [1, 2, 3, 4, 5, 6, 7, 8, 10, 12, 14, 16, 18, 20, 22, 24, 28, 32, 36, 40, 48, 56, 64, 72, 80, 96];

// Tools and what their size means. `symbol` is not a toolbar tool; it is armed from the Symbols panel.
const TOOLS = {
	select:   { key: "v", label: "Select" },
	rect:     { key: "r", label: "Rectangle", size: { min: 1, max: 32, def: 4, what: "Outline" } },
	ellipse:  { key: "e", label: "Ellipse", size: { min: 1, max: 32, def: 4, what: "Outline" } },
	line:     { key: "l", label: "Line", size: { min: 1, max: 32, def: 4, what: "Width" } },
	arrow:    { key: "a", label: "Arrow", size: { min: 1, max: 32, def: 4, what: "Width" } },
	pen:      { key: "p", label: "Pen", size: { min: 1, max: 32, def: 4, what: "Width" } },
	marker:   { key: "m", label: "Marker", size: { min: 8, max: 64, def: 20, what: "Highlight" } },
	text:     { key: "t", label: "Text", size: { min: 10, max: 96, def: 18, what: "Font size" } },
	badge:    { key: "b", label: "Badge", size: { min: 16, max: 64, def: 28, what: "Diameter" } },
	symbol:   { key: "", label: "Symbol", size: { min: 16, max: 96, def: 32, what: "Symbol size" } },
	blur:     { key: "u", label: "Blur", size: { min: 2, max: 32, def: 10, what: "Strength" } },
	pixelate: { key: "x", label: "Pixelate", size: { min: 4, max: 40, def: 12, what: "Block size" } },
};

// Non-tool toolbar buttons.
const BUTTONS = {
	symbols: { label: "Symbols", key: "S" },
	style:   { label: "Color", key: "Right-click" },
	undo:    { label: "Undo", key: "Ctrl+Z" },
	redo:    { label: "Redo", key: "Ctrl+Shift+Z" },
	layers:  { label: "Layers", key: "Space" },
	copy:    { label: "Copy", key: "Enter" },
	save:    { label: "Save", key: "Ctrl+S" },
	close:   { label: "Close", key: "Esc" },
};

// Toolbar groups, left to right. A separator sits between groups.
const TOOLBAR = [
	["select"],
	["rect", "ellipse", "line", "arrow", "pen", "marker"],
	["text", "badge", "symbols"],
	["blur", "pixelate"],
	["style"],
	["undo", "redo", "layers"],
	["copy", "save", "close"],
];

// Color wheel slots, clockwise from 12 o'clock; each slot is one ring block (an annular sector).
// Outer slots 6 and 7 (around 6 o'clock) form one wide block: the custom color picker (later).
const WHEEL_OUTER = [
	["Red", "#E53935"], ["Orange", "#FB8C00"], ["Amber", "#FFB300"], ["Yellow", "#FDD835"],
	["Lime", "#C0CA33"], ["Green", "#43A047"], ["Custom color", null], ["Custom color", null],
	["Teal", "#00897B"], ["Cyan", "#00ACC1"], ["Blue", "#1E88E5"], ["Indigo", "#3949AB"],
	["Purple", "#8E24AA"], ["Pink", "#D81B60"],
];
const WHEEL_INNER = [
	["Light red", "#E57373"], ["Light orange", "#FFB74D"], ["Light amber", "#FFD54F"], ["Light yellow", "#FFF176"],
	["Light lime", "#DCE775"], ["Light green", "#81C784"], ["White", "#FFFFFF"], ["Black", "#000000"],
	["Light teal", "#4DB6AC"], ["Light cyan", "#4DD0E1"], ["Light blue", "#64B5F6"], ["Light indigo", "#7986CB"],
	["Light purple", "#BA68C8"], ["Light pink", "#F06292"],
];
// Keys 1–8 keep the old toolbar palette; all eight are wheel colors.
const NUMBER_KEYS = ["#E53935", "#FB8C00", "#FDD835", "#43A047", "#1E88E5", "#8E24AA", "#000000", "#FFFFFF"];
const CUSTOM_SLOTS = [6, 7];

// Color wheel geometry: radii of the hole, the ring boundary and the outer edge.
const WG = { SLOTS: 14, R_BG: 116, R_HOLE: 36, R_MID: 72, R_OUT: 110, R_PREVIEW: 26, GAP: 2, POP: 4, SLACK: 4, DRAG: 6 };

const SYMBOLS = ["✓", "✗", "★", "⚠", "❤", "➜", "❓", "❗", "👍", "👎", "🔥", "💡"];

// Timings in milliseconds.
const HUD_MS = 1200;
const TIP_MS = 500;

// Icons: 20×20 boxes built only from lines, polygons, rects and circles (see notes §2.4).
const ICON = {
	select: '<path d="M5 3 L5 16 L8.6 12.6 L11 17.6 L13.2 16.6 L10.8 11.6 L15.4 11.6 Z"/>',
	rect: '<rect x="3.5" y="5" width="13" height="10" rx="1"/>',
	ellipse: '<ellipse cx="10" cy="10" rx="6.75" ry="5.5"/>',
	line: '<path d="M4 16 L16 4"/>',
	arrow: '<path d="M4 16 L15.5 4.5 M9 4.5 H15.5 V11"/>',
	pen: '<path d="M4 16 L4.8 12.6 L12.8 4.6 L15.4 7.2 L7.4 15.2 Z M11 6.4 L13.6 9"/>',
	marker: '<path d="M3 17 H17" stroke-width="3" opacity=".5"/><path d="M6 13.5 L6.6 10.6 L12.6 4.6 L15.4 7.4 L9.4 13.4 Z"/>',
	text: '<path d="M4.5 5 H15.5 M10 5 V16 M7.5 16 H12.5"/>',
	badge: '<circle cx="10" cy="10" r="6.75"/><path d="M8.5 8.2 L10.3 6.8 V13.4"/>',
	symbols: '<path d="M10 3.2 L12 7.6 L16.8 8.1 L13.2 11.3 L14.2 16 L10 13.6 L5.8 16 L6.8 11.3 L3.2 8.1 L8 7.6 Z"/>',
	symbol: '<path d="M10 3.2 L12 7.6 L16.8 8.1 L13.2 11.3 L14.2 16 L10 13.6 L5.8 16 L6.8 11.3 L3.2 8.1 L8 7.6 Z"/>',
	blur: '<g fill="currentColor" stroke="none"><circle cx="5" cy="5" r="1.6"/><circle cx="10" cy="5" r="1.2" opacity=".7"/><circle cx="15" cy="5" r="1.6"/><circle cx="5" cy="10" r="1.2" opacity=".7"/><circle cx="10" cy="10" r="2"/><circle cx="15" cy="10" r="1.2" opacity=".7"/><circle cx="5" cy="15" r="1.6"/><circle cx="10" cy="15" r="1.2" opacity=".7"/><circle cx="15" cy="15" r="1.6"/></g>',
	pixelate: '<rect x="3.5" y="3.5" width="13" height="13" rx="1"/><g fill="currentColor" stroke="none"><rect x="3.5" y="3.5" width="4.33" height="4.33"/><rect x="12.17" y="3.5" width="4.33" height="4.33"/><rect x="7.83" y="7.83" width="4.33" height="4.33"/><rect x="3.5" y="12.17" width="4.33" height="4.33"/><rect x="12.17" y="12.17" width="4.33" height="4.33"/></g>',
	undo: '<path d="M7.5 4.5 L4 8 L7.5 11.5 M4 8 H12 L13.8 8.6 L15.2 10 L15.8 11.8 L15.2 13.6 L13.8 15 L12 15.6 H9"/>',
	redo: '<path d="M12.5 4.5 L16 8 L12.5 11.5 M16 8 H8 L6.2 8.6 L4.8 10 L4.2 11.8 L4.8 13.6 L6.2 15 L8 15.6 H11"/>',
	layers: '<path d="M10 3.5 L17 7.25 L10 11 L3 7.25 Z M3 10.5 L10 14.25 L17 10.5 M3 13.75 L10 17.5 L17 13.75"/>',
	copy: '<rect x="7" y="7" width="9.5" height="9.5" rx="1.5"/><path d="M13 7 V3.5 H3.5 V13 H7"/>',
	save: '<path d="M10 3.5 V12 M6.5 8.5 L10 12 L13.5 8.5 M4 14 V16.5 H16 V14"/>',
	close: '<path d="M5 5 L15 15 M15 5 L5 15"/>',
	eye: '<path d="M2.5 10 L5 6.8 L8 5.3 H12 L15 6.8 L17.5 10 L15 13.2 L12 14.7 H8 L5 13.2 Z"/><circle cx="10" cy="10" r="2.4"/>',
	eyeoff: '<path d="M2.5 10 L5 6.8 L8 5.3 H12 L15 6.8 L17.5 10 L15 13.2 L12 14.7 H8 L5 13.2 Z" opacity=".45"/><path d="M4 16 L16 4"/>',
	trash: '<path d="M4 6 H16 M8 6 V3.8 H12 V6 M5.5 6 L6.4 16.5 H13.6 L14.5 6"/>',
	front: '<path d="M4.5 3.5 H15.5 M10 17 V7 M6 11 L10 7 L14 11"/>',
	forward: '<path d="M10 16 V5 M6 9 L10 5 L14 9"/>',
	backward: '<path d="M10 4 V15 M6 11 L10 15 L14 11"/>',
	back: '<path d="M4.5 16.5 H15.5 M10 3 V13 M6 9 L10 13 L14 9"/>',
};

// Wraps an icon body in its 20×20 stroked svg.
function icon(name) {
	return `<svg viewBox="0 0 20 20" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round">${ICON[name]}</svg>`;
}

// Odin source shown in the fake code window.
const DESK_CODE = `// Returns the toolbar rectangle in capture pixels.
toolbar_rect :: proc(s: ^State) -> raster.Rect {
	if raster.rect_empty(s.selection) || s.drag.active {
		return {}
	}
	b := i32(TOOLBAR_BUTTON * s.ui_scale)
	gap := i32(TOOLBAR_GAP * s.ui_scale)
	pad := i32(TOOLBAR_PADDING * s.ui_scale)
	width := pad * 2
	for c, i in counts {
		width += c * b
		if i > 0 {
			width += group
		}
	}
	height := b + pad * 2
	slice := screen_for(s, {f32(s.selection.x), f32(s.selection.y)})
	below := ui_size(8, s.ui_scale)
	x := s.selection.x + s.selection.w / 2 - width / 2
	y := s.selection.y + s.selection.h + below
	if y + height > slice.y + slice.h {
		y = s.selection.y - below - height // above
	}
	return raster.Rect{x, y, width, height}
}`;

// Colors one line of Odin for the fake screen.
function highlight(line) {
	const esc = line.replace(/&/g, "&amp;").replace(/</g, "&lt;");
	if (esc.trim().startsWith("//")) return `<span class="tc">${esc}</span>`;
	return esc
		.replace(/(\/\/.*)$/, '<span class="tc">$1</span>')
		.replace(/\b(proc|return|if|for|in)\b/g, '<span class="tk">$1</span>')
		.replace(/\b(i32|f32|State|Rect)\b/g, '<span class="tt">$1</span>')
		.replace(/\b(\d+)\b/g, '<span class="tn">$1</span>');
}

// Builds the fake frozen screen: a dark code window and a light document window.
function buildDesk() {
	const code = DESK_CODE.split("\n")
		.map((l, i) => `<span class="ln">${i + 1}</span>${highlight(l)}`).join("\n");
	document.getElementById("desk").innerHTML = `
		<div class="topbar"><span>Activities</span><span class="mid">Dec 6  19:07</span><span>EN  ⏻</span></div>
		<div class="win code" style="left:3%;top:7%;width:62%;height:84%">
			<div class="title">toolbar.odin — oshot — Visual Studio Code</div>
			<div class="body">
				<div class="tree"><div>▾ src</div><div>&nbsp;&nbsp;▾ editor</div><div>&nbsp;&nbsp;&nbsp;&nbsp;render.odin</div>
				<div>&nbsp;&nbsp;&nbsp;&nbsp;shapes.odin</div><div class="on">&nbsp;&nbsp;&nbsp;&nbsp;toolbar.odin</div><div>&nbsp;&nbsp;&nbsp;&nbsp;update.odin</div>
				<div>&nbsp;&nbsp;▸ platform</div><div>&nbsp;&nbsp;▸ raster</div><div>▸ gnome</div><div>&nbsp;&nbsp;AGENTS.md</div></div>
				<pre>${code}</pre>
			</div>
		</div>
		<div class="win doc" style="left:67%;top:12%;width:30%;height:62%">
			<div class="title">Release notes.md — Text Editor</div>
			<div class="page">
				<h2>Oshot 0.8</h2>
				<span class="tag">editor</span><span class="tag">wayland</span>
				<p>The frozen screen appears within one frame of the hotkey. Annotations draw straight into the capture buffer.</p>
				<div class="card"><b>Copy</b> puts a PNG on the clipboard and keeps serving it until another app copies.</div>
				<div class="card"><b>Save</b> writes <code>Screenshot_2026-12-06_19-07-12.png</code>.</div>
			</div>
		</div>`;
}
