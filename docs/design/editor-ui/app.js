"use strict";
// Prototype state, shapes, canvas input and keys. Widgets live in widgets.js.

const S = {
	W: 0, H: 0,
	sel: null,                  // {x, y, w, h} or null
	tool: "rect",
	color: "#E53935",
	sizes: {},                  // per-tool size, logical px
	shapes: [],                 // draw order: index 0 is the bottom, last is the top
	nextId: 1,
	seq: {},                    // per-kind counters for layer names
	picked: [],                 // ids of the picked shapes (transform box shown around them)
	hover: null,                // shape id hovered in the layers panel
	undo: [], redo: [],
	coalesce: null,             // shape id whose size changes merge into one undo step
	drag: null,
	typing: null,               // {id, created}
	armedSymbol: null,
	ptr: { x: 0, y: 0 },
	panelOpen: false, panelDrag: null,
	symbolsOpen: false,
	wheel: { open: false },
	wheelAccum: 0,
};
for (const [k, t] of Object.entries(TOOLS)) if (t.size) S.sizes[k] = t.size.def;

const LINE = 1.25; // text line height, in font sizes
const measure = document.createElement("canvas").getContext("2d");

// ---------------------------------------------------------------- geometry

const inRect = (r, p) => p.x >= r.x && p.y >= r.y && p.x < r.x + r.w && p.y < r.y + r.h;
const grow = (r, m) => ({ x: r.x - m, y: r.y - m, w: r.w + 2 * m, h: r.h + 2 * m });
const norm = (a, b) => ({ x: Math.min(a.x, b.x), y: Math.min(a.y, b.y), w: Math.abs(b.x - a.x), h: Math.abs(b.y - a.y) });

// Distance from p to segment ab.
function segDist(p, a, b) {
	const dx = b.x - a.x, dy = b.y - a.y, l2 = dx * dx + dy * dy;
	const t = l2 ? clamp(((p.x - a.x) * dx + (p.y - a.y) * dy) / l2, 0, 1) : 0;
	return Math.hypot(p.x - a.x - t * dx, p.y - a.y - t * dy);
}

// Bounding box of a point list.
function ptsRect(pts) {
	let x0 = Infinity, y0 = Infinity, x1 = -Infinity, y1 = -Infinity;
	for (const p of pts) { x0 = Math.min(x0, p.x); y0 = Math.min(y0, p.y); x1 = Math.max(x1, p.x); y1 = Math.max(y1, p.y); }
	return { x: x0, y: y0, w: x1 - x0, h: y1 - y0 };
}

// Measured box of a text shape.
function textBox(s) {
	measure.font = `${s.size}px ${getComputedStyle(document.body).fontFamily}`;
	const lines = s.text.split("\n");
	let w = 0;
	for (const l of lines) w = Math.max(w, measure.measureText(l).width);
	return { x: s.pos.x, y: s.pos.y, w: Math.max(w, 2), h: lines.length * s.size * LINE };
}

// Bounding box of any shape.
function bbox(s) {
	const p = s.size / 2;
	switch (s.kind) {
	case "rect": case "ellipse": case "line": return grow(norm(s.a, s.b), p);
	case "arrow": return grow(norm(s.a, s.b), Math.max(p, arrowHead(s.size) * 0.6));
	case "blur": case "pixelate": return norm(s.a, s.b);
	case "pen": case "marker": return grow(ptsRect(s.pts), p);
	case "text": return textBox(s);
	case "badge": {
		const r = { x: s.c.x - p, y: s.c.y - p, w: s.size, h: s.size };
		return s.tip ? norm({ x: Math.min(r.x, s.tip.x), y: Math.min(r.y, s.tip.y) }, { x: Math.max(r.x + r.w, s.tip.x), y: Math.max(r.y + r.h, s.tip.y) }) : r;
	}
	case "symbol": return { x: s.c.x - s.size * 0.6, y: s.c.y - s.size * 0.6, w: s.size * 1.2, h: s.size * 1.2 };
	}
}

// Arrow head length for a stroke width.
const arrowHead = (w) => Math.max(12, w * 3.2);

