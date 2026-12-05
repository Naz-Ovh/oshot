package editor

import "../raster"
import "base:runtime"

// Blur_Strength returns the blur radius in capture pixels for a stroke width.
blur_radius :: proc(width: f32) -> i32 {
	return max(6, i32(2 * width))
}

// pixelate_block returns the pixelate cell size in capture pixels for a stroke width.
pixelate_block :: proc(width: f32) -> i32 {
	return max(8, i32(3 * width))
}

// Computes an effect's cache from the capture at the shape's current position.
effect_recompute :: proc(s: ^State, id: Shape_Id) {
	index := int(u32(id))
	if index >= len(s.shapes) {
		return
	}
	shape := &s.shapes[index]
	switch k in shape.kind {
	case Blur_Shape:
		blur := shape.kind.(Blur_Shape)
		free_cache(&blur.cache, s.bitmap_allocator)
		r := effect_rect(shape)
		if raster.rect_empty(r) {
			shape.kind = blur
			return
		}
		cache_data, cache_err := make([]u32, int(r.w) * int(r.h), s.bitmap_allocator)
		if cache_err != nil {
			shape.kind = blur
			return
		}
		for &p in cache_data {
			p = 0
		}
		cache := raster.Pixels {
			data   = cache_data,
			width  = r.w,
			height = r.h,
			stride = r.w,
		}
		scratch := ensure_blur_scratch(s, r, blur_radius(shape.style.width))
		raster.blur_rect(cache, s.image, r, blur_radius(shape.style.width), scratch)
		blur.cache = cache
		blur.cache_valid = true
		shape.kind = blur
	case Pixelate_Shape:
		pix := shape.kind.(Pixelate_Shape)
		free_cache(&pix.cache, s.bitmap_allocator)
		r := effect_rect(shape)
		if raster.rect_empty(r) {
			shape.kind = pix
			return
		}
		cache_data, cache_err := make([]u32, int(r.w) * int(r.h), s.bitmap_allocator)
		if cache_err != nil {
			shape.kind = pix
			return
		}
		for &p in cache_data {
			p = 0
		}
		cache := raster.Pixels {
			data   = cache_data,
			width  = r.w,
			height = r.h,
			stride = r.w,
		}
		raster.pixelate_rect(cache, s.image, r, pixelate_block(shape.style.width))
		pix.cache = cache
		pix.cache_valid = true
		shape.kind = pix
	case Rect_Shape,
	     Ellipse_Shape,
	     Line_Shape,
	     Arrow_Shape,
	     Pen_Shape,
	     Marker_Shape,
	     Text_Shape,
	     Badge_Shape:
	}
}

// Returns the capture-space rect an effect covers (including offset).
@(private)
effect_rect :: proc(shape: ^Shape) -> raster.Rect {
	switch k in shape.kind {
	case Blur_Shape:
		return rect_of(k.a, k.b, shape.offset)
	case Pixelate_Shape:
		return rect_of(k.a, k.b, shape.offset)
	case Rect_Shape,
	     Ellipse_Shape,
	     Line_Shape,
	     Arrow_Shape,
	     Pen_Shape,
	     Marker_Shape,
	     Text_Shape,
	     Badge_Shape:
	}
	return {}
}

// Frees a cache buffer.
@(private)
free_cache :: proc(cache: ^raster.Pixels, allocator: runtime.Allocator) {
	if len(cache.data) > 0 {
		delete(cache.data, allocator)
	}
	cache^ = {}
}

// Returns the blur scratch, growing and freeing the old buffer when the region grew.
@(private)
ensure_blur_scratch :: proc(s: ^State, r: raster.Rect, radius: i32) -> []u32 {
	need := int(r.w + 6 * radius) * int(r.h + 6 * radius) * 2
	if len(s.blur_scratch) >= need && s.blur_scratch != nil {
		return s.blur_scratch
	}
	if len(s.blur_scratch) > 0 {
		delete(s.blur_scratch, s.bitmap_allocator)
	}
	buf, buf_err := make([]u32, need, s.bitmap_allocator)
	if buf_err != nil {
		s.blur_scratch = nil
		return nil
	}
	s.blur_scratch = buf
	return s.blur_scratch
}

// draw_effect_outline draws a dashed rectangle to show an effect region while dragging.
draw_effect_outline :: proc(s: ^State, dst: raster.Pixels, r: raster.Rect) {
	if raster.rect_empty(r) {
		return
	}
	thickness := max(1, i32(2 * s.ui_scale))
	period := i32(8 * s.ui_scale)
	color := u32(0xFFFF_FFFF)
	for x := r.x; x < r.x + r.w; x += period {
		w := min(period / 2, r.x + r.w - x)
		raster.fill_rect(dst, raster.Rect{x, r.y, w, thickness}, color)
		raster.fill_rect(dst, raster.Rect{x, r.y + r.h - thickness, w, thickness}, color)
	}
	for y := r.y; y < r.y + r.h; y += period {
		h := min(period / 2, r.y + r.h - y)
		raster.fill_rect(dst, raster.Rect{r.x, y, thickness, h}, color)
		raster.fill_rect(dst, raster.Rect{r.x + r.w - thickness, y, thickness, h}, color)
	}
}

// Copies an effect's cache into dst at the rect's position (opaque pixels).
draw_effect_cache :: proc(dst: raster.Pixels, cache: raster.Pixels, r: raster.Rect) {
	if len(cache.data) == 0 || raster.rect_empty(r) {
		return
	}
	clip := raster.rect_intersect(raster.pixels_bounds(dst), r)
	if raster.rect_empty(clip) {
		return
	}
	for y in 0 ..< clip.h {
		src_row := cache.data[i64(y) * i64(cache.stride):][:clip.w]
		dst_row := dst.data[i64(clip.y + y) * i64(dst.stride) + i64(clip.x):][:clip.w]
		copy(dst_row, src_row)
	}
}
