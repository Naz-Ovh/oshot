package raster

// blur_rect writes a box-blurred copy of src's rect r into dst (r's size), sampling src
// outside r up to radius and clamping at src's edges.
@(require_results)
blur_rect :: proc(dst: Pixels, src: Pixels, r: Rect, radius: i32, scratch: []u32) -> bool {
	if rect_empty(r) || radius < 0 {
		return false
	}
	// Grow the working region by 3*radius on each side, clamped to src.
	pad := 3 * radius
	grown := Rect{r.x - pad, r.y - pad, r.w + 2 * pad, r.h + 2 * pad}
	grown = rect_intersect(grown, pixels_bounds(src))
	if rect_empty(grown) {
		return false
	}
	gw, gh := int(grown.w), int(grown.h)
	need := gw * gh
	if len(scratch) < need * 2 || gw <= 0 || gh <= 0 {
		return false
	}
	a := scratch[:need]
	b := scratch[need:need * 2]
	// Copy the grown region into a.
	for y in 0 ..< gh {
		src_row := src.data[i64(grown.y + i32(y)) * i64(src.stride) + i64(grown.x):][:gw]
		copy(a[y * gw:], src_row)
	}
	// Three passes of horizontal then vertical box blur.
	for _ in 0 ..< 3 {
		box_blur_h(a, b, i32(gw), i32(gh), radius)
		box_blur_v(b, a, i32(gw), i32(gh), radius)
	}
	// Copy the overlapping source and destination area with the original rect's offset.
	area := rect_intersect(r, grown)
	dst_bounds := Rect{r.x, r.y, dst.width, dst.height}
	area = rect_intersect(area, dst_bounds)
	for y in area.y ..< area.y + area.h {
		src_off := int(y - grown.y) * gw + int(area.x - grown.x)
		dst_off := int(y - r.y) * int(dst.stride) + int(area.x - r.x)
		copy(dst.data[dst_off:][:area.w], a[src_off:][:area.w])
	}
	return true
}

// box_blur_h applies a horizontal running-sum box blur of radius.
@(private)
box_blur_h :: proc(src, dst: []u32, w, h, radius: i32) {
	if radius <= 0 || w <= 0 || h <= 0 {
		copy(dst, src)
		return
	}
	window := 2 * radius + 1
	for y in 0 ..< h {
		row := src[int(y) * int(w):][:w]
		out := dst[int(y) * int(w):][:w]
		sum: [3]i32
		for k in 0 ..< 3 {
			sum[k] = 0
		}
		// Prime the window [-radius, radius] with clamping.
		for i := -radius; i <= radius; i += 1 {
			pixel := row[int(clampi(i, 0, w - 1))]
			for k in 0 ..< 3 {
				sum[k] += i32((pixel >> uint(k * 8)) & 0xFF)
			}
		}
		for x in 0 ..< w {
			out[x] = pack_avg(sum, window)
			enter := row[int(clampi(x + radius + 1, 0, w - 1))]
			leave := row[int(clampi(x - radius, 0, w - 1))]
			for k in 0 ..< 3 {
				sum[k] += i32((enter >> uint(k * 8)) & 0xFF) - i32((leave >> uint(k * 8)) & 0xFF)
			}
		}
	}
}

// box_blur_v applies a vertical running-sum box blur of radius.
@(private)
box_blur_v :: proc(src, dst: []u32, w, h, radius: i32) {
	if radius <= 0 || w <= 0 || h <= 0 {
		copy(dst, src)
		return
	}
	window := 2 * radius + 1
	for tile := i32(0); tile < w; tile += 16 {
		count := min(16, w - tile)
		sums: [16][3]i32
		for i := -radius; i <= radius; i += 1 {
			row := int(clampi(i, 0, h - 1)) * int(w) + int(tile)
			for x in 0 ..< count {
				pixel := src[row + int(x)]
				for k in 0 ..< 3 {sums[x][k] += i32((pixel >> uint(k * 8)) & 0xFF)}
			}
		}
		for y in 0 ..< h {
			row := int(y) * int(w) + int(tile)
			enter := int(clampi(y + radius + 1, 0, h - 1)) * int(w) + int(tile)
			leave := int(clampi(y - radius, 0, h - 1)) * int(w) + int(tile)
			for x in 0 ..< count {
				dst[row + int(x)] = pack_avg(sums[x], window)
				for k in 0 ..< 3 {
					sums[x][k] +=
						i32((src[enter + int(x)] >> uint(k * 8)) & 0xFF) -
						i32((src[leave + int(x)] >> uint(k * 8)) & 0xFF)
				}
			}
		}
	}
}

// pack_avg builds an opaque ARGB pixel from per-channel sums divided by count.
@(private)
pack_avg :: proc(sum: [3]i32, count: i32) -> u32 {
	r := u32(max(0, (sum[2] + count / 2) / count))
	g := u32(max(0, (sum[1] + count / 2) / count))
	b := u32(max(0, (sum[0] + count / 2) / count))
	return 0xFF00_0000 | r << 16 | g << 8 | b
}

@(private)
clampi :: proc(v, lo, hi: i32) -> int {
	if v < lo {
		return int(lo)
	}
	if v > hi {
		return int(hi)
	}
	return int(v)
}

// pixelate_rect writes a pixelated copy of src's rect r into dst: each block x block cell,
// aligned to r's top-left, becomes its average.
pixelate_rect :: proc(dst: Pixels, src: Pixels, r: Rect, block: i32) {
	if rect_empty(r) || block <= 0 {
		return
	}
	clipped := rect_intersect(
		rect_intersect(r, pixels_bounds(src)),
		Rect{r.x, r.y, dst.width, dst.height},
	)
	if rect_empty(clipped) {
		return
	}
	for y := i32(0); y < clipped.h; y += block {
		for x := i32(0); x < clipped.w; x += block {
			cw := min(block, clipped.w - x)
			ch := min(block, clipped.h - y)
			sum: [4]u32
			for yy in 0 ..< ch {
				row := src.data[i64(clipped.y + y + yy) * i64(src.stride) +
				i64(clipped.x + x):][:cw]
				for px in row {
					sum[0] += px & 0xFF
					sum[1] += (px >> 8) & 0xFF
					sum[2] += (px >> 16) & 0xFF
				}
			}
			total := u32(cw * ch)
			avg :=
				0xFF00_0000 |
				((sum[2] + total / 2) / total) << 16 |
				((sum[1] + total / 2) / total) << 8 |
				((sum[0] + total / 2) / total)
			for yy in 0 ..< ch {
				drow := dst.data[i64(clipped.y - r.y + y + yy) * i64(dst.stride) +
				i64(clipped.x - r.x + x):][:cw]
				for xx in 0 ..< len(drow) {
					drow[xx] = avg
				}
			}
		}
	}
}