// True when p hits the visible part of s.
function hits(s, p) {
	const tol = 6;
	switch (s.kind) {
	case "line": case "arrow": return segDist(p, s.a, s.b) <= s.size / 2 + tol;
	case "badge":
		return Math.hypot(p.x - s.c.x, p.y - s.c.y) <= s.size / 2 + tol || (!!s.tip && segDist(p, s.c, s.tip) <= s.size / 4 + tol);
	case "pen": case "marker":
		for (let i = 0; i + 1 < s.pts.length; i++) if (segDist(p, s.pts[i], s.pts[i + 1]) <= s.size / 2 + tol) return true;
		return s.pts.length === 1 && Math.hypot(p.x - s.pts[0].x, p.y - s.pts[0].y) <= s.size / 2 + tol;
	default: return inRect(grow(bbox(s), tol), p);
	}
}

// Topmost visible shape under p.
function hitShape(p) {
	for (let i = S.shapes.length - 1; i >= 0; i--) if (!S.shapes[i].hidden && hits(S.shapes[i], p)) return S.shapes[i];
	return null;
}

// Moves a shape by (dx, dy).
function translate(s, dx, dy) {
	const mv = (q) => { q.x += dx; q.y += dy; };
	if (s.a) { mv(s.a); mv(s.b); }
	if (s.pts) s.pts.forEach(mv);
	if (s.pos) mv(s.pos);
	if (s.c) mv(s.c);
	if (s.tip) mv(s.tip);
}

// ---------------------------------------------------------------- shapes

// Layer-panel name of a shape.
function shapeName(s) {
	switch (s.kind) {
	case "text": {
		const t = s.text.replace(/\n/g, " ").trim();
		return t ? `Text “${t.length > 18 ? t.slice(0, 17) + "…" : t}”` : "Text";
	}
	case "badge": return `Badge ${s.n}`;
	case "symbol": return `Symbol ${s.glyph}`;
	default: return `${TOOLS[s.kind].label} ${s.seq}`;
	}
}

// Creates a shape of kind at p with the current color and the tool's size.
function newShape(kind, p, extra) {
	S.seq[kind] = (S.seq[kind] || 0) + 1;
	const s = { id: S.nextId++, kind, color: S.color, size: S.sizes[kind], hidden: false, seq: S.seq[kind], ...extra };
	if (["rect", "ellipse", "line", "arrow", "blur", "pixelate"].includes(kind)) { s.a = { ...p }; s.b = { ...p }; }
	if (kind === "pen" || kind === "marker") s.pts = [{ ...p }];
	S.shapes.push(s);
	return s;
}

// SVG markup for one shape.
function shapeSvg(s) {
	const c = s.color, w = s.size;
	switch (s.kind) {
	case "rect": { const r = norm(s.a, s.b); return `<rect x="${r.x}" y="${r.y}" width="${r.w}" height="${r.h}" fill="none" stroke="${c}" stroke-width="${w}"/>`; }
	case "ellipse": { const r = norm(s.a, s.b); return `<ellipse cx="${r.x + r.w / 2}" cy="${r.y + r.h / 2}" rx="${r.w / 2}" ry="${r.h / 2}" fill="none" stroke="${c}" stroke-width="${w}"/>`; }
	case "line": return `<line x1="${s.a.x}" y1="${s.a.y}" x2="${s.b.x}" y2="${s.b.y}" stroke="${c}" stroke-width="${w}" stroke-linecap="round"/>`;
	case "arrow": {
		const L = arrowHead(w), dx = s.b.x - s.a.x, dy = s.b.y - s.a.y, len = Math.hypot(dx, dy) || 1;
		const ux = dx / len, uy = dy / len, bx = s.b.x - ux * L, by = s.b.y - uy * L, hw = L * 0.55;
		const sx = s.b.x - ux * L * 0.6, sy = s.b.y - uy * L * 0.6;
		return `<line x1="${s.a.x}" y1="${s.a.y}" x2="${sx}" y2="${sy}" stroke="${c}" stroke-width="${w}" stroke-linecap="round"/>` +
			`<polygon points="${s.b.x},${s.b.y} ${bx - uy * hw},${by + ux * hw} ${bx + uy * hw},${by - ux * hw}" fill="${c}"/>`;
	}
	case "pen": case "marker": {
		const pts = s.pts.length === 1 ? [s.pts[0], { x: s.pts[0].x + 0.01, y: s.pts[0].y }] : s.pts;
		const op = s.kind === "marker" ? ' stroke-opacity="0.4"' : "";
		return `<polyline points="${pts.map((q) => `${q.x},${q.y}`).join(" ")}" fill="none" stroke="${c}" stroke-width="${w}" stroke-linecap="round" stroke-linejoin="round"${op}/>`;
	}
	case "text": {
		const lines = s.text.split("\n");
		let out = `<text font-size="${w}" fill="${c}" font-family="${getComputedStyle(document.body).fontFamily.replace(/"/g, "'")}" xml:space="preserve">`;
		lines.forEach((l, i) => { out += `<tspan x="${s.pos.x}" y="${s.pos.y + w * (i * LINE + 0.98)}">${escapeHtml(l) || " "}</tspan>`; });
		out += "</text>";
		if (S.typing && S.typing.id === s.id) {
			measure.font = `${w}px ${getComputedStyle(document.body).fontFamily}`;
			const last = lines.length - 1, x = s.pos.x + measure.measureText(lines[last]).width + 1;
			const y0 = s.pos.y + w * (last * LINE + 0.1), y1 = y0 + w * 1.08;
			out += `<line class="caret" x1="${x}" y1="${y0}" x2="${x}" y2="${y1}" stroke="${c}" stroke-width="1.5"/>`;
		}
		return out;
	}
	case "badge": {
		// A thin ring in a shade of the badge's own color keeps the circle readable where it meets the cone.
		const fg = luminance(c) > 0.5 ? "#111" : "#fff";
		const ring = Math.max(1.5, w * 0.07);
		return badgeCone(s) + `<circle cx="${s.c.x}" cy="${s.c.y}" r="${w / 2 - ring / 2}" fill="${c}" stroke="${ringShade(c)}" stroke-width="${ring}"/>` +
			`<text x="${s.c.x}" y="${s.c.y}" font-size="${w * 0.55}" font-weight="700" fill="${fg}" text-anchor="middle" dominant-baseline="central">${s.n}</text>`;
	}
	case "symbol":
		return `<text x="${s.c.x}" y="${s.c.y}" font-size="${w}" fill="${c}" text-anchor="middle" dominant-baseline="central">${s.glyph}</text>`;
	}
}

