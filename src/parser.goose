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
        1000, 1002, 1003 => { s.st.mouse_mode = if enable { mode } else { 0 }; },
        1006 => { s.st.mouse_sgr = enable; },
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
            while i < n {
                let b = data[i];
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
                    var k: i64 = 0;
                    if row_plain && default_style {
                        let chunk = data[i..(i + run)];
                        let row = s.cells[(cur_base + cx)..(cur_base + cx + run)];
                        let lim = if chunk.len < row.len { chunk.len } else { row.len };
                        var kk: i64 = 0;
                        while kk < lim {
                            let c = chunk[kk];
                            if c < 0x20 || c >= 0x7F { break; }
                            row[kk].w0 = 0x00200000 | (c as u32);
                            kk += 1;
                        }
                        if kk > 0 { last_ch = chunk[kk - 1] as u32; }
                        k = kk;
                    } else {
                        let chunk = data[i..(i + run)];
                        let row = s.cells[(cur_base + cx)..(cur_base + cx + run)];
                        let lim = if chunk.len < row.len { chunk.len } else { row.len };
                        while k < lim {
                            let c = chunk[k];
                            if c < 0x20 || c >= 0x7F { break; }
                            if has_wide && !row_plain {
                                let old_cell = row[k];
                                if screen::pc_flags(old_cell) != 0 || screen::pc_width(old_cell) == 2 {
                                    screen::clean_wide_boundary(s, cur_base, cx + (k as i32));
                                }
                            }
                            cell_pc.w0 = (cell_pc.w0 & 0xFFE00000) | (c as u32);
                            row[k] = cell_pc;
                            k += 1;
                        }
                        if k > 0 { last_ch = chunk[k - 1] as u32; }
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
                    continue;
                }
                break;
            }
            s.st.cx = cx;
            s.st.wrap_pending = wrap;
            p.last_char = last_ch;
            if i > start_i { continue; }
        }

        // Fast-path for simple SGR CSI sequences: ESC [ digits/;/: m
        if p.state == ST_GROUND && p.utf8_dec.expected == 0 && data[i] == 0x1B &&
           i + 1 < n && data[i + 1] == '[' {
            var j = i + 2;
            var cnt: i32 = 0;
            var cur: i32 = 0;
            var hp = false;
            var nsub = false;
            var ok = false;
            while j < n {
                let ch = data[j]; // bce:elide
                if ch >= '0' && ch <= '9' {
                    hp = true;
                    if cur < 100000 { cur = cur * 10 + (ch - '0') as i32; }
                    j += 1;
                } else if ch == ';' || ch == ':' {
                    if cnt < MAX_PARAMS {
                        p.params[cnt] = cur;
                        p.is_subparam[cnt] = nsub;
                        cnt += 1;
                    }
                    cur = 0;
                    hp = false;
                    nsub = (ch == ':');
                    j += 1;
                } else if ch == 'm' {
                    if hp && cnt < MAX_PARAMS {
                        p.params[cnt] = cur;
                        p.is_subparam[cnt] = nsub;
                        cnt += 1;
                    }
                    p.param_count = cnt;
                    p.cur_param = 0;
                    p.has_param = false;
                    p.next_is_sub = false;
                    p.private_prefix = 0;
                    p.intermediate = 0;
                    {

    if p.param_count == 0 {
        s.st.cur_fg = pal.fg; s.st.cur_bg = pal.bg; s.st.cur_attrs = 0;
        s.st.cur_ul_style = screen::UL_NONE; s.st.cur_ul_color = 0;
        return;
    }

    var sgi: i32 = 0;
    while sgi < p.param_count {
        let code = p.params[sgi];
        match code {
            0 => {
                s.st.cur_fg = pal.fg; s.st.cur_bg = pal.bg; s.st.cur_attrs = 0;
                s.st.cur_ul_style = screen::UL_NONE; s.st.cur_ul_color = 0;
            },
            1 => { s.st.cur_attrs = s.st.cur_attrs | screen::ATTR_BOLD; },
            2 => { s.st.cur_attrs = s.st.cur_attrs | screen::ATTR_DIM; },
            3 => { s.st.cur_attrs = s.st.cur_attrs | screen::ATTR_ITALIC; },
            4 => {
                if sgi + 1 < p.param_count && p.is_subparam[sgi + 1] && (p.params[sgi + 1] >= 0 && p.params[sgi + 1] <= 5) {
                    let sub = p.params[sgi + 1];
                    if sub == 0 {
                        s.st.cur_attrs = s.st.cur_attrs & ~screen::ATTR_UNDERLINE;
                        s.st.cur_ul_style = screen::UL_NONE;
                    } else {
                        s.st.cur_attrs = s.st.cur_attrs | screen::ATTR_UNDERLINE;
                        s.st.cur_ul_style = sub as! u8;
                    }
                    sgi += 1;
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
                if sgi + 2 < p.param_count && p.params[sgi + 1] == 5 {
                    s.st.cur_ul_color = colors::resolve_256(pal, p.params[sgi + 2]);
                    sgi += 2;
                } else if sgi + 4 < p.param_count && p.params[sgi + 1] == 2 {
                    if sgi + 5 < p.param_count && p.is_subparam[sgi + 1] && p.is_subparam[sgi + 2] {
                        s.st.cur_ul_color = colors::pack_rgb(p.params[sgi + 3] as u32, p.params[sgi + 4] as u32, p.params[sgi + 5] as u32);
                        sgi += 5;
                    } else {
                        s.st.cur_ul_color = colors::pack_rgb(p.params[sgi + 2] as u32, p.params[sgi + 3] as u32, p.params[sgi + 4] as u32);
                        sgi += 4;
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
                if sgi + 2 < p.param_count && p.params[sgi + 1] == 5 {
                    let rgb = colors::resolve_256(pal, p.params[sgi + 2]);
                    if is_fg { s.st.cur_fg = rgb; } else { s.st.cur_bg = rgb; }
                    sgi += 2;
                } else if sgi + 4 < p.param_count && p.params[sgi + 1] == 2 {
                    if sgi + 5 < p.param_count && p.is_subparam[sgi + 1] && p.is_subparam[sgi + 2] {
                        let rgb = colors::pack_rgb(p.params[sgi + 3] as u32, p.params[sgi + 4] as u32, p.params[sgi + 5] as u32);
                        if is_fg { s.st.cur_fg = rgb; } else { s.st.cur_bg = rgb; }
                        sgi += 5;
                    } else {
                        let rgb = colors::pack_rgb(p.params[sgi + 2] as u32, p.params[sgi + 3] as u32, p.params[sgi + 4] as u32);
                        if is_fg { s.st.cur_fg = rgb; } else { s.st.cur_bg = rgb; }
                        sgi += 4;
                    }
                }
            },
            _ => {},
        }
        sgi += 1;
    }

                    }
                    j += 1;
                    ok = true;
                    break;
                } else {
                    break;
                }
            }
            if ok {
                i = j;
                continue;
            }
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
