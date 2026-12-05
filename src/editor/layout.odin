package editor

import "../raster"

// Maps a surface-local logical position on a screen to capture pixels.
surface_to_image :: proc "contextless" (
	slice: raster.Rect,
	logical_w, logical_h: i32,
	x, y: f32,
) -> Point {
	sx := f32(slice.w) / f32(max(logical_w, 1))
	sy := f32(slice.h) / f32(max(logical_h, 1))
	return {f32(slice.x) + x * sx, f32(slice.y) + y * sy}
}

// Returns the screen slice containing the point, or the first screen when none does.
screen_for :: proc "contextless" (s: ^State, p: Point) -> raster.Rect {
	ix := i32(p[0])
	iy := i32(p[1])
	for i in 0 ..< s.screen_count {
		r := s.screens[i]
		if ix >= r.x && ix < r.x + r.w && iy >= r.y && iy < r.y + r.h {
			return r
		}
	}
	if s.screen_count > 0 {
		return s.screens[0]
	}
	return {}
}