// RING_SHIFT is how far the badge ring's HSL lightness moves from the badge color.
const RING_SHIFT = 0.18;

// The badge ring color: the same hue, lighter for darker colors (lightness < 0.6), darker for light ones.
function ringShade(hex) {
	const n = parseInt(hex.slice(1), 16);
	const r = (n >> 16 & 255) / 255, g = (n >> 8 & 255) / 255, b = (n & 255) / 255;
	const max = Math.max(r, g, b), min = Math.min(r, g, b), l = (max + min) / 2, d = max - min;
	let h = 0, sat = 0;
	if (d) {
		sat = d / (1 - Math.abs(2 * l - 1));
		h = max === r ? ((g - b) / d) % 6 : max === g ? (b - r) / d + 2 : (r - g) / d + 4;
		h *= 60;
	}
	const l2 = clamp(l >= 0.6 ? l - RING_SHIFT : l + RING_SHIFT, 0, 1);
	const c = (1 - Math.abs(2 * l2 - 1)) * sat, x = c * (1 - Math.abs((h / 60) % 2 - 1)), m = l2 - c / 2;
	const [r1, g1, b1] = h < 60 ? [c, x, 0] : h < 120 ? [x, c, 0] : h < 180 ? [0, c, x] : h < 240 ? [0, x, c] : h < 300 ? [x, 0, c] : [c, 0, x];
	const to = (v) => Math.round((v + m) * 255).toString(16).padStart(2, "0");
	return `#${to(r1)}${to(g1)}${to(b1)}`;
}

// The badge pointer: a triangle from the tip to the circle's two tangent points, or "" without a tip.
function badgeCone(s) {
	if (!s.tip) return "";
	const r = s.size / 2, dx = s.tip.x - s.c.x, dy = s.tip.y - s.c.y, d = Math.hypot(dx, dy);
	if (d <= r) return "";
	const phi = Math.atan2(dy, dx), theta = Math.acos(r / d);
	const t1 = { x: s.c.x + r * Math.cos(phi + theta), y: s.c.y + r * Math.sin(phi + theta) };
	const t2 = { x: s.c.x + r * Math.cos(phi - theta), y: s.c.y + r * Math.sin(phi - theta) };
	return `<polygon points="${s.tip.x},${s.tip.y} ${t1.x},${t1.y} ${t2.x},${t2.y}" fill="${s.color}"/>`;
}

