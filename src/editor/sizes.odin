package editor

// Size_Kind names a resizable tool size; each kind has its own value.
Size_Kind :: enum u8 {
	Rect,
	Ellipse,
	Line,
	Arrow,
	Pen,
	Marker,
	Text,
	Badge,
	Symbol,
	Blur,
	Pixelate,
}

// SIZE_LADDER holds every rung a size may sit on, in logical pixels.
SIZE_LADDER :: [26]f32 {
	1,
	2,
	3,
	4,
	5,
	6,
	7,
	8,
	10,
	12,
	14,
	16,
	18,
	20,
	22,
	24,
	28,
	32,
	36,
	40,
	48,
	56,
	64,
	72,
	80,
	96,
}

// SIZE_MIN holds each kind's minimum logical size.
SIZE_MIN := [Size_Kind]f32 {
	.Rect     = 1,
	.Ellipse  = 1,
	.Line     = 1,
	.Arrow    = 1,
	.Pen      = 1,
	.Marker   = 8,
	.Text     = 10,
	.Badge    = 16,
	.Symbol   = 16,
	.Blur     = 2,
	.Pixelate = 4,
}

// SIZE_MAX holds each kind's maximum logical size.
SIZE_MAX := [Size_Kind]f32 {
	.Rect     = 32,
	.Ellipse  = 32,
	.Line     = 32,
	.Arrow    = 32,
	.Pen      = 32,
	.Marker   = 64,
	.Text     = 96,
	.Badge    = 64,
	.Symbol   = 96,
	.Blur     = 32,
	.Pixelate = 40,
}

// SIZE_DEFAULT holds each kind's starting logical size.
SIZE_DEFAULT := [Size_Kind]f32 {
	.Rect     = 4,
	.Ellipse  = 4,
	.Line     = 4,
	.Arrow    = 4,
	.Pen      = 4,
	.Marker   = 20,
	.Text     = 18,
	.Badge    = 28,
	.Symbol   = 32,
	.Blur     = 10,
	.Pixelate = 12,
}

// SIZE_WHAT labels each kind's size for the readout.
SIZE_WHAT := [Size_Kind]string {
	.Rect     = "Outline",
	.Ellipse  = "Outline",
	.Line     = "Width",
	.Arrow    = "Width",
	.Pen      = "Width",
	.Marker   = "Highlight",
	.Text     = "Font size",
	.Badge    = "Diameter",
	.Symbol   = "Symbol size",
	.Blur     = "Strength",
	.Pixelate = "Block size",
}

// SIZE_LABEL names each kind for titles and layer names.
SIZE_LABEL := [Size_Kind]string {
	.Rect     = "Rectangle",
	.Ellipse  = "Ellipse",
	.Line     = "Line",
	.Arrow    = "Arrow",
	.Pen      = "Pen",
	.Marker   = "Marker",
	.Text     = "Text",
	.Badge    = "Badge",
	.Symbol   = "Symbol",
	.Blur     = "Blur",
	.Pixelate = "Pixelate",
}

// size_kind_for_tool maps a drawing tool to its size kind; Select has none.
size_kind_for_tool :: proc "contextless" (tool: Tool) -> (kind: Size_Kind, ok: bool) {
	switch tool {
	case .Rectangle:
		return .Rect, true
	case .Ellipse:
		return .Ellipse, true
	case .Line:
		return .Line, true
	case .Arrow:
		return .Arrow, true
	case .Pen:
		return .Pen, true
	case .Marker:
		return .Marker, true
	case .Text:
		return .Text, true
	case .Badge:
		return .Badge, true
	case .Blur:
		return .Blur, true
	case .Pixelate:
		return .Pixelate, true
	case .Crop, .Select:
	}
	return .Rect, false
}

// size_kind_for_shape maps a shape kind to its size kind.
size_kind_for_shape :: proc "contextless" (kind: Shape_Kind) -> Size_Kind {
	switch k in kind {
	case Rect_Shape:
		return .Rect
	case Ellipse_Shape:
		return .Ellipse
	case Line_Shape:
		return .Line
	case Arrow_Shape:
		return .Arrow
	case Pen_Shape:
		return .Pen
	case Marker_Shape:
		return .Marker
	case Text_Shape:
		return .Symbol if k.symbol else .Text
	case Badge_Shape:
		return .Badge
	case Blur_Shape:
		return .Blur
	case Pixelate_Shape:
		return .Pixelate
	}
	return .Rect
}

// is_stroke_kind reports whether a kind draws a stroke with a round size preview.
is_stroke_kind :: proc "contextless" (kind: Size_Kind) -> bool {
	switch kind {
	case .Rect, .Ellipse, .Line, .Arrow, .Pen, .Marker:
		return true
	case .Text, .Badge, .Symbol, .Blur, .Pixelate:
		return false
	}
	return false
}

// ladder_rungs fills rungs with the ladder values inside [lo, hi] and returns the count.
ladder_rungs :: proc(rungs: []f32, lo, hi: f32) -> int {
	n := 0
	for r in SIZE_LADDER {
		if r >= lo && r <= hi {
			rungs[n] = r
			n += 1
		}
	}
	return n
}

// size_step moves value steps rungs along the ladder slice [lo, hi]; a value between rungs snaps
// one rung in the step's direction on the first step. The result stays inside [lo, hi].
size_step :: proc(value: f32, steps: i32, lo, hi: f32) -> f32 {
	rungs: [len(SIZE_LADDER)]f32
	n := ladder_rungs(rungs[:], lo, hi)
	if n == 0 {
		return clamp(value, lo, hi)
	}
	index := n - 1
	for r, i in rungs[:n] {
		if r >= value {
			index = i
			break
		}
	}
	remaining := int(steps)
	if rungs[index] != value {
		if remaining > 0 {
			remaining -= 1
		} else {
			index -= 1
			remaining += 1
		}
	}
	final := clamp(index + remaining, 0, n - 1)
	return rungs[final]
}

// size_slice_fraction returns the fraction of the rung index within the slice, 0..1.
size_slice_fraction :: proc(value, lo, hi: f32) -> f32 {
	rungs: [len(SIZE_LADDER)]f32
	n := ladder_rungs(rungs[:], lo, hi)
	if n <= 1 {
		return 1
	}
	index := 0
	for r, i in rungs[:n] {
		if r >= value {
			index = i
			break
		}
	}
	return f32(index) / f32(n - 1)
}
