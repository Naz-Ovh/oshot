package platform_linux

// Wayland interface name.
WL_CALLBACK_INTERFACE :: "wl_callback"
// wl_callback event opcode.
WL_CALLBACK_EVENT_DONE :: 0
// Wayland interface name.
WL_COMPOSITOR_INTERFACE :: "wl_compositor"
// wl_compositor request opcode.
WL_COMPOSITOR_REQUEST_CREATE_SURFACE :: 0
// wl_compositor request opcode.
WL_COMPOSITOR_REQUEST_CREATE_REGION :: 1
// Wayland interface name.
WL_REGION_INTERFACE :: "wl_region"
// wl_region request opcode.
WL_REGION_REQUEST_DESTROY :: 0
// wl_region request opcode.
WL_REGION_REQUEST_ADD :: 1
// Wayland interface name.
WL_SHM_INTERFACE :: "wl_shm"
// wl_shm request opcode.
WL_SHM_REQUEST_CREATE_POOL :: 0
// Wayland interface name.
WL_SHM_POOL_INTERFACE :: "wl_shm_pool"
// wl_shm_pool request opcode.
WL_SHM_POOL_REQUEST_CREATE_BUFFER :: 0
// wl_shm_pool request opcode.
WL_SHM_POOL_REQUEST_DESTROY :: 1
// Wayland interface name.
WL_BUFFER_INTERFACE :: "wl_buffer"
// wl_buffer request opcode.
WL_BUFFER_REQUEST_DESTROY :: 0
// wl_buffer event opcode.
WL_BUFFER_EVENT_RELEASE :: 0
// Wayland interface name.
WL_SURFACE_INTERFACE :: "wl_surface"
// wl_surface request opcode.
WL_SURFACE_REQUEST_DESTROY :: 0
// wl_surface request opcode.
WL_SURFACE_REQUEST_ATTACH :: 1
// wl_surface request opcode.
WL_SURFACE_REQUEST_FRAME :: 3
// wl_surface request opcode.
WL_SURFACE_REQUEST_SET_OPAQUE_REGION :: 4
// wl_surface request opcode.
WL_SURFACE_REQUEST_COMMIT :: 6
// wl_surface request opcode.
WL_SURFACE_REQUEST_DAMAGE_BUFFER :: 9
// Wayland interface name.
WL_SEAT_INTERFACE :: "wl_seat"
// wl_seat request opcode.
WL_SEAT_REQUEST_GET_POINTER :: 0
// wl_seat request opcode.
WL_SEAT_REQUEST_GET_KEYBOARD :: 1
// wl_seat request opcode.
WL_SEAT_REQUEST_RELEASE :: 3
// wl_seat event opcode.
WL_SEAT_EVENT_CAPABILITIES :: 0
// Wayland interface name.
WL_POINTER_INTERFACE :: "wl_pointer"
// wl_pointer request opcode.
WL_POINTER_REQUEST_RELEASE :: 1
// wl_pointer event opcode.
WL_POINTER_EVENT_ENTER :: 0
// Wayland interface name.
WL_KEYBOARD_INTERFACE :: "wl_keyboard"
// wl_keyboard request opcode.
WL_KEYBOARD_REQUEST_RELEASE :: 0
// wl_keyboard event opcode.
WL_KEYBOARD_EVENT_KEYMAP :: 0
// wl_keyboard event opcode.
WL_KEYBOARD_EVENT_LEAVE :: 2
// Keyboard key event.
WL_KEYBOARD_EVENT_KEY :: 3
// wl_keyboard event opcode.
WL_KEYBOARD_EVENT_MODIFIERS :: 4
// wl_keyboard event opcode.
WL_KEYBOARD_EVENT_REPEAT_INFO :: 5
// Wayland interface name.
WL_OUTPUT_INTERFACE :: "wl_output"
// wl_output request opcode.
WL_OUTPUT_REQUEST_RELEASE :: 0
// wl_output event opcode.
WL_OUTPUT_EVENT_GEOMETRY :: 0
// wl_output event opcode.
WL_OUTPUT_EVENT_MODE :: 1
// wl_output event opcode.
WL_OUTPUT_EVENT_DONE :: 2
// wl_output event opcode.
WL_OUTPUT_EVENT_SCALE :: 3
// wl_output event opcode.
WL_OUTPUT_EVENT_NAME :: 4
// wl_output event opcode.
WL_OUTPUT_EVENT_DESCRIPTION :: 5
// Wayland interface name.
ZXDG_OUTPUT_MANAGER_V1_INTERFACE :: "zxdg_output_manager_v1"
// zxdg_output_manager_v1 request opcode.
ZXDG_OUTPUT_MANAGER_V1_REQUEST_DESTROY :: 0
// zxdg_output_manager_v1 request opcode.
ZXDG_OUTPUT_MANAGER_V1_REQUEST_GET_XDG_OUTPUT :: 1
// Wayland interface name.
ZXDG_OUTPUT_V1_INTERFACE :: "zxdg_output_v1"
// zxdg_output_v1 request opcode.
ZXDG_OUTPUT_V1_REQUEST_DESTROY :: 0
// zxdg_output_v1 event opcode.
ZXDG_OUTPUT_V1_EVENT_LOGICAL_POSITION :: 0
// zxdg_output_v1 event opcode.
ZXDG_OUTPUT_V1_EVENT_LOGICAL_SIZE :: 1
// zxdg_output_v1 event opcode.
ZXDG_OUTPUT_V1_EVENT_DONE :: 2
// Wayland interface name.
XDG_WM_BASE_INTERFACE :: "xdg_wm_base"
// xdg_wm_base request opcode.
XDG_WM_BASE_REQUEST_DESTROY :: 0
// xdg_wm_base request opcode.
XDG_WM_BASE_REQUEST_GET_XDG_SURFACE :: 2
// xdg_wm_base request opcode.
XDG_WM_BASE_REQUEST_PONG :: 3
// xdg_wm_base event opcode.
XDG_WM_BASE_EVENT_PING :: 0
// Wayland interface name.
XDG_SURFACE_INTERFACE :: "xdg_surface"
// xdg_surface request opcode.
XDG_SURFACE_REQUEST_DESTROY :: 0
// xdg_surface request opcode.
XDG_SURFACE_REQUEST_GET_TOPLEVEL :: 1
// xdg_surface request opcode.
XDG_SURFACE_REQUEST_ACK_CONFIGURE :: 4
// xdg_surface event opcode.
XDG_SURFACE_EVENT_CONFIGURE :: 0
// Wayland interface name.
XDG_TOPLEVEL_INTERFACE :: "xdg_toplevel"
// xdg_toplevel request opcode.
XDG_TOPLEVEL_REQUEST_DESTROY :: 0
// xdg_toplevel request opcode.
XDG_TOPLEVEL_REQUEST_SET_TITLE :: 2
// xdg_toplevel request opcode.
XDG_TOPLEVEL_REQUEST_SET_APP_ID :: 3
// xdg_toplevel request opcode.
XDG_TOPLEVEL_REQUEST_SET_FULLSCREEN :: 11
// xdg_toplevel event opcode.
XDG_TOPLEVEL_EVENT_CLOSE :: 1
// Wayland interface name.
WP_VIEWPORTER_INTERFACE :: "wp_viewporter"
// wp_viewporter request opcode.
WP_VIEWPORTER_REQUEST_DESTROY :: 0
// wp_viewporter request opcode.
WP_VIEWPORTER_REQUEST_GET_VIEWPORT :: 1
// Wayland interface name.
WP_VIEWPORT_INTERFACE :: "wp_viewport"
// wp_viewport request opcode.
WP_VIEWPORT_REQUEST_DESTROY :: 0
// wp_viewport request opcode.
WP_VIEWPORT_REQUEST_SET_DESTINATION :: 2
// Wayland interface name.
WP_CURSOR_SHAPE_MANAGER_V1_INTERFACE :: "wp_cursor_shape_manager_v1"
// wp_cursor_shape_manager_v1 request opcode.
WP_CURSOR_SHAPE_MANAGER_V1_REQUEST_DESTROY :: 0
// wp_cursor_shape_manager_v1 request opcode.
WP_CURSOR_SHAPE_MANAGER_V1_REQUEST_GET_POINTER :: 1
// Wayland interface name.
WP_CURSOR_SHAPE_DEVICE_V1_INTERFACE :: "wp_cursor_shape_device_v1"
// wp_cursor_shape_device_v1 request opcode.
WP_CURSOR_SHAPE_DEVICE_V1_REQUEST_DESTROY :: 0
// wp_cursor_shape_device_v1 request opcode.
WP_CURSOR_SHAPE_DEVICE_V1_REQUEST_SET_SHAPE :: 1

