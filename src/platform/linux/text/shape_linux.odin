package text

import raster "../../../raster"
import "core:c"
import "core:unicode/utf8"

// Glyph_Key identifies a rasterized glyph by font and pixel size.
Glyph_Key :: struct {
	font: int,
	id:   u32,
	px:   i32,
}
// Glyph describes pixels stored in the engine's flat buffers.
Glyph :: struct {
	left, top, w, h: i32,
	color:           bool,
	offset:          int,
}
// Shaped_Glyph records a glyph and its run position.
Shaped_Glyph :: struct {
	font:                        int,
	id, cluster:                 u32,
	advance, x_offset, y_offset: i32,
}

// shape appends shaped runs after replacing ASCII controls with spaces.
@(private, require_results)
shape :: proc(e: ^Engine, text: string) -> (out: [dynamic]Shaped_Glyph, err: Error) {
	out = make([dynamic]Shaped_Glyph, context.temp_allocator)
	if len(text) == 0 {
		return
	}
	line := make([]u8, len(text), context.temp_allocator) or_return
	defer delete(line, context.temp_allocator)
	copy(line, transmute([]u8)text)
	for &b in line {
		if b < 0x20 || b == 0x7f {
			b = ' '
		}
	}
	s := string(line)
	start, pos, previous := 0, 0, -1
	for pos < len(s) {
		r, size := utf8.decode_rune_in_string(s[pos:])
		next: rune
		if pos + size < len(s) {
			next, _ = utf8.decode_rune_in_string(s[pos + size:])
		}
		font := choose_font(e, r, next, previous)
		if previous >= 0 && font != previous {
			err = shape_run(e, s, start, pos, previous, &out)
			if err != nil {
				return
			}
			start = pos
		}
		previous = font
		pos += size
	}
	if previous >= 0 {
		err = shape_run(e, s, start, pos, previous, &out)
	}
	return
}
// shape_run shapes an entire font run with surrounding UTF-8 context.
@(private, require_results)
shape_run :: proc(
	e: ^Engine,
	line: string,
	start, end, font_index: int,
	out: ^[dynamic]Shaped_Glyph,
) -> Error {
	if !open_font(e, font_index) {
		return Text_Error.Face_Failed
	}
	font := &e.fonts[font_index]
	e.hb.hb_buffer_clear_contents(e.buffer)
	e.hb.hb_buffer_add_utf8(e.buffer, raw_data(line), i32(len(line)), u32(start), i32(end - start))
	e.hb.hb_buffer_guess_segment_properties(e.buffer)
	e.hb.hb_shape(font.hb, e.buffer, nil, 0)
	count: u32
	infos := e.hb.hb_buffer_get_glyph_infos(e.buffer, &count)
	positions := e.hb.hb_buffer_get_glyph_positions(e.buffer, &count)
	if count > 0 && (infos == nil || positions == nil) {
		return Text_Error.Shape_Failed
	}
	for i in 0 ..< int(count) {
		p := positions[i]
		g := Shaped_Glyph {
			font_index,
			infos[i].codepoint,
			infos[i].cluster,
			p.x_advance,
			p.x_offset,
			p.y_offset,
		}
		if font.fixed_strike {
			g.advance = i32(i64(g.advance) * i64(e.px) / i64(font.strike_px))
			g.x_offset = i32(i64(g.x_offset) * i64(e.px) / i64(font.strike_px))
			g.y_offset = i32(i64(g.y_offset) * i64(e.px) / i64(font.strike_px))
		}
		append(out, g) or_return
	}
	return nil
}
// rasterize loads and caches a glyph bitmap.
@(private, require_results)
rasterize :: proc(e: ^Engine, key: Glyph_Key) -> (g: Glyph, err: Error) {
	if cached, ok := e.cache[key]; ok {
		return cached, nil
	}
	font := &e.fonts[key.font]
	flags: i32 = FT_LOAD_TARGET_LIGHT
	mode: c.int = FT_RENDER_MODE_LIGHT
	if font.color {
		flags |= FT_LOAD_COLOR
		mode = FT_RENDER_MODE_NORMAL
	}
	if e.ft.FT_Load_Glyph(font.face, key.id, flags) != 0 ||
	   e.ft.FT_Render_Glyph(font.face.glyph, mode) != 0 {
		return {}, Text_Error.Face_Failed
	}
	slot := font.face.glyph
	bitmap := slot.bitmap
	g.left, g.top = i32(slot.bitmap_left), i32(slot.bitmap_top)
	g.w, g.h = i32(bitmap.width), i32(bitmap.rows)
	if g.w > 0 && g.h > 0 {
		if bitmap.buffer == nil {
			return {}, Text_Error.Face_Failed
		}
		if bitmap.pixel_mode == FT_PIXEL_MODE_GRAY || bitmap.pixel_mode == FT_PIXEL_MODE_MONO {
			w, h := g.w, g.h
			if font.fixed_strike {
				w = max(1, i32(i64(g.w) * i64(e.px) / i64(font.strike_px)))
				h = max(1, i32(i64(g.h) * i64(e.px) / i64(font.strike_px)))
			}
			g.offset = len(e.gray)
			for y in 0 ..< int(h) {
				source_y := y * int(g.h) / int(h)
				if bitmap.pitch < 0 {
					source_y = int(g.h) - 1 - source_y
				}
				for x in 0 ..< int(w) {
					source_x := x * int(g.w) / int(w)
					index := source_y * abs(int(bitmap.pitch))
					value: u8
					if bitmap.pixel_mode == FT_PIXEL_MODE_MONO {
						if bitmap.buffer[index + source_x / 8] &
							   (u8(0x80) >> uint(source_x % 8)) !=
						   0 {
							value = 255
						}
					} else {
						value = bitmap.buffer[index + source_x]
					}
					append(&e.gray, value) or_return
				}
			}
			if font.fixed_strike {
				g.left = i32(i64(g.left) * i64(e.px) / i64(font.strike_px))
				g.top = i32(i64(g.top) * i64(e.px) / i64(font.strike_px))
			}
			g.w, g.h = w, h
		} else if bitmap.pixel_mode == FT_PIXEL_MODE_BGRA {
			g.color = true
			src := make([]u32, int(g.w) * int(g.h), context.temp_allocator) or_return
			defer delete(src, context.temp_allocator)
			for y in 0 ..< int(g.h) {
				row := y
				if bitmap.pitch < 0 {
					row = int(g.h) - 1 - y
				}
				for x in 0 ..< int(g.w) {
					i := row * abs(int(bitmap.pitch)) + x * 4
					src[y * int(g.w) + x] =
						u32(bitmap.buffer[i]) |
						u32(bitmap.buffer[i + 1]) << 8 |
						u32(bitmap.buffer[i + 2]) << 16 |
						u32(bitmap.buffer[i + 3]) << 24
				}
			}
			w, h := g.w, g.h
			if font.fixed_strike {
				w = max(1, i32(i64(g.w) * i64(e.px) / i64(font.strike_px)))
				h = max(1, i32(i64(g.h) * i64(e.px) / i64(font.strike_px)))
			}
			dst := make([]u32, int(w) * int(h), context.temp_allocator) or_return
			defer delete(dst, context.temp_allocator)
			scale_argb(dst, w, h, src, g.w, g.h, g.w)
			g.w, g.h = w, h
			if font.fixed_strike {
				g.left = i32(i64(g.left) * i64(e.px) / i64(font.strike_px))
				g.top = i32(i64(g.top) * i64(e.px) / i64(font.strike_px))
			}
			g.offset = len(e.color_pixels)
			append(&e.color_pixels, ..dst) or_return
		} else {
			return {}, Text_Error.Face_Failed
		}
	}
	_, insert_err := map_insert(&e.cache, key, g)
	if insert_err != nil {
		return {}, insert_err
	}
	return g, nil
}
// measure returns the advance of one shaped line in device pixels.
@(require_results)
measure :: proc(e: ^Engine, text: string) -> (width: i32, err: Error) {
	if !e.loaded {
		return 0, Text_Error.Shape_Failed
	}
	glyphs, shape_err := shape(e, text)
	defer delete(glyphs)
	if shape_err != nil {
		return 0, shape_err
	}
	pen: i32
	for g in glyphs {
		pen += g.advance
	}
	return (pen + 32) >> 6, nil
}
// draw_line shapes and paints one line of text into dst at (x, baseline), clipped to width.
@(require_results)
draw_line :: proc(
	e: ^Engine,
	dst: raster.Pixels,
	x, baseline: i32,
	text: string,
	color: u32,
) -> (
	width: i32,
	err: Error,
) {
	if !e.loaded {
		return 0, Text_Error.Shape_Failed
	}
	glyphs, shape_err := shape(e, text)
	defer delete(glyphs)
	if shape_err != nil {
		return 0, shape_err
	}
	pen: i32
	for g in glyphs {
		err = draw_glyph(e, dst, x, baseline, pen, g, color)
		if err != nil {
			return 0, err
		}
		pen += g.advance
	}
	return (pen + 32) >> 6, nil
}
// draw_glyph composites one cached glyph at its shaped position.
@(private, require_results)
draw_glyph :: proc(
	e: ^Engine,
	dst: raster.Pixels,
	x, baseline, pen: i32,
	shaped: Shaped_Glyph,
	color: u32,
) -> Error {
	g := rasterize(e, {shaped.font, shaped.id, e.px}) or_return
	if g.w == 0 || g.h == 0 {
		return nil
	}
	px := x + ((pen + shaped.x_offset + 32) >> 6) + g.left
	py := baseline - ((shaped.y_offset + 32) >> 6) - g.top
	n := int(g.w) * int(g.h)
	if g.color {
		blend_argb(dst, px, py, e.color_pixels[g.offset:][:n], g.w, g.h, g.w)
	} else {
		blend_gray(dst, px, py, e.gray[g.offset:][:n], g.w, g.h, g.w, color)
	}
	return nil
}
