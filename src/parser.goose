// Goosy — VT100/VT220/ECMA-48 State-Machine Escape Sequence Parser
// Supports OSC 0/2 (title), OSC 7 (working directory), OSC 133;A (prompt marks),
// and disables OSC 52 clipboard writes by default.

namespace parser;

import src.colors;
import src.ffi;
import src.screen;
import src.utf8;

let ST_GROUND     = 0;
let ST_ESC        = 1;
let ST_ESC_INT    = 2;
let ST_CSI_ENTRY  = 3;
let ST_CSI_PARAM  = 4;
let ST_CSI_IGNORE = 5;
let ST_OSC_STRING = 6;
let ST_DCS_IGNORE = 7;
let ST_DCS_DATA   = 8;
let ST_APC_DATA   = 9;

let MAX_PARAMS = 16;
let MAX_OSC    = 4096;

root struct Parser {
    state: i32 = 0,
    utf8_dec: utf8::Decoder = utf8::Decoder { .. },
    params: i32[16] = [0; 16],
    is_subparam: bool[16] = [false; 16],
    param_count: i32 = 0,
    cur_param: i32 = 0,
    has_param: bool = false,
    next_is_sub: bool = false,
    private_prefix: u8 = 0,
    intermediate: u8 = 0,
    osc_esc_seen: bool = false,
    esc_seen: bool = false,
    osc_buf: u8[..4096] = [],
    dcs_buf: u8[>..] = [],
    apc_buf: u8[>..] = [],
    allow_osc52: bool = false,
    last_char: u32 = 0x20,
}

fn init(p: Parser&, allow_osc52: bool) {
    p.state = 0;
    p.param_count = 0;
    p.cur_param = 0;
    p.has_param = false;
    p.next_is_sub = false;
    p.private_prefix = 0;
    p.intermediate = 0;
    p.osc_esc_seen = false;
    p.esc_seen = false;
    p.osc_buf.clear();
    p.dcs_buf.clear();
    p.apc_buf.clear();
    p.allow_osc52 = allow_osc52;
    p.last_char = 0x20;
    for i in 0..MAX_PARAMS { p.params[i] = 0; p.is_subparam[i] = false; }
}

fn clear_csi(p: Parser&) {
    for i in 0..MAX_PARAMS { p.params[i] = 0; p.is_subparam[i] = false; }
    p.param_count = 0;
    p.cur_param = 0;
    p.has_param = false;
    p.next_is_sub = false;
    p.private_prefix = 0;
    p.intermediate = 0;
}

fn param_or(p: Parser&, idx: i32, def: i32) -> i32 {
    if idx < 0 || idx >= p.param_count { return def; }
    let v = p.params[idx];
    return if v == 0 { def } else { v };
}

fn apply_sgr(p: Parser&, s: screen::Screen&, pal: colors::Palette&) {
    if p.param_count == 0 {
        s.st.cur_fg = pal.fg; s.st.cur_bg = pal.bg; s.st.cur_attrs = 0;
        s.st.cur_ul_style = screen::UL_NONE; s.st.cur_ul_color = 0;
        return;
    }

    var i: i32 = 0;
    while i < p.param_count {
        let code = p.params[i];
        match code {
            0 => {
                s.st.cur_fg = pal.fg; s.st.cur_bg = pal.bg; s.st.cur_attrs = 0;
                s.st.cur_ul_style = screen::UL_NONE; s.st.cur_ul_color = 0;
            },
            1 => { s.st.cur_attrs = s.st.cur_attrs | screen::ATTR_BOLD; },
            2 => { s.st.cur_attrs = s.st.cur_attrs | screen::ATTR_DIM; },
            3 => { s.st.cur_attrs = s.st.cur_attrs | screen::ATTR_ITALIC; },
            4 => {
                if i + 1 < p.param_count && p.is_subparam[i + 1] && (p.params[i + 1] >= 0 && p.params[i + 1] <= 5) {
                    let sub = p.params[i + 1];
                    if sub == 0 {
                        s.st.cur_attrs = s.st.cur_attrs & ~screen::ATTR_UNDERLINE;
                        s.st.cur_ul_style = screen::UL_NONE;
                    } else {
                        s.st.cur_attrs = s.st.cur_attrs | screen::ATTR_UNDERLINE;
                        s.st.cur_ul_style = sub as! u8;
                    }
                    i += 1;
                } else {
                    s.st.cur_attrs = s.st.cur_attrs | screen::ATTR_UNDERLINE;
                    s.st.cur_ul_style = screen::UL_SINGLE;
                }
            },
            5, 6 => { s.st.cur_attrs = s.st.cur_attrs | screen::ATTR_BLINK; },
            7 => { s.st.cur_attrs = s.st.cur_attrs | screen::ATTR_INVERSE; },
            8 => { s.st.cur_attrs = s.st.cur_attrs | screen::ATTR_HIDDEN; },
            9 => { s.st.cur_attrs = s.st.cur_attrs | screen::ATTR_STRIKE; },
            22 => { s.st.cur_attrs = s.st.cur_attrs & ~(screen::ATTR_BOLD | screen::ATTR_DIM); },
            23 => { s.st.cur_attrs = s.st.cur_attrs & ~screen::ATTR_ITALIC; },
            24 => {
                s.st.cur_attrs = s.st.cur_attrs & ~screen::ATTR_UNDERLINE;
                s.st.cur_ul_style = screen::UL_NONE;
                s.st.cur_ul_color = 0;
            },
            25 => { s.st.cur_attrs = s.st.cur_attrs & ~screen::ATTR_BLINK; },
            27 => { s.st.cur_attrs = s.st.cur_attrs & ~screen::ATTR_INVERSE; },
            28 => { s.st.cur_attrs = s.st.cur_attrs & ~screen::ATTR_HIDDEN; },
            29 => { s.st.cur_attrs = s.st.cur_attrs & ~screen::ATTR_STRIKE; },
            30..38 => { s.st.cur_fg = pal.ansi[code - 30]; },
            39 => { s.st.cur_fg = pal.fg; },
            40..48 => { s.st.cur_bg = pal.ansi[code - 40]; },
            49 => { s.st.cur_bg = pal.bg; },
            58 => {
                if i + 2 < p.param_count && p.params[i + 1] == 5 {
                    s.st.cur_ul_color = colors::resolve_256(pal, p.params[i + 2]);
                    i += 2;
                } else if i + 4 < p.param_count && p.params[i + 1] == 2 {
                    if i + 5 < p.param_count && p.is_subparam[i + 1] && p.is_subparam[i + 2] {
                        s.st.cur_ul_color = colors::pack_rgb(p.params[i + 3] as u32, p.params[i + 4] as u32, p.params[i + 5] as u32);
                        i += 5;
                    } else {
                        s.st.cur_ul_color = colors::pack_rgb(p.params[i + 2] as u32, p.params[i + 3] as u32, p.params[i + 4] as u32);
                        i += 4;
                    }
                }
            },
            59 => {
                s.st.cur_ul_color = 0;
            },
            90..98 => { s.st.cur_fg = pal.ansi[code - 90 + 8]; },
            100..108 => { s.st.cur_bg = pal.ansi[code - 100 + 8]; },
            38, 48 => {
                let is_fg = (code == 38);
                if i + 2 < p.param_count && p.params[i + 1] == 5 {
                    let rgb = colors::resolve_256(pal, p.params[i + 2]);
                    if is_fg { s.st.cur_fg = rgb; } else { s.st.cur_bg = rgb; }
                    i += 2;
                } else if i + 4 < p.param_count && p.params[i + 1] == 2 {
                    if i + 5 < p.param_count && p.is_subparam[i + 1] && p.is_subparam[i + 2] {
                        let rgb = colors::pack_rgb(p.params[i + 3] as u32, p.params[i + 4] as u32, p.params[i + 5] as u32);
                        if is_fg { s.st.cur_fg = rgb; } else { s.st.cur_bg = rgb; }
                        i += 5;
                    } else {
                        let rgb = colors::pack_rgb(p.params[i + 2] as u32, p.params[i + 3] as u32, p.params[i + 4] as u32);
                        if is_fg { s.st.cur_fg = rgb; } else { s.st.cur_bg = rgb; }
                        i += 4;
                    }
                }
            },
            _ => {},
        }
        i += 1;
    }
}