// Markup for one shape; blur and pixelate use backdrop filters on a div.
function shapeHtml(s) {
	if (s.kind === "blur" || s.kind === "pixelate") {
		const r = norm(s.a, s.b);
		if (S.drag && S.drag.type === "draw" && S.drag.shape === s) {
			return `<svg class="layer"><rect x="${r.x}" y="${r.y}" width="${r.w}" height="${r.h}" fill="none" stroke="#fff" stroke-dasharray="4 4"/></svg>`;
		}
		const fx = s.kind === "blur" ? `backdrop-filter:blur(${s.size * 0.6}px)` :
			`backdrop-filter:blur(${s.size * 0.3}px) saturate(1.1);background-image:linear-gradient(rgba(0,0,0,.14) 1px,transparent 1px),linear-gradient(90deg,rgba(0,0,0,.14) 1px,transparent 1px);background-size:${s.size}px ${s.size}px`;
		return `<div class="fx" style="left:${r.x}px;top:${r.y}px;width:${r.w}px;height:${r.h}px;${fx}"></div>`;
	}
	return `<svg class="layer">${shapeSvg(s)}</svg>`;
}

// ---------------------------------------------------------------- history

const snapshot = () => JSON.stringify({ shapes: S.shapes, seq: S.seq, nextId: S.nextId });

// Restores a snapshot.
function restore(json) {
	const v = JSON.parse(json);
	S.shapes = v.shapes; S.seq = v.seq; S.nextId = v.nextId;
	pick(S.picked);
}

// Records the state before a change.
function commit() {
	S.undo.push(snapshot());
	S.redo = [];
	S.coalesce = null;
}

function undo() {
	if (S.typing) endTyping();
	if (!S.undo.length) return;
	S.redo.push(snapshot());
	restore(S.undo.pop());
	S.coalesce = null;
	render();
}

function redo() {
	if (!S.redo.length) return;
	S.undo.push(snapshot());
	restore(S.redo.pop());
	render();
}

// ---------------------------------------------------------------- actions

function setTool(t) {
	if (S.typing) endTyping();
	S.tool = t;
	S.armedSymbol = null;
	S.symbolsOpen = false;
	render();
}

// Applies a picked color; the picked shapes (or the text being typed) are restyled as one step.
function setColor(hex) {
	S.color = hex;
	const list = S.typing ? S.shapes.filter((x) => x.id === S.typing.id) : pickedShapes();
	if (list.some((x) => x.color !== hex)) {
		commit();
		for (const x of list) x.color = hex;
	}
	render();
}

// What the mouse wheel resizes: {key, shapes?} or null. Picked shapes win over the tool default.
function sizeTarget() {
	if (S.typing) return { key: "text", shapes: S.shapes.filter((s) => s.id === S.typing.id) };
	if (S.armedSymbol) return { key: "symbol" };
	const list = pickedShapes().filter((s) => TOOLS[s.kind].size);
	if (list.length) return { key: list[0].kind, shapes: list };
	return S.tool === "select" ? null : { key: S.tool };
}

const currentSize = (t) => (t.shapes ? t.shapes[0].size : S.sizes[t.key]);

// Moves value n rungs along the tool's slice of the ladder.
function ladderStep(v, n, min, max) {
	const rungs = LADDER.filter((r) => r >= min && r <= max);
	let i = rungs.findIndex((r) => r >= v);
	if (i < 0) i = rungs.length - 1;
	if (rungs[i] !== v) {
		if (n > 0) n -= 1; else { i -= 1; n += 1; }
	}
	return rungs[clamp(i + n, 0, rungs.length - 1)];
}

// Changes the active size by n rungs (each shape on its own ladder slice) and shows the HUD.
function stepSize(n) {
	const t = sizeTarget();
	if (!t) return toast("Pick a shape to resize it");
	const spec = TOOLS[t.key].size;
	const next = ladderStep(currentSize(t), n, spec.min, spec.max);
	if (t.shapes) {
		const key = t.shapes.map((x) => x.id).join(",");
		if (S.coalesce !== key) { commit(); S.coalesce = key; }
		for (const x of t.shapes) {
			const sp = TOOLS[x.kind].size;
			x.size = ladderStep(x.size, n, sp.min, sp.max);
		}
	}
	S.sizes[t.key] = next;
	const limit = next === spec.max && n > 0 ? "max" : next === spec.min && n < 0 ? "min" : "";
	render();
	showHud(t.key, next, limit, t.shapes ? t.shapes.length : 0);
}

function deleteShape(id) {
	const i = S.shapes.findIndex((s) => s.id === id);
	if (i < 0) return;
	commit();
	S.shapes.splice(i, 1);
	pick(S.picked);
	if (S.hover === id) S.hover = null;
	render();
}

function toggleHidden(id) {
	const s = S.shapes.find((x) => x.id === id);
	if (!s) return;
	commit();
	s.hidden = !s.hidden;
	render();
}

