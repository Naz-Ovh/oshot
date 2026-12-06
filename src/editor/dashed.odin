package editor

import "../raster"

// dashed_rect draws a dashed rectangle outline (4 on, 4 off) into target at r.
dashed_rect :: proc(target: raster.Pixels, r: raster.Rect, thickness: i32, color: u32) {
	if thickness <= 0 {
		return
	}
	period := max(thickness * 4, 4)
	for x := r.x; x < r.x + r.w; x += period {
		w := min(period / 2, r.x + r.w - x)
		raster.fill_rect(target, raster.Rect{x, r.y, w, thickness}, color)
		raster.fill_rect(target, raster.Rect{x, r.y + r.h - thickness, w, thickness}, color)
	}
	for y := r.y; y < r.y + r.h; y += period {
		h := min(period / 2, r.y + r.h - y)
		raster.fill_rect(target, raster.Rect{r.x, y, thickness, h}, color)
		raster.fill_rect(target, raster.Rect{r.x + r.w - thickness, y, thickness, h}, color)
	}
}
