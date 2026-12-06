"use strict";
// Overlay widgets: toolbar, tooltip, size HUD, color wheel, layers panel, symbols panel.
// They read and change the global state `S` defined in app.js.

const $ = (id) => document.getElementById(id);
const clamp = (v, lo, hi) => Math.max(lo, Math.min(hi, v));

// ---------------------------------------------------------------- toolbar

// Builds the toolbar buttons once.
function buildToolbar() {
	const tb = $("toolbar");
	tb.innerHTML = TOOLBAR.map((group) => group.map((id) => {
		const body = id === "style" ? '<span class="chip"></span>' : icon(id);
		return `<button class="tb" data-id="${id}">${body}</button>`;
	}).join("")).join('<span class="sep"></span>');
	tb.addEventListener("mousedown", (e) => e.stopPropagation());
	tb.addEventListener("click", (e) => {
		const b = e.target.closest(".tb");
		if (b) pressButton(b.dataset.id, b);
	});
	tb.addEventListener("mouseover", (e) => {
		const b = e.target.closest(".tb");
		if (b) scheduleTip(b);
	});
	tb.addEventListener("mouseleave", hideTip);
}

// Runs one toolbar button.
function pressButton(id, el) {
	hideTip();
	if (TOOLS[id]) return setTool(id);
	switch (id) {
	case "symbols": return toggleSymbols();
	case "style": {
		const r = el.getBoundingClientRect();
		return openWheel({ x: r.left + r.width / 2, y: r.top + r.height / 2 });
	}
	case "undo": return undo();
	case "redo": return redo();
	case "layers": return togglePanel();
	case "copy": return toast("Copied to the clipboard (prototype)");
	case "save": return toast("Saved Screenshot_2026-12-06_19-07-12.png (prototype)");
	case "close": return toast("The editor would close now (prototype)");
	}
}

// Updates button states, the style chip and the toolbar position.
function renderToolbar() {
	const tb = $("toolbar");
	const show = S.sel && !(S.drag && ["newsel", "movesel", "resize"].includes(S.drag.type));
	tb.hidden = !show;
	if (!show) return;
	for (const b of tb.querySelectorAll(".tb")) {
		const id = b.dataset.id;
		const on = id === S.tool ||
			(id === "symbols" && (S.symbolsOpen || S.armedSymbol)) ||
			(id === "layers" && S.panelOpen);
		b.classList.toggle("on", on);
		if (id === "undo") b.disabled = S.undo.length === 0;
		if (id === "redo") b.disabled = S.redo.length === 0;
	}
	const chip = tb.querySelector(".chip");
	const t = sizeTarget();
	const size = t ? currentSize(t) : 4;
	chip.style.setProperty("--c", S.color);
	chip.style.setProperty("--d", `${clamp(Math.round(6 + size * 0.5), 8, 20)}px`);

	// Below the selection; above when it does not fit; inside the bottom edge as a last resort.
	const w = tb.offsetWidth, h = tb.offsetHeight, gap = 8;
	let x = S.sel.x + S.sel.w / 2 - w / 2;
	let y = S.sel.y + S.sel.h + gap;
	if (y + h > S.H) y = S.sel.y - gap - h;
	if (y < 0) y = S.sel.y + S.sel.h - h - gap;
	const left = S.panelOpen ? $("layers").offsetWidth + 8 : 0; // never under the side panel
	tb.style.left = `${clamp(x, left, Math.max(left, S.W - w))}px`;
	tb.style.top = `${clamp(y, 0, Math.max(0, S.H - h))}px`;
}

// ---------------------------------------------------------------- tooltip

// Shows the tooltip for a toolbar button after TIP_MS.
function scheduleTip(b) {
	if (S.tipFor === b) return;
	hideTip();
	S.tipFor = b;
	S.tipTimer = setTimeout(() => {
		const id = b.dataset.id;
		const info = TOOLS[id] || BUTTONS[id];
		const key = TOOLS[id] ? TOOLS[id].key.toUpperCase() : info.key;
		const tip = $("tip");
		tip.innerHTML = `${info.label}${key ? `<kbd>${key}</kbd>` : ""}`;
		tip.hidden = false;
		const r = b.getBoundingClientRect();
		const tw = tip.offsetWidth, th = tip.offsetHeight;
		let y = r.top - 8 - th;
		if (y < 0) y = r.bottom + 8;
		tip.style.left = `${clamp(r.left + r.width / 2 - tw / 2, 4, S.W - tw - 4)}px`;
		tip.style.top = `${y}px`;
	}, TIP_MS);
}