// Ends text editing; an empty text shape is dropped with its undo step.
function endTyping() {
	const t = S.typing;
	S.typing = null;
	const s = S.shapes.find((x) => x.id === t.id);
	if (s && !s.text.trim()) {
		S.shapes = S.shapes.filter((x) => x !== s);
		if (t.created) S.undo.pop();
	} else if (s) {
		pick([s.id]);
	}
	render();
}

// ---------------------------------------------------------------- render

function render() {
	renderSelection();
	renderShapes();
	renderPanel();
	renderToolbar();
	renderSymbols();
	renderWheel();
	placeHud();
	renderRing();
}

// Selection box, dim and size label.
function renderSelection() {
	const box = $("sel"), label = $("dimlabel");
	$("dimall").hidden = !!S.sel;
	box.hidden = label.hidden = !S.sel;
	if (!S.sel) return;
	const r = S.sel;
	Object.assign(box.style, { left: `${r.x}px`, top: `${r.y}px`, width: `${r.w}px`, height: `${r.h}px` });
	const dpr = window.devicePixelRatio || 1;
	label.textContent = `${Math.round(r.w * dpr)} × ${Math.round(r.h * dpr)}`;
	const lh = label.offsetHeight;
	label.style.left = `${r.x}px`;
	label.style.top = `${r.y - 8 - lh < 0 ? r.y + 8 : r.y - 8 - lh}px`;
	if (r.y - 8 - lh < 0) label.style.left = `${r.x + 8}px`;
}

function renderShapes() {
	$("shapes").innerHTML = S.shapes.filter((s) => !s.hidden).map(shapeHtml).join("");
	renderOutlines();
}

// The layers-panel hover outline and the transform UI.
function renderOutlines() {
	let out = "";
	const s = S.hover !== null && S.shapes.find((x) => x.id === S.hover);
	if (s && !s.hidden) {
		const r = grow(bbox(s), 6);
		out += `<rect x="${r.x}" y="${r.y}" width="${r.w}" height="${r.h}" fill="none" stroke="#000" stroke-opacity=".5" stroke-width="3"/>` +
			`<rect x="${r.x}" y="${r.y}" width="${r.w}" height="${r.h}" fill="none" stroke="${ACCENT}" stroke-dasharray="4 3"/>`;
	}
	$("outlines").innerHTML = out + transformSvg();
}

// ---------------------------------------------------------------- canvas input

const HANDLES = { nw: [0, 0], n: [0.5, 0], ne: [1, 0], e: [1, 0.5], se: [1, 1], s: [0.5, 1], sw: [0, 1], w: [0, 0.5] };
const HANDLE_CURSOR = { nw: "nwse-resize", se: "nwse-resize", ne: "nesw-resize", sw: "nesw-resize", n: "ns-resize", s: "ns-resize", e: "ew-resize", w: "ew-resize" };

function hitHandle(p) {
	if (!S.sel) return null;
	for (const [h, [fx, fy]] of Object.entries(HANDLES)) {
		if (Math.abs(p.x - (S.sel.x + fx * S.sel.w)) <= 10 && Math.abs(p.y - (S.sel.y + fy * S.sel.h)) <= 10) return h;
	}
	return null;
}

// True when p is on the capture selection's border band (not a handle): dragging there moves the selection.
function onSelBorder(p) {
	if (!S.sel) return false;
	const r = S.sel, b = 6;
	const near = (v, e) => Math.abs(v - e) <= b;
	const inX = p.x >= r.x - b && p.x <= r.x + r.w + b, inY = p.y >= r.y - b && p.y <= r.y + r.h + b;
	return (inX && (near(p.y, r.y) || near(p.y, r.y + r.h))) || (inY && (near(p.x, r.x) || near(p.x, r.x + r.w)));
}