inline fn parse_num(data: const u8[:], start: i64) -> i64, i32 {
    var j = start;
    var v: i32 = 0;
    var any = false;
    if j >= 0 {
        while j + 1 < data.len {
            let c0 = data[j];
            let d0 = c0 - '0';
            if d0 > 9 { break; }
            let c1 = data[j + 1];
            let d1 = c1 - '0';
            if d1 > 9 {
                if v < 100000 { v = v * 10 + d0; }
                any = true;
                j += 1;
                break;
            }
            if v < 100000 { v = v * 100 + (d0 as i32) * 10 + d1; }
            any = true;
            j += 2;
        }
        if j < data.len {
            let c2 = data[j];
            let d2 = c2 - '0';
            if d2 <= 9 {
                if v < 100000 { v = v * 10 + d2; }
                any = true;
                j += 1;
            }
        }
    }
    return j, if any { v } else { -1 };
}

inline fn apply_sgr1(s: screen::Screen&, pal: colors::Palette&, code: i32) {
    match code {
        0 => {
            s.st.cur_fg = pal.fg; s.st.cur_bg = pal.bg; s.st.cur_attrs = 0;
            s.st.cur_ul_style = screen::UL_NONE; s.st.cur_ul_color = 0;
        },
        1 => { s.st.cur_attrs = s.st.cur_attrs | screen::ATTR_BOLD; },
        2 => { s.st.cur_attrs = s.st.cur_attrs | screen::ATTR_DIM; },
        3 => { s.st.cur_attrs = s.st.cur_attrs | screen::ATTR_ITALIC; },
        4 => {
            s.st.cur_attrs = s.st.cur_attrs | screen::ATTR_UNDERLINE;
            s.st.cur_ul_style = screen::UL_SINGLE;
        },
        5, 6 => { s.st.cur_attrs = s.st.cur_attrs | screen::ATTR_BLINK; },
        7 => { s.st.cur_attrs = s.st.cur_attrs | screen::ATTR_INVERSE; },
        8 => { s.st.cur_attrs = s.st.cur_attrs | screen::ATTR_HIDDEN; },
        9 => { s.st.cur_attrs = s.st.cur_attrs | screen::ATTR_STRIKE; },
        22 => { s.st.cur_attrs = s.st.cur_attrs & ~(screen::ATTR_BOLD | screen::ATTR_DIM); },
        23 => { s.st.cur_attrs = s.st.cur_attrs & ~screen::ATTR_ITALIC; },
        24 => {
            s.st.cur_attrs = s.st.cur_attrs & ~screen::ATTR_UNDERLINE;
            s.st.cur_ul_style = screen::UL_NONE;
            s.st.cur_ul_color = 0;
        },
        25 => { s.st.cur_attrs = s.st.cur_attrs & ~screen::ATTR_BLINK; },
        27 => { s.st.cur_attrs = s.st.cur_attrs & ~screen::ATTR_INVERSE; },
        28 => { s.st.cur_attrs = s.st.cur_attrs & ~screen::ATTR_HIDDEN; },
        29 => { s.st.cur_attrs = s.st.cur_attrs & ~screen::ATTR_STRIKE; },
        30..38 => { s.st.cur_fg = pal.ansi[code - 30]; },
        39 => { s.st.cur_fg = pal.fg; },
        40..48 => { s.st.cur_bg = pal.ansi[code - 40]; },
        49 => { s.st.cur_bg = pal.bg; },
        59 => { s.st.cur_ul_color = 0; },
        90..98 => { s.st.cur_fg = pal.ansi[code - 90 + 8]; },
        100..108 => { s.st.cur_bg = pal.ansi[code - 100 + 8]; },
        _ => {},
    }
}

fn derive_mouse_mode(mask: u8) -> i32 {
    if (mask & 4) != 0 { return 1003; }
    if (mask & 2) != 0 { return 1002; }
    if (mask & 1) != 0 { return 1000; }
    return 0;
}

fn apply_dec_private_mode(s: screen::Screen&, mode: i32, enable: bool) {
    match mode {
        1 => { s.st.app_cursor = enable; },
        6 => { s.st.origin_mode = enable; screen::set_cursor(s, 0, if enable { s.st.scroll_top } else { 0 }); },
        7 => { s.st.autowrap = enable; if !enable { s.st.wrap_pending = false; } },
        25 => { s.st.cursor_visible = enable; screen::mark_row_dirty(s, s.st.cy); },
        47, 1047 => {
            if enable { screen::enter_alt_screen(s, false, false); }
            else { screen::leave_alt_screen(s, false); }
        },
        1049 => {
            if enable { screen::enter_alt_screen(s, true, true); }
            else { screen::leave_alt_screen(s, true); }
        },
        1000, 1002, 1003 => {
            // The three tracking modes are independent in xterm/Foot.  Apps
            // such as crossterm/ratatui enable all of them and may toggle one
            // off later; clearing mouse_mode on any DECRST drops the still
            // active modes and breaks dragging.
            let bit: u8 = if mode == 1000 { 1 } else if mode == 1002 { 2 } else { 4 };
            if enable { s.st.mouse_modes = s.st.mouse_modes | bit; }
            else { s.st.mouse_modes = s.st.mouse_modes & (~bit); }
            s.st.mouse_mode = derive_mouse_mode(s.st.mouse_modes);
        },
        1006 => { s.st.mouse_sgr = enable; },
        1016 => { s.st.mouse_pixels = enable; },
        1007 => { s.st.alt_scroll_mode = enable; },
        2004 => { s.st.bracketed_paste = enable; },
        _ => {},
    }
}