// Hides the tooltip and cancels a pending one.
function hideTip() {
	clearTimeout(S.tipTimer);
	S.tipFor = null;
	$("tip").hidden = true;
}

// ---------------------------------------------------------------- size HUD

// Shows the size HUD for a tool key and value; it hides HUD_MS after the last change.
function showHud(key, value, limit, count) {
	const spec = TOOLS[key].size;
	const rungs = LADDER.filter((r) => r >= spec.min && r <= spec.max);
	const frac = rungs.length > 1 ? rungs.indexOf(value) / (rungs.length - 1) : 1;
	const hud = $("hud");
	let prev;
	if (key === "text" || key === "symbol") {
		prev = `<span style="font-size:${Math.min(value, 22)}px;color:${S.color};font-weight:600;line-height:1">Aa</span>`;
	} else if (key === "blur" || key === "pixelate") {
		prev = `<span style="color:var(--ui-icon)">${icon(key)}</span>`;
	} else {
		const d = Math.min(value, 22);
		const alpha = key === "marker" ? 0.45 : 1;
		prev = `<span style="width:${d}px;height:${d}px;border-radius:50%;background:${S.color};opacity:${alpha};box-shadow:0 0 0 1px rgba(255,255,255,.25)"></span>`;
	}
	hud.innerHTML = `<span class="hud-icon">${icon(key === "symbol" ? "symbols" : key)}</span>
		<span class="hud-prev">${prev}</span>
		<span class="hud-what">${count > 1 ? `${count} shapes · ` : ""}${spec.what}</span>
		<span class="hud-val">${value} px</span>
		<span class="hud-bar"><i style="width:${Math.round(frac * 100)}%"></i></span>
		${limit ? `<span class="hud-limit">${limit}</span>` : ""}`;
	hud.hidden = false;
	placeHud();
	clearTimeout(S.hudTimer);
	S.hudTimer = setTimeout(hideHud, HUD_MS);
	renderRing();
}

// Hides the HUD and ends size-change coalescing for undo.
function hideHud() {
	$("hud").hidden = true;
	S.coalesce = null;
	renderRing();
}

// Puts the HUD at the selection's top-right corner, mirroring the size label at top-left.
function placeHud() {
	const hud = $("hud");
	if (hud.hidden) return;
	const w = hud.offsetWidth, h = hud.offsetHeight, gap = 8;
	const base = S.sel || { x: 0, y: 0, w: S.W, h: S.H };
	let x = base.x + base.w - w;
	let y = base.y - gap - h;
	if (y < 0) {
		x = base.x + base.w - w - gap;
		y = base.y + gap;
	}
	// Stack above the size label when a narrow selection makes them collide.
	const label = $("dimlabel");
	if (!label.hidden) {
		const lx = label.offsetLeft + label.offsetWidth;
		const ly = label.offsetTop;
		if (x < lx + gap && Math.abs(y - ly) < h) y = y === base.y + gap ? ly + label.offsetHeight + 4 : ly - h - 4;
	}
	hud.style.left = `${clamp(x, 0, S.W - w)}px`;
	hud.style.top = `${clamp(y, 0, S.H - h)}px`;
}

// Draws the brush-size ring at the pointer while the HUD is visible.
function renderRing() {
	const ring = $("ring");
	const stroke = ["rect", "ellipse", "line", "arrow", "pen", "marker"];
	const t = sizeTarget();
	const show = !$("hud").hidden && t && !t.shapes && stroke.includes(t.key) && S.sel && inRect(S.sel, S.ptr);
	ring.hidden = !show;
	if (!show) return;
	const d = Math.max(currentSize(t), 2);
	Object.assign(ring.style, { left: `${S.ptr.x}px`, top: `${S.ptr.y}px`, width: `${d + 2}px`, height: `${d + 2}px` });
}

// ---------------------------------------------------------------- color wheel

// Nothing to prebuild: the wheel is redrawn as one svg on each change.
function buildWheel() {}

// Opens the wheel centred on p, kept fully on screen.
function openWheel(p) {
	hideTip();
	const m = WG.R_BG + 8;
	S.wheel = { open: true, c: { x: clamp(p.x, m, S.W - m), y: clamp(p.y, m, S.H - m) }, start: p, moved: false, hover: null };
	renderWheel();
}

