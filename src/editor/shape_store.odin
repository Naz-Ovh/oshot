package editor

import "../raster"
import "base:runtime"

// Ensures the shapes/points/mask/layer slices exist, allocated from init's allocator.
@(private, require_results)
shapes_init :: proc(s: ^State, allocator: runtime.Allocator) -> runtime.Allocator_Error {
	s.shapes = make([dynamic]Shape, 0, 256, allocator) or_return
	s.points = make([dynamic]Point, 0, 8192, allocator) or_return
	mask_data := make([]u8, int(s.image.width) * int(s.image.height), allocator) or_return
	s.mask = raster.Mask{mask_data, s.image.width, s.image.height, s.image.width}
	layer_data := make([]u32, int(s.image.width) * int(s.image.height), allocator) or_return
	s.layer = raster.Pixels{layer_data, s.image.width, s.image.height, s.image.width}
	s.order = make([dynamic]Shape_Id, 0, 256, allocator) or_return
	s.picked = make([dynamic]Shape_Id, 0, 64, allocator) or_return
	s.transform_snaps = make([dynamic]Geom_Snap, 0, 64, allocator) or_return
	s.move_ids = make([dynamic]Shape_Id, 0, 64, allocator) or_return
	s.move_offsets = make([dynamic]Point, 0, 64, allocator) or_return
	s.marquee.base = make([dynamic]Shape_Id, 0, 64, allocator) or_return
	s.panel_name_runs = make([dynamic]Text_Run_Id, 0, 256, allocator) or_return
	s.panel_size_runs = make([dynamic]Text_Run_Id, 0, 256, allocator) or_return
	s.panel_title_run = NO_RUN
	s.panel_label_run = NO_RUN
	s.panel_value_run = NO_RUN
	s.panel_hex_run = NO_RUN
	s.panel_count_run = NO_RUN
	s.panel_head_run = NO_RUN
	s.panel_color_run = NO_RUN
	s.panel_sub_run = NO_RUN
	s.panel_sub_muted_run = NO_RUN
	s.panel_empty1_run = NO_RUN
	s.panel_empty2_run = NO_RUN
	s.hover_shape = NO_SHAPE
	s.style = Style {
		color = PALETTE[0],
		width = SIZE_DEFAULT[.Rect] * s.ui_scale,
	}
	s.undo_stack = make([dynamic]Edit, 0, 128, allocator) or_return
	s.redo_stack = make([dynamic]Edit, 0, 128, allocator) or_return
	for kind in Size_Kind {
		s.sizes[kind] = SIZE_DEFAULT[kind]
	}
	s.hud.label_run = NO_RUN
	s.hud.value_run = NO_RUN
	s.hud.limit_run = NO_RUN
	s.hud.preview_run = NO_RUN
	s.coalesce.id = NO_SHAPE
	s.tooltip.label_run = NO_RUN
	s.tooltip.key_run = NO_RUN
	s.hover = .None
	s.wheel.label_run = NO_RUN
	return nil
}

// Frees the heap-owned bitmaps and caches; leaves session-arena buffers alone.
destroy_heap :: proc(s: ^State) {
	runs_destroy(s)
	if len(s.blur_scratch) > 0 {
		delete(s.blur_scratch, s.bitmap_allocator)
		s.blur_scratch = nil
	}
	for &shape in s.shapes {
		switch k in shape.kind {
		case Blur_Shape:
			if len(k.cache.data) > 0 {
				delete(k.cache.data, s.bitmap_allocator)
			}
			shape.kind = Blur_Shape {
				a = k.a,
				b = k.b,
			}
		case Pixelate_Shape:
			if len(k.cache.data) > 0 {
				delete(k.cache.data, s.bitmap_allocator)
			}
			shape.kind = Pixelate_Shape {
				a = k.a,
				b = k.b,
			}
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
}

// Frees the state's annotation buffers, allocated by init with the same allocator.
destroy :: proc(s: ^State, allocator := context.allocator) {
	destroy_heap(s)
	delete(s.shapes)
	delete(s.points)
	delete(s.mask.data, allocator)
	delete(s.layer.data, allocator)
	delete(s.undo_stack)
	delete(s.redo_stack)
	delete(s.order)
	delete(s.picked)
	delete(s.transform_snaps)
	delete(s.move_ids)
	delete(s.move_offsets)
	delete(s.marquee.base)
	delete(s.panel_name_runs)
	delete(s.panel_size_runs)
	delete(s.runs)
	delete(s.text_bytes)
	s^ = {}
}