fn push_reply_int(out: u8[>..]&, v: i32) {
    var n = if v < 0 { 0 } else { v };
    var digits: u8[..12] = [];
    if n == 0 { out.push('0'); return; }
    while n > 0 {
        digits.push(('0' + (n % 10)) as! u8);
        n = n / 10;
    }
    var k: i64 = digits.len - 1;
    while k >= 0 { out.push(digits[k]); k -= 1; }
}

fn dispatch_csi(p: Parser&, s: screen::Screen&, pal: colors::Palette&, final_b: u8) {
    if p.has_param && p.param_count < MAX_PARAMS {
        p.params[p.param_count] = p.cur_param;
        p.is_subparam[p.param_count] = p.next_is_sub;
        p.param_count += 1;
    }

    if p.private_prefix == '?' {
        if final_b == 'h' || final_b == 'l' {
            let enable = (final_b == 'h');
            for i in 0..p.param_count { apply_dec_private_mode(s, p.params[i], enable); }
        } else if final_b == 'u' {
            s.reply_buf.append("\x1b[?");
            push_reply_int(s.reply_buf, s.st.kitty_keyboard_flags);
            s.reply_buf.push('u');
        } else if p.intermediate == '$' && final_b == 'p' {
            if p.param_count > 0 {
                s.reply_buf.append("\x1b[?");
                push_reply_int(s.reply_buf, p.params[0]);
                s.reply_buf.append(";0$y");
            }
        }
        return;
    }

    if p.private_prefix == '>' {
        if final_b == 'c' {
            s.reply_buf.append("\x1b[>0;10;0c");
            return;
        }
        if final_b == 'u' {
            let flags = param_or(p, 0, 0);
            screen::push_kitty_keyboard(s, flags);
            return;
        }
        return;
    }

    if p.private_prefix == '=' {
        if final_b == 'u' {
            let flags = param_or(p, 0, 0);
            let mode = if p.param_count >= 2 { p.params[1] } else { 1 };
            if mode == 1 {
                s.st.kitty_keyboard_flags = flags;
            } else if mode == 2 {
                s.st.kitty_keyboard_flags |= flags;
            } else if mode == 3 {
                s.st.kitty_keyboard_flags &= ~flags;
            }
            return;
        }
    }

    if p.private_prefix == '<' {
        if final_b == 'u' {
            let count = if p.param_count > 0 { p.params[0] } else { 1 };
            screen::pop_kitty_keyboard(s, count);
            return;
        }
    }

    if p.private_prefix != 0 {
        return;
    }

    if p.intermediate == '!' && final_b == 'p' {
        // DECSTR — Soft Terminal Reset
        s.st.kitty_keyboard_flags = 0;
        s.st.kitty_keyboard_stack.clear();
        s.st.mouse_mode = 0;
        s.st.mouse_sgr = false;
        s.st.mouse_pixels = false;
        s.st.mouse_modes = 0;
        s.st.cursor_style = 0;
        s.st.bracketed_paste = false;
        return;
    }

    if p.intermediate == ' ' && final_b == 'q' {
        let st = param_or(p, 0, 1);
        match st {
            0, 1, 2 => { s.st.cursor_style = 0; },
            3, 4 => { s.st.cursor_style = 1; },
            5, 6 => { s.st.cursor_style = 2; },
            _ => {},
        }
        screen::mark_row_dirty(s, s.st.cy);
        return;
    }

    if p.intermediate != 0 {
        return;
    }

    match final_b {
        'A' => { screen::set_cursor(s, s.st.cx, s.st.cy - param_or(p, 0, 1)); },
        'B', 'e' => { screen::set_cursor(s, s.st.cx, s.st.cy + param_or(p, 0, 1)); },
        'C', 'a' => { screen::set_cursor(s, s.st.cx + param_or(p, 0, 1), s.st.cy); },
        'D' => { screen::set_cursor(s, s.st.cx - param_or(p, 0, 1), s.st.cy); },
        'E' => { screen::set_cursor(s, 0, s.st.cy + param_or(p, 0, 1)); },
        'F' => { screen::set_cursor(s, 0, s.st.cy - param_or(p, 0, 1)); },
        'G', '`' => { screen::set_cursor(s, param_or(p, 0, 1) - 1, s.st.cy); },
        'd' => {
            let row = param_or(p, 0, 1) - 1;
            let y = if s.st.origin_mode { s.st.scroll_top + row } else { row };
            screen::set_cursor(s, s.st.cx, y);
        },
        'b' => {
            let rep_count = param_or(p, 0, 1);
            if p.last_char >= 0x20 {
                for _ in 0..rep_count { screen::put_codepoint(s, p.last_char); }
            }
        },
        'H', 'f' => {
            let row = param_or(p, 0, 1) - 1;
            let col = param_or(p, 1, 1) - 1;
            let y = if s.st.origin_mode { s.st.scroll_top + row } else { row };
            screen::set_cursor(s, col, y);
        },
        'J' => { screen::erase_display(s, if p.param_count > 0 { p.params[0] } else { 0 }); },
        'K' => { screen::erase_line(s, if p.param_count > 0 { p.params[0] } else { 0 }); },
        'L' => { screen::insert_lines(s, param_or(p, 0, 1)); },
        'M' => { screen::delete_lines(s, param_or(p, 0, 1)); },
        '@' => { screen::insert_chars(s, param_or(p, 0, 1)); },
        'P' => { screen::delete_chars(s, param_or(p, 0, 1)); },
        'X' => { screen::erase_chars(s, param_or(p, 0, 1)); },
        'S' => { screen::scroll_up(s, s.st.scroll_top, s.st.scroll_bottom, param_or(p, 0, 1)); },
        'T' => { screen::scroll_down(s, s.st.scroll_top, s.st.scroll_bottom, param_or(p, 0, 1)); },
        'm' => { apply_sgr(p, s, pal); },
        'r' => {
            let top = param_or(p, 0, 1) - 1;
            let bot = param_or(p, 1, s.st.rows) - 1;
            if top >= 0 && bot < s.st.rows && top < bot {
                screen::normalize_grid(s);
                s.st.scroll_top = top; s.st.scroll_bottom = bot;
                screen::set_cursor(s, 0, if s.st.origin_mode { top } else { 0 });
            }
        },
        's' => { screen::save_cursor(s); },
        'u' => { screen::restore_cursor(s); },
        'n' => {
            if p.param_count > 0 && p.params[0] == 6 {
                s.reply_buf.append("\x1b[");
                push_reply_int(s.reply_buf, s.st.cy + 1);
                s.reply_buf.push(';');
                push_reply_int(s.reply_buf, s.st.cx + 1);
                s.reply_buf.push('R');
            } else if p.param_count > 0 && p.params[0] == 5 {
                s.reply_buf.append("\x1b[0n");
            }
        },
        'c' => { if p.private_prefix == 0 { s.reply_buf.append("\x1b[?62;22c"); } },
        't' => {
            if p.param_count > 0 && p.params[0] == 14 {
                let cw = ffi::font_cell_width();
                let ch = ffi::font_cell_height();
                s.reply_buf.append("\x1b[4;");
                push_reply_int(s.reply_buf, s.st.rows * ch);
                s.reply_buf.push(';');
                push_reply_int(s.reply_buf, s.st.cols * cw);
                s.reply_buf.push('t');
            } else if p.param_count > 0 && p.params[0] == 18 {
                s.reply_buf.append("\x1b[8;");
                push_reply_int(s.reply_buf, s.st.rows);
                s.reply_buf.push(';');
                push_reply_int(s.reply_buf, s.st.cols);
                s.reply_buf.push('t');
            }
        },
        _ => {},
    }
}