// Left press on the canvas.
function canvasDown(e) {
	if (e.button !== 0) return;
	const p = { x: e.clientX, y: e.clientY };
	hideTip();
	if (S.symbolsOpen) { S.symbolsOpen = false; render(); return; }
	if (S.typing) { endTyping(); return; }
	const th = hitTransformHandle(p);
	if (th) { startTransform(th); return render(); }
	const h = hitHandle(p);
	if (h) { S.drag = { type: "resize", h, orig: { ...S.sel } }; return render(); }
	if (onSelBorder(p)) { S.drag = { type: "movesel", start: p, orig: { ...S.sel } }; return render(); }
	if (!S.sel || !inRect(S.sel, p)) { S.drag = { type: "newsel", start: p, prev: S.sel }; return; }

	if (S.armedSymbol) {
		commit();
		const sym = newShape("symbol", p, { c: { ...p }, glyph: S.armedSymbol });
		S.armedSymbol = null;
		pick([sym.id]);
		return render();
	}
	switch (S.tool) {
	case "select": {
		// Click picks, Shift+click adds or removes, drag moves the picked set; empty space starts a marquee.
		const s = hitShape(p);
		if (s && e.shiftKey) { togglePick(s.id); return render(); }
		if (s) {
			if (!isPicked(s.id)) pick([s.id]);
			S.drag = { type: "movepicked", last: p, moved: false };
			return render();
		}
		if (!e.shiftKey) pick([]);
		S.drag = { type: "marquee", start: p, base: S.picked.slice(), rect: null };
		return render();
	}
	case "text": {
		const s = hitShape(p);
		pick([]);
		if (s && s.kind === "text") { commit(); S.typing = { id: s.id, created: false }; S.coalesce = null; return render(); }
		commit();
		const t = newShape("text", p, { pos: { x: p.x, y: p.y - S.sizes.text * 0.6 }, text: "" });
		S.typing = { id: t.id, created: true };
		return render();
	}
	case "badge": {
		pick([]);
		commit();
		const n = S.shapes.filter((s) => s.kind === "badge").reduce((m, s) => Math.max(m, s.n), 0) + 1;
		S.drag = { type: "badge", shape: newShape("badge", p, { c: { ...p }, n, tip: null }) };
		return render();
	}
	default:
		pick([]);
		commit();
		S.drag = { type: "draw", shape: newShape(S.tool, p) };
		return render();
	}
}

// Pointer motion anywhere.
function pointerMove(e) {
	const p = { x: e.clientX, y: e.clientY };
	S.ptr = p;
	if (S.wheel.open) {
		if ((e.buttons & 2) && Math.hypot(p.x - S.wheel.start.x, p.y - S.wheel.start.y) > WG.DRAG) S.wheel.moved = true;
		S.wheel.hover = wheelHit(p);
		renderWheel();
		return;
	}
	if (S.panelSlider) return panelSlide(e.clientX);
	if (panelDragMove(e)) return;
	renderRing();
	const d = S.drag;
	if (!d) return updateCursor(p);
	switch (d.type) {
	case "newsel": {
		const r = norm(d.start, p);
		S.sel = { x: clamp(r.x, 0, S.W), y: clamp(r.y, 0, S.H), w: Math.min(r.w, S.W - r.x), h: Math.min(r.h, S.H - r.y) };
		break;
	}
	case "movesel":
		S.sel = { ...d.orig, x: clamp(d.orig.x + p.x - d.start.x, 0, S.W - d.orig.w), y: clamp(d.orig.y + p.y - d.start.y, 0, S.H - d.orig.h) };
		break;
	case "resize": {
		let x0 = d.orig.x, y0 = d.orig.y, x1 = x0 + d.orig.w, y1 = y0 + d.orig.h;
		if (d.h.includes("w")) x0 = p.x; if (d.h.includes("e")) x1 = p.x;
		if (d.h.includes("n")) y0 = p.y; if (d.h.includes("s")) y1 = p.y;
		const r = norm({ x: clamp(x0, 0, S.W), y: clamp(y0, 0, S.H) }, { x: clamp(x1, 0, S.W), y: clamp(y1, 0, S.H) });
		S.sel = r;
		break;
	}
	case "badge": {
		// The pointer appears once the drag leaves the circle; Shift snaps it to 45° steps.
		const s = d.shape, q = e.shiftKey ? constrain("line", s.c, p) : p;
		s.tip = Math.hypot(q.x - s.c.x, q.y - s.c.y) > s.size / 2 + 4 ? q : null;
		break;
	}
	case "movepicked":
		if (!d.moved) { commit(); d.moved = true; }
		movePicked(p.x - d.last.x, p.y - d.last.y);
		d.last = p;
		break;
	case "transform":
		transformMove(d, p, e.shiftKey);
		break;
	case "marquee":
		marqueeMove(d, p);
		break;
	case "draw": {
		const s = d.shape;
		if (s.pts) {
			const last = s.pts[s.pts.length - 1];
			if (Math.hypot(p.x - last.x, p.y - last.y) >= 1) s.pts.push(p);
		} else {
			s.b = e.shiftKey ? constrain(s.kind, s.a, p) : p;
		}
		break;
	}
	}
	render();
}

