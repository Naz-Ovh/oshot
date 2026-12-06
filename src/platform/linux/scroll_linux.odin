package platform_linux

// Value120 units that make one wheel notch.
VALUE120_PER_STEP :: 120
// Continuous axis units that make one wheel notch.
AXIS_UNITS_PER_STEP :: f32(10)

// Scroll_Accum turns wl_pointer axis events into whole wheel notches.
Scroll_Accum :: struct {
	v120:           i32, // accumulated 120ths, kept across frames
	cont:           f32, // accumulated continuous units, kept across frames
	frame_v120:     bool, // a value120 event arrived this frame
	frame_discrete: bool, // an axis_discrete event arrived this frame
	frame_cont:     bool, // an axis event arrived this frame
	discrete:       i32, // discrete steps summed this frame
}

// value120_to_steps splits an accumulated 120th total into whole steps and the kept remainder.
value120_to_steps :: proc(total: i32) -> (steps, remainder: i32) {
	steps = total / VALUE120_PER_STEP
	remainder = total % VALUE120_PER_STEP
	return
}

// axis_to_steps splits accumulated continuous units into whole steps and the kept remainder.
axis_to_steps :: proc(total: f32) -> (steps: i32, remainder: f32) {
	steps = i32(total / AXIS_UNITS_PER_STEP)
	remainder = total - f32(steps) * AXIS_UNITS_PER_STEP
	return
}

// add_continuous records a vertical axis value in surface units.
scroll_add_continuous :: proc(sc: ^Scroll_Accum, value: f32) {
	sc.cont += value
	sc.frame_cont = true
}

// add_discrete records a vertical axis_discrete step count.
scroll_add_discrete :: proc(sc: ^Scroll_Accum, discrete: i32) {
	sc.discrete += discrete
	sc.frame_discrete = true
}

// add_value120 records a vertical axis_value120 delta.
scroll_add_value120 :: proc(sc: ^Scroll_Accum, value120: i32) {
	sc.v120 += value120
	sc.frame_v120 = true
}

// scroll_frame_steps returns the frame's summed up-positive steps and resets the per-frame state.
// value120 wins over axis_discrete, which wins over continuous axis values.
scroll_frame_steps :: proc(sc: ^Scroll_Accum) -> i32 {
	raw: i32
	switch {
	case sc.frame_v120:
		steps, rest := value120_to_steps(sc.v120)
		sc.v120 = rest
		raw = steps
	case sc.frame_discrete:
		raw = sc.discrete
	case sc.frame_cont:
		steps, rest := axis_to_steps(sc.cont)
		sc.cont = rest
		raw = steps
	}
	sc.frame_v120 = false
	sc.frame_discrete = false
	sc.frame_cont = false
	sc.discrete = 0
	// Wayland reports scrolling down as positive, so invert to up-positive steps.
	return -raw
}
