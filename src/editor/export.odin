package editor

import "../raster"
import "base:runtime"
import "core:compress/deflate"
import "core:image"
import "core:image/png"
import "core:os"

// Save_Error names the ways exporting or saving can fail on its own terms.
Save_Error :: enum u8 {
	None,
	Name_Taken,
	Empty_Rect,
	Image_Too_Large,
}

// Error carries a PNG, allocation, file or save failure.
Error :: union #shared_nil {
	png.Error,
	runtime.Allocator_Error,
	os.Error,
	Save_Error,
}

// Encodes the selection (or rect) of the capture as PNG bytes in allocator.
@(require_results)
export_png :: proc(
	s: ^State,
	rect: raster.Rect,
	allocator := context.allocator,
) -> (
	png_bytes: []byte,
	err: Error,
) {
	clipped := raster.rect_intersect(rect, raster.pixels_bounds(s.image))
	if raster.rect_empty(clipped) {
		return nil, Save_Error.Empty_Rect
	}

	img := image.Image {
		width    = int(clipped.w),
		height   = int(clipped.h),
		channels = 4,
		depth    = 8,
	}
	if img.width > max(int) / img.height / 4 {
		return nil, Save_Error.Image_Too_Large
	}
	img.pixels = make([dynamic]byte, img.width * img.height * 4, allocator) or_return
	defer delete(img.pixels)
	for y in 0 ..< clipped.h {
		row := s.image.data[i64(clipped.y + y) * i64(s.image.stride) + i64(clipped.x):][:clipped.w]
		layer_row := s.layer.data[i64(clipped.y + y) * i64(s.layer.stride) +
		i64(clipped.x):][:clipped.w]
		for px, i in row {
			// Convert the straight capture to premultiplied form for compositing.
			pixel := raster.over(raster.premultiply(px), layer_row[i])
			alpha := pixel >> 24
			offset := (int(y) * img.width + i) * 4
			for channel in 0 ..< 3 {
				value := (pixel >> uint((2 - channel) * 8)) & 0xFF
				if alpha > 0 && alpha < 255 {
					value = min(255, (value * 255 + alpha / 2) / alpha)
				}
				img.pixels[offset + channel] = byte(value)
			}
			img.pixels[offset + 3] = byte(alpha)
		}
	}

	out := make([dynamic]byte, 0, 4096, allocator) or_return
	defer delete(out)
	save_err := png.save_to_buffer(
		&out,
		&img,
		level = deflate.Deflate_Level.Level_1,
		allocator = allocator,
	)
	if save_err != nil {
		return nil, save_err
	}
	// Return an exact-size slice so the caller frees it with a matching delete.
	result := make([]byte, len(out), allocator) or_return
	copy(result, out[:])
	return result, nil
}
