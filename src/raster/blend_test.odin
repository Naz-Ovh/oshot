package raster

import "core:testing"

@(test)
test_premultiply :: proc(t: ^testing.T) {
	testing.expect_value(t, premultiply(0x0000_0000), u32(0))
	testing.expect_value(t, premultiply(0xFF11_2233), u32(0xFF11_2233))
	// alpha 0x80 = 128; 0x11*128/255 = 8, 0x22->0x11, 0x33->0x1A.
	testing.expect_value(t, premultiply(0x8011_2233), u32(0x8009_111A))
}

@(test)
test_over_opaque_src :: proc(t: ^testing.T) {
	testing.expect_value(t, over(0xFF00_0000, 0xFFFF_FFFF), u32(0xFFFF_FFFF))
}

@(test)
test_over_transparent_src :: proc(t: ^testing.T) {
	testing.expect_value(t, over(0xFF11_2233, 0x0000_0000), u32(0xFF11_2233))
}

@(test)
test_over_half :: proc(t: ^testing.T) {
	// A premultiplied gray at alpha 128 over opaque black: 128 + 0*(127) -> 128.
	dst := u32(0xFF00_0000)
	src := u32(0x8080_8080) // premultiplied 0.5 white
	out := over(dst, src)
	// each channel = 0x80 + 0 = 0x80; alpha = 0x80 + 0xFF*127/255 = 128+127 = 255.
	testing.expect_value(t, out, u32(0xFF80_8080))
}

@(test)
test_blend_coverage :: proc(t: ^testing.T) {
	dst := u32(0xFF00_0000)
	testing.expect_value(t, blend_coverage(dst, 0xFFFF_FFFF, 0), dst)
	testing.expect_value(t, blend_coverage(dst, 0xFFFF_FFFF, 255), u32(0xFFFF_FFFF))
	// 50% coverage of opaque white over black.
	out := blend_coverage(dst, 0xFFFF_FFFF, 128)
	testing.expect_value(t, out, u32(0xFF80_8080))
}

@(test)
test_composite_rect_clip :: proc(t: ^testing.T) {
	dst_data := make([]u32, 4)
	defer delete(dst_data)
	layer_data := make([]u32, 4)
	defer delete(layer_data)
	for i in 0 ..< 4 {
		dst_data[i] = 0xFF00_0000
	}
	layer_data[1] = 0xFFFF_FFFF
	dst := Pixels{dst_data, 2, 2, 2}
	layer := Pixels{layer_data, 2, 2, 2}
	// Only the opaque layer pixel at (1,0) is composited.
	composite_rect(dst, layer, Rect{0, 0, 2, 2})
	testing.expect_value(t, dst_data[0], u32(0xFF00_0000))
	testing.expect_value(t, dst_data[1], u32(0xFFFF_FFFF))
}