// Shift: lines and arrows snap to 45°, boxes become square.
function constrain(kind, a, p) {
	const dx = p.x - a.x, dy = p.y - a.y;
	if (kind === "line" || kind === "arrow") {
		const ang = Math.round(Math.atan2(dy, dx) / (Math.PI / 4)) * (Math.PI / 4), len = Math.hypot(dx, dy);
		return { x: a.x + Math.cos(ang) * len, y: a.y + Math.sin(ang) * len };
	}
	const m = Math.max(Math.abs(dx), Math.abs(dy));
	return { x: a.x + Math.sign(dx || 1) * m, y: a.y + Math.sign(dy || 1) * m };
}

// Left release anywhere.
function pointerUp(e) {
	if (e.button !== 0) return;
	if (S.panelSlider) { S.panelSlider = false; return; }
	if (panelDragEnd()) return;
	const d = S.drag;
	S.drag = null;
	if (!d) return;
	if (d.type === "newsel" && (!S.sel || S.sel.w < 4 || S.sel.h < 4)) S.sel = d.prev;
	if (d.type === "draw") {
		const s = d.shape, r = s.pts ? null : norm(s.a, s.b);
		const tiny = r && (s.kind === "line" || s.kind === "arrow" ? Math.hypot(r.w, r.h) < 3 : r.w < 3 || r.h < 3);
		if (tiny) { S.shapes.pop(); S.undo.pop(); } else pick([s.id]);
	}
	if (d.type === "badge") pick([d.shape.id]);
	render();
}

// Cursor for the pointer position when nothing is dragged.
function updateCursor(p) {
	const st = $("stage");
	const th = hitTransformHandle(p);
	if (th) { st.style.cursor = th.round ? "move" : HANDLE_CURSOR[th.id]; return; }
	const h = hitHandle(p);
	if (h) { st.style.cursor = HANDLE_CURSOR[h]; return; }
	if (onSelBorder(p)) { st.style.cursor = "move"; return; }
	if (S.sel && inRect(S.sel, p) && S.tool === "select" && !S.armedSymbol) {
		const s = hitShape(p);
		st.style.cursor = s ? "move" : "default";
		return;
	}
	st.style.cursor = S.tool === "text" && S.sel && inRect(S.sel, p) ? "text" : "crosshair";
}

// ---------------------------------------------------------------- keys

const TOOL_KEYS = Object.fromEntries(Object.entries(TOOLS).filter(([, t]) => t.key).map(([k, t]) => [t.key, k]));

function keyDown(e) {
	if (S.typing) return typingKey(e);
	const k = e.key, ctrl = e.ctrlKey || e.metaKey;
	if (k === "Escape") return escape();
	if (ctrl && e.code === "BracketRight") { e.preventDefault(); return reorderPicked(e.shiftKey ? "front" : "forward"); }
	if (ctrl && e.code === "BracketLeft") { e.preventDefault(); return reorderPicked(e.shiftKey ? "back" : "backward"); }
	if (ctrl && k.toLowerCase() === "a") { e.preventDefault(); pick(S.shapes.filter((s) => !s.hidden).map((s) => s.id)); return render(); }
	if (ctrl && (k === "z" || k === "Z")) { e.preventDefault(); return e.shiftKey ? redo() : undo(); }
	if (ctrl && k === "y") { e.preventDefault(); return redo(); }
	if (ctrl && k === "s") { e.preventDefault(); return pressButton("save"); }
	if (ctrl && k === "c") return pressButton("copy");
	if (ctrl) return;
	if (k === "Enter") return pressButton("copy");
	if (k === " ") { e.preventDefault(); return togglePanel(); }
	if (k === "?" || k === "F1") { e.preventDefault(); $("help").hidden = !$("help").hidden; return; }
	if (k === "Delete" || k === "Backspace") return deletePicked();
	const arrows = { ArrowLeft: [-1, 0], ArrowRight: [1, 0], ArrowUp: [0, -1], ArrowDown: [0, 1] }[k];
	if (arrows) { e.preventDefault(); const m = e.shiftKey ? 10 : 1; return nudge(arrows[0] * m, arrows[1] * m); }
	if (k === "[" || k === "]") return stepSize(k === "]" ? 1 : -1);
	if (k >= "1" && k <= "8") return setColor(NUMBER_KEYS[+k - 1]);
	if (k.toLowerCase() === "s") return toggleSymbols();
	const tool = TOOL_KEYS[k.toLowerCase()];
	if (tool) setTool(tool);
}

