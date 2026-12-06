package editor

import "core:math"
import "core:unicode/utf8"

// shape_name returns a shape's layers list name.
shape_name :: proc(s: ^State, shape: ^Shape) -> string {
	switch k in shape.kind {
	case Text_Shape:
		if k.symbol {
			glyph := run_text(s, s.runs[int(u32(k.run))])
			return concat3("Symbol ", glyph, "")
		}
		return text_shape_name(s, k.run)
	case Badge_Shape:
		return concat3("Badge ", int_text(k.number), "")
	case Rect_Shape,
	     Ellipse_Shape,
	     Line_Shape,
	     Arrow_Shape,
	     Pen_Shape,
	     Marker_Shape,
	     Blur_Shape,
	     Pixelate_Shape:
	}
	label := SIZE_LABEL[size_kind_for_shape(shape.kind)]
	return concat3(label, " ", int_text(u32(shape.seq)))
}

// text_shape_name formats a text shape's name from its run text.
@(private)
text_shape_name :: proc(s: ^State, run_id: Text_Run_Id) -> string {
	index := int(u32(run_id))
	if index >= len(s.runs) {
		return "Text"
	}
	raw := run_text(s, s.runs[index])
	buf, _ := make([]u8, len(raw), context.temp_allocator)
	for i in 0 ..< len(raw) {
		buf[i] = ' ' if raw[i] == '\n' else raw[i]
	}
	text := string(buf)
	start := 0
	end := len(text)
	for start < end && (text[start] == ' ' || text[start] == '\t') {
		start += 1
	}
	for end > start && (text[end - 1] == ' ' || text[end - 1] == '\t') {
		end -= 1
	}
	text = text[start:end]
	if len(text) == 0 {
		return "Text"
	}
	// Count runes; names longer than 18 runes keep the first 17 plus an ellipsis.
	count := 0
	cut := len(text)
	for i := 0; i < len(text); {
		_, size := utf8.decode_rune_in_string(text[i:])
		if size <= 0 {
			size = 1
		}
		count += 1
		if count == 18 {
			cut = i
		}
		i += size
	}
	body := text
	if count > 18 {
		body = concat3(text[:cut], "…", "")
	}
	return concat3("Text “", body, "”")
}

// sync_panel_texts refreshes panel text runs when they are stale.
sync_panel_texts :: proc(s: ^State) {
	if !s.panel_open || s.panel_synced {
		return
	}
	scale := s.ui_scale
	fg := u32(0xFFE4_E4E7)
	muted := u32(0xFFA1_A1AA)
	// Header and subheader.
	alive := panel_alive_count(s)
	count_text := int_text(u32(alive)) if alive > 0 else ""
	s.panel_count_run = hud_run(s, s.panel_count_run, count_text, 14 * scale, muted)
	s.panel_head_run = hud_run(s, s.panel_head_run, "Layers", 14 * scale, fg)
	s.panel_color_run = hud_run(s, s.panel_color_run, "Color", 12.5 * scale, muted)
	s.panel_sub_run = hud_run(s, s.panel_sub_run, "Layers", 12 * scale, fg)
	s.panel_sub_muted_run = hud_run(
		s,
		s.panel_sub_muted_run,
		"top first · drag to reorder",
		12 * scale,
		muted,
	)
	s.panel_empty1_run = hud_run(s, s.panel_empty1_run, "No annotations yet.", 12.5 * scale, muted)
	s.panel_empty2_run = hud_run(
		s,
		s.panel_empty2_run,
		"Draw something, then reorder it here.",
		12.5 * scale,
		muted,
	)
	// Tool section.
	target, has_target := size_target(s)
	if has_target {
		title := panel_tool_title(s, target)
		s.panel_title_run = hud_run(s, s.panel_title_run, title, 13 * scale, fg)
		s.panel_label_run = hud_run(
			s,
			s.panel_label_run,
			SIZE_WHAT[target.kind],
			12.5 * scale,
			muted,
		)
		value := concat3(int_text(u32(math.round(target.size))), " px", "")
		s.panel_value_run = hud_run(s, s.panel_value_run, value, 12.5 * scale, fg)
	} else {
		s.panel_title_run = hud_run(s, s.panel_title_run, "Select", 13 * scale, fg)
		s.panel_label_run = hud_run(s, s.panel_label_run, "", 12.5 * scale, muted)
		s.panel_value_run = hud_run(s, s.panel_value_run, "", 12.5 * scale, fg)
	}
	s.panel_hex_run = hud_run(s, s.panel_hex_run, hex_text(s.style.color), 12.5 * scale, fg)
	// Per-shape rows.
	for id in s.order {
		shape := shape_mut(s, id)
		if shape == nil || !shape.alive {
			continue
		}
		idx := int(u32(id))
		for len(s.panel_name_runs) <= idx {
			append(&s.panel_name_runs, NO_RUN)
		}
		for len(s.panel_size_runs) <= idx {
			append(&s.panel_size_runs, NO_RUN)
		}
		name_color := fg if !shape.hidden else u32(0x66E4_E4E7)
		size_color := muted if !shape.hidden else u32(0x66A1_A1AA)
		s.panel_name_runs[idx] = hud_run(
			s,
			s.panel_name_runs[idx],
			shape_name(s, shape),
			12.5 * scale,
			name_color,
		)
		size_text := int_text(u32(math.round(shape.style.width / scale)))
		s.panel_size_runs[idx] = hud_run(
			s,
			s.panel_size_runs[idx],
			size_text,
			12.5 * scale,
			size_color,
		)
	}
	s.panel_synced = true
}

// panel_tool_title returns the tool section title for a size target.
@(private)
panel_tool_title :: proc(s: ^State, target: Size_Target) -> string {
	n := int(target.count) if target.shapes else 0
	if n > 1 {
		return concat3(int_text(u32(n)), " picked shapes", "")
	}
	if n == 1 {
		return concat3(SIZE_LABEL[target.kind], " (picked)", "")
	}
	return SIZE_LABEL[target.kind]
}
