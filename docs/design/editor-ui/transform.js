"use strict";
// Shape selection and transforms: picking (one or many), the transform box and its handles,
// marquee selection, moving, nudging, resizing, restacking and deleting the picked shapes.

const ACCENT = "#60A5FA";
const BOX_HANDLES = { nw: [0, 0], n: [0.5, 0], ne: [1, 0], e: [1, 0.5], se: [1, 1], s: [0.5, 1], sw: [0, 1], w: [0, 0.5] };
const SIZED_KINDS = ["text", "badge", "symbol"]; // kinds whose size scales with the box
const HANDLE_HIT = 8;

const isPicked = (id) => S.picked.includes(id);
const pickedShapes = () => S.shapes.filter((s) => isPicked(s.id) && !s.hidden);

// Replaces the picked set.
function pick(ids) {
	S.picked = ids.filter((id) => S.shapes.some((s) => s.id === id));
}

// Adds or removes one shape from the picked set.
function togglePick(id) {
	pick(isPicked(id) ? S.picked.filter((x) => x !== id) : S.picked.concat(id));
}

// Union of the picked shapes' visual boxes, grown by 4 px; null when nothing is picked.
function pickedBox() {
	const list = pickedShapes();
	if (!list.length) return null;
	let x0 = Infinity, y0 = Infinity, x1 = -Infinity, y1 = -Infinity;
	for (const s of list) {
		const r = bbox(s);
		x0 = Math.min(x0, r.x); y0 = Math.min(y0, r.y); x1 = Math.max(x1, r.x + r.w); y1 = Math.max(y1, r.y + r.h);
	}
	return grow({ x: x0, y: y0, w: x1 - x0, h: y1 - y0 }, 4);
}

// Union of the picked shapes' geometry (points without stroke padding); resizing maps this box.
function pickedGeomBox() {
	let x0 = Infinity, y0 = Infinity, x1 = -Infinity, y1 = -Infinity;
	for (const s of pickedShapes()) {
		const r = s.a ? norm(s.a, s.b) : s.pts ? ptsRect(s.pts) : bbox(s);
		x0 = Math.min(x0, r.x); y0 = Math.min(y0, r.y); x1 = Math.max(x1, r.x + r.w); y1 = Math.max(y1, r.y + r.h);
	}
	return { x: x0, y: y0, w: x1 - x0, h: y1 - y0 };
}

// Handles of the transform UI: endpoints for one line or arrow, else eight box handles (+ a badge tip).
function transformHandles() {
	if (S.typing || (S.drag && S.drag.type === "draw")) return [];
	const list = pickedShapes();
	if (!list.length) return [];
	const one = list.length === 1 ? list[0] : null;
	if (one && (one.kind === "line" || one.kind === "arrow")) {
		return [{ id: "a", x: one.a.x, y: one.a.y, round: true }, { id: "b", x: one.b.x, y: one.b.y, round: true }];
	}
	const r = pickedBox();
	const out = Object.entries(BOX_HANDLES).map(([id, [fx, fy]]) => ({ id, x: r.x + fx * r.w, y: r.y + fy * r.h }));
	if (one && one.kind === "badge" && one.tip) out.push({ id: "tip", x: one.tip.x, y: one.tip.y, round: true });
	return out;
}

// The transform handle under p, or null.
function hitTransformHandle(p) {
	const hs = transformHandles();
	for (let i = hs.length - 1; i >= 0; i--) {
		if (Math.abs(p.x - hs[i].x) <= HANDLE_HIT && Math.abs(p.y - hs[i].y) <= HANDLE_HIT) return hs[i];
	}
	return null;
}

// The geometry box and the padding between it and the drawn box, so the handle sits on the drawn edge.
function transformFrame() {
	const vis = pickedBox(), box = pickedGeomBox();
	return { box, pad: { l: box.x - vis.x, t: box.y - vis.y, r: vis.x + vis.w - box.x - box.w, b: vis.y + vis.h - box.y - box.h } };
}

// Starts dragging a transform handle; the picked shapes are copied so every move maps from the start.
function startTransform(h) {
	S.drag = {
		type: "transform", h: h.id, moved: false, ...transformFrame(),
		orig: new Map(pickedShapes().map((s) => [s.id, JSON.parse(JSON.stringify(s))])),
	};
}