// Shared memory ARGB8888 pixel format.
SHM_FORMAT_ARGB8888 :: 0
// Seat pointer capability bit.
SEAT_CAPABILITY_POINTER :: 1
// Seat keyboard capability bit.
SEAT_CAPABILITY_KEYBOARD :: 2
// Pressed key or button state.
INPUT_STATE_PRESSED :: 1
// Crosshair cursor shape value.
CURSOR_SHAPE_CROSSHAIR :: 8
// Linux evdev code for Escape; wl_keyboard.key sends evdev codes.
KEY_ESC :: 1

// Wayland interface name.
WL_DATA_DEVICE_MANAGER_INTERFACE :: "wl_data_device_manager"
// wl_data_device_manager request opcode.
WL_DATA_DEVICE_MANAGER_REQUEST_CREATE_DATA_SOURCE :: 0
// wl_data_device_manager request opcode.
WL_DATA_DEVICE_MANAGER_REQUEST_GET_DATA_DEVICE :: 1
// Wayland interface name.
WL_DATA_DEVICE_INTERFACE :: "wl_data_device"
// wl_data_device request opcode.
WL_DATA_DEVICE_REQUEST_SET_SELECTION :: 1
// wl_data_device event opcode.
WL_DATA_DEVICE_EVENT_DATA_OFFER :: 0
// Wayland interface name.
WL_DATA_SOURCE_INTERFACE :: "wl_data_source"
// wl_data_source request opcode.
WL_DATA_SOURCE_REQUEST_OFFER :: 0
// wl_data_source request opcode.
WL_DATA_SOURCE_REQUEST_DESTROY :: 1
// wl_data_source event opcode.
WL_DATA_SOURCE_EVENT_SEND :: 1
// wl_data_source event opcode.
WL_DATA_SOURCE_EVENT_CANCELLED :: 2
// Wayland interface name.
WL_DATA_OFFER_INTERFACE :: "wl_data_offer"
// wl_data_offer request opcode.
WL_DATA_OFFER_REQUEST_DESTROY :: 2