// Closes the wheel without changing anything.
function closeWheel() {
	S.wheel = { open: false };
	renderWheel();
}

// Returns the block under p: {ring, i, name, hex}, {custom:true, ...}, {center:true}, or null.
function wheelHit(p) {
	const dx = p.x - S.wheel.c.x, dy = p.y - S.wheel.c.y;
	const d = Math.hypot(dx, dy);
	if (d < WG.R_HOLE) return { center: true };
	if (d > WG.R_OUT + WG.SLACK) return null;
	const ring = d < WG.R_MID ? "i" : "o";
	const deg = ((Math.atan2(dy, dx) * 180 / Math.PI + 90) % 360 + 360) % 360;
	const i = Math.floor(deg / (360 / WG.SLOTS)) % WG.SLOTS;
	if (ring === "o" && CUSTOM_SLOTS.includes(i)) return { ring, i: CUSTOM_SLOTS[0], custom: true, name: "Custom color", hex: null };
	const [name, hex] = (ring === "o" ? WHEEL_OUTER : WHEEL_INNER)[i];
	return { ring, i, name, hex };
}

// Applies a wheel hit: a color is picked; the custom block is a placeholder for now.
function wheelPick(h) {
	if (!h || h.center) return;
	if (h.custom) return toast("The custom color picker comes later");
	setColor(h.hex);
}

// Svg path of one ring block between radii r0..r1 and slot angles a0..a1 (radians).
function sectorPath(r0, r1, a0, a1) {
	const c = WG.R_BG;
	const pt = (r, a) => `${(c + Math.cos(a) * r).toFixed(2)} ${(c + Math.sin(a) * r).toFixed(2)}`;
	const large = a1 - a0 > Math.PI ? 1 : 0;
	return `M${pt(r1, a0)} A${r1} ${r1} 0 ${large} 1 ${pt(r1, a1)} L${pt(r0, a1)} A${r0} ${r0} 0 ${large} 0 ${pt(r0, a0)} Z`;
}

// Start and end angle of slot i spanning n slots; slot 0 starts at 12 o'clock.
function slotAngles(i, n) {
	const step = 2 * Math.PI / WG.SLOTS;
	const a0 = -Math.PI / 2 + i * step;
	return [a0, a0 + n * step];
}

// Draws the wheel: ring blocks, the custom block, the current-color dot, the hover pop-out and the preview.
function renderWheel() {
	const wheel = $("wheel"), label = $("wlabel");
	wheel.hidden = label.hidden = !S.wheel.open;
	if (!S.wheel.open) return;
	wheel.style.left = `${S.wheel.c.x}px`;
	wheel.style.top = `${S.wheel.c.y}px`;
	const h = S.wheel.hover;
	const hoverKey = h && !h.center ? `${h.ring}${h.i}` : "";
	const c = WG.R_BG, cur = S.color.toUpperCase();
	let blocks = "", top = "";
	for (const [ring, list, r0, r1] of [["i", WHEEL_INNER, WG.R_HOLE, WG.R_MID], ["o", WHEEL_OUTER, WG.R_MID, WG.R_OUT]]) {
		for (let i = 0; i < WG.SLOTS; i++) {
			const custom = ring === "o" && CUSTOM_SLOTS.includes(i);
			if (custom && i !== CUSTOM_SLOTS[0]) continue;
			const span = custom ? CUSTOM_SLOTS.length : 1;
			const [a0, a1] = slotAngles(i, span);
			const hex = list[i][1];
			const hov = hoverKey === `${ring}${i}`;
			const fill = custom ? "url(#rainbow)" : hex;
			const path = sectorPath(r0, r1 + (hov ? WG.POP : 0), a0, a1);
			const block = `<path d="${path}" fill="${fill}" stroke="#18181b" stroke-width="${WG.GAP}"/>`;
			const mid = (a0 + a1) / 2, rm = (r0 + r1) / 2;
			const mx = c + Math.cos(mid) * rm, my = c + Math.sin(mid) * rm;
			let mark = "";
			if (custom) {
				mark = `<path d="M${mx - 6} ${my} H${mx + 6} M${mx} ${my - 6} V${my + 6}" stroke="#000" stroke-opacity=".45" stroke-width="4" stroke-linecap="round"/>` +
					`<path d="M${mx - 6} ${my} H${mx + 6} M${mx} ${my - 6} V${my + 6}" stroke="#fff" stroke-width="2" stroke-linecap="round"/>`;
			} else if (hex === cur) {
				mark = `<circle cx="${mx}" cy="${my}" r="3.5" fill="${luminance(hex) > 0.5 ? "#18181b" : "#fff"}"/>`;
			}
			if (hov) top = block + `<path d="${path}" fill="none" stroke="#fff" stroke-width="2"/>` + mark;
			else blocks += block + mark;
		}
	}
	const shown = h && !h.center && !h.custom ? h.hex : S.color;
	wheel.innerHTML = `<svg width="${2 * c}" height="${2 * c}" viewBox="0 0 ${2 * c} ${2 * c}">
		<defs><linearGradient id="rainbow" x1="0" x2="1">
			<stop offset="0" stop-color="#FF3B30"/><stop offset=".2" stop-color="#FFCC00"/><stop offset=".4" stop-color="#34C759"/>
			<stop offset=".6" stop-color="#00C7FF"/><stop offset=".8" stop-color="#5856D6"/><stop offset="1" stop-color="#FF2D92"/>
		</linearGradient></defs>
		<circle cx="${c}" cy="${c}" r="${WG.R_OUT + WG.POP + 1}" fill="#18181b" stroke="rgba(255,255,255,.1)"/>
		${blocks}${top}
		<circle cx="${c}" cy="${c}" r="${WG.R_PREVIEW}" fill="${shown}" stroke="rgba(255,255,255,.5)"/>
	</svg>`;
	const name = h && !h.center ? (h.custom ? "Custom color" : h.name) : (colorName(S.color) || "Custom");
	label.textContent = h && h.custom ? "Custom color · later" : `${name} · ${shown.toUpperCase()}`;
	const lw = label.offsetWidth, lh = label.offsetHeight;
	let ly = S.wheel.c.y + WG.R_BG + 6;
	if (ly + lh > S.H) ly = S.wheel.c.y - WG.R_BG - 6 - lh;
	label.style.left = `${S.wheel.c.x - lw / 2}px`;
	label.style.top = `${ly}px`;
}