fn hex_val(c: u8) -> i32 {
    if c >= '0' && c <= '9' { return (c - '0'); }
    if c >= 'a' && c <= 'f' { return (c - 'a' + 10); }
    if c >= 'A' && c <= 'F' { return (c - 'A' + 10); }
    return -1;
}

// Parse OSC 7 URI: "file://<hostname>/path/to/dir" -> decode %XX into s.st.cwd
fn parse_osc7_cwd(s: screen::Screen&, uri: const u8[:]) {
    if uri.len < 8 { return; }
    if uri[0] != 'f' || uri[1] != 'i' || uri[2] != 'l' || uri[3] != 'e' ||
       uri[4] != ':' || uri[5] != '/' || uri[6] != '/' {
        return;
    }
    // Find the '/' that begins the path after hostname
    var slash: i64 = 7;
    while slash < uri.len && uri[slash] != '/' { slash += 1; }
    if slash >= uri.len { return; }

    s.st.cwd.clear();
    var i = slash;
    while i < uri.len && s.st.cwd.len < 511 {
        if uri[i] == '%' && i + 2 < uri.len {
            let hi = hex_val(uri[i + 1]);
            let lo = hex_val(uri[i + 2]);
            if hi >= 0 && lo >= 0 {
                let dec = ((hi << 4) | lo) as! u8;
                if dec != 0 { s.st.cwd.push(dec); }
                i += 3;
                continue;
            }
        }
        s.st.cwd.push(uri[i]);
        i += 1;
    }
}

fn hex_nibble(v: u32) -> u8 {
    let nib = (v & 0xF) as u8;
    return if nib < 10 { '0' + nib } else { 'a' + (nib - 10) };
}

fn push_reply_hex2(out: u8[>..]&, v: u32) {
    let byte_val = v & 0xFF;
    let hi = hex_nibble(byte_val >> 4);
    let lo = hex_nibble(byte_val & 0xF);
    out.push(hi); out.push(lo); out.push(hi); out.push(lo);
}

fn dispatch_osc(p: Parser&, s: screen::Screen&) {
    if p.osc_buf.len < 2 { return; }
    var semi: i64 = -1;
    for i in 0..p.osc_buf.len {
        if p.osc_buf[i] == ';' { semi = i; break; }
    }
    if semi <= 0 { return; }

    var cmd: i32 = 0;
    for i in 0..semi {
        let c = p.osc_buf[i];
        if c < '0' || c > '9' { return; }
        cmd = cmd * 10 + (c - '0');
        if cmd > 10000 { return; }
    }

    let payload = p.osc_buf[(semi + 1)..];
    if cmd == 0 || cmd == 2 {
        s.st.title.clear();
        var dec = utf8::Decoder { .. };
        var enc: u8[>..] = [];
        for i in 0..payload.len {
            let cp, ready = utf8::feed(dec, payload[i]);
            if ready {
                if cp >= 0x20 && cp != 0x7F && !(cp >= 0x80 && cp < 0xA0) {
                    enc.clear();
                    utf8::encode_to(enc, cp);
                    if s.st.title.len + enc.len > 255 { break; }
                    for k in 0..enc.len { s.st.title.push(enc[k]); }
                }
            }
        }
        s.st.title_dirty = true;
    } else if cmd == 7 {
        parse_osc7_cwd(s, payload);
    } else if cmd == 8 {
        // OSC 8: Hyperlinks: \x1b]8;params;url\x1b\
        var semi2: i64 = -1;
        for i in 0..payload.len {
            if payload[i] == ';' { semi2 = i; break; }
        }
        if semi2 >= 0 {
            let url = payload[(semi2 + 1)..];
            if url.len == 0 {
                s.st.cur_link_id = 0;
            } else {
                s.st.cur_link_id = screen::add_hyperlink(s, url);
            }
        }
    } else if cmd == 10 {
        if payload.len >= 1 && payload[0] == '?' {
            s.reply_buf.append("\x1b]10;rgb:");
            push_reply_hex2(s.reply_buf, (s.st.default_fg >> 16) & 0xFF);
            s.reply_buf.push('/');
            push_reply_hex2(s.reply_buf, (s.st.default_fg >> 8) & 0xFF);
            s.reply_buf.push('/');
            push_reply_hex2(s.reply_buf, s.st.default_fg & 0xFF);
            s.reply_buf.append("\x1b\\");
        }
    } else if cmd == 11 {
        if payload.len >= 1 && payload[0] == '?' {
            s.reply_buf.append("\x1b]11;rgb:");
            push_reply_hex2(s.reply_buf, (s.st.default_bg >> 16) & 0xFF);
            s.reply_buf.push('/');
            push_reply_hex2(s.reply_buf, (s.st.default_bg >> 8) & 0xFF);
            s.reply_buf.push('/');
            push_reply_hex2(s.reply_buf, s.st.default_bg & 0xFF);
            s.reply_buf.append("\x1b\\");
        }
    } else if cmd == 133 {
        // Shell integration: OSC 133;A marks prompt start for Ctrl+Shift+Z/X
        if payload.len >= 1 && payload[0] == 'A' {
            screen::mark_prompt_row(s);
        }
    } else if cmd == 52 && !p.allow_osc52 {
        return;
    }
}