// Esc closes the innermost open thing first.
function escape() {
	if (S.wheel.open) return closeWheel();
	if (S.symbolsOpen || S.armedSymbol) { S.symbolsOpen = false; S.armedSymbol = null; return render(); }
	if (S.picked.length) { pick([]); return render(); }
	if (S.panelOpen) return togglePanel();
	if (!$("help").hidden) { $("help").hidden = true; return; }
	toast("Esc would cancel and close the editor (prototype)");
}

// Keys while a text shape is being edited.
function typingKey(e) {
	const s = S.shapes.find((x) => x.id === S.typing.id);
	const k = e.key;
	if (k === "Escape" || (k === "Enter" && !e.shiftKey)) { e.preventDefault(); return endTyping(); }
	if (k === "Enter") s.text += "\n";
	else if (k === "Backspace") s.text = e.ctrlKey ? s.text.replace(/\S*\s*$/, "") : s.text.slice(0, -1);
	else if (k.length === 1 && !e.ctrlKey && !e.metaKey) s.text += k;
	else if (e.ctrlKey && (k === "[" || k === "]")) return;
	else return;
	e.preventDefault();
	render();
}

// ---------------------------------------------------------------- wiring

function onWheel(e) {
	if (e.target.closest && e.target.closest(".lp-list")) return; // the layers list scrolls
	e.preventDefault();
	if (S.wheel.open) return;
	let steps = 0;
	if (e.deltaMode === 1 || Math.abs(e.deltaY) >= 50) {
		steps = -Math.sign(e.deltaY);
	} else {
		S.wheelAccum -= e.deltaY; // touchpads: one step per 50 px of travel
		steps = Math.trunc(S.wheelAccum / 50);
		S.wheelAccum -= steps * 50;
	}
	if (steps) stepSize(steps);
}

function resize() {
	S.W = window.innerWidth;
	S.H = window.innerHeight;
	render();
}

function init() {
	buildDesk();
	buildToolbar();
	buildWheel();
	buildPanel();
	buildSymbols();
	buildHelp();
	S.W = window.innerWidth;
	S.H = window.innerHeight;
	S.sel = { x: Math.round(S.W * 0.14), y: Math.round(S.H * 0.17), w: Math.round(S.W * 0.5), h: Math.round(S.H * 0.52) };
	seed();
	$("stage").addEventListener("mousedown", canvasDown);
	window.addEventListener("mousemove", pointerMove);
	window.addEventListener("mouseup", pointerUp);
	window.addEventListener("keydown", keyDown);
	window.addEventListener("wheel", onWheel, { passive: false });
	window.addEventListener("resize", resize);
	window.addEventListener("contextmenu", (e) => e.preventDefault());
	// Right button: open the wheel on press; pick on release when the pointer moved.
	window.addEventListener("mousedown", (e) => {
		const p = { x: e.clientX, y: e.clientY };
		if (e.button === 2) {
			e.preventDefault(); e.stopPropagation();
			if (S.wheel.open) closeWheel(); else openWheel(p);
			return;
		}
		if (S.wheel.open && e.button === 0) {
			e.preventDefault(); e.stopPropagation();
			const h = wheelHit(p);
			closeWheel();
			wheelPick(h);
		}
	}, true);
	window.addEventListener("mouseup", (e) => {
		if (e.button !== 2 || !S.wheel.open || !S.wheel.moved) return;
		const h = wheelHit({ x: e.clientX, y: e.clientY });
		closeWheel();
		wheelPick(h);
	}, true);
	render();
}

// A few starting annotations so the layers panel has content.
function seed() {
	const r = S.sel;
	const at = (fx, fy) => ({ x: r.x + r.w * fx, y: r.y + r.h * fy });
	let s = newShape("rect", at(0.08, 0.14)); s.b = at(0.62, 0.34);
	s = newShape("marker", at(0.1, 0.5)); s.pts = [at(0.1, 0.5), at(0.3, 0.5), at(0.5, 0.505)]; s.color = "#FDD835";
	s = newShape("arrow", at(0.9, 0.86)); s.b = at(0.66, 0.4); s.color = "#1E88E5";
	s = newShape("badge", at(0.86, 0.12), { c: at(0.86, 0.12), n: 1, tip: at(0.64, 0.2) });
	s = newShape("text", at(0.66, 0.86), { pos: at(0.5, 0.86), text: "Toolbar math lives here" }); s.color = "#FFFFFF";
}

init();