// Returns the palette name of a hex color, or "".
function colorName(hex) {
	const all = WHEEL_OUTER.concat(WHEEL_INNER);
	const hit = all.find(([, h]) => h && h === hex.toUpperCase());
	return hit ? hit[0] : "";
}

// Relative luminance of a #RRGGBB color, 0..1.
function luminance(hex) {
	const n = parseInt(hex.slice(1), 16);
	const lin = (c) => { c /= 255; return c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4; };
	return 0.2126 * lin(n >> 16 & 255) + 0.7152 * lin(n >> 8 & 255) + 0.0722 * lin(n & 255);
}

// ---------------------------------------------------------------- layers panel

// Builds the panel's footer and wires its events once.
function buildPanel() {
	const panel = $("layers");
	panel.querySelector('[data-act="close-panel"]').innerHTML = icon("close");
	panel.querySelector(".lp-foot").innerHTML = [
		["front", "Bring to front", "Ctrl+Shift+]"], ["forward", "Bring forward", "Ctrl+]"],
		["backward", "Send backward", "Ctrl+["], ["back", "Send to back", "Ctrl+Shift+["],
	].map(([a, t, k]) => `<button class="ib" data-act="${a}" title="${t}  ${k}">${icon(a)}</button>`).join("") +
		'<span class="sp"></span><button class="ib" data-act="delete" title="Delete  Del">' + icon("trash") + "</button>";
	panel.addEventListener("mousedown", (e) => {
		e.stopPropagation();
		const act = e.target.closest("[data-act]");
		if (act && act.dataset.act === "size") { S.panelSlider = true; panelSlide(e.clientX); return; }
		if (act && act.dataset.act === "color") { const r = act.getBoundingClientRect(); return openWheel({ x: r.left + r.width / 2, y: r.bottom + WG.R_BG }); }
		if (act) return;
		const row = e.target.closest(".row");
		if (row) S.panelDrag = { id: +row.dataset.id, y: e.clientY, active: false, add: e.shiftKey || e.ctrlKey };
	});
	panel.addEventListener("click", (e) => {
		const act = e.target.closest("[data-act]");
		if (!act) return;
		const row = e.target.closest(".row");
		switch (act.dataset.act) {
		case "size": case "color": return;
		case "close-panel": return togglePanel();
		case "eye": return toggleHidden(+row.dataset.id);
		case "delete": return row ? deleteShape(+row.dataset.id) : deletePicked();
		default: return reorderPicked(act.dataset.act);
		}
	});
	const list = panel.querySelector(".lp-list");
	list.addEventListener("mouseover", (e) => {
		const row = e.target.closest(".row");
		const id = row ? +row.dataset.id : null;
		if (id !== S.hover) { S.hover = id; renderOutlines(); }
	});
	list.addEventListener("mouseleave", () => { S.hover = null; renderOutlines(); });
}