// wl_pointer event opcode.
WL_POINTER_EVENT_LEAVE :: 1
// wl_pointer event opcode.
WL_POINTER_EVENT_MOTION :: 2
// wl_pointer event opcode.
WL_POINTER_EVENT_BUTTON :: 3
// wl_pointer event opcode.
WL_POINTER_EVENT_AXIS :: 4
// wl_pointer event opcode.
WL_POINTER_EVENT_FRAME :: 5
// wl_pointer event opcode.
WL_POINTER_EVENT_AXIS_SOURCE :: 6
// wl_pointer event opcode.
WL_POINTER_EVENT_AXIS_STOP :: 7
// wl_pointer event opcode.
WL_POINTER_EVENT_AXIS_DISCRETE :: 8
// wl_pointer event opcode.
WL_POINTER_EVENT_AXIS_VALUE120 :: 9
// wl_pointer axis value for the vertical axis.
AXIS_VERTICAL_SCROLL :: 0
// Linux left mouse button evdev code.
BTN_LEFT :: 0x110
// Linux right mouse button evdev code.
BTN_RIGHT :: 0x111
// Linux middle mouse button evdev code.
BTN_MIDDLE :: 0x112

// Cursor shape protocol values.
CURSOR_SHAPE_DEFAULT :: 1
CURSOR_SHAPE_MOVE :: 13
CURSOR_SHAPE_EW_RESIZE :: 26
CURSOR_SHAPE_NS_RESIZE :: 27
CURSOR_SHAPE_NESW_RESIZE :: 28
CURSOR_SHAPE_NWSE_RESIZE :: 29
