// Goosy — Native Wayland Terminal Emulator written in Goose
// Event-driven architecture: blocks on epoll when idle, batches PTY reads,
// supports Foot-compatible Normal, Scrollback Search, URL, and Unicode modes,
// multi-click/block/extend mouse selection, primary selection, and touchscreen gestures.

import src.colors;
import src.config;
import src.ffi;
import src.input;
import src.modes;
import src.parser;
import src.renderer;
import src.screen;

extern fn trim_memory() -> bool = "gs_trim_memory";
extern fn malloc_trim(n: u64) -> i32 = "malloc_trim";

fn calc_grid(win_w: i32, win_h: i32, scale: i32, pad_px: i32, cell_w: i32, cell_h: i32, title_h: i32) -> i32, i32 {
    let eff_w = win_w * scale - 2 * pad_px * scale;
    let eff_h = win_h * scale - title_h - 2 * pad_px * scale;
    var cols = if cell_w > 0 { eff_w / cell_w } else { 80 };
    var rows = if cell_h > 0 { eff_h / cell_h } else { 24 };
    if cols < 2 { cols = 2; }
    if rows < 2 { rows = 2; }
    if cols > screen::MAX_COLS { cols = screen::MAX_COLS; }
    if rows > screen::MAX_ROWS { rows = screen::MAX_ROWS; }
    return cols, rows;
}

fn px_to_cell(px: i32, py: i32, scale: i32, pad_px: i32, cell_w: i32, cell_h: i32, cols: i32, rows: i32, title_h: i32) -> i32, i32 {
    var c = if cell_w > 0 { (px * scale - pad_px * scale) / cell_w } else { 0 };
    var r = if cell_h > 0 { (py * scale - title_h - pad_px * scale) / cell_h } else { 0 };
    if c < 0 { c = 0; }
    if c >= cols { c = cols - 1; }
    if r < 0 { r = 0; }
    if r >= rows { r = rows - 1; }
    return c, r;
}

fn mouse_px_coords(scr: screen::Screen&, px: i32, py: i32, sc: i32, pad_px: i32,
                   cw: i32, ch: i32, title_h: i32) -> i32, i32 {
    var mx = px * sc - pad_px * sc;
    var my = py * sc - title_h - pad_px * sc;
    let max_x = scr.st.cols * cw - 1;
    let max_y = scr.st.rows * ch - 1;
    if mx < 0 { mx = 0; } else if max_x >= 0 && mx > max_x { mx = max_x; }
    if my < 0 { my = 0; } else if max_y >= 0 && my > max_y { my = max_y; }
    return mx, my;
}

fn send_mouse(out: u8[>..]&, scr: screen::Screen&, btn: i32, px: i32, py: i32,
              sc: i32, pad_px: i32, cw: i32, ch: i32, title_h: i32, mods: i32, pressed: bool) {
    let c, r = px_to_cell(px, py, sc, pad_px, cw, ch, scr.st.cols, scr.st.rows, title_h);
    let mx, my = mouse_px_coords(scr, px, py, sc, pad_px, cw, ch, title_h);
    input::encode_mouse_xy(out, scr, btn, c, r, mx, my, mods, pressed);
}

fn update_drag_endpoint(scr: screen::Screen&, px: i32, py: i32, sc: i32, pad_px: i32, title_h: i32, override_row: i32) {
    let c, pr = px_to_cell(px, py, sc, pad_px, ffi::font_cell_width(), ffi::font_cell_height(), scr.st.cols, scr.st.rows, title_h);
    let r = if override_row >= 0 && override_row < scr.st.rows { override_row } else { pr };
    let abs_r = screen::visible_row_to_abs(scr, r);
    screen::update_drag_abs(scr, c, abs_r);
}

fn hit_test_title_bar(px: i32, py: i32, win_logical_w: i32, title_h_logical: i32) -> i32 {
    return renderer::hit_test_title_button(px, py, win_logical_w, title_h_logical);
}

let RESIZE_NONE: i32         = 0;
let RESIZE_TOP: i32          = 1;
let RESIZE_BOTTOM: i32       = 2;
let RESIZE_LEFT: i32         = 4;
let RESIZE_TOP_LEFT: i32     = 5;
let RESIZE_BOTTOM_LEFT: i32  = 6;
let RESIZE_RIGHT: i32        = 8;
let RESIZE_TOP_RIGHT: i32    = 9;
let RESIZE_BOTTOM_RIGHT: i32 = 10;

fn hit_test_resize(px: i32, py: i32, w: i32, h: i32, margin: i32) -> i32 {
    let top = (py < margin);
    let bot = (py >= h - margin);
    let left = (px < margin);
    let right = (px >= w - margin);

    if top && left { return RESIZE_TOP_LEFT; }
    if top && right { return RESIZE_TOP_RIGHT; }
    if bot && left { return RESIZE_BOTTOM_LEFT; }
    if bot && right { return RESIZE_BOTTOM_RIGHT; }
    if top { return RESIZE_TOP; }
    if bot { return RESIZE_BOTTOM; }
    if left { return RESIZE_LEFT; }
    if right { return RESIZE_RIGHT; }
    return RESIZE_NONE;
}

fn cursor_for_resize_edge(edge: i32) -> i32 {
    match edge {
        RESIZE_TOP, RESIZE_BOTTOM => 3, // ns-resize
        RESIZE_LEFT, RESIZE_RIGHT => 4, // ew-resize
        RESIZE_TOP_LEFT, RESIZE_BOTTOM_RIGHT => 5, // nwse-resize
        RESIZE_BOTTOM_LEFT, RESIZE_TOP_RIGHT => 6, // nesw-resize
        _ => 1,
    }
}