// Opens or closes the layers panel.
function togglePanel() {
	S.panelOpen = !S.panelOpen;
	S.hover = null;
	render();
}

// Redraws the rows (topmost shape first) and places the panel beside the selection.
function renderPanel() {
	const panel = $("layers");
	panel.hidden = !S.panelOpen;
	if (panel.hidden) return;
	const rows = S.shapes.slice().reverse();
	panel.querySelector(".lp-count").textContent = rows.length ? rows.length : "";
	const list = panel.querySelector(".lp-list");
	const keep = list.scrollTop;
	list.innerHTML = rows.length ? rows.map((s) => `
		<div class="row${isPicked(s.id) ? " sel" : ""}${s.hidden ? " off" : ""}" data-id="${s.id}">
			<button class="ib" data-act="eye" title="${s.hidden ? "Show" : "Hide"}">${icon(s.hidden ? "eyeoff" : "eye")}</button>
			<span class="kind">${icon(s.kind)}</span>
			<span class="name">${escapeHtml(shapeName(s))}</span>
			<span class="dot" style="background:${s.color}"></span>
			<span class="size">${s.size}</span>
			<button class="ib del" data-act="delete" title="Delete">${icon("trash")}</button>
		</div>`).join("") :
		'<div class="empty">No annotations yet.<br>Draw something, then reorder it here.</div>';
	list.scrollTop = keep;
	for (const b of panel.querySelectorAll(".lp-foot .ib")) {
		const a = b.dataset.act;
		b.disabled = !S.picked.length || (a !== "delete" && !canRestack(a));
	}

	renderPanelTool();
}

// Active tool section: what the wheel resizes and the current color, like Flameshot's side panel.
function renderPanelTool() {
	const host = $("layers").querySelector(".lp-tool");
	const t = sizeTarget();
	if (!t) {
		host.innerHTML = `<div class="tname">${icon("select")}Select</div>
			<span class="lbl">Color</span><span class="swatch" data-act="color" style="background:${S.color}"></span><span class="val">${S.color.toUpperCase()}</span>`;
		return;
	}
	const spec = TOOLS[t.key].size, value = currentSize(t);
	const rungs = LADDER.filter((r) => r >= spec.min && r <= spec.max);
	const frac = rungs.length > 1 ? rungs.indexOf(value) / (rungs.length - 1) : 1;
	const n = t.shapes ? t.shapes.length : 0;
	const title = n > 1 ? `${n} picked shapes` : n === 1 ? `${TOOLS[t.key].label} (picked)` : TOOLS[t.key].label;
	host.innerHTML = `<div class="tname">${icon(t.key === "symbol" ? "symbols" : t.key)}${title}</div>
		<span class="lbl">${spec.what}</span>
		<span class="track" data-act="size"><i style="width:${frac * 100}%"></i><b style="left:${frac * 100}%"></b></span>
		<span class="val">${value} px</span>
		<span class="lbl">Color</span><span class="swatch" data-act="color" style="background:${S.color}"></span><span class="val">${S.color.toUpperCase()}</span>`;
}

// Sets the active size from a pointer x over the panel's size track.
function panelSlide(clientX) {
	const track = $("layers").querySelector('.track');
	const t = sizeTarget();
	if (!track || !t) return;
	const spec = TOOLS[t.key].size;
	const rungs = LADDER.filter((r) => r >= spec.min && r <= spec.max);
	const r = track.getBoundingClientRect();
	const want = rungs[Math.round(clamp((clientX - r.left) / r.width, 0, 1) * (rungs.length - 1))];
	const steps = rungs.indexOf(want) - rungs.indexOf(ladderStep(currentSize(t), 0, spec.min, spec.max));
	if (steps) stepSize(steps);
}