fn handle_c0(s: screen::Screen&, b: u8) {
    match b {
        0x07 => {},
        0x08 => { s.st.wrap_pending = false; if s.st.cx > 0 { s.st.cx -= 1; screen::mark_row_dirty(s, s.st.cy); } },
        0x09 => { screen::tab_forward(s); },
        0x0A, 0x0B, 0x0C => { screen::linefeed(s); },
        0x0D => { s.st.wrap_pending = false; s.st.cx = 0; screen::mark_row_dirty(s, s.st.cy); },
        _ => {},
    }
}

fn feed_byte(p: Parser&, s: screen::Screen&, pal: colors::Palette&, b: u8) {
    if b == 0x18 || b == 0x1A {
        p.state = ST_GROUND;
        utf8::reset(p.utf8_dec);
        return;
    }

    if p.state == ST_GROUND {
        if b == 0x1B { utf8::reset(p.utf8_dec); p.state = ST_ESC; return; }
        if b < 0x20 { handle_c0(s, b); return; }
        if b == 0x7F { return; }
        let cp, ready = utf8::feed(p.utf8_dec, b);
        if ready {
            if utf8::cell_width(cp) > 0 {
                p.last_char = cp;
            }
            screen::put_codepoint(s, cp);
        }
        return;
    }

    if p.state == ST_ESC {
        match b {
            '[' => { clear_csi(p); p.state = ST_CSI_ENTRY; },
            ']' => { p.osc_buf.clear(); p.osc_esc_seen = false; p.state = ST_OSC_STRING; },
            'P' => { p.dcs_buf.clear(); p.esc_seen = false; p.state = ST_DCS_DATA; },
            '_' => { p.apc_buf.clear(); p.esc_seen = false; p.state = ST_APC_DATA; },
            '^' => { p.state = ST_DCS_IGNORE; },
            '7' => { screen::save_cursor(s); p.state = ST_GROUND; },
            '8' => { screen::restore_cursor(s); p.state = ST_GROUND; },
            'D' => { screen::linefeed(s); p.state = ST_GROUND; },
            'E' => { s.st.cx = 0; screen::linefeed(s); p.state = ST_GROUND; },
            'M' => { screen::reverse_index(s); p.state = ST_GROUND; },
            'H' => { if s.st.cx < s.tab_stops.len { s.tab_stops[s.st.cx] = 1; } p.state = ST_GROUND; },
            'c' => { screen::init(s, s.st.cols, s.st.rows, pal.fg, pal.bg, s.st.sb_cap_lines, s.st.cursor_style); ffi::image_clear(); p.state = ST_GROUND; },
            '(', ')', '*', '+', '#', '%' => { p.state = ST_ESC_INT; },
            _ => { p.state = ST_GROUND; },
        }
        return;
    }

    if p.state == ST_ESC_INT {
        if b >= 0x30 && b <= 0x7E { p.state = ST_GROUND; }
        return;
    }

    if p.state == ST_CSI_ENTRY || p.state == ST_CSI_PARAM {
        if b < 0x20 { handle_c0(s, b); return; }
        if p.state == ST_CSI_ENTRY && (b == '?' || b == '>' || b == '=' || b == '<') {
            p.private_prefix = b; p.state = ST_CSI_PARAM; return;
        }
        if b >= '0' && b <= '9' {
            p.state = ST_CSI_PARAM; p.has_param = true;
            if p.cur_param < 100000 { p.cur_param = p.cur_param * 10 + (b - '0'); }
            return;
        }
        if b == ';' || b == ':' {
            p.state = ST_CSI_PARAM;
            if p.param_count < MAX_PARAMS {
                p.params[p.param_count] = p.cur_param;
                p.is_subparam[p.param_count] = p.next_is_sub;
                p.param_count += 1;
            }
            p.cur_param = 0;
            p.has_param = false;
            p.next_is_sub = (b == ':');
            return;
        }
        if b >= 0x20 && b <= 0x2F { p.intermediate = b; p.state = ST_CSI_PARAM; return; }
        if b >= 0x40 && b <= 0x7E { dispatch_csi(p, s, pal, b); p.state = ST_GROUND; return; }
        p.state = ST_CSI_IGNORE;
        return;
    }

    if p.state == ST_CSI_IGNORE {
        if b >= 0x40 && b <= 0x7E { p.state = ST_GROUND; }
        return;
    }

    if p.state == ST_OSC_STRING {
        if b == 0x07 { dispatch_osc(p, s); p.state = ST_GROUND; return; }
        if p.osc_esc_seen {
            p.osc_esc_seen = false;
            if b == '\\' { dispatch_osc(p, s); p.state = ST_GROUND; return; }
        }
        if b == 0x1B { p.osc_esc_seen = true; return; }
        if p.osc_buf.len < MAX_OSC - 1 { p.osc_buf.push(b); }
        return;
    }

    if p.state == ST_DCS_IGNORE {
        if b == 0x1B || b == 0x9C || b == 0x07 { p.state = ST_GROUND; }
        return;
    }

    if p.state == ST_DCS_DATA {
        if b == 0x07 {
            if p.dcs_buf.len > 0 && p.dcs_buf[0] == 'q' {
                let cw = ffi::font_cell_width();
                let ch = ffi::font_cell_height();
                let abs_r = if s.st.alt_screen { s.st.cy } else { s.st.sb_count + s.st.cy };
                let rows_cov = ffi::sixel_decode(p.dcs_buf, s.st.cx, abs_r, cw, ch);
                if rows_cov > 0 {
                    for _ in 0..rows_cov { screen::linefeed(s); }
                }
            } else if p.dcs_buf.len >= 2 && p.dcs_buf[0] == '+' && p.dcs_buf[1] == 'q' {
                s.reply_buf.append("\x1bP0+r\x1b\\");
            }
            p.state = ST_GROUND;
            return;
        }
        if p.esc_seen {
            p.esc_seen = false;
            if b == '\\' {
                if p.dcs_buf.len > 0 && p.dcs_buf[0] == 'q' {
                    let cw = ffi::font_cell_width();
                    let ch = ffi::font_cell_height();
                    let abs_r = if s.st.alt_screen { s.st.cy } else { s.st.sb_count + s.st.cy };
                    let rows_cov = ffi::sixel_decode(p.dcs_buf, s.st.cx, abs_r, cw, ch);
                    if rows_cov > 0 {
                        for _ in 0..rows_cov { screen::linefeed(s); }
                    }
                } else if p.dcs_buf.len >= 2 && p.dcs_buf[0] == '+' && p.dcs_buf[1] == 'q' {
                    s.reply_buf.append("\x1bP0+r\x1b\\");
                }
                p.state = ST_GROUND;
                return;
            }
        }
        if b == 0x1B { p.esc_seen = true; return; }
        if p.dcs_buf.len < 1048576 { p.dcs_buf.push(b); }
        return;
    }

    if p.state == ST_APC_DATA {
        if b == 0x07 {
            let cw = ffi::font_cell_width();
            let ch = ffi::font_cell_height();
            let abs_r = if s.st.alt_screen { s.st.cy } else { s.st.sb_count + s.st.cy };
            if p.apc_buf.len > 1 && p.apc_buf[0] == 'G' {
                let rows_cov = ffi::kitty_graphics(p.apc_buf[1..], s.st.cx, abs_r, cw, ch);
                if rows_cov > 0 {
                    for _ in 0..rows_cov { screen::linefeed(s); }
                }
            }
            p.state = ST_GROUND;
            return;
        }
        if p.esc_seen {
            p.esc_seen = false;
            if b == '\\' {
                let cw = ffi::font_cell_width();
                let ch = ffi::font_cell_height();
                let abs_r = if s.st.alt_screen { s.st.cy } else { s.st.sb_count + s.st.cy };
                if p.apc_buf.len > 1 && p.apc_buf[0] == 'G' {
                    let rows_cov = ffi::kitty_graphics(p.apc_buf[1..], s.st.cx, abs_r, cw, ch);
                    if rows_cov > 0 {
                        for _ in 0..rows_cov { screen::linefeed(s); }
                    }
                }
                p.state = ST_GROUND;
                return;
            }
        }
        if b == 0x1B { p.esc_seen = true; return; }
        if p.apc_buf.len < 1048576 { p.apc_buf.push(b); }
        return;
    }
}

