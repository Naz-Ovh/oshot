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
	img.pixels = make([dynamic]byte, 0, img.width * img.height * 4, allocator) or_return
	defer delete(img.pixels)
	for y in 0 ..< clipped.h {
		row := s.image.data[i64(clipped.y + y) * i64(s.image.stride) + i64(clipped.x):][:clipped.w]
		layer_row := s.layer.data[i64(clipped.y + y) * i64(s.layer.stride) +
		i64(clipped.x):][:clipped.w]
		for px, i in row {
			// Composite the premultiplied annotation layer over the opaque capture.
			rgb := raster.over(px, layer_row[i])
			append(
				&img.pixels,
				byte((rgb >> 16) & 0xFF),
				byte((rgb >> 8) & 0xFF),
				byte(rgb & 0xFF),
				byte((rgb >> 24) & 0xFF),
			) or_return
		}
	}

	out := make([dynamic]byte, 0, 4096, allocator) or_return
	save_err := png.save_to_buffer(
		&out,
		&img,
		level = deflate.Deflate_Level.Level_1,
		allocator = allocator,
	)
	if save_err != nil {
		delete(out)
		return nil, save_err
	}
	// Return an exact-size slice so the caller frees it with a matching delete.
	result := make([]byte, len(out), allocator) or_return
	copy(result, out[:])
	delete(out)
	return result, nil
}