// Applies a transform drag at pointer p; Shift keeps the aspect ratio (corners) or snaps 45° (endpoints).
function transformMove(d, p, shift) {
	if (!d.moved) { commit(); d.moved = true; }
	const byId = new Map(S.shapes.map((s) => [s.id, s]));
	if (d.h === "a" || d.h === "b" || d.h === "tip") {
		const [id, o] = [...d.orig][0];
		const s = byId.get(id);
		if (d.h === "tip") {
			const q = shift ? constrain("line", s.c, p) : p;
			s.tip = Math.hypot(q.x - s.c.x, q.y - s.c.y) > s.size / 2 + 4 ? q : null;
		} else {
			const other = d.h === "a" ? o.b : o.a;
			s[d.h] = shift ? constrain("line", other, p) : { ...p };
		}
		return;
	}
	const b = d.box, h = d.h, MIN = 2;
	const bw = Math.max(b.w, 1), bh = Math.max(b.h, 1); // a flat stroke keeps its thin axis
	let x0 = b.x, y0 = b.y, x1 = b.x + b.w, y1 = b.y + b.h;
	if (h.includes("w") && b.w >= 1) x0 = Math.min(p.x + d.pad.l, x1 - MIN);
	if (h.includes("e") && b.w >= 1) x1 = Math.max(p.x - d.pad.r, x0 + MIN);
	if (h.includes("n") && b.h >= 1) y0 = Math.min(p.y + d.pad.t, y1 - MIN);
	if (h.includes("s") && b.h >= 1) y1 = Math.max(p.y - d.pad.b, y0 + MIN);
	let sx = b.w >= 1 ? (x1 - x0) / bw : 1, sy = b.h >= 1 ? (y1 - y0) / bh : 1;
	if (shift && h.length === 2) {
		const k = Math.max(sx, sy);
		sx = sy = k;
		if (h.includes("w")) x0 = x1 - bw * k; else x1 = x0 + bw * k;
		if (h.includes("n")) y0 = y1 - bh * k; else y1 = y0 + bh * k;
	}
	const map = (q) => ({ x: x0 + (q.x - b.x) * sx, y: y0 + (q.y - b.y) * sy });
	const factor = h.length === 2 ? Math.sqrt(sx * sy) : h === "e" || h === "w" ? sx : sy;
	for (const [id, o] of d.orig) {
		const s = byId.get(id);
		if (!s) continue;
		if (o.a) { s.a = map(o.a); s.b = map(o.b); }
		if (o.pts) s.pts = o.pts.map(map);
		if (o.pos) s.pos = map(o.pos);
		if (o.c) s.c = map(o.c);
		if (o.tip) s.tip = map(o.tip);
		if (SIZED_KINDS.includes(s.kind)) {
			const spec = TOOLS[s.kind].size;
			s.size = Math.round(clamp(o.size * factor, spec.min, spec.max));
		}
	}
}

// Moves the picked shapes by (dx, dy).
function movePicked(dx, dy) {
	for (const s of pickedShapes()) translate(s, dx, dy);
}

// Arrow keys: move picked shapes, else the capture selection; Shift moves 10 px.
function nudge(dx, dy) {
	if (S.picked.length) {
		commit();
		movePicked(dx, dy);
	} else if (S.sel) {
		S.sel = { ...S.sel, x: clamp(S.sel.x + dx, 0, S.W - S.sel.w), y: clamp(S.sel.y + dy, 0, S.H - S.sel.h) };
	}
	render();
}

// Updates the marquee: picks every visible shape whose box touches it (added to the base set with Shift).
function marqueeMove(d, p) {
	d.rect = norm(d.start, p);
	const hit = S.shapes.filter((s) => !s.hidden && rectsTouch(bbox(s), d.rect)).map((s) => s.id);
	pick([...new Set(d.base.concat(hit))]);
}

const rectsTouch = (a, b) => a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h;

// The draw order after restacking the picked shapes: front, forward, backward or back.
function restacked(how) {
	const list = S.shapes.slice();
	const on = (s) => isPicked(s.id);
	switch (how) {
	case "front": return list.filter((s) => !on(s)).concat(list.filter(on));
	case "back": return list.filter(on).concat(list.filter((s) => !on(s)));
	case "forward":
		for (let i = list.length - 2; i >= 0; i--) if (on(list[i]) && !on(list[i + 1])) [list[i], list[i + 1]] = [list[i + 1], list[i]];
		return list;
	case "backward":
		for (let i = 1; i < list.length; i++) if (on(list[i]) && !on(list[i - 1])) [list[i], list[i - 1]] = [list[i - 1], list[i]];
		return list;
	}
	return list;
}

// True when restacking would change the draw order.
const canRestack = (how) => restacked(how).some((s, i) => s !== S.shapes[i]);

// Restacks the picked shapes as one undo step.
function reorderPicked(how) {
	if (!canRestack(how)) return;
	commit();
	S.shapes = restacked(how);
	render();
}

// Deletes every picked shape as one undo step.
function deletePicked() {
	if (!S.picked.length) return;
	commit();
	S.shapes = S.shapes.filter((s) => !isPicked(s.id));
	S.picked = [];
	S.hover = null;
	render();
}

// Svg for the transform UI: per-shape outlines when several are picked, the box, the handles, the marquee.
function transformSvg() {
	let out = "";
	const list = pickedShapes();
	const handles = transformHandles();
	if (list.length > 1) {
		for (const s of list) {
			const r = grow(bbox(s), 2);
			out += `<rect x="${r.x}" y="${r.y}" width="${r.w}" height="${r.h}" fill="none" stroke="${ACCENT}" stroke-opacity=".6"/>`;
		}
	}
	if (handles.length && !handles[0].round) {
		const r = pickedBox();
		out += `<rect x="${r.x}" y="${r.y}" width="${r.w}" height="${r.h}" fill="none" stroke="#000" stroke-opacity=".45" stroke-width="3"/>` +
			`<rect x="${r.x}" y="${r.y}" width="${r.w}" height="${r.h}" fill="none" stroke="${ACCENT}"/>`;
	}
	for (const h of handles) {
		out += h.round ?
			`<circle cx="${h.x}" cy="${h.y}" r="5" fill="#fff" stroke="${ACCENT}" stroke-width="1.5"/>` :
			`<rect x="${h.x - 4}" y="${h.y - 4}" width="8" height="8" fill="#fff" stroke="${ACCENT}" stroke-width="1.5"/>`;
	}
	const m = S.drag && S.drag.type === "marquee" && S.drag.rect;
	if (m) out += `<rect x="${m.x}" y="${m.y}" width="${m.w}" height="${m.h}" fill="${ACCENT}" fill-opacity=".08" stroke="${ACCENT}" stroke-dasharray="4 3"/>`;
	return out;
}