fn feed_slice(p: Parser&, s: screen::Screen&, pal: colors::Palette&, data: const u8[:]) {
    var i: i64 = 0;
    let n = data.len;
    while i < n {
        // Fast-path: printable ASCII, CR and LF in the ground state.
        if p.state == ST_GROUND && p.utf8_dec.expected == 0 && !screen::sel_overlaps_live(s) {
            let start_i = i;
            let cols = s.st.cols;
            let autowrap = s.st.autowrap;
            let has_wide = s.st.has_wide_cells;
            var cell_tmpl = screen::Cell {
                cp: 0x20, combining: 0, fg: s.st.cur_fg, bg: s.st.cur_bg,
                attrs: s.st.cur_attrs, width: 1, flags: 0,
                ul_style: s.st.cur_ul_style, ul_color: s.st.cur_ul_color, link_id: s.st.cur_link_id,
            };
            var cell_pc = screen::pc_from_cell(cell_tmpl);
            var cx = s.st.cx;
            var wrap = s.st.wrap_pending;
            var last_ch = p.last_char;
            var cur_live = s.st.cy;
            var cur_pr = screen::phys_row(s, s.st.cy);
            var cur_base = (cur_pr as i64) * cols;
            var row_marked = false;
            var default_style = cell_tmpl.combining == 0 && cell_tmpl.width == 1 && cell_tmpl.flags == 0 &&
                cell_tmpl.attrs == 0 && cell_tmpl.ul_style == 0 && cell_tmpl.ul_color == 0 && cell_tmpl.link_id == 0 &&
                cell_tmpl.fg == s.st.default_fg && cell_tmpl.bg == s.st.default_bg;
            var row_plain = cur_pr >= 0 && cur_pr < s.plain_rows.len && s.plain_rows[cur_pr] != 0;
            var row_blank_r = cur_pr >= 0 && cur_pr < s.row_blank.len && s.row_blank[cur_pr] != 0;
            var tail_default = row_plain && !row_blank_r;
            var style_dirty = false;
            while i < n {
                let b = data[i];
                if b == 0x1B && i + 2 < n && data[i + 1] == '[' {
                    var sj = i + 2;
                    var sok = false;
                    var sfall = false;
                    let old_fg = s.st.cur_fg; let old_bg = s.st.cur_bg;
                    let old_attrs = s.st.cur_attrs; let old_ul_style = s.st.cur_ul_style;
                    let old_ul_color = s.st.cur_ul_color;
                    while sj < data.len {
                        let nj, scur = parse_num(data, sj);
                        if scur < 0 {
                            if sj >= data.len { sfall = true; break; }
                            let sep0 = data[sj]; // bce:elide
                            if sep0 == 'm' {
                                apply_sgr1(s, pal, 0);
                                sj += 1; sok = true; break;
                            }
                            if sep0 == ';' {
                                apply_sgr1(s, pal, 0);
                                sj += 1; continue;
                            }
                            sfall = true; break;
                        }
                        sj = nj;
                        if sj >= data.len { sfall = true; break; }
                        let sep = data[sj]; // bce:elide
                        if sep == 'm' {
                            apply_sgr1(s, pal, scur);
                            sj += 1; sok = true; break;
                        }
                        if sep == ':' {
                            if scur == 4 && sj + 1 < data.len {
                                let nj2, sub = parse_num(data, sj + 1);
                                if sub >= 0 && nj2 < data.len && data[nj2] == 'm' && sub <= 5 {
                                    if sub == 0 {
                                        s.st.cur_attrs = s.st.cur_attrs & ~screen::ATTR_UNDERLINE;
                                        s.st.cur_ul_style = screen::UL_NONE;
                                    } else {
                                        s.st.cur_attrs = s.st.cur_attrs | screen::ATTR_UNDERLINE;
                                        s.st.cur_ul_style = sub as! u8;
                                    }
                                    sj = nj2 + 1; sok = true; break;
                                }
                            }
                            sfall = true; break;
                        }
                        if sep != ';' { sfall = true; break; }
                        sj += 1;
                        if scur == 38 || scur == 48 || scur == 58 {
                            let nt, styp = parse_num(data, sj);
                            if styp < 0 { sfall = true; break; }
                            sj = nt;
                            if sj >= data.len || data[sj] != ';' { sfall = true; break; }
                            sj += 1;
                            if styp == 2 {
                                let nr, vr = parse_num(data, sj);
                                if vr < 0 || nr >= data.len || data[nr] != ';' { sfall = true; break; }
                                let ng, vg = parse_num(data, nr + 1);
                                if vg < 0 || ng >= data.len || data[ng] != ';' { sfall = true; break; }
                                let nb, vb = parse_num(data, ng + 1);
                                if vb < 0 || nb >= data.len { sfall = true; break; }
                                let rgb = colors::pack_rgb(vr as u32, vg as u32, vb as u32);
                                if scur == 38 { s.st.cur_fg = rgb; }
                                else if scur == 48 { s.st.cur_bg = rgb; }
                                else { s.st.cur_ul_color = rgb; }
                                sj = nb;
                                let after = data[sj]; // bce:elide
                                if after == ';' { sj += 1; continue; }
                                if after == 'm' { sj += 1; sok = true; break; }
                                sfall = true; break;
                            } else if styp == 5 {
                                let ni, idx = parse_num(data, sj);
                                if idx < 0 || ni >= data.len { sfall = true; break; }
                                let rgb = colors::resolve_256(pal, idx);
                                if scur == 38 { s.st.cur_fg = rgb; }
                                else if scur == 48 { s.st.cur_bg = rgb; }
                                else { s.st.cur_ul_color = rgb; }
                                sj = ni;
                                let after = data[sj]; // bce:elide
                                if after == ';' { sj += 1; continue; }
                                if after == 'm' { sj += 1; sok = true; break; }
                                sfall = true; break;
                            } else { sfall = true; break; }
                        }
                        apply_sgr1(s, pal, scur);
                    }
                    if sok {
                        p.param_count = 0; p.cur_param = 0; p.has_param = false;
                        p.next_is_sub = false; p.private_prefix = 0; p.intermediate = 0;
                        i = sj;
                        style_dirty = true;
                        continue;
                    }
                    if sfall {
                        s.st.cur_fg = old_fg; s.st.cur_bg = old_bg;
                        s.st.cur_attrs = old_attrs; s.st.cur_ul_style = old_ul_style;
                        s.st.cur_ul_color = old_ul_color;
                        break;
                    }
                }
                if b == 0x7F {
                    i += 1;
                    continue;
                }
                if b >= 0x80 {
                    var need: i64 = 0;
                    var cp: u32 = 0;
                    if (b & 0xE0) == 0xC0 {
                        if b < 0xC2 { break; }
                        need = 1; cp = (b & 0x1F) as u32;
                    } else if (b & 0xF0) == 0xE0 {
                        need = 2; cp = (b & 0x0F) as u32;
                    } else if (b & 0xF8) == 0xF0 {
                        if b >= 0xF5 { break; }
                        need = 3; cp = (b & 0x07) as u32;
                    } else {
                        break;
                    }
                    if i + need >= n { break; }
                    var k2: i64 = 1;
                    var valid = true;
                    while k2 <= need {
                        let cb = data[i + k2];
                        if (cb & 0xC0) != 0x80 { valid = false; break; }
                        cp = (cp << 6) | ((cb & 0x3F) as u32);
                        k2 += 1;
                    }
                    if !valid { break; }
                    if (need == 1 && cp < 0x80) || (need == 2 && cp < 0x800) ||
                       (need == 3 && cp < 0x10000) || cp > 0x10FFFF ||
                       (cp >= 0xD800 && cp <= 0xDFFF) {
                        break;
                    }
                    s.st.cx = cx;
                    s.st.wrap_pending = wrap;
                    let w = utf8::cell_width(cp);
                    if w > 0 {
                        last_ch = cp;
                        p.last_char = cp;
                    }
                    screen::put_codepoint(s, cp);
                    cx = s.st.cx;
                    wrap = s.st.wrap_pending;
                    cur_live = s.st.cy;
                    cur_pr = screen::phys_row(s, s.st.cy);
                    cur_base = (cur_pr as i64) * cols;
                    row_marked = false;
                    row_plain = cur_pr >= 0 && cur_pr < s.plain_rows.len && s.plain_rows[cur_pr] != 0;
                    row_blank_r = cur_pr >= 0 && cur_pr < s.row_blank.len && s.row_blank[cur_pr] != 0;
                    tail_default = row_plain && !row_blank_r;
                    i += need + 1;
                    continue;
                }
                if b >= 0x20 && b < 0x7F {
                    if wrap {
                        wrap = false;
                        if autowrap {
                            if cur_pr >= 0 && cur_pr < s.wrapped_rows.len { s.wrapped_rows[cur_pr] = 1; }
                            cx = 0;
                            screen::linefeed(s);
                            cur_live = s.st.cy;
                            cur_pr = screen::phys_row(s, s.st.cy);
                            cur_base = (cur_pr as i64) * cols;
                            row_marked = false;
                            row_plain = cur_pr >= 0 && cur_pr < s.plain_rows.len && s.plain_rows[cur_pr] != 0;
                            row_blank_r = cur_pr >= 0 && cur_pr < s.row_blank.len && s.row_blank[cur_pr] != 0;
                            tail_default = row_plain && !row_blank_r;
                        }
                    }
                    if !row_marked {
                        let vis_r = if s.st.alt_screen || s.st.view_offset == 0 { s.st.cy } else { s.st.cy + s.st.view_offset };
                        if vis_r >= 0 && vis_r < s.st.rows && vis_r < s.dirty_rows.len {
                            s.dirty_rows[vis_r] = 2;
                            s.st.sel_cache_valid = false;
                        }
                        row_marked = true;
                    }
                    var run = n - i;
                    let room = cols - cx;
                    if run > room { run = room; }
                    if style_dirty {
                        cell_tmpl.fg = s.st.cur_fg; cell_tmpl.bg = s.st.cur_bg;
                        cell_tmpl.attrs = s.st.cur_attrs;
                        cell_tmpl.ul_style = s.st.cur_ul_style; cell_tmpl.ul_color = s.st.cur_ul_color;
                        cell_tmpl.link_id = s.st.cur_link_id;
                        cell_pc = screen::pc_from_cell(cell_tmpl);
                        default_style = cell_tmpl.attrs == 0 && cell_tmpl.ul_style == 0 && cell_tmpl.ul_color == 0 && cell_tmpl.link_id == 0 &&
                            cell_tmpl.fg == s.st.default_fg && cell_tmpl.bg == s.st.default_bg;
                        style_dirty = false;
                    }
                    var k: i64 = 0;
                    if row_plain && default_style {
                        if row_blank_r && cx != 0 {
                            screen::materialize_row(s, cur_pr);
                            row_blank_r = false;
                            tail_default = true;
                        }
                        let chunk = data[i..(i + run)];
                        let row = s.cells[(cur_base + cx)..(cur_base + cx + run)];
                        var kk: i64 = 0;
                        let stale_plain = row_blank_r && cur_pr >= 0 && cur_pr < s.row_blank.len && s.row_blank[cur_pr] == 1;
                        if row_blank_r && !stale_plain {
                            let def_pc = screen::blank_pcell(s);
                            while kk < chunk.len && kk < row.len {
                                let c = chunk[kk];
                                if c < 0x20 || c >= 0x7F { break; }
                                var cc = def_pc;
                                cc.w0 = 0x00200000 | (c as u32);
                                row[kk] = cc;
                                kk += 1;
                            }
                        } else {
                            while kk < chunk.len && kk < row.len {
                                let c = chunk[kk];
                                if c < 0x20 || c >= 0x7F { break; }
                                row[kk].w0 = 0x00200000 | (c as u32);
                                kk += 1;
                            }
                        }
                        if kk > 0 {
                            if row_blank_r {
                                var su = if cur_pr < s.row_used.len { s.row_used[cur_pr] as i32 } else { 0 };
                                if su > cols { su = cols; }
                                if (kk as i32) < su {
                                    if stale_plain {
                                        var t = kk as i32;
                                        while t < su {
                                            s.cells[cur_base + (t as i64)].w0 = 0x00200020;
                                            t += 1;
                                        }
                                    } else {
                                        screen::cells_fill(s.cells[..], cur_base + kk, (su as i64) - kk, s.st.default_fg, s.st.default_bg);
                                    }
                                }
                                s.row_blank[cur_pr] = 0;
                                row_blank_r = false;
                                tail_default = true;
                                if cur_pr < s.row_used.len { s.row_used[cur_pr] = (cx + (kk as i32)) as u16; }
                            } else if cur_pr < s.row_used.len {
                                let newu = cx + (kk as i32);
                                if newu > (s.row_used[cur_pr] as i32) { s.row_used[cur_pr] = newu as u16; }
                            }
                            last_ch = chunk[kk - 1] as u32;
                        }
                        k = kk;
                    } else {
                        var was_blank = false;
                        let stale_plain = row_blank_r && cur_pr >= 0 && cur_pr < s.row_blank.len && s.row_blank[cur_pr] == 1;
                        if row_blank_r {
                            if cx != 0 {
                                screen::materialize_row(s, cur_pr);
                                row_blank_r = false;
                                tail_default = true;
                            } else {
                                was_blank = true;
                            }
                        }
                        let chunk = data[i..(i + run)];
                        let row = s.cells[(cur_base + cx)..(cur_base + cx + run)];
                        let w0_base = cell_pc.w0 & 0xFFE00000;
                        if default_style && (tail_default || stale_plain) {
                            while k < chunk.len && k < row.len {
                                let c = chunk[k];
                                if c < 0x20 || c >= 0x7F { break; }
                                row[k].w0 = 0x00200000 | (c as u32);
                                k += 1;
                            }
                        } else if has_wide && !row_plain {
                            while k < chunk.len && k < row.len {
                                let c = chunk[k];
                                if c < 0x20 || c >= 0x7F { break; }
                                let old_cell = row[k];
                                if screen::pc_flags(old_cell) != 0 || screen::pc_width(old_cell) == 2 {
                                    screen::clean_wide_boundary(s, cur_base, cx + (k as i32));
                                }
                                var cc = cell_pc;
                                cc.w0 = w0_base | (c as u32);
                                row[k] = cc;
                                k += 1;
                            }
                        } else {
                            while k < chunk.len && k < row.len {
                                let c = chunk[k];
                                if c < 0x20 || c >= 0x7F { break; }
                                var cc = cell_pc;
                                cc.w0 = w0_base | (c as u32);
                                row[k] = cc;
                                k += 1;
                            }
                        }
                        if k > 0 {
                            if was_blank {
                                var su = if cur_pr < s.row_used.len { s.row_used[cur_pr] as i32 } else { 0 };
                                if su > cols { su = cols; }
                                let endc = cx + (k as i32);
                                if endc < su {
                                    if stale_plain {
                                        var t = endc;
                                        while t < su {
                                            s.cells[cur_base + (t as i64)].w0 = 0x00200020;
                                            t += 1;
                                        }
                                    } else {
                                        screen::cells_fill(s.cells[..], cur_base + endc, (su - endc) as i64, s.st.default_fg, s.st.default_bg);
                                    }
                                }
                                s.row_blank[cur_pr] = 0;
                                row_blank_r = false;
                                tail_default = true;
                                if cur_pr < s.row_used.len { s.row_used[cur_pr] = endc as u16; }
                            } else if cur_pr < s.row_used.len {
                                let newu = cx + (k as i32);
                                if newu > (s.row_used[cur_pr] as i32) { s.row_used[cur_pr] = newu as u16; }
                            }
                            last_ch = chunk[k - 1] as u32;
                        }
                        if row_plain && k > 0 {
                            row_plain = false;
                            if cur_pr >= 0 && cur_pr < s.plain_rows.len { s.plain_rows[cur_pr] = 0; }
                        }
                    }
                    i += k;
                    cx += k as i32;
                    if cx >= cols {
                        cx = cols - 1;
                        if autowrap { wrap = true; }
                    }
                    continue;
                }
                if b == 0x0D {
                    cx = 0;
                    wrap = false;
                    i += 1;
                    continue;
                }
                if b == 0x0A {
                    screen::linefeed(s);
                    wrap = false;
                    i += 1;
                    cur_live = s.st.cy;
                    cur_pr = screen::phys_row(s, s.st.cy);
                    cur_base = (cur_pr as i64) * cols;
                    row_marked = false;
                    row_plain = cur_pr >= 0 && cur_pr < s.plain_rows.len && s.plain_rows[cur_pr] != 0;
                    row_blank_r = cur_pr >= 0 && cur_pr < s.row_blank.len && s.row_blank[cur_pr] != 0;
                    tail_default = row_plain && !row_blank_r;
                    continue;
                }
                break;
            }
            s.st.cx = cx;
            s.st.wrap_pending = wrap;
            p.last_char = last_ch;
            if i > start_i { continue; }
        }

        // Fast-path for CRLF (\r\n) and LF (\n) in ST_GROUND
        if p.state == ST_GROUND && p.utf8_dec.expected == 0 {
            let b0 = data[i]; // bce:elide
            if b0 == 0x0D {
                if i + 1 < n && data[i + 1] == 0x0A {
                    s.st.wrap_pending = false;
                    s.st.cx = 0;
                    screen::linefeed(s);
                    i += 2;
                    continue;
                } else {
                    s.st.wrap_pending = false;
                    s.st.cx = 0;
                    screen::mark_live_row_dirty(s, s.st.cy);
                    i += 1;
                    continue;
                }
            } else if b0 == 0x0A {
                s.st.wrap_pending = false;
                screen::linefeed(s);
                i += 1;
                continue;
            }
        }

        feed_byte(p, s, pal, data[i]); // bce:elide
        i += 1;
    }
}