fn adjust_font(scr: screen::Screen&, cfg: config::Config&, font_size: i32&, base_size: i32, delta: i32) {
    if delta == 0 {
        font_size = base_size;
    } else {
        let next = font_size + delta;
        if next < 6 || next > 72 { return; }
        font_size = next;
    }
    let sc = ffi::wl_scale();
    if ffi::font_resize(font_size, 96 * sc) == 0 {
        let is_csd = cfg.title_bar && (ffi::wl_is_csd() != 0);
        let title_h = if is_csd { cfg.title_bar_height * sc } else { 0 };
        let cw = ffi::font_cell_width();
        let ch = ffi::font_cell_height();
        let nc, nr = calc_grid(ffi::wl_width(), ffi::wl_height(), sc,
                               cfg.padding, cw, ch, title_h);
        screen::resize(scr, nc, nr);
        ffi::pty_resize(nc, nr, nc * cw, nr * ch);
        // Drop stale glyph metrics, damage state and cached paint bits before
        // the next frame is composed from the old SHM buffer.
        ffi::renderer_invalidate();
        screen::mark_all_dirty(scr);
    }
}

fn main() {
    var cfg = config::load_user_config();
    var font_size = cfg.font_size;
    let base_font_size = cfg.font_size;

    guard ffi::font_init(cfg.font_family, font_size, 96, cfg.line_spacing) == 0 else {
        print("goosy: failed to initialize font engine");
        exit(1);
    }

    var init_cols = cfg.initial_cols;
    var init_rows = cfg.initial_rows;
    if cfg.remember_window_size {
        let sc = ffi::state_load_cols();
        let sr = ffi::state_load_rows();
        if sc >= 20 && sr >= 5 {
            init_cols = sc;
            init_rows = sr;
        }
    }
    let cmd_cols = ffi::cmdline_cols();
    let cmd_rows = ffi::cmdline_rows();
    if cmd_cols >= 10 && cmd_rows >= 3 {
        init_cols = cmd_cols;
        init_rows = cmd_rows;
    }

    let init_cw = ffi::font_cell_width();
    let init_ch = ffi::font_cell_height();
    let init_title_h = if cfg.title_bar { cfg.title_bar_height } else { 0 };
    let init_w  = init_cols * init_cw + 2 * cfg.padding;
    let init_h  = init_rows * init_ch + 2 * cfg.padding + init_title_h;

    guard ffi::wl_init(cfg.title, "goosy", init_w, init_h) == 0 else {
        print("goosy: failed to initialize Wayland display (is WAYLAND_DISPLAY set?)");
        exit(1);
    }

    var pref_backend = ffi::cmdline_renderer();
    if pref_backend == 0 {
        pref_backend = cfg.renderer_backend;
    }
    ffi::renderer_init(pref_backend);

    ffi::wl_set_decoration_mode(cfg.decorations);

    var scr = screen::Screen { .. };
    screen::init(scr, init_cols, init_rows,
                 cfg.palette.fg, cfg.palette.bg,
                 cfg.scrollback_lines, cfg.cursor_style);
    var par = parser::Parser { allow_osc52: cfg.allow_osc52, .. };
    var mstate = modes::new_state();

    guard ffi::pty_spawn("", "xterm-256color", scr.st.cols, scr.st.rows, init_cols * init_cw, init_rows * init_ch) == 0 else {
        print("goosy: failed to spawn PTY shell");
        exit(1);
    }

    guard ffi::poll_init(ffi::wl_fd(), ffi::pty_fd()) == 0 else {
        print("goosy: failed to initialize epoll loop");
        exit(1);
    }

    var pty_buf: u8[16384] = [0; 16384];
    var clip_buf: u8[>..] = [];
    var key_utf8: u8[16]    = [0; 16];
    var key_out: u8[>..]    = [];
    var paste_out: u8[>..]  = [];
    var sel_out: u8[>..]    = [];
    var mouse_out: u8[>..]  = [];
    var uni_out: u8[>..]    = [];

    var running              = true;
    var focused              = true;
    var cur_scale: i32       = 1;
    var drag_left            = false;
    var drag_right           = false;
    var right_force_c        = false;
    var ptr_x: i32           = 0;
    var ptr_y: i32           = 0;
    var drag_start_y: i32    = 0;
    var autoscroll_active    = false;
    var last_autoscroll_ns: i64 = 0;

    var mouse_btn_held: i32  = -1; // 0=left, 1=middle, 2=right held by app
    var mouse_last_px: i32 = -1;
    var mouse_last_py: i32 = -1;
    var ctrl_link_press      = false;
    var mouse_press_c: i32   = 0;
    var mouse_press_r: i32   = 0;

    var hover_btn: i32           = renderer::BTN_NONE;
    var pressed_btn: i32         = renderer::BTN_NONE;
    var titlebar_drag: bool      = false;
    var last_title_click_ns: i64 = 0;

    // Multi-click tracking (single / double / triple / quad)
    var last_click_ns: i64 = 0;
    var last_click_c: i32  = -1;
    var last_click_r: i32  = -1;
    var click_count: i32   = 0;

    // Touchscreen gesture state
    var touch_active      = false;
    var touch_selecting   = false;
    var touch_down_ns: i64 = 0;
    var touch_start_x: i32 = 0;
    var touch_start_y: i32 = 0;
    var touch_last_y: i32  = 0;

    renderer::draw_frame(scr, cfg, mstate, focused, hover_btn, pressed_btn);
    let _ = trim_memory();
    let _ = malloc_trim(0);

    while running {
        if ffi::wl_dispatch_pending() < 0 || ffi::wl_flush() < 0 { break; }

        let sc_cur = ffi::wl_scale();
        let is_csd_cur = cfg.title_bar && (ffi::wl_is_csd() != 0);
        let title_h_cur = if is_csd_cur { cfg.title_bar_height * sc_cur } else { 0 };
        let cell_h_cur = ffi::font_cell_height();
        let pad_px_cur = cfg.padding * sc_cur;
        let content_top_cur = title_h_cur + pad_px_cur;
        let content_bot_cur = content_top_cur + scr.st.rows * cell_h_cur;
        let win_h_cur = ffi::wl_height() * sc_cur;

        var scroll_step: i32 = 0;
        var scroll_interval_ms: i32 = -1;
        if drag_left && !scr.st.alt_screen && scr.st.sb_count > 0 {
            let sd, si = screen::calc_autoscroll(ptr_y * sc_cur, content_top_cur, content_bot_cur,
                                                 win_h_cur, cell_h_cur, sc_cur, drag_start_y * sc_cur, autoscroll_active);
            scroll_step = sd;
            scroll_interval_ms = si;
        } else {
            autoscroll_active = false;
        }

        var poll_timeout: i32 = -1;
        if scroll_step != 0 && scroll_interval_ms > 0 {
            let now_ns = ffi::time_monotonic_ns();
            let interval_ns = (scroll_interval_ms as i64) * 1000000;
            let elapsed_ns = now_ns - last_autoscroll_ns;
            if !autoscroll_active || elapsed_ns >= interval_ns {
                poll_timeout = 1;
            } else {
                let rem_ms = ((interval_ns - elapsed_ns + 999999) / 1000000) as i32;
                poll_timeout = if rem_ms < 1 { 1 } else { rem_ms };
            }
        }
        let clip_to = ffi::wl_clipboard_next_timeout_ms();
        if clip_to > 0 && (poll_timeout < 0 || clip_to < poll_timeout) {
            poll_timeout = clip_to;
        }

        let ready = ffi::poll_wait(poll_timeout);
        if ready == ffi::POLL_ERR { break; }

        if drag_left && !scr.st.alt_screen && scr.st.sb_count > 0 {
            let sd, si = screen::calc_autoscroll(ptr_y * sc_cur, content_top_cur, content_bot_cur,
                                                 win_h_cur, cell_h_cur, sc_cur, drag_start_y * sc_cur, autoscroll_active);
            if sd != 0 && si > 0 {
                let now_ns = ffi::time_monotonic_ns();
                let interval_ns = (si as i64) * 1000000;
                if !autoscroll_active || (now_ns - last_autoscroll_ns) >= interval_ns {
                    autoscroll_active = true;
                    last_autoscroll_ns = now_ns;
                    screen::scroll_viewport(scr, sd);
                    let edge_row = if sd > 0 { 0 } else { scr.st.rows - 1 };
                    update_drag_endpoint(scr, ptr_x, ptr_y, sc_cur, cfg.padding, title_h_cur, edge_row);
                }
            } else {
                autoscroll_active = false;
            }
        }

        if (ready & ffi::POLL_WAYLAND) != 0 {
            if ffi::wl_prepare_and_read() < 0 { break; }
        }
        if (ready & ffi::POLL_TIMER) != 0 {
            ffi::wl_handle_timer_repeat();
        }
        ffi::wl_clipboard_service();

        loop {
            let ev = ffi::wl_poll_event();
            if ev == ffi::EV_NONE { break; }

            if ev == ffi::EV_CLOSE {
                running = false;
                break;
            } else if ev == ffi::EV_CONFIGURE {
                let w = ffi::wl_ev_a();
                let h = ffi::wl_ev_b();
                let sc = ffi::wl_ev_c();
                if sc != cur_scale && sc > 0 {
                    cur_scale = sc;
                    let _ = ffi::font_resize(font_size, 96 * sc);
                }
                ffi::renderer_resize(w, h, sc);
                let is_csd = cfg.title_bar && (ffi::wl_is_csd() != 0);
                let title_h = if is_csd { cfg.title_bar_height * sc } else { 0 };
                let cw = ffi::font_cell_width();
                let ch = ffi::font_cell_height();
                let nc, nr = calc_grid(w, h, sc, cfg.padding, cw, ch, title_h);
                if nc != scr.st.cols || nr != scr.st.rows {
                    screen::resize(scr, nc, nr);
                    ffi::pty_resize(nc, nr, nc * cw, nr * ch);
                    if cfg.remember_window_size && ffi::wl_is_maximized() == 0 && ffi::wl_is_fullscreen() == 0 {
                        ffi::state_save_geometry(nc, nr);
                    }
                } else {
                    screen::mark_all_dirty(scr);
                }
            } else if ev == ffi::EV_FOCUS {
                focused = (ffi::wl_ev_a() != 0);
                if !focused {
                    drag_left = false;
                    drag_right = false;
                    autoscroll_active = false;
                    ctrl_link_press = false;
                    if mouse_btn_held >= 0 {
                        input::encode_mouse_xy(mouse_out, scr, mouse_btn_held, mouse_press_c, mouse_press_r,
                                               mouse_press_c * ffi::font_cell_width(), mouse_press_r * ffi::font_cell_height(), 0, false);
                        if mouse_out.len > 0 { ffi::pty_write(mouse_out); }
                        mouse_btn_held = -1;
                    }
                }
                scr.st.title_dirty = true;
                screen::mark_row_dirty(scr, scr.st.cy);
            } else if ev == ffi::EV_KEY {
                let sym   = ffi::wl_ev_a();
                let mods  = ffi::wl_ev_b();
                let ulen  = ffi::wl_ev_utf8(key_utf8);
                let ctrl  = (mods & ffi::MOD_CTRL) != 0;
                let shift = (mods & ffi::MOD_SHIFT) != 0;

                if mstate.kind == modes::MODE_SEARCH {
                    if sym == input::XKB_Escape || (ctrl && (sym == 'g' || sym == 'G')) {
                        modes::cancel_search(mstate, scr);
                    } else if sym == input::XKB_Return {
                        screen::extract_selection(scr, sel_out);
                        if sel_out.len > 0 { ffi::wl_primary_set(sel_out); }
                        mstate.kind = modes::MODE_NORMAL;
                        screen::mark_all_dirty(scr);
                    } else if ctrl && (sym == 'r' || sym == 'R') {
                        let _ = modes::search_step(mstate, scr, -1, true);
                    } else if ctrl && (sym == 's' || sym == 'S') {
                        let _ = modes::search_step(mstate, scr, 1, true);
                    } else if ctrl && (sym == 'w' || sym == 'W') {
                        modes::search_extend_word(mstate, scr, shift);
                    } else if sym == input::XKB_XF86Paste || (ctrl && (sym == 'v' || sym == 'V' || sym == 'y' || sym == 'Y')) {
                        ffi::wl_clipboard_request();
                    } else if shift && sym == input::XKB_Insert {
                        ffi::wl_primary_request();
                    } else if sym == input::XKB_BackSpace {
                        if mstate.search_query.len > 0 {
                            mstate.search_query.pop();
                            let _ = modes::search_step(mstate, scr, -1, false);
                        }
                    } else if !ctrl && ulen > 0 {
                        modes::search_append_text(mstate, scr, key_utf8[..ulen]);
                    }
                } else if mstate.kind == modes::MODE_URL {
                    if sym == input::XKB_Escape || (ctrl && (sym == 'c' || sym == 'C' || sym == 'g' || sym == 'G' || sym == 'd' || sym == 'D')) {
                        mstate.kind = modes::MODE_NORMAL;
                        screen::mark_all_dirty(scr);
                    } else if !ctrl && (sym == 't' || sym == 'T') {
                        mstate.url_show_text = !mstate.url_show_text;
                        screen::mark_all_dirty(scr);
                    } else if !ctrl && ulen == 1 {
                        let hit = modes::url_feed_char(mstate, key_utf8[0]);
                        if hit >= 0 && hit < mstate.url_count {
                            let _ = ffi::open_url(modes::url_of_item(mstate.urls[hit]));
                            mstate.kind = modes::MODE_NORMAL;
                        }
                        screen::mark_all_dirty(scr);
                    }
                } else if mstate.kind == modes::MODE_UNICODE {
                    if sym == input::XKB_Escape || (ctrl && (sym == 'c' || sym == 'C' || sym == 'g' || sym == 'G')) {
                        mstate.kind = modes::MODE_NORMAL;
                        screen::mark_all_dirty(scr);
                    } else if sym == input::XKB_Return || sym == ' ' {
                        if modes::unicode_commit(mstate, uni_out) && uni_out.len > 0 {
                            ffi::pty_write(uni_out);
                        }
                        mstate.kind = modes::MODE_NORMAL;
                        screen::mark_all_dirty(scr);
                    } else if sym == input::XKB_BackSpace {
                        if mstate.uni_hex.len > 0 { mstate.uni_hex.pop(); }
                        screen::mark_all_dirty(scr);
                    } else if !ctrl && ulen == 1 && modes::is_hex_digit(key_utf8[0]) && mstate.uni_hex.len < 6 {
                        mstate.uni_hex.push(key_utf8[0]);
                        screen::mark_all_dirty(scr);
                    }
                } else {
                    // Normal mode
                    let act = input::check_shortcut(sym, mods);
                    if act == input::ACT_COPY {
                        screen::extract_selection(scr, sel_out);
                        if sel_out.len > 0 { ffi::wl_clipboard_set(sel_out); }
                    } else if act == input::ACT_PASTE_CLIP {
                        ffi::wl_clipboard_request();
                    } else if act == input::ACT_PASTE_PRIMARY {
                        ffi::wl_primary_request();
                    } else if act == input::ACT_FONT_INC {
                        adjust_font(scr, cfg, font_size, base_font_size, 1);
                    } else if act == input::ACT_FONT_DEC {
                        adjust_font(scr, cfg, font_size, base_font_size, -1);
                    } else if act == input::ACT_FONT_RST {
                        adjust_font(scr, cfg, font_size, base_font_size, 0);
                    } else if act == input::ACT_SCROLL_UP {
                        screen::scroll_viewport(scr, scr.st.rows / 2);
                    } else if act == input::ACT_SCROLL_DN {
                        screen::scroll_viewport(scr, -(scr.st.rows / 2));
                    } else if act == input::ACT_SEARCH_START {
                        modes::enter_search(mstate, scr);
                    } else if act == input::ACT_SPAWN_TERM {
                        let _ = ffi::spawn_self(scr.st.cwd);
                    } else if act == input::ACT_URL_MODE {
                        modes::enter_url_mode(mstate, scr, cfg.url_label_letters);
                    } else if act == input::ACT_UNICODE_MODE {
                        modes::enter_unicode_mode(mstate, scr);
                    } else if act == input::ACT_PROMPT_PREV {
                        let _ = screen::jump_prev_prompt(scr);
                    } else if act == input::ACT_PROMPT_NEXT {
                        let _ = screen::jump_next_prompt(scr);
                    } else if act == input::ACT_COPY_LAST_OUTPUT {
                        if screen::select_last_command_output(scr) {
                            screen::extract_selection(scr, sel_out);
                            if sel_out.len > 0 {
                                let _ = ffi::wl_clipboard_set(sel_out);
                                let _ = ffi::wl_primary_set(sel_out);
                            }
                        }
                    } else if !input::is_modifier_key(sym) {
                        input::translate_key(key_out, sym, mods, key_utf8[..ulen], scr.st.app_cursor, scr.st.kitty_keyboard_flags);
                        if key_out.len > 0 {
                            if scr.st.view_offset > 0 { scr.st.view_offset = 0; screen::mark_all_dirty(scr); }
                            ffi::pty_write(key_out);
                        }
                    }
                }
            } else if ev == ffi::EV_CLIPBOARD_DATA || ev == ffi::EV_PRIMARY_DATA {
                if clip_buf.len < 262144 {
                    clip_buf.clear();
                    while clip_buf.len < 262144 { clip_buf.push(0); }
                }
                let n = if ev == ffi::EV_CLIPBOARD_DATA {
                    ffi::wl_clipboard_read(clip_buf)
                } else {
                    ffi::wl_primary_read(clip_buf)
                };
                if n > 0 {
                    if mstate.kind == modes::MODE_SEARCH {
                        modes::search_append_text(mstate, scr, clip_buf[..n]);
                    } else {
                        input::format_paste(paste_out, clip_buf[..n], scr.st.bracketed_paste);
                        if paste_out.len > 0 { ffi::pty_write(paste_out); }
                    }
                }
            } else if ev == ffi::EV_POINTER_MOTION {
                ptr_x = ffi::wl_ev_a();
                ptr_y = ffi::wl_ev_b();
                let mods = ffi::wl_ev_c();
                let sc = ffi::wl_scale();
                let is_csd = cfg.title_bar && (ffi::wl_is_csd() != 0);
                let title_h = if is_csd { cfg.title_bar_height * sc } else { 0 };
                let title_h_logical = if is_csd { cfg.title_bar_height } else { 0 };
                let win_logical_w = ffi::wl_width();
                let win_logical_h = ffi::wl_height();
                let in_titlebar = title_h_logical > 0 && ptr_y >= 0 && ptr_y < title_h_logical;
                let title_btn = if in_titlebar {
                    renderer::hit_test_title_button(ptr_x, ptr_y, win_logical_w, title_h_logical)
                } else { renderer::BTN_NONE };
                let is_resizable = (ffi::wl_is_maximized() == 0) && (ffi::wl_is_fullscreen() == 0);
                let resize_margin: i32 = if cfg.padding > 2 { 2 } else { 1 };
                // Title bar controls win over the resize border at window edges.
                let resize_edge = if is_resizable && title_btn == renderer::BTN_NONE {
                    hit_test_resize(ptr_x, ptr_y, win_logical_w, win_logical_h, resize_margin)
                } else { RESIZE_NONE };

                if drag_left {
                    update_drag_endpoint(scr, ptr_x, ptr_y, sc, cfg.padding, title_h, -1);

                    // Auto-scroll when dragging into/beyond the upper or lower edge zones
                    let pad_px = cfg.padding * sc;
                    let ch_px = ffi::font_cell_height();
                    let content_top = title_h + pad_px;
                    let content_bot = content_top + scr.st.rows * ch_px;
                    let win_h = ffi::wl_height() * sc;
                    if !scr.st.alt_screen && scr.st.sb_count > 0 {
                        let sd, si = screen::calc_autoscroll(ptr_y * sc, content_top, content_bot,
                                                             win_h, ch_px, sc, drag_start_y * sc, autoscroll_active);
                        if sd != 0 && si > 0 {
                            let now_ns = ffi::time_monotonic_ns();
                            let interval_ns = (si as i64) * 1000000;
                            if !autoscroll_active || (now_ns - last_autoscroll_ns) >= interval_ns {
                                autoscroll_active = true;
                                last_autoscroll_ns = now_ns;
                                screen::scroll_viewport(scr, sd);
                                let edge_row = if sd > 0 { 0 } else { scr.st.rows - 1 };
                                update_drag_endpoint(scr, ptr_x, ptr_y, sc, cfg.padding, title_h, edge_row);
                            }
                        } else {
                            autoscroll_active = false;
                        }
                    }
                } else if mouse_btn_held >= 0 && (scr.st.mouse_mode == 1002 || scr.st.mouse_mode == 1003) {
                    let cw = ffi::font_cell_width();
                    let ch = ffi::font_cell_height();
                    let c, r = px_to_cell(ptr_x, ptr_y, sc, cfg.padding, cw, ch, scr.st.cols, scr.st.rows, title_h);
                    let mx, my = mouse_px_coords(scr, ptr_x, ptr_y, sc, cfg.padding, cw, ch, title_h);
                    if c != mouse_press_c || r != mouse_press_r ||
                       (scr.st.mouse_pixels && (mx != mouse_last_px || my != mouse_last_py)) {
                        mouse_press_c = c;
                        mouse_press_r = r;
                        mouse_last_px = mx;
                        mouse_last_py = my;
                        send_mouse(mouse_out, scr, 32 + mouse_btn_held, ptr_x, ptr_y, sc, cfg.padding,
                                   cw, ch, title_h, mods, true);
                        if mouse_out.len > 0 { ffi::pty_write(mouse_out); }
                    }
                } else if scr.st.mouse_mode == 1003 && mouse_btn_held < 0 && !drag_left && !drag_right {
                    let cw = ffi::font_cell_width();
                    let ch = ffi::font_cell_height();
                    let c, r = px_to_cell(ptr_x, ptr_y, sc, cfg.padding, cw, ch, scr.st.cols, scr.st.rows, title_h);
                    let mx, my = mouse_px_coords(scr, ptr_x, ptr_y, sc, cfg.padding, cw, ch, title_h);
                    if c != mouse_press_c || r != mouse_press_r ||
                       (scr.st.mouse_pixels && (mx != mouse_last_px || my != mouse_last_py)) {
                        mouse_press_c = c;
                        mouse_press_r = r;
                        mouse_last_px = mx;
                        mouse_last_py = my;
                        send_mouse(mouse_out, scr, 35, ptr_x, ptr_y, sc, cfg.padding,
                                   cw, ch, title_h, mods, true);
                        if mouse_out.len > 0 { ffi::pty_write(mouse_out); }
                    }
                } else if drag_right {
                    let c, r = px_to_cell(ptr_x, ptr_y, sc, cfg.padding,
                                          ffi::font_cell_width(), ffi::font_cell_height(), scr.st.cols, scr.st.rows, title_h);
                    screen::extend_selection(scr, c, r, right_force_c);
                } else if resize_edge != RESIZE_NONE {
                    if hover_btn != renderer::BTN_NONE {
                        hover_btn = renderer::BTN_NONE;
                        scr.st.title_dirty = true;
                    }
                    ffi::wl_set_cursor_shape(cursor_for_resize_edge(resize_edge));
                } else if in_titlebar {
                    let next_hover = title_btn;
                    if hover_btn != next_hover {
                        hover_btn = next_hover;
                        scr.st.title_dirty = true;
                    }
                    if hover_btn != renderer::BTN_NONE {
                        ffi::wl_set_cursor_shape(2); // pointer
                    } else {
                        ffi::wl_set_cursor_shape(1); // default
                    }
                } else {
                    if hover_btn != renderer::BTN_NONE {
                        hover_btn = renderer::BTN_NONE;
                        scr.st.title_dirty = true;
                    }
                    let c, r = px_to_cell(ptr_x, ptr_y, sc, cfg.padding,
                                          ffi::font_cell_width(), ffi::font_cell_height(), scr.st.cols, scr.st.rows, title_h);
                    let cell = screen::visible_cell(scr, c, r);
                    if cell.link_id > 0 || screen::has_url_at(scr, c, r) {
                        ffi::wl_set_cursor_shape(2); // pointer for hyperlinks
                    } else {
                        ffi::wl_set_cursor_shape(0); // text
                    }
                }
            } else if ev == ffi::EV_POINTER_BUTTON {
                let btn     = ffi::wl_ev_a();
                let pressed = (ffi::wl_ev_b() != 0);
                let mods    = ffi::wl_ev_c();
                let shift   = (mods & ffi::MOD_SHIFT) != 0;
                let ctrl    = (mods & ffi::MOD_CTRL) != 0;
                let sc      = ffi::wl_scale();
                let is_csd  = cfg.title_bar && (ffi::wl_is_csd() != 0);
                let title_h = if is_csd { cfg.title_bar_height * sc } else { 0 };
                let title_h_logical = if is_csd { cfg.title_bar_height } else { 0 };
                let win_logical_w = ffi::wl_width();
                let win_logical_h = ffi::wl_height();
                let in_titlebar = title_h_logical > 0 && ptr_y >= 0 && ptr_y < title_h_logical;
                // Hit-test the button directly from the click coordinates. Do not
                // depend on hover state, which can be stale if no motion event
                // arrived before the press.
                let title_btn = if in_titlebar {
                    renderer::hit_test_title_button(ptr_x, ptr_y, win_logical_w, title_h_logical)
                } else { renderer::BTN_NONE };
                let is_resizable = (ffi::wl_is_maximized() == 0) && (ffi::wl_is_fullscreen() == 0);
                let resize_margin: i32 = if cfg.padding > 2 { 2 } else { 1 };
                let resize_edge = if is_resizable && title_btn == renderer::BTN_NONE {
                    hit_test_resize(ptr_x, ptr_y, win_logical_w, win_logical_h, resize_margin)
                } else { RESIZE_NONE };
                let is_left_release = (btn == 272) && !pressed;

                if is_left_release && pressed_btn != renderer::BTN_NONE {
                    // Always consume the release of a title bar button, even if
                    // the pointer moved outside the button before releasing.
                    let was_pressed = pressed_btn;
                    pressed_btn = renderer::BTN_NONE;
                    scr.st.title_dirty = true;
                    if was_pressed == renderer::BTN_CLOSE && title_btn == renderer::BTN_CLOSE {
                        running = false;
                        break;
                    } else if was_pressed == renderer::BTN_MAX && title_btn == renderer::BTN_MAX {
                        ffi::wl_toplevel_toggle_maximize();
                    } else if was_pressed == renderer::BTN_MIN && title_btn == renderer::BTN_MIN {
                        ffi::wl_toplevel_minimize();
                    }
                } else if btn == 272 && pressed && title_btn != renderer::BTN_NONE && !drag_left && !drag_right {
                    // Title bar buttons take priority over the nearby resize edge.
                    pressed_btn = title_btn;
                    titlebar_drag = false;
                    scr.st.title_dirty = true;
                } else if is_left_release && titlebar_drag {
                    // Finish a title bar background drag/maximize gesture.
                    titlebar_drag = false;
                } else if resize_edge != RESIZE_NONE && btn == 272 && pressed && !drag_left && !drag_right {
                    ffi::wl_toplevel_resize(resize_edge);
                } else if in_titlebar && !drag_left && !drag_right {
                    if btn == 272 {
                        if pressed {
                            pressed_btn = renderer::BTN_NONE;
                            titlebar_drag = true;
                            let now = ffi::time_monotonic_ns();
                            if now - last_title_click_ns < 350000000 {
                                ffi::wl_toplevel_toggle_maximize();
                                last_title_click_ns = 0;
                            } else {
                                last_title_click_ns = now;
                                ffi::wl_toplevel_move();
                            }
                        }
                    }
                } else {
                    let c, r = px_to_cell(ptr_x, ptr_y, sc, cfg.padding,
                                          ffi::font_cell_width(), ffi::font_cell_height(), scr.st.cols, scr.st.rows, title_h);

                    if btn == 272 { // Left click
                        if pressed {
                            var link_url: u8[>..] = [];
                            if ctrl && screen::url_at_cell(scr, c, r, link_url) {
                                ctrl_link_press = true;
                                let _ = ffi::open_url(link_url);
                            } else {
                                ctrl_link_press = false;
                                let now = ffi::time_monotonic_ns();
                                if now - last_click_ns < 400000000 && c == last_click_c && r == last_click_r {
                                    click_count += 1;
                                    if click_count > 4 { click_count = 1; }
                                } else {
                                    click_count = 1;
                                }
                                last_click_ns = now; last_click_c = c; last_click_r = r;

                                if (shift || scr.st.mouse_mode == 0) && click_count >= 2 {
                                    // Multi-click selection only when not reporting to an app
                                    drag_left = true;
                                    drag_start_y = ptr_y;
                                    autoscroll_active = false;
                                    if click_count == 2 {
                                        screen::select_word(scr, c, r, ctrl);
                                    } else if click_count == 3 {
                                        screen::select_quote_or_line(scr, c, r);
                                    } else if click_count == 4 {
                                        screen::select_line_at(scr, c, r);
                                    }
                                    screen::extract_selection(scr, sel_out);
                                    if sel_out.len > 0 {
                                        ffi::wl_primary_set(sel_out);
                                        ffi::wl_clipboard_set(sel_out);
                                    }
                                } else if shift || scr.st.mouse_mode == 0 {
                                    drag_left = true;
                                    drag_start_y = ptr_y;
                                    autoscroll_active = false;
                                    let abs_r = screen::visible_row_to_abs(scr, r);
                                    let sc0 = screen::snap_wide_col(scr, abs_r, c, true);
                                    let sel_mode = if ctrl { screen::SEL_BLOCK } else { screen::SEL_CHAR };
                                    screen::set_sel_abs(scr, sel_mode, sc0, abs_r, sc0, abs_r);
                                    screen::mark_all_dirty(scr);
                                } else {
                                    // Client mouse tracking active (agy, codex, etc.):
                                    // If there was an active text selection, dismiss it on click!
                                    if scr.st.sel_active {
                                        scr.st.sel_active = false;
                                        screen::mark_all_dirty(scr);
                                    }
                                    mouse_btn_held = 0;
                                    mouse_press_c = c;
                                    mouse_press_r = r;
                                    mouse_last_px = -1;
                                    mouse_last_py = -1;
                                    send_mouse(mouse_out, scr, 0, ptr_x, ptr_y, sc, cfg.padding,
                                               ffi::font_cell_width(), ffi::font_cell_height(), title_h, mods, true);
                                    if mouse_out.len > 0 { ffi::pty_write(mouse_out); }
                                }
                            }
                        } else {
                            // Button released
                            if ctrl_link_press {
                                ctrl_link_press = false;
                            } else if drag_left {
                                drag_left = false;
                                autoscroll_active = false;
                                if scr.st.sel_active {
                                    if click_count == 1 && scr.st.sel_x0 == scr.st.sel_x1 && scr.st.sel_id0 == scr.st.sel_id1 && !shift {
                                        scr.st.sel_active = false;
                                        screen::mark_all_dirty(scr);
                                    } else {
                                        scr.st.sel_anchor_x0 = scr.st.sel_x0; scr.st.sel_anchor_id0 = scr.st.sel_id0;
                                        scr.st.sel_anchor_x1 = scr.st.sel_x1; scr.st.sel_anchor_id1 = scr.st.sel_id1;
                                        screen::extract_selection(scr, sel_out);
                                        if sel_out.len > 0 {
                                            ffi::wl_primary_set(sel_out);
                                            ffi::wl_clipboard_set(sel_out);
                                        }
                                    }
                                }
                            } else if mouse_btn_held == 0 {
                                mouse_btn_held = -1;
                                send_mouse(mouse_out, scr, 0, ptr_x, ptr_y, sc, cfg.padding,
                                           ffi::font_cell_width(), ffi::font_cell_height(), title_h, mods, false);
                                if mouse_out.len > 0 { ffi::pty_write(mouse_out); }
                                if scr.st.sel_active {
                                    scr.st.sel_active = false;
                                    screen::mark_all_dirty(scr);
                                }
                            } else if scr.st.mouse_mode != 0 && !shift {
                                send_mouse(mouse_out, scr, 0, ptr_x, ptr_y, sc, cfg.padding,
                                           ffi::font_cell_width(), ffi::font_cell_height(), title_h, mods, false);
                                if mouse_out.len > 0 { ffi::pty_write(mouse_out); }
                            }
                        }
                    } else if btn == 274 { // Middle click: paste from primary selection or forward to client
                        if scr.st.mouse_mode != 0 && !shift {
                            if pressed {
                                mouse_btn_held = 1;
                                mouse_press_c = c;
                                mouse_press_r = r;
                                mouse_last_px = -1;
                                mouse_last_py = -1;
                            } else if mouse_btn_held == 1 {
                                mouse_btn_held = -1;
                            }
                            send_mouse(mouse_out, scr, 1, ptr_x, ptr_y, sc, cfg.padding,
                                       ffi::font_cell_width(), ffi::font_cell_height(), title_h, mods, pressed);
                            if mouse_out.len > 0 { ffi::pty_write(mouse_out); }
                        } else if pressed {
                            ffi::wl_primary_request();
                        }
                    } else if btn == 273 { // Right click
                        if scr.st.mouse_mode != 0 && !shift {
                            if pressed {
                                mouse_btn_held = 2;
                                mouse_press_c = c;
                                mouse_press_r = r;
                                mouse_last_px = -1;
                                mouse_last_py = -1;
                            } else if mouse_btn_held == 2 {
                                mouse_btn_held = -1;
                            }
                            send_mouse(mouse_out, scr, 2, ptr_x, ptr_y, sc, cfg.padding,
                                       ffi::font_cell_width(), ffi::font_cell_height(), title_h, mods, pressed);
                            if mouse_out.len > 0 { ffi::pty_write(mouse_out); }
                        } else if pressed {
                            drag_right = true;
                            right_force_c = ctrl;
                            screen::extend_selection(scr, c, r, ctrl);
                        } else {
                            drag_right = false;
                            if scr.st.sel_active {
                                scr.st.sel_anchor_x0 = scr.st.sel_x0; scr.st.sel_anchor_id0 = scr.st.sel_id0;
                                scr.st.sel_anchor_x1 = scr.st.sel_x1; scr.st.sel_anchor_id1 = scr.st.sel_id1;
                                screen::extract_selection(scr, sel_out);
                                if sel_out.len > 0 {
                                    ffi::wl_primary_set(sel_out);
                                    ffi::wl_clipboard_set(sel_out);
                                }
                            }
                        }
                    }
                }
            } else if ev == ffi::EV_POINTER_AXIS {
                let delta = ffi::wl_ev_a();
                let mods  = ffi::wl_ev_b();
                let ctrl  = (mods & ffi::MOD_CTRL) != 0;
                let shift = (mods & ffi::MOD_SHIFT) != 0;
                let sc    = ffi::wl_scale();
                let is_csd = cfg.title_bar && (ffi::wl_is_csd() != 0);
                let title_h = if is_csd { cfg.title_bar_height * sc } else { 0 };

                if delta != 0 {
                    if ctrl {
                        adjust_font(scr, cfg, font_size, base_font_size, if delta < 0 { 1 } else { -1 });
                    } else if !drag_left && !drag_right && scr.st.mouse_mode != 0 && !shift {
                        let c, r = px_to_cell(ptr_x, ptr_y, sc, cfg.padding,
                                              ffi::font_cell_width(), ffi::font_cell_height(), scr.st.cols, scr.st.rows, title_h);
                        let mbtn: i32 = if delta < 0 { 64 } else { 65 };
                        send_mouse(mouse_out, scr, mbtn, ptr_x, ptr_y, sc, cfg.padding,
                                   ffi::font_cell_width(), ffi::font_cell_height(), title_h, mods, true);
                        if mouse_out.len > 0 { ffi::pty_write(mouse_out); }
                    } else if !drag_left && !drag_right && scr.st.alt_screen && scr.st.alt_scroll_mode && !shift {
                        mouse_out.clear();
                        let dir_b: u8 = if delta < 0 { 'A' } else { 'B' };
                        let mid_b: u8 = if scr.st.app_cursor { 'O' } else { '[' };
                        for _ in 0..3 {
                            mouse_out.push(0x1B);
                            mouse_out.push(mid_b);
                            mouse_out.push(dir_b);
                        }
                        if mouse_out.len > 0 { ffi::pty_write(mouse_out); }
                    } else {
                        screen::scroll_viewport(scr, if delta < 0 { 3 } else { -3 });
                        if drag_left {
                            update_drag_endpoint(scr, ptr_x, ptr_y, sc, cfg.padding, title_h, -1);
                        } else if drag_right {
                            let c, r = px_to_cell(ptr_x, ptr_y, sc, cfg.padding,
                                                  ffi::font_cell_width(), ffi::font_cell_height(), scr.st.cols, scr.st.rows, title_h);
                            screen::extend_selection(scr, c, r, right_force_c);
                        }
                        screen::mark_all_dirty(scr);
                    }
                }
            } else if ev == ffi::EV_TOUCH_DOWN {
                touch_active    = true;
                touch_selecting = false;
                touch_down_ns   = ffi::time_monotonic_ns();
                touch_start_x   = ffi::wl_ev_a();
                touch_start_y   = ffi::wl_ev_b();
                touch_last_y    = touch_start_y;
            } else if ev == ffi::EV_TOUCH_MOTION {
                if touch_active {
                    let tx = ffi::wl_ev_a();
                    let ty = ffi::wl_ev_b();
                    let sc = ffi::wl_scale();
                    let is_csd = cfg.title_bar && (ffi::wl_is_csd() != 0);
                    let title_h = if is_csd { cfg.title_bar_height * sc } else { 0 };
                    let held_ms = (ffi::time_monotonic_ns() - touch_down_ns) / 1000000;
                    if !touch_selecting && held_ms >= cfg.touch_long_press_ms {
                        touch_selecting = true;
                        let c0, r0 = px_to_cell(touch_start_x, touch_start_y, sc, cfg.padding,
                                                ffi::font_cell_width(), ffi::font_cell_height(), scr.st.cols, scr.st.rows, title_h);
                        let abs_r0 = screen::visible_row_to_abs(scr, r0);
                        screen::set_sel_abs(scr, screen::SEL_CHAR, c0, abs_r0, c0, abs_r0);
                    }
                    if touch_selecting {
                        let c1, r1 = px_to_cell(tx, ty, sc, cfg.padding,
                                                ffi::font_cell_width(), ffi::font_cell_height(), scr.st.cols, scr.st.rows, title_h);
                        let abs_r1 = screen::visible_row_to_abs(scr, r1);
                        screen::update_drag_abs(scr, c1, abs_r1);
                    } else {
                        let dy = ty - touch_last_y;
                        let ch = ffi::font_cell_height();
                        if ch > 0 && (dy >= ch || dy <= -ch) {
                            screen::scroll_viewport(scr, dy / ch);
                            touch_last_y = ty;
                        }
                    }
                }
            } else if ev == ffi::EV_TOUCH_UP {
                if touch_active {
                    let sc = ffi::wl_scale();
                    let is_csd = cfg.title_bar && (ffi::wl_is_csd() != 0);
                    let title_h = if is_csd { cfg.title_bar_height * sc } else { 0 };

                    if touch_selecting && scr.st.sel_active {
                        screen::extract_selection(scr, sel_out);
                        if sel_out.len > 0 { ffi::wl_primary_set(sel_out); }
                    } else if scr.st.mouse_mode != 0 {
                        // Tap emulates left click when client wants mouse events
                        send_mouse(mouse_out, scr, 0, touch_start_x, touch_start_y, sc, cfg.padding,
                                   ffi::font_cell_width(), ffi::font_cell_height(), title_h, 0, true);
                        if mouse_out.len > 0 { ffi::pty_write(mouse_out); }
                        send_mouse(mouse_out, scr, 0, touch_start_x, touch_start_y, sc, cfg.padding,
                                   ffi::font_cell_width(), ffi::font_cell_height(), title_h, 0, false);
                        if mouse_out.len > 0 { ffi::pty_write(mouse_out); }
                    }
                    touch_active = false;
                    touch_selecting = false;
                }
            }
        }

        if (ready & ffi::POLL_PTY) != 0 {
            var batch: i32 = 0;
            while batch < 256 {
                let n = ffi::pty_read(pty_buf);
                if n > 0 {
                    parser::feed_slice(par, scr, cfg.palette, pty_buf[..n]);
                    batch += 1;
                } else if n == 0 {
                    if ffi::cmdline_hold() == 0 {
                        running = false;
                    } else {
                        ffi::poll_detach_pty();
                    }
                    break;
                } else {
                    break;
                }
            }
            if scr.reply_buf.len > 0 {
                ffi::pty_write(scr.reply_buf);
                scr.reply_buf.clear();
            }
        }

        if (ready & (ffi::POLL_PTY_HUP | ffi::POLL_SIGNAL)) != 0 {
            if ffi::poll_terminated() != 0 {
                running = false;
            } else if ffi::pty_check_child() != 0 {
                if ffi::cmdline_hold() == 0 {
                    running = false;
                } else {
                    ffi::poll_detach_pty();
                }
            }
        }

        if scr.st.title_dirty {
            ffi::wl_set_title(scr.st.title);
        }

        if running {
            renderer::draw_frame(scr, cfg, mstate, focused, hover_btn, pressed_btn);
            scr.st.title_dirty = false;
        }
    }

    if cfg.remember_window_size && ffi::cmdline_has_custom_size() == 0 && ffi::wl_is_maximized() == 0 && ffi::wl_is_fullscreen() == 0 {
        ffi::state_save_geometry(scr.st.cols, scr.st.rows);
    }

    ffi::pty_close();
    ffi::poll_close();
    ffi::renderer_close();
    ffi::wl_close();
    ffi::font_close();
}