// Tracks a row drag in the panel; returns true while it owns the pointer.
function panelDragMove(e) {
	const d = S.panelDrag;
	if (!d) return false;
	if (!d.active && Math.abs(e.clientY - d.y) < 4) return true;
	d.active = true;
	const list = $("layers").querySelector(".lp-list");
	const rows = [...list.querySelectorAll(".row")];
	let gap = rows.length;
	for (let i = 0; i < rows.length; i++) {
		const r = rows[i].getBoundingClientRect();
		if (e.clientY < r.top + r.height / 2) { gap = i; break; }
	}
	d.gap = gap;
	for (const r of rows) r.classList.toggle("dragging", +r.dataset.id === d.id);
	let drop = list.querySelector(".drop");
	if (!drop) { drop = document.createElement("div"); drop.className = "drop"; list.appendChild(drop); }
	const ref = rows[gap] || rows[rows.length - 1];
	drop.style.top = `${gap < rows.length ? ref.offsetTop : ref.offsetTop + ref.offsetHeight}px`;
	return true;
}

// Finishes a row drag: a click selects, a drag moves the shape to the drop gap.
function panelDragEnd() {
	const d = S.panelDrag;
	if (!d) return false;
	S.panelDrag = null;
	if (!d.active) {
		if (d.add) togglePick(d.id); else pick([d.id]);
		render();
		return true;
	}
	const rows = S.shapes.slice().reverse().map((s) => s.id);
	const from = rows.indexOf(d.id);
	let to = d.gap > from ? d.gap - 1 : d.gap;
	if (to !== from) {
		commit();
		rows.splice(from, 1);
		rows.splice(to, 0, d.id);
		const byId = new Map(S.shapes.map((s) => [s.id, s]));
		S.shapes = rows.reverse().map((id) => byId.get(id));
	}
	pick([d.id]);
	render();
	return true;
}

// ---------------------------------------------------------------- symbols panel

// Builds the 6×2 symbol grid once.
function buildSymbols() {
	const p = $("symbols");
	p.innerHTML = SYMBOLS.map((g) => `<button data-g="${g}">${g}</button>`).join("");
	p.addEventListener("mousedown", (e) => e.stopPropagation());
	p.addEventListener("click", (e) => {
		const b = e.target.closest("button");
		if (!b) return;
		S.armedSymbol = b.dataset.g;
		S.symbolsOpen = false;
		render();
	});
}

// Opens or closes the symbols panel.
function toggleSymbols() {
	S.symbolsOpen = !S.symbolsOpen;
	if (!S.symbolsOpen) S.armedSymbol = null;
	render();
}

// Places the symbols panel above the toolbar (below when there is no room).
function renderSymbols() {
	const p = $("symbols"), tb = $("toolbar");
	p.hidden = !S.symbolsOpen || tb.hidden;
	if (p.hidden) return;
	const w = p.offsetWidth, h = p.offsetHeight;
	let y = tb.offsetTop - 6 - h;
	if (y < 0) y = tb.offsetTop + tb.offsetHeight + 6;
	p.style.left = `${clamp(tb.offsetLeft + tb.offsetWidth / 2 - w / 2, 0, S.W - w)}px`;
	p.style.top = `${y}px`;
}

// ---------------------------------------------------------------- prototype chrome

// Fills the key reference card.
function buildHelp() {
	const keys = [
		["Right-click", "color wheel"], ["Mouse wheel", "size of active tool"], ["Space", "layers panel"],
		["V R E L A P M", "select · shapes · pen · marker"], ["T S", "text · symbols"], ["B, then drag", "badge with a pointer"], ["U X", "blur · pixelate"],
		["[ ]", "size down / up"], ["1–8", "quick colors"], ["Ctrl+] / Ctrl+[", "forward / backward"],
		["Ctrl+Shift+] / [", "to front / to back"], ["Delete", "delete picked"], ["Shift+click · drag box", "pick several (Select tool)"],
		["Ctrl+A", "pick all"], ["Arrows", "move picked (Shift: 10 px)"], ["Handles", "resize · Shift keeps ratio"], ["Ctrl+Z / Ctrl+Shift+Z", "undo / redo"],
		["Shift + drag", "snap / square"], ["Esc", "close the open popup"], ["?", "this card"],
	];
	$("help").innerHTML = "<h4>Keys</h4>" + keys.map(([k, v]) => `<div><kbd>${k}</kbd><span>${v}</span></div>`).join("");
}

// Shows a short message at the top of the screen.
function toast(text) {
	const t = $("toast");
	t.textContent = text;
	t.hidden = false;
	clearTimeout(S.toastTimer);
	S.toastTimer = setTimeout(() => { t.hidden = true; }, 1600);
}

// Escapes text for innerHTML.
function escapeHtml(s) {
	return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
}
