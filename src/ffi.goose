// Goosy — pure Goose FFI facade. No C bridge, no headers.
// Every function delegates to a Goose module that talks to system libraries.

namespace ffi;

import src.posix;
import src.wayland;
import src.font;
import src.render;
import src.image;

let EV_NONE           = 0;
let EV_CLOSE          = 1;
let EV_CONFIGURE      = 2;
let EV_FRAME_DONE     = 3;
let EV_KEY            = 4;
let EV_POINTER_MOTION = 5;
let EV_POINTER_BUTTON = 6;
let EV_POINTER_AXIS   = 7;
let EV_FOCUS          = 8;
let EV_CLIPBOARD_DATA = 9;
let EV_PRIMARY_DATA   = 10;
let EV_TOUCH_DOWN     = 11;
let EV_TOUCH_UP       = 12;
let EV_TOUCH_MOTION   = 13;

let MOD_SHIFT = 1;
let MOD_CTRL  = 2;
let MOD_ALT   = 4;
let MOD_SUPER = 8;

let POLL_ERR     = -1;
let POLL_TIMEOUT = 0;
let POLL_WAYLAND = 1;
let POLL_PTY     = 2;
let POLL_SIGNAL  = 4;
let POLL_PTY_HUP = 8;
let POLL_TIMER   = 16;
let POLL_AUX     = 32;

fn pty_spawn(shell_override: const u8[:], term_env: const u8[:], cols: i32, rows: i32, width_px: i32, height_px: i32) -> i32 {
    return posix::pty_spawn(shell_override, term_env, cols, rows, width_px, height_px);
}
fn pty_fd() -> i32 { return posix::pty_fd(); }
fn pty_child_pid() -> i32 { return posix::pty_child_pid(); }
fn pty_read(buf: u8[:]) -> i64 { return posix::pty_read(buf); }
fn pty_write(data: const u8[:]) -> i64 { return posix::pty_write(data); }
fn pty_resize(cols: i32, rows: i32, width_px: i32, height_px: i32) -> i32 { return posix::pty_resize(cols, rows, width_px, height_px); }
fn pty_check_child() -> i32 { return posix::pty_check_child(); }
fn pty_exit_code() -> i32 { return posix::pty_exit_code(); }
fn pty_close() { posix::pty_close(); }
fn spawn_self(cwd: const u8[:]) -> i32 { return posix::spawn_self(cwd); }
fn validate_url(url: const u8[:]) -> i32 { return posix::validate_url(url); }
fn open_url(url: const u8[:]) -> i32 { return posix::open_url(url); }

fn poll_init(wl_fd: i32, pty_fd: i32) -> i32 { return posix::poll_init(wl_fd, pty_fd); }
fn poll_wait(timeout_ms: i32) -> i32 { return posix::poll_wait(timeout_ms); }
fn poll_terminated() -> i32 { return posix::poll_terminated(); }
fn poll_arm_repeat(delay_ms: i32, interval_ms: i32) { posix::poll_arm_repeat(delay_ms, interval_ms); }
fn poll_disarm_repeat() { posix::poll_disarm_repeat(); }
fn poll_close() { posix::poll_close(); }
fn time_monotonic_ns() -> i64 { return posix::time_monotonic_ns(); }

fn wl_init(title: const u8[:], app_id: const u8[:], init_width: i32, init_height: i32) -> i32 {
    return wl::init(title, app_id, init_width, init_height);
}
fn wl_fd() -> i32 { return wl::fd(); }
fn wl_dispatch_pending() -> i32 { return wl::dispatch_pending(); }
fn wl_prepare_and_read() -> i32 { return wl::prepare_and_read(); }
fn wl_flush() -> i32 { return wl::flush(); }
fn wl_poll_event() -> i32 { return wl::poll_event(); }
fn wl_ev_a() -> i32 { return wl::ev_a(); }
fn wl_ev_b() -> i32 { return wl::ev_b(); }
fn wl_ev_c() -> i32 { return wl::ev_c(); }
fn wl_ev_utf8(out_buf: u8[:]) -> i64 { return wl::ev_utf8(out_buf); }
fn wl_set_title(title: const u8[:]) { wl::set_title(title); }
fn wl_width() -> i32 { return wl::width(); }
fn wl_height() -> i32 { return wl::height(); }
fn wl_scale() -> i32 { return wl::scale(); }
fn wl_frame_ready() -> bool { return wl::frame_ready(); }
fn wl_is_maximized() -> i32 { return wl::is_maximized(); }
fn wl_is_fullscreen() -> i32 { return wl::is_fullscreen(); }
fn wl_is_activated() -> i32 { return wl::is_activated(); }
fn wl_is_csd() -> i32 { return wl::is_csd(); }
fn wl_set_decoration_mode(pref: i32) { wl::set_decoration_mode(pref); }
fn wl_toplevel_move() { wl::toplevel_move(); }
fn wl_toplevel_resize(edges: i32) { wl::toplevel_resize(edges); }
fn wl_toplevel_minimize() { wl::toplevel_minimize(); }
fn wl_toplevel_toggle_maximize() { wl::toplevel_toggle_maximize(); }
fn wl_handle_timer_repeat() { wl::handle_timer_repeat(); }
fn wl_set_cursor_shape(shape: i32) { wl::set_cursor_shape(shape); }
fn wl_clipboard_set(text: const u8[:]) -> i32 { return wl::clipboard_set(text); }
fn wl_clipboard_request() -> i32 { return wl::clipboard_request(); }
fn wl_clipboard_read(out_buf: u8[:]) -> i64 { return wl::clipboard_read(out_buf); }
fn wl_primary_set(text: const u8[:]) -> i32 { return wl::primary_set(text); }
fn wl_primary_request() -> i32 { return wl::primary_request(); }
fn wl_primary_read(out_buf: u8[:]) -> i64 { return wl::primary_read(out_buf); }
fn wl_clipboard_service() { wl::clipboard_service(); }
fn wl_clipboard_next_timeout_ms() -> i32 { return wl::clipboard_next_timeout_ms(); }
fn wl_close() { wl::close(); }

fn font_init(family: const u8[:], size_pt: i32, dpi: i32, line_spacing_px: i32) -> i32 {
    return font::init(family, size_pt, dpi, line_spacing_px);
}
fn font_resize(size_pt: i32, dpi: i32) -> i32 { return font::resize(size_pt, dpi); }
fn font_cell_width() -> i32 { return font::cell_width(); }
fn font_cell_height() -> i32 { return font::cell_height(); }
fn font_baseline() -> i32 { return font::baseline(); }
fn font_ui_cell_width() -> i32 { return font::ui_cell_width(); }
fn font_ui_cell_height() -> i32 { return font::ui_cell_height(); }
fn font_ui_baseline() -> i32 { return font::ui_baseline(); }
fn font_generation() -> u32 { return font::generation(); }
fn font_is_rtl(cp: u32) -> i32 { return font::is_rtl(cp); }
fn font_close() { font::close(); }

fn render_begin(bg_rgb: u32) -> i32 { return render::begin(bg_rgb); }
fn render_fill_rect(x: i32, y: i32, w: i32, h: i32, rgb: u32) { render::fill_rect(x, y, w, h, rgb); }
fn render_cell(px: i32, py: i32, cell_w: i32, cell_h: i32, codepoint: u32, fg_rgb: u32, bg_rgb: u32, attr_flags: u32, span_cols: i32) {
    render::cell(px, py, cell_w, cell_h, codepoint, fg_rgb, bg_rgb, attr_flags, span_cols);
}
fn render_cell_ext(px: i32, py: i32, cell_w: i32, cell_h: i32, codepoint: u32, combining: u32,
                   fg_rgb: u32, bg_rgb: u32, attr_flags: u32, span_cols: i32,
                   ul_style: u8, ul_color: u32) {
    render::cell_ext(px, py, cell_w, cell_h, codepoint, combining, fg_rgb, bg_rgb, attr_flags, span_cols, ul_style, ul_color);
}
fn render_cursor(px: i32, py: i32, cell_w: i32, cell_h: i32, color_rgb: u32, style: i32) {
    render::cursor(px, py, cell_w, cell_h, color_rgb, style);
}
fn render_title_icon(x: i32, y: i32, size_px: i32) -> i32 { return render::title_icon(x, y, size_px); }
fn render_damage(x: i32, y: i32, w: i32, h: i32) { render::damage(x, y, w, h); }
fn render_images(pad_px: i32, title_h: i32, view_top_abs_row: i32, rows: i32, cols: i32, cell_w: i32, cell_h: i32) {
    render::images(pad_px, title_h, view_top_abs_row, rows, cols, cell_w, cell_h);
}
fn render_end(request_frame_cb: bool) { render::end(request_frame_cb); }
fn renderer_init(pref_type: i32) -> i32 { return render::init(pref_type); }
fn renderer_get_active_type() -> i32 { return render::active_type(); }
fn renderer_resize(width_px: i32, height_px: i32, scale: i32) { render::resize(width_px, height_px, scale); }
fn renderer_invalidate() { render::invalidate(); }
fn renderer_close() { render::close(); }

let RENDERER_VULKAN: i32 = 1;
let RENDERER_OPENGL: i32 = 2;
let RENDERER_PIXMAN: i32 = 3;

fn sixel_decode(data: const u8[:], col: i32, abs_row: i32, cell_w: i32, cell_h: i32) -> i32 {
    return image::sixel_decode(data, col, abs_row, cell_w, cell_h);
}
fn kitty_graphics(data: const u8[:], col: i32, abs_row: i32, cell_w: i32, cell_h: i32) -> i32 {
    return image::kitty_graphics(data, col, abs_row, cell_w, cell_h);
}
inline fn image_scroll(evicted_lines: i32) { if image::has_any() { image::scroll(evicted_lines); } }
fn image_clear() { image::clear(); }

fn env_get(name: const u8[:], out_buf: u8[:]) -> i64 { return posix::env_get(name, out_buf); }
fn file_read(path: const u8[:], out_buf: u8[:]) -> i64 { return posix::file_read(path, out_buf); }
fn file_read_append(path: const u8[:], out_buf: u8[>..]&) -> i64 { return posix::file_read_append(path, out_buf); }
fn state_load_cols() -> i32 { return posix::state_load_cols(); }
fn state_load_rows() -> i32 { return posix::state_load_rows(); }
fn state_save_geometry(cols: i32, rows: i32) { posix::state_save_geometry(cols, rows); }
fn poll_detach_pty() { posix::poll_detach_pty(); }
fn cmdline_cols() -> i32 { return posix::cmdline_cols(); }
fn cmdline_rows() -> i32 { return posix::cmdline_rows(); }
fn cmdline_has_custom_size() -> i32 { return posix::cmdline_has_custom_size(); }
fn cmdline_hold() -> i32 { return posix::cmdline_hold(); }
fn cmdline_renderer() -> i32 { return posix::cmdline_renderer(); }
fn fast_sgr(data: const u8[:], pos: i64, out_state: u32[:], ansi_pal: const u32[:]) -> i32 { return 0; }
