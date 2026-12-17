// Goosy — Pure Goose Terminal Engine Unit Test Suite
// Covers UTF-8, SGR, scrollback, alt screen, OSC 7/133/52, Search/URL/Unicode modes,
// multi-click/block/quote/extend selection, Foot-compatible shortcuts, and goosy.ini parsing.

import src.colors;
import src.config;
import src.ffi;
import src.font;
import src.input;
import src.modes;
import src.parser;
import src.render;
import src.renderer;
import src.screen;
import src.sys;
import src.utf8;
import src.wayland;

fn test_utf8_decoding() {
    var d = utf8::Decoder { .. };
    let cp1, ok1 = utf8::feed(d, 'A');
    assert(ok1 && cp1 == 0x41);

    let _, r0 = utf8::feed(d, 0xC3);
    assert(!r0);
    let cp2, ok2 = utf8::feed(d, 0xA9);
    assert(ok2 && cp2 == 0x00E9);

    let _, _ = utf8::feed(d, 0xE4);
    let _, _ = utf8::feed(d, 0xB8);
    let cp3, ok3 = utf8::feed(d, 0xAD);
    assert(ok3 && cp3 == 0x4E2D && utf8::cell_width(cp3) == 2);

    assert(utf8::cell_width(0x0301) == 0 && utf8::is_combining(0x0301));
    let bad1, bok1 = utf8::feed(d, 0xC0);
    assert(bok1 && bad1 == utf8::REPLACEMENT_CHAR);
}

fn test_osc7_and_osc133_prompt_jumps() {
    var pal = colors::default_palette();
    var scr = screen::Screen { .. };
    screen::init(scr, 40, 4, pal.fg, pal.bg, 20, 0);
    var par = parser::Parser { .. };

    // OSC 7 CWD with percent-encoding
    parser::feed_slice(par, scr, pal, "\x1b]7;file://artix/home/user/my%20dir\x07");
    assert(scr.st.cwd.len == 17);

    // Emit prompts via OSC 133;A and push into scrollback
    parser::feed_slice(par, scr, pal, "\x1b]133;A\x07$ first\r\nout1\r\nout2\r\nout3\r\n\x1b]133;A\x07$ second\r\nout4\r\nout5");
    assert(screen::jump_prev_prompt(scr));
    assert(scr.st.view_offset > 0);
    assert(screen::jump_next_prompt(scr));
}

fn test_search_url_and_unicode_modes() {
    var pal = colors::default_palette();
    var scr = screen::Screen { .. };
    screen::init(scr, 50, 5, pal.fg, pal.bg, 20, 0);
    var par = parser::Parser { .. };
    var ms  = modes::new_state();

    parser::feed_slice(par, scr, pal, "visit https://aardappel.github.io/goose/ now\r\nhello world foo_bar");

    // URL mode detection & 't' toggle
    modes::enter_url_mode(ms, scr, "sadf");
    assert(ms.kind == modes::MODE_URL && ms.url_count == 1);
    assert(ms.urls[0].label[0] == 's');
    let hit = modes::url_feed_char(ms, 's');
    assert(hit == 0);

    // Scrollback search + Ctrl+W word extension
    modes::enter_search(ms, scr);
    modes::search_append_text(ms, scr, "hel");
    assert(ms.search_found && ms.search_col == 0);
    modes::search_extend_word(ms, scr, false);
    assert(ms.search_query.len == 5); // "hello"
    modes::cancel_search(ms, scr);
    assert(ms.kind == modes::MODE_NORMAL);

    // Unicode input mode: U+03BB ('λ')
    modes::enter_unicode_mode(ms, scr);
    ms.uni_hex.push('0'); ms.uni_hex.push('3'); ms.uni_hex.push('b'); ms.uni_hex.push('b');
    var uout: u8[>..] = [];
    assert(modes::unicode_commit(ms, uout) && uout.len == 2 && uout[0] == 0xCE && uout[1] == 0xBB);
}

fn test_mouse_selection_modes() {
    var pal = colors::default_palette();
    var scr = screen::Screen { .. };
    screen::init(scr, 40, 6, pal.fg, pal.bg, 10, 0);
    var par = parser::Parser { .. };
    parser::feed_slice(par, scr, pal, "say \"hello world\" today\r\n123456");

    // Double-click word selection
    screen::select_word(scr, 6, 0, false);
    var out: u8[>..] = [];
    screen::extract_selection(scr, out);
    assert(out.len == 5); // "hello"

    // Triple-click quote selection
    screen::select_quote_or_line(scr, 6, 0);
    screen::extract_selection(scr, out);
    assert(out.len == 11); // "hello world"

    // Quad-click full line
    screen::select_line(scr, 1);
    screen::extract_selection(scr, out);
    assert(out.len == 6); // "123456"

    // Block selection
    screen::set_sel_abs(scr, screen::SEL_BLOCK, 0, 0, 2, 1);
    assert(screen::is_selected(scr, 1, 1));
    assert(!screen::is_selected(scr, 3, 0));

    // Single line left-to-right selection from (5, 2) to (15, 2)
    screen::set_sel_abs(scr, screen::SEL_CHAR, 5, 2, 15, 2);
    assert(screen::is_selected(scr, 5, 2));
    assert(screen::is_selected(scr, 10, 2));
    assert(screen::is_selected(scr, 15, 2));
    assert(!screen::is_selected(scr, 4, 2));
    assert(!screen::is_selected(scr, 16, 2));
    assert(!screen::is_selected(scr, 10, 1));

    // Single line right-to-left selection from (15, 2) to (5, 2)
    screen::set_sel_abs(scr, screen::SEL_CHAR, 15, 2, 5, 2);
    assert(screen::is_selected(scr, 10, 2));
    assert(screen::is_selected(scr, 5, 2));
    assert(screen::is_selected(scr, 15, 2));
    assert(!screen::is_selected(scr, 4, 2));
    assert(!screen::is_selected(scr, 16, 2));

    // Multi-line top-to-bottom selection from (10, 2) to (5, 4)
    screen::set_sel_abs(scr, screen::SEL_CHAR, 10, 2, 5, 4);
    assert(!screen::is_selected(scr, 9, 2));
    assert(screen::is_selected(scr, 10, 2));
    assert(screen::is_selected(scr, 39, 2));
    assert(screen::is_selected(scr, 0, 3));
    assert(screen::is_selected(scr, 39, 3));
    assert(screen::is_selected(scr, 5, 4));
    assert(!screen::is_selected(scr, 6, 4));

    // Multi-line bottom-to-top selection from (5, 4) to (10, 2)
    screen::set_sel_abs(scr, screen::SEL_CHAR, 5, 4, 10, 2);
    assert(!screen::is_selected(scr, 9, 2));
    assert(screen::is_selected(scr, 10, 2));
    assert(screen::is_selected(scr, 39, 2));
    assert(screen::is_selected(scr, 0, 3));
    assert(screen::is_selected(scr, 5, 4));
    assert(!screen::is_selected(scr, 6, 4));

    // Selection must never alter viewport scroll offset
    assert(scr.st.view_offset == 0);
}

fn test_shortcuts_and_goosy_ini() {
    assert(input::check_shortcut('C', ffi::MOD_CTRL | ffi::MOD_SHIFT) == input::ACT_COPY);
    assert(input::check_shortcut(input::XKB_XF86Copy, 0) == input::ACT_COPY);
    assert(input::check_shortcut(input::XKB_XF86Paste, 0) == input::ACT_PASTE_CLIP);
    assert(input::check_shortcut(input::XKB_Insert, ffi::MOD_SHIFT) == input::ACT_PASTE_PRIMARY);
    assert(input::check_shortcut('R', ffi::MOD_CTRL | ffi::MOD_SHIFT) == input::ACT_SEARCH_START);
    assert(input::check_shortcut('=', ffi::MOD_CTRL) == input::ACT_FONT_INC);
    assert(input::check_shortcut('+', ffi::MOD_CTRL) == input::ACT_FONT_INC);
    assert(input::check_shortcut('-', ffi::MOD_CTRL) == input::ACT_FONT_DEC);
    assert(input::check_shortcut('0', ffi::MOD_CTRL) == input::ACT_FONT_RST);
    assert(input::check_shortcut('N', ffi::MOD_CTRL | ffi::MOD_SHIFT) == input::ACT_SPAWN_TERM);
    assert(input::check_shortcut('O', ffi::MOD_CTRL | ffi::MOD_SHIFT) == input::ACT_URL_MODE);
    assert(input::check_shortcut('U', ffi::MOD_CTRL | ffi::MOD_SHIFT) == input::ACT_UNICODE_MODE);
    assert(input::check_shortcut('Z', ffi::MOD_CTRL | ffi::MOD_SHIFT) == input::ACT_PROMPT_PREV);
    assert(input::check_shortcut('X', ffi::MOD_CTRL | ffi::MOD_SHIFT) == input::ACT_PROMPT_NEXT);

    var cfg = config::default_config();
    config::parse_text(cfg, "[touch]\nlong-press-delay = 550\n[url]\nlabel-letters = asdf\n[colors]\nbackground = #1a1b26\nforeground = #c0caf5 # inline comment\nregular0 = #15161e\n");
    assert(cfg.touch_long_press_ms == 550);
    assert(cfg.url_label_letters.len == 4);
    assert(cfg.palette.bg == 0x1a1b26);
    assert(cfg.palette.fg == 0xc0caf5);
    assert(cfg.palette.ansi[0] == 0x15161e);
}

fn test_fastfetch_alignment_and_box_drawing() {
    var pal = colors::default_palette();
    var scr = screen::Screen { .. };
    screen::init(scr, 120, 30, pal.fg, pal.bg, 100, 0);
    var par = parser::Parser { .. };

    // Fastfetch line with Artix logo on left (col 0..43) and sysinfo on right (col 44..),
    // testing ITU colon truecolor syntax, bold SGR, and box-drawing horizontal lines (U+2500).
    let sample = "                    '                       \x1b[38:2::0;150;255mArtix Linux\x1b[0m\r\n                   'o'                      \x1b[1mSYSTEM\x1b[0m ────────────────────────────────────────────────────────\r\n";
    parser::feed_slice(par, scr, pal, sample);

    // Row 0 checks:
    let c_quote = screen::visible_cell(scr, 20, 0);
    assert(c_quote.cp == '\'');
    let c_a = screen::visible_cell(scr, 44, 0);
    assert(c_a.cp == 'A');
    assert(c_a.fg == 0x0096FF); // 0, 150, 255 RGB

    // Row 1 checks:
    let c_o = screen::visible_cell(scr, 20, 1);
    assert(c_o.cp == 'o');
    let c_sys = screen::visible_cell(scr, 44, 1);
    assert(c_sys.cp == 'S');
    let c_dash = screen::visible_cell(scr, 51, 1);
    assert(c_dash.cp == 0x2500);

    // Row 2 should be empty (no unwanted wrapping occurred)
    let c_r2 = screen::visible_cell(scr, 0, 2);
    assert(c_r2.cp == 0 || c_r2.cp == 0x20);
}

fn test_underlines_hyperlinks_and_reflow() {
    var pal = colors::default_palette();
    var scr = screen::Screen { .. };
    screen::init(scr, 30, 4, pal.fg, pal.bg, 20, 0);
    var par = parser::Parser { .. };

    // Test Underline styles: curly (4:3), double (4:2), dotted (4:4), dashed (4:5)
    // and custom underline truecolor (58;2;255;0;128)
    parser::feed_slice(par, scr, pal, "\x1b[4:3m\x1b[58;2;255;0;128mCurly\x1b[59m\x1b[24m\r\n");
    let c0 = screen::visible_cell(scr, 0, 0);
    assert(c0.ul_style == screen::UL_CURLY);
    assert(c0.ul_color == 0xFF0080);

    // Test OSC 8 hyperlinks
    parser::feed_slice(par, scr, pal, "\x1b]8;;https://artixlinux.org\x1b\\Link\x1b]8;;\x1b\\\r\n");
    let c_link = screen::visible_cell(scr, 0, 1);
    assert(c_link.link_id > 0);
    var link_out: u8[>..] = [];
    assert(screen::get_hyperlink(scr, c_link.link_id, link_out));
    assert(link_out.len == 22);

    // Test Scrollback Reflow: narrow to wide and wide to narrow
    var reflow_scr = screen::Screen { .. };
    screen::init(reflow_scr, 10, 4, pal.fg, pal.bg, 20, 0);
    var reflow_par = parser::Parser { .. };
    // "1234567890abcdef" on 10-col screen soft-wraps "abcdef" to row 1
    parser::feed_slice(reflow_par, reflow_scr, pal, "1234567890abcdef\r\n");
    assert(screen::visible_cell(reflow_scr, 0, 1).cp == 'a');
    assert(reflow_scr.wrapped_rows[0] == 1);

    // Now resize wider to 20 cols: logical line should unwrap and fit on row 0
    screen::resize(reflow_scr, 20, 4);
    assert(screen::visible_cell(reflow_scr, 10, 0).cp == 'a');
    assert(reflow_scr.wrapped_rows[0] == 0);
}

fn test_agy_escape_sequences_and_state() {
    var pal = colors::default_palette();
    var scr = screen::Screen { .. };
    screen::init(scr, 80, 24, pal.fg, pal.bg, 20, 0);
    var par = parser::Parser { .. };

    // 1. CSI > 4;2m (modifyOtherKeys) must NOT trigger underline
    parser::feed_slice(par, scr, pal, "\x1b[>4;2mHello\x1b[m");
    let c0 = screen::visible_cell(scr, 0, 0);
    assert((c0.attrs & screen::ATTR_UNDERLINE) == 0);
    assert(c0.ul_style == screen::UL_NONE);

    // 2. CSI > 5 u and CSI ? u must NOT jump cursor
    scr.st.saved_cx = 50; scr.st.saved_cy = 20;
    scr.st.cx = 5; scr.st.cy = 2;
    parser::feed_slice(par, scr, pal, "\x1b[>5u\x1b[?u");
    assert(scr.st.cx == 5 && scr.st.cy == 2); // Not jumped to 50, 20

    // 3. OSC 11 background query reply
    scr.reply_buf.clear();
    parser::feed_slice(par, scr, pal, "\x1b]11;?\x07");
    assert(scr.reply_buf.len > 0);

    // 4. Window size report CSI 14 t
    scr.reply_buf.clear();
    parser::feed_slice(par, scr, pal, "\x1b[14t");
    assert(scr.reply_buf.len > 0);

    // 5. Persistent geometry save & load
    ffi::state_save_geometry(115, 38);
    assert(ffi::state_load_cols() == 115);
    assert(ffi::state_load_rows() == 38);

    // 5b. CLI argument inspection helpers
    let _ = ffi::cmdline_cols();
    let _ = ffi::cmdline_rows();
    let _ = ffi::cmdline_has_custom_size();
    let _ = ffi::cmdline_hold();

    // 6. Compound SGR with 38;2;...;48;2;... (such as agy banner)
    parser::feed_slice(par, scr, pal, "\x1b[38;2;242;146;46;48;2;246;145;46mX\x1b[m");
    let c_comp = screen::visible_cell(scr, 5, 2);
    assert(c_comp.fg == 0xF2922E);
    assert(c_comp.bg == 0xF6912E);
}

fn test_rendering_glitches_and_unicode_width() {
    var pal = colors::default_palette();
    var scr = screen::Screen { .. };
    screen::init(scr, 80, 24, pal.fg, pal.bg, 20, 0);
    var par = parser::Parser { .. };

    // 1. Emoji / Symbol cell widths matching agy / Bubble Tea
    assert(utf8::cell_width(0x2728) == 2); // ✨
    assert(utf8::cell_width(0x26A1) == 2); // ⚡
    assert(utf8::cell_width(0x23F3) == 2); // ⏳
    assert(utf8::cell_width(0x2705) == 2); // ✅
    assert(utf8::cell_width(0x274C) == 2); // ❌
    assert(utf8::cell_width(0x2B50) == 2); // ⭐

    // 2. Cursor save/restore (ESC 7 / ESC 8) preserves SGR attributes and colors
    scr.st.cur_fg = 0x112233;
    scr.st.cur_bg = 0x445566;
    scr.st.cur_attrs = screen::ATTR_BOLD;
    parser::feed_slice(par, scr, pal, "\x1b7\x1b[38;2;255;0;0;48;2;0;255;0;1mTest\x1b8");
    assert(scr.st.cur_fg == 0x112233);
    assert(scr.st.cur_bg == 0x445566);
    assert(scr.st.cur_attrs == screen::ATTR_BOLD);

    // 3. Wide character boundary integrity
    // Writing 2-column emoji ✨ takes col 0 and 1
    parser::feed_slice(par, scr, pal, "\x1b[1;1H\xE2\x9C\xA8AB");
    assert(screen::visible_cell(scr, 0, 0).width == 2);
    assert(screen::visible_cell(scr, 1, 0).flags == screen::CELL_WIDE_CONT);
    assert(screen::visible_cell(scr, 2, 0).cp == 'A');
    assert(screen::visible_cell(scr, 3, 0).cp == 'B');

    // Overwriting col 0 with 1-width 'X' must clear continuation cell at col 1
    parser::feed_slice(par, scr, pal, "\x1b[1;1HX");
    let c0 = screen::visible_cell(scr, 0, 0);
    let c1 = screen::visible_cell(scr, 1, 0);
    assert(c0.cp == 'X' && c0.width == 1 && c0.flags == 0);
    assert(c1.cp == ' ' && c1.flags == 0);

    // Overwriting continuation cell (col 1) must clear left half at col 0
    parser::feed_slice(par, scr, pal, "\x1b[1;1H\xE2\x9C\xA8");
    parser::feed_slice(par, scr, pal, "\x1b[1;2HY");
    let c0_b = screen::visible_cell(scr, 0, 0);
    let c1_b = screen::visible_cell(scr, 1, 0);
    assert(c0_b.cp == ' ' && c0_b.width == 1);
    assert(c1_b.cp == 'Y' && c1_b.width == 1);

    // 4. Origin mode (DECOM) positioning and clamping
    parser::feed_slice(par, scr, pal, "\x1b[5;15r\x1b[?6h\x1b[1;1H");
    assert(scr.st.cy == 4); // Line 1 in origin mode maps to row 4 (0-based)
    screen::clamp_cursor(scr);
    assert(scr.st.cy == 4);

    // 5. ECMA-48 Repeat character (REP: CSI b)
    parser::feed_slice(par, scr, pal, "\x1b[?6l\x1b[1;24r\x1b[2;1HZ\x1b[4b");
    for col in 0..5 {
        let cz = screen::visible_cell(scr, col as i32, 1);
        assert(cz.cp == 'Z');
    }
    assert(scr.st.cx == 5);

    // 6. ECMA-48 HPR (CSI a) and VPR (CSI e)
    parser::feed_slice(par, scr, pal, "\x1b[1;1H\x1b[3a");
    assert(scr.st.cx == 3 && scr.st.cy == 0);
    parser::feed_slice(par, scr, pal, "\x1b[2e");
    assert(scr.st.cx == 3 && scr.st.cy == 2);

    // 7. ECMA-48 VPA (CSI d) respecting origin mode
    parser::feed_slice(par, scr, pal, "\x1b[?6l\x1b[10d");
    assert(scr.st.cy == 9);
    parser::feed_slice(par, scr, pal, "\x1b[5;15r\x1b[?6h\x1b[3d");
    assert(scr.st.cy == 6);
    parser::feed_slice(par, scr, pal, "\x1b[?6l\x1b[1;24r");
}

fn test_crlf_paste_and_resize_preservation() {
    var out: u8[>..] = [];
    input::format_paste(out, "hello\r\nworld\nfoo\rbar", false);
    // Should be "hello\rworld\rfoo\rbar" with no double \r\r (len = 19)
    assert(out.len == 19);
    assert(out[5] == '\r' && out[6] == 'w');
    assert(out[11] == '\r' && out[12] == 'f');
    assert(out[15] == '\r' && out[16] == 'b');

    var pal = colors::default_palette();
    var scr = screen::Screen { .. };
    screen::init(scr, 40, 4, pal.fg, pal.bg, 10, 0);
    scr.st.cy = 1;
    screen::mark_prompt_row(scr);
    assert(scr.prompt_rows[1] == 1);

    // Height-only resize: row 1 prompt mark must be preserved
    screen::resize(scr, 40, 8);
    assert(scr.prompt_rows.len == 8);
    assert(scr.prompt_rows[1] == 1);
}

fn test_kitty_keyboard_protocol() {
    var pal = colors::default_palette();
    var scr = screen::Screen { .. };
    screen::init(scr, 40, 4, pal.fg, pal.bg, 10, 0);
    var par = parser::Parser { .. };

    // Query flags: initial 0
    scr.reply_buf.clear();
    parser::feed_slice(par, scr, pal, "\x1b[?u");
    assert(scr.reply_buf.len == 5); // "\x1b[?0u"
    assert(scr.reply_buf[0] == 0x1B && scr.reply_buf[1] == '[' && scr.reply_buf[2] == '?' && scr.reply_buf[3] == '0' && scr.reply_buf[4] == 'u');

    // Set flags to 3
    parser::feed_slice(par, scr, pal, "\x1b[=3u");
    assert(scr.st.kitty_keyboard_flags == 3);

    // Query flags again: now 3
    scr.reply_buf.clear();
    parser::feed_slice(par, scr, pal, "\x1b[?u");
    assert(scr.reply_buf.len == 5);
    assert(scr.reply_buf[3] == '3');

    // Test key translation in standard mode (flags == 0)
    var key_out: u8[>..] = [];
    input::translate_key(key_out, input::XKB_Return, 0, [], false, 0);
    assert(key_out.len == 1 && key_out[0] == 0x0D);
    input::translate_key(key_out, input::XKB_KP_Enter, 0, [], false, 0);
    assert(key_out.len == 1 && key_out[0] == 0x0D);
    input::translate_key(key_out, input::XKB_Up, 0, [], false, 0);
    assert(key_out.len == 3 && key_out[0] == 0x1B && key_out[1] == '[' && key_out[2] == 'A');
    input::translate_key(key_out, input::XKB_ISO_Left_Tab, 0, [], false, 0);
    assert(key_out.len == 3 && key_out[0] == 0x1B && key_out[1] == '[' && key_out[2] == 'Z');

    // Test key translation in Kitty Keyboard mode (flags & 1 != 0)
    // Unmodified keys MUST NOT emit \x1b[...u to prevent typing literal 'u' in shells and REPLs
    input::translate_key(key_out, input::XKB_Return, 0, [], false, 1);
    assert(key_out.len == 1 && key_out[0] == 0x0D);
    input::translate_key(key_out, input::XKB_KP_Enter, 0, [], false, 1);
    assert(key_out.len == 1 && key_out[0] == 0x0D);
    input::translate_key(key_out, input::XKB_Escape, 0, [], false, 1);
    assert(key_out.len == 1 && key_out[0] == 0x1B);
    input::translate_key(key_out, input::XKB_Tab, 0, [], false, 1);
    assert(key_out.len == 1 && key_out[0] == 0x09);
    input::translate_key(key_out, input::XKB_BackSpace, 0, [], false, 1);
    assert(key_out.len == 1 && key_out[0] == 0x7F);

    // Modified keys under Kitty Keyboard disambiguation mode (flags & 1 != 0) emit CSI ... u
    input::translate_key(key_out, input::XKB_Return, ffi::MOD_SHIFT, [], false, 1);
    assert(key_out.len == 7 && key_out[0] == 0x1B && key_out[1] == '[' && key_out[2] == '1' && key_out[3] == '3' && key_out[4] == ';' && key_out[5] == '2' && key_out[6] == 'u');
    input::translate_key(key_out, input::XKB_Return, ffi::MOD_CTRL, [], false, 1);
    assert(key_out.len == 7 && key_out[0] == 0x1B && key_out[1] == '[' && key_out[2] == '1' && key_out[3] == '3' && key_out[4] == ';' && key_out[5] == '5' && key_out[6] == 'u');
    input::translate_key(key_out, input::XKB_Tab, ffi::MOD_SHIFT, [], false, 1);
    assert(key_out.len == 6 && key_out[0] == 0x1B && key_out[1] == '[' && key_out[2] == '9' && key_out[3] == ';' && key_out[4] == '2' && key_out[5] == 'u');
    input::translate_key(key_out, input::XKB_BackSpace, ffi::MOD_CTRL, [], false, 1);
    assert(key_out.len == 8 && key_out[0] == 0x1B && key_out[1] == '[' && key_out[2] == '1' && key_out[3] == '2' && key_out[4] == '7' && key_out[5] == ';' && key_out[6] == '5' && key_out[7] == 'u');
    input::translate_key(key_out, input::XKB_Up, 0, [], true, 1);
    assert(key_out.len == 3 && key_out[0] == 0x1B && key_out[1] == '[' && key_out[2] == 'A');

    // Test Kitty Keyboard push, pop, clear mode (mode 3), and DECSTR reset
    parser::feed_slice(par, scr, pal, "\x1b[>1u"); // push 1
    assert(scr.st.kitty_keyboard_flags == 1);
    assert(scr.st.kitty_keyboard_stack.len == 1);
    parser::feed_slice(par, scr, pal, "\x1b[<1u"); // pop 1
    assert(scr.st.kitty_keyboard_flags == 3);
    assert(scr.st.kitty_keyboard_stack.len == 0);
    parser::feed_slice(par, scr, pal, "\x1b[=3;3u"); // clear flags 3
    assert(scr.st.kitty_keyboard_flags == 0);
    parser::feed_slice(par, scr, pal, "\x1b[=1u"); // set flag 1
    assert(scr.st.kitty_keyboard_flags == 1);
    parser::feed_slice(par, scr, pal, "\x1b[!p"); // DECSTR soft reset
    assert(scr.st.kitty_keyboard_flags == 0);
}

fn test_command_output_selection_and_combining() {
    var pal = colors::default_palette();
    var scr = screen::Screen { .. };
    screen::init(scr, 40, 10, pal.fg, pal.bg, 20, 0);
    var par = parser::Parser { .. };

    // 1. Combining marks
    // 'e' (U+0065) + combining acute (U+0301 = 0xCC 0x81)
    parser::feed_slice(par, scr, pal, "e\xCC\x81");
    let c = screen::visible_cell(scr, 0, 0);
    assert(c.cp == 'e');
    assert(c.combining == 0x0301);
    assert(c.width == 1);

    // 2. OSC 133 semantic prompt output selection
    parser::feed_slice(par, scr, pal, "\r\n\x1b]133;A\x07$ ls\r\nfile1.txt\r\nfile2.txt\r\n\x1b]133;A\x07$ ");
    let ok = screen::select_last_command_output(scr);
    assert(ok);
    assert(scr.st.sel_active);
    assert(scr.st.sel_mode == screen::SEL_LINE);
    var sel_out: u8[>..] = [];
    screen::extract_selection(scr, sel_out);
    assert(sel_out.len > 0);
}

fn test_selection_scroll_and_multiscreen() {
    var pal = colors::default_palette();
    var scr = screen::Screen { .. };
    screen::init(scr, 20, 4, pal.fg, pal.bg, 20, 0);
    var par = parser::Parser { .. };

    // Emit 10 lines of text -> 6 lines in scrollback, 4 lines visible
    parser::feed_slice(par, scr, pal, "line0\r\nline1\r\nline2\r\nline3\r\nline4\r\nline5\r\nline6\r\nline7\r\nline8\r\nline9");
    assert(scr.st.sb_count == 6);

    // Initial visible screen has line6 (row 0), line7 (row 1), line8 (row 2), line9 (row 3)
    // Select "line7" on visible row 1:
    let abs_r1 = screen::visible_row_to_abs(scr, 1);
    assert(abs_r1 == 7); // line7 is abs_line 7
    screen::set_sel_abs(scr, screen::SEL_CHAR, 0, abs_r1, 4, abs_r1);

    // Verify cell (0, 1) is selected:
    assert(screen::is_selected(scr, 0, 1));
    assert(screen::is_selected(scr, 4, 1));
    assert(!screen::is_selected(scr, 0, 0));

    // Scroll viewport up by 2:
    screen::scroll_viewport(scr, 2);
    assert(scr.st.view_offset == 2);
    // Now visible row 3 has line7 (row 3 + (6 - 2) = 7)!
    assert(screen::is_selected(scr, 0, 3));
    assert(screen::is_selected(scr, 4, 3));
    assert(!screen::is_selected(scr, 0, 1)); // row 1 is now line5, not selected!

    // Multi-screen selection extraction across scrollback and live screen:
    // Select from line2 (in scrollback) to line8 (in live screen)
    screen::set_sel_abs(scr, screen::SEL_CHAR, 0, 2, 4, 8);
    var sel_out: u8[>..] = [];
    screen::extract_selection(scr, sel_out);
    assert(sel_out.len > 0);

    // Alt-screen rectangular resize test:
    // Switch to alt screen
    parser::feed_slice(par, scr, pal, "\x1b[?1049h");
    assert(scr.st.alt_screen);
    parser::feed_slice(par, scr, pal, "\x1b[1;1HTOPLEFT\x1b[4;1HBOTTOM");
    let c_top = screen::visible_cell(scr, 0, 0);
    assert(c_top.cp == 'T');

    // Maximize / resize alt-screen:
    screen::resize(scr, 60, 12);
    assert(scr.st.cols == 60 && scr.st.rows == 12);
    let c_top_after = screen::visible_cell(scr, 0, 0);
    assert(c_top_after.cp == 'T'); // text preserved without reflow corruption

    // Exit alt screen
    parser::feed_slice(par, scr, pal, "\x1b[?1049l");
    assert(!scr.st.alt_screen);
    // Primary scrollback must remain intact
    assert(scr.st.sb_count == 6);
}

fn test_maximize_restore_preservation() {
    var pal = colors::default_palette();
    var scr = screen::Screen { .. };
    screen::init(scr, 80, 24, pal.fg, pal.bg, 100, 0);
    var par = parser::Parser { .. };

    // 1. Terminal with 3 lines of output and trailing blank rows
    parser::feed_slice(par, scr, pal, "echo hello\r\nhello\r\n$ ");
    assert(scr.st.cy == 2 && scr.st.cx == 2);
    assert(scr.st.sb_count == 0);
    assert(screen::visible_cell(scr, 0, 0).cp == 'e');
    assert(screen::visible_cell(scr, 0, 1).cp == 'h');
    assert(screen::visible_cell(scr, 0, 2).cp == '$');

    // Maximize window to 160x50:
    screen::resize(scr, 160, 50);
    assert(scr.st.cols == 160 && scr.st.rows == 50);
    // Cursor MUST remain on the prompt line ($ )
    assert(scr.st.cy == 2 && scr.st.cx == 2);
    // Content must NOT be duplicated or pushed into scrollback
    assert(scr.st.sb_count == 0);
    assert(screen::visible_cell(scr, 0, 0).cp == 'e');
    assert(screen::visible_cell(scr, 0, 1).cp == 'h');
    assert(screen::visible_cell(scr, 0, 2).cp == '$');
    // Row 3 and beyond must be blank
    assert(screen::visible_cell(scr, 0, 3).cp == 0x20);
    assert(screen::visible_cell(scr, 0, 49).cp == 0x20);

    // Restore window back to 80x24:
    screen::resize(scr, 80, 24);
    assert(scr.st.cols == 80 && scr.st.rows == 24);
    assert(scr.st.cy == 2 && scr.st.cx == 2);
    assert(scr.st.sb_count == 0);
    assert(screen::visible_cell(scr, 0, 0).cp == 'e');
    assert(screen::visible_cell(scr, 0, 1).cp == 'h');
    assert(screen::visible_cell(scr, 0, 2).cp == '$');

    // Maximize again: must still be completely stable
    screen::resize(scr, 160, 50);
    assert(scr.st.cy == 2 && scr.st.cx == 2);
    assert(scr.st.sb_count == 0);
    assert(screen::visible_cell(scr, 0, 2).cp == '$');
    screen::resize(scr, 80, 24);
    assert(scr.st.cy == 2 && scr.st.cx == 2);
    assert(scr.st.sb_count == 0);

    // 2. Wrapped command line reflow and cursor tracking
    var wrap_scr = screen::Screen { .. };
    screen::init(wrap_scr, 40, 10, pal.fg, pal.bg, 50, 0);
    var wrap_par = parser::Parser { .. };
    // Type a 60-character line (wraps across 40 cols: 40 on row 0, 20 on row 1)
    parser::feed_slice(wrap_par, wrap_scr, pal, "012345678901234567890123456789012345678901234567890123456789");
    assert(wrap_scr.st.cy == 1 && wrap_scr.st.cx == 20);
    assert(wrap_scr.wrapped_rows[0] == 1);

    // Maximize to 80 cols: the 60 characters unwrap to fit on row 0!
    screen::resize(wrap_scr, 80, 20);
    assert(wrap_scr.wrapped_rows[0] == 0);
    assert(wrap_scr.st.cy == 0 && wrap_scr.st.cx == 60);

    // Restore to 40 cols: wraps back to 2 rows, cursor at row 1 col 20!
    screen::resize(wrap_scr, 40, 10);
    assert(wrap_scr.wrapped_rows[0] == 1);
    assert(wrap_scr.st.cy == 1 && wrap_scr.st.cx == 20);
}

fn test_autoscroll_and_upward_line_selection() {
    // 1. Auto-scroll edge zones & distance-based speed curves
    // Window: content_top=32, content_bottom=788, win_h=792, cell_h=18, scale=1
    // edge_px = max(18/3, 4) = 6 -> top_trigger = 38, bot_trigger = 782
    let d_mid, i_mid = screen::calc_autoscroll(300, 32, 788, 792, 18, 1, 200, false);
    assert(d_mid == 0 && i_mid == -1);

    // Pressing near top of row 0 and dragging horizontally does NOT accidentally scroll
    let d_h, i_h = screen::calc_autoscroll(35, 32, 788, 792, 18, 1, 34, false);
    assert(d_h == 0 && i_h == -1);

    // Dragging from interior toward upper edge triggers slow precision scroll (1 line, 55ms)
    let d_top1, i_top1 = screen::calc_autoscroll(36, 32, 788, 792, 18, 1, 200, false);
    assert(d_top1 == 1 && i_top1 == 55);

    // Dragging further above window scales up scroll speed (2 lines/18ms, up to 8 lines/16ms)
    let d_top2, i_top2 = screen::calc_autoscroll(-10, 32, 788, 792, 18, 1, 200, true);
    assert(d_top2 == 2 && i_top2 == 18);
    let d_top3, i_top3 = screen::calc_autoscroll(-120, 32, 788, 792, 18, 1, 200, true);
    assert(d_top3 == 8 && i_top3 == 16);

    // Dragging toward lower edge / maximized bottom screen bezel triggers downward scroll
    let d_bot1, i_bot1 = screen::calc_autoscroll(785, 32, 788, 792, 18, 1, 200, false);
    assert(d_bot1 == -1 && i_bot1 == 55);
    let d_bot2, i_bot2 = screen::calc_autoscroll(930, 32, 788, 792, 18, 1, 200, true);
    assert(d_bot2 == -8 && i_bot2 == 16);

    // Borderless maximized top/bottom screen edge (content_top=0, win_h=1080)
    let d_max_top, _ = screen::calc_autoscroll(0, 0, 1080, 1080, 18, 1, 100, false);
    assert(d_max_top == 1);
    let d_max_bot, _ = screen::calc_autoscroll(1079, 0, 1080, 1080, 18, 1, 100, false);
    assert(d_max_bot == -1);

    // 2. Upward multi-screen SEL_LINE selection & complete multi-screen extraction
    var pal = colors::default_palette();
    var scr = screen::Screen { .. };
    screen::init(scr, 20, 3, pal.fg, pal.bg, 20, 0);
    var par = parser::Parser { .. };
    parser::feed_slice(par, scr, pal, "aaa\r\nbbb\r\nccc\r\nddd\r\neee\r\nfff");
    assert(scr.st.sb_count == 3);

    // Start line selection on bottom live row (abs_line 5 = "fff")
    screen::select_line(scr, 2);
    assert(screen::sel_abs_y0(scr) == 5);

    // Simulate auto-scrolling up by 3 lines to top of scrollback and dragging onto row 0 (abs_line 0 = "aaa")
    screen::scroll_viewport(scr, 3);
    assert(scr.st.view_offset == 3);
    screen::update_drag_abs(scr, 0, screen::visible_row_to_abs(scr, 0));
    assert(screen::sel_abs_y1(scr) == 0);

    // Verify all columns on the top line and bottom line are selected (no x0/x1 inversion)
    assert(screen::is_selected(scr, 0, 0) && screen::is_selected(scr, 19, 0));
    screen::scroll_viewport(scr, -3);
    assert(screen::is_selected(scr, 0, 2) && screen::is_selected(scr, 19, 2));

    var out: u8[>..] = [];
    screen::extract_selection(scr, out);
    // "aaa\nbbb\nccc\nddd\neee\nfff" -> 23 bytes
    assert(out.len == 23);
    assert(out[0] == 'a' && out[4] == 'b' && out[20] == 'f' && out[22] == 'f');
}

fn eq_bytes(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in 0..a.len {
        if a[i] != b[i] { return false; }
    }
    return true;
}

fn test_sidebar_exact_character_selection() {
    var pal = colors::default_palette();
    var out: u8[>..] = [];

    // 1. Box-drawing right sidebar (OpenCode/Freebuff style):
    // Cols 0..24: main area, Col 25: '│', Cols 26..59: right sidebar
    var scr = screen::Screen { .. };
    screen::init(scr, 60, 10, pal.fg, pal.bg, 20, 0);
    var par = parser::Parser { .. };
    parser::feed_slice(par, scr, pal, "\x1b[?1049h");
    parser::feed_slice(par, scr, pal, "\x1b[1;1HMAIN_LINE_ZERO_LEFT      \xe2\x94\x82https://example.com/alpha");
    parser::feed_slice(par, scr, pal, "\x1b[2;1HMAIN_LINE_ONE_SHOULD_NOT \xe2\x94\x82beta/gamma/delta");
    parser::feed_slice(par, scr, pal, "\x1b[3;1HMAIN_LINE_TWO_LEFT       \xe2\x94\x82status: active");

    // 1a. Multi-row drag inside right sidebar: must select ONLY sidebar cols 26..59, NEVER main pane!
    screen::set_sel_abs(scr, screen::SEL_CHAR, 26, 0, 35, 1);
    assert(!screen::is_selected(scr, 0, 1));
    assert(!screen::is_selected(scr, 24, 1));
    assert(!screen::is_selected(scr, 25, 0)); // '│' divider excluded
    assert(!screen::is_selected(scr, 25, 1));
    assert(screen::is_selected(scr, 26, 0) && screen::is_selected(scr, 59, 0));
    assert(screen::is_selected(scr, 26, 1) && screen::is_selected(scr, 35, 1));
    assert(!screen::is_selected(scr, 36, 1));
    screen::extract_selection(scr, out);
    assert(eq_bytes(out, "https://example.com/alpha\nbeta/gamma"));

    // 1b. Triple/quad-click inside sidebar selects only sidebar row, not whole terminal width
    screen::select_line_at(scr, 30, 2);
    assert(!screen::is_selected(scr, 0, 2) && !screen::is_selected(scr, 25, 2));
    assert(screen::is_selected(scr, 26, 2) && screen::is_selected(scr, 59, 2));
    screen::extract_selection(scr, out);
    assert(eq_bytes(out, "status: active"));

    // 1c. Ctrl+double-click URL touching '│' border excludes '│'
    screen::select_word(scr, 30, 0, true);
    screen::extract_selection(scr, out);
    assert(eq_bytes(out, "https://example.com/alpha"));

    // 1d. Intentional cross-pane drag from main pane into sidebar still spans full range
    screen::set_sel_abs(scr, screen::SEL_CHAR, 0, 0, 30, 1);
    assert(screen::is_selected(scr, 10, 1));
    assert(screen::is_selected(scr, 25, 1));

    // 2. Borderless background-shaded right sidebar (OpenCode style):
    // Cols 0..29: bg default (0x000000), Cols 30..59: bg 0x1E1E2E
    var bg_scr = screen::Screen { .. };
    screen::init(bg_scr, 60, 6, pal.fg, pal.bg, 10, 0);
    var bg_par = parser::Parser { .. };
    parser::feed_slice(bg_par, bg_scr, pal, "\x1b[1;1HLEFT_CHAT_ROW_ZERO\x1b[1;31H\x1b[48;2;30;30;46mSession Title                 ");
    parser::feed_slice(bg_par, bg_scr, pal, "\x1b[2;1H\x1b[49mLEFT_CHAT_ROW_ONE \x1b[2;31H\x1b[48;2;30;30;46mhttps://opencode.ai/share/123 ");
    screen::set_sel_abs(bg_scr, screen::SEL_CHAR, 38, 0, 48, 1);
    assert(!screen::is_selected(bg_scr, 0, 1));
    assert(!screen::is_selected(bg_scr, 29, 1));
    assert(screen::is_selected(bg_scr, 30, 1) && screen::is_selected(bg_scr, 48, 1));
    assert(!screen::is_selected(bg_scr, 49, 1));
    screen::extract_selection(bg_scr, out);
    assert(eq_bytes(out, "Title\nhttps://opencode.ai"));

    // 3. Left sidebar with box-drawing divider at col 20
    var l_scr = screen::Screen { .. };
    screen::init(l_scr, 60, 5, pal.fg, pal.bg, 10, 0);
    var l_par = parser::Parser { .. };
    parser::feed_slice(l_par, l_scr, pal, "\x1b[1;1Hitem_one_long       \xe2\x94\x82MAIN_RIGHT_0");
    parser::feed_slice(l_par, l_scr, pal, "\x1b[2;1Hitem_two_abc        \xe2\x94\x82MAIN_RIGHT_1");
    screen::set_sel_abs(l_scr, screen::SEL_CHAR, 5, 0, 7, 1);
    assert(screen::is_selected(l_scr, 5, 0) && !screen::is_selected(l_scr, 20, 0));
    assert(!screen::is_selected(l_scr, 25, 0));
    assert(screen::is_selected(l_scr, 0, 1) && screen::is_selected(l_scr, 7, 1));
    screen::extract_selection(l_scr, out);
    assert(eq_bytes(out, "one_long\nitem_two"));

    // 4. Normal terminal without sidebar preserves full-width multi-line selection
    var norm_scr = screen::Screen { .. };
    screen::init(norm_scr, 40, 5, pal.fg, pal.bg, 10, 0);
    var norm_par = parser::Parser { .. };
    parser::feed_slice(norm_par, norm_scr, pal, "first line here\r\nsecond line here");
    screen::set_sel_abs(norm_scr, screen::SEL_CHAR, 6, 0, 5, 1);
    assert(screen::is_selected(norm_scr, 0, 1));
    screen::extract_selection(norm_scr, out);
    assert(eq_bytes(out, "line here\nsecond"));
}

fn test_antigravity_link_opening() {
    var pal = colors::default_palette();
    var out: u8[>..] = [];

    // 1. Plain-text URLs (with balanced parens & trailing punctuation) and file:// links
    var scr = screen::Screen { .. };
    screen::init(scr, 80, 10, pal.fg, pal.bg, 20, 0);
    var par = parser::Parser { .. };
    parser::feed_slice(par, scr, pal, "see (https://en.wikipedia.org/wiki/Foo_(bar)).\r\n");
    parser::feed_slice(par, scr, pal, "file:///home/pc/docs/plan.md#L12-L34");

    assert(!screen::has_url_at(scr, 0, 0)); // 's' of see
    assert(!screen::has_url_at(scr, 4, 0)); // '(' outside URL
    assert(!screen::has_url_at(scr, 45, 0)); // outer ')'
    assert(!screen::has_url_at(scr, 46, 0)); // trailing '.'
    assert(screen::url_at_cell(scr, 10, 0, out));
    assert(eq_bytes(out, "https://en.wikipedia.org/wiki/Foo_(bar)"));

    assert(screen::url_at_cell(scr, 0, 1, out));
    assert(eq_bytes(out, "file:///home/pc/docs/plan.md#L12-L34"));

    // 2. Soft-wrapped plain-text URL across rows on narrow screen
    var wscr = screen::Screen { .. };
    screen::init(wscr, 40, 6, pal.fg, pal.bg, 10, 0);
    var wpar = parser::Parser { .. };
    parser::feed_slice(wpar, wscr, pal, "https://accounts.google.com/o/oauth2/auth?client_id=1234567890abcdef");
    assert(wscr.wrapped_rows[0] == 1);
    assert(screen::url_at_cell(wscr, 5, 0, out));
    assert(eq_bytes(out, "https://accounts.google.com/o/oauth2/auth?client_id=1234567890abcdef"));
    assert(screen::url_at_cell(wscr, 10, 1, out));
    assert(eq_bytes(out, "https://accounts.google.com/o/oauth2/auth?client_id=1234567890abcdef"));

    // 3. Long OSC 8 hyperlink (> 512 bytes OAuth/token URL) on alt-screen
    var lscr = screen::Screen { .. };
    screen::init(lscr, 60, 6, pal.fg, pal.bg, 10, 0);
    var lpar = parser::Parser { .. };
    var long_osc: u8[>..] = [];
    long_osc.append("\x1b[?1049h\x1b]8;;https://accounts.google.com/o/oauth2/v2/auth?token=");
    for _ in 0..600 { long_osc.push('a'); }
    long_osc.append("\x1b\\SignIn\x1b]8;;\x1b\\\r\nplain (https://example.org/wrapped-check)");
    parser::feed_slice(lpar, lscr, pal, long_osc);

    assert(screen::url_at_cell(lscr, 2, 0, out));
    assert(out.len == 651);
    assert(out[0] == 'h' && out[out.len - 1] == 'a');

    // 4. URL Jump Mode (Ctrl+Shift+O) detects both OSC 8 labeled links & plain URLs
    var ms = modes::new_state();
    modes::enter_url_mode(ms, lscr, "sadf");
    assert(ms.kind == modes::MODE_URL);
    assert(ms.url_count == 2);
    assert(modes::url_of_item(ms.urls[0]).len == 651);
    assert(eq_bytes(modes::url_of_item(ms.urls[1]), "https://example.org/wrapped-check"));

    // 5. Hard-wrapped, indented URL fragments as printed by `agy`
    //    ("Please verify your account...": 319-char link split over 4 rows).
    var hscr = screen::Screen { .. };
    screen::init(hscr, 140, 8, pal.fg, pal.bg, 10, 0);
    var hpar = parser::Parser { .. };
    var hmsg: u8[>..] = [];
    hmsg.append("     https://accounts.google.com/v3/signin/continue?plt=\r\n");
    hmsg.append("     AKgnsbvQv2X1pDdu-gC9cdBhqH-h-5wwZ9_FDlmUB8U2MyJsy9dG0qMVmaR2Gj41r7XIxbFoarSTTDKA-pOXehIg3dGmERp_slDiTxcbcPl1NimFel-3_lbDc\r\n");
    hmsg.append("     C8lQZYIRrZpQoEm4fMZ&continue=https://developers.google.com/gemini-code-assist/auth/auth_success_gemini&sarp=1&scc=1&\r\n");
    hmsg.append("     flowName=GlifWebSignIn&authuser\r\n");
    parser::feed_slice(hpar, hscr, pal, hmsg);

    assert(screen::url_at_cell(hscr, 10, 0, out));
    assert(out.len == 319);
    assert(screen::url_at_cell(hscr, 20, 2, out));
    assert(out.len == 319);
    assert(out[out.len - 1] == 'r');

    var hms = modes::new_state();
    modes::enter_url_mode(hms, hscr, "sadf");
    var found_full = false;
    for i in 0..hms.url_count {
        if modes::url_of_item(hms.urls[i]).len == 319 { found_full = true; }
    }
    assert(found_full);
}

fn test_osc_utf8_title_and_zoom_reflow() {
    var pal = colors::default_palette();
    var scr = screen::Screen { .. };
    screen::init(scr, 80, 24, pal.fg, pal.bg, 100, 0);
    var par = parser::Parser { .. };

    // 1. Codex animated OSC 0 / OSC 2 Braille spinner titles split across arbitrary byte boundaries
    let seq1 = "\x1b]0;\xe2\xa0";
    let seq2 = "\x8b Codex \xe2\x80\x94 Working\xe2\x80\xa6 \xf0\x9f\x9a\x80\x07";
    parser::feed_slice(par, scr, pal, seq1);
    parser::feed_slice(par, scr, pal, seq2);
    assert(scr.st.title_dirty);
    assert(eq_bytes(scr.st.title, "⠋ Codex — Working… 🚀"));

    // Verify full Braille spinner sequence updates cleanly via OSC 2
    parser::feed_slice(par, scr, pal, "\x1b]2;⠙⠹⠸⠼⠴⠦⠧⠇⠏ Done\x1b\\");
    assert(eq_bytes(scr.st.title, "⠙⠹⠸⠼⠴⠦⠧⠇⠏ Done"));

    // Verify 255-byte title cap never truncates in the middle of a multi-byte UTF-8 sequence
    var long_title: u8[>..] = [];
    long_title.append("\x1b]0;");
    for _ in 0..254 { long_title.push('A'); }
    long_title.append("⠋"); // 3 bytes; byte 254 + 3 = 257 > 255 so '⠋' must be omitted whole
    long_title.push(0x07);
    parser::feed_slice(par, scr, pal, long_title);
    assert(scr.st.title.len == 254);
    assert(scr.st.title[253] == 'A');

    // Verify title UTF-8 incremental decode produces expected codepoint count and column width
    var dec = utf8::Decoder { .. };
    var title_cols: i32 = 0;
    var title_len: i32 = 0;
    parser::feed_slice(par, scr, pal, "\x1b]0;⠋ Codex\x07");
    for i in 0..scr.st.title.len {
        let cp, ready = utf8::feed(dec, scr.st.title[i]);
        if ready {
            title_cols += utf8::cell_width(cp);
            title_len += 1;
        }
    }
    assert(title_len == 7);
    assert(title_cols == 7);

    // 2. Keypad zoom shortcuts match regular Ctrl+/Ctrl-/Ctrl+0
    assert(input::check_shortcut(input::XKB_KP_Add, ffi::MOD_CTRL) == input::ACT_FONT_INC);
    assert(input::check_shortcut(input::XKB_KP_Subtract, ffi::MOD_CTRL) == input::ACT_FONT_DEC);
    assert(input::check_shortcut(input::XKB_KP_0, ffi::MOD_CTRL) == input::ACT_FONT_RST);

    // 3. Zoom grid reflow and cursor preservation across shrink / expand / restore cycles
    var zscr = screen::Screen { .. };
    screen::init(zscr, 80, 24, pal.fg, pal.bg, 100, 0);
    var zpar = parser::Parser { .. };
    parser::feed_slice(zpar, zscr, pal, "line-one-content-across-columns\r\nprompt> cursor_here");
    assert(zscr.st.cy == 1 && zscr.st.cx == 19);

    // Zoom in: 80x24 -> 53x16 must request a full two-frame redraw.
    screen::resize(zscr, 53, 16);
    assert(zscr.st.cols == 53 && zscr.st.rows == 16);
    assert(zscr.st.full_redraw_frames == 2);
    for r in 0..zscr.st.rows { assert(zscr.dirty_rows[r] == 2); }
    assert(zscr.st.cy >= 0 && zscr.st.cy < zscr.st.rows);
    assert(zscr.st.cx >= 0 && zscr.st.cx < zscr.st.cols);

    // Zoom out: 53x16 -> 100x30
    screen::resize(zscr, 100, 30);
    assert(zscr.st.cols == 100 && zscr.st.rows == 30);

    // Restore: 100x30 -> 80x24 preserves both lines without duplication or cursor corruption
    screen::resize(zscr, 80, 24);
    assert(zscr.st.cols == 80 && zscr.st.rows == 24);
    assert(zscr.st.cy == 1 && zscr.st.cx == 19);
    assert(screen::visible_cell(zscr, 0, 0).cp == 'l');
    assert(screen::visible_cell(zscr, 0, 1).cp == 'p');
    assert(screen::visible_cell(zscr, 0, 2).cp == 0x20);
}

fn test_selection_anchoring_output_resize_zoom() {
    var pal = colors::default_palette();
    var out: u8[>..] = [];

    // 1. Incoming output via fast-path with full scrollback ring wrap keeps selection anchored
    var scr = screen::Screen { .. };
    screen::init(scr, 30, 4, pal.fg, pal.bg, 8, 0);
    var par = parser::Parser { .. };

    // Push 14 lines -> sb_cap=8 full, 2 lines dropped; last live lines are row10..row13
    parser::feed_slice(par, scr, pal, "row00\r\nrow01\r\nrow02\r\nrow03\r\nrow04\r\nrow05\r\nrow06\r\nrow07\r\nrow08\r\nrow09\r\nrow10\r\nrow11\r\nrow12\r\nrow13");
    assert(scr.st.sb_count == 8);
    assert(scr.st.sb_dropped == 2);

    // Select "row11" on visible row 1 (abs_line = 8 + 1 = 9)
    let abs7 = screen::visible_row_to_abs(scr, 1);
    assert(abs7 == 9);
    screen::set_sel_abs(scr, screen::SEL_CHAR, 0, abs7, 4, abs7);
    let orig_id = scr.st.sel_id0;
    assert(orig_id > 0 && scr.st.sel_id1 == orig_id);
    screen::extract_selection(scr, out);
    assert(eq_bytes(out, "row11"));

    // Scroll away to the very top of scrollback (off-screen from row11)
    screen::scroll_viewport(scr, 8);
    assert(scr.st.view_offset == 8);
    for vr in 0..4 { assert(!screen::is_selected(scr, 0, vr as i32)); }

    // Scroll back down to bottom -> original text is STILL highlighted at row 1!
    screen::scroll_viewport(scr, -8);
    assert(scr.st.view_offset == 0);
    assert(screen::is_selected(scr, 0, 1) && screen::is_selected(scr, 4, 1));
    assert(scr.st.sel_id0 == orig_id);

    // Stream 3 more lines (pushes "row11" from abs_line 9 -> 6 in full ring buffer WITHOUT mutating sel_id0!)
    parser::feed_slice(par, scr, pal, "\r\nlineA\r\nlineB\r\nlineC");
    assert(scr.st.sel_active);
    assert(scr.st.sb_dropped == 5);
    assert(scr.st.sel_id0 == orig_id && scr.st.sel_id1 == orig_id);
    assert(screen::sel_abs_y0(scr) == 6 && screen::sel_abs_y1(scr) == 6);
    screen::extract_selection(scr, out);
    assert(eq_bytes(out, "row11"));

    // Scroll up 2 lines -> view_offset=2 -> abs_line 6 is at visible row 0!
    screen::scroll_viewport(scr, 2);
    assert(screen::is_selected(scr, 0, 0) && screen::is_selected(scr, 4, 0));
    assert(!screen::is_selected(scr, 0, 1));

    // Incoming output while scrolled up preserves viewport position & selection (Foot behavior)
    let seen_before = screen::visible_cell(scr, 4, 0).cp;
    assert(seen_before == '1');
    parser::feed_slice(par, scr, pal, "\r\nmore_out");
    // Now row11 moved to abs_line 5, view_offset incremented to 3 so visible row 0 STILL shows row11!
    assert(scr.st.view_offset == 3);
    assert(scr.st.sel_id0 == orig_id);
    assert(screen::visible_cell(scr, 4, 0).cp == '1');
    assert(screen::is_selected(scr, 0, 0) && screen::is_selected(scr, 4, 0));
    screen::extract_selection(scr, out);
    assert(eq_bytes(out, "row11"));

    // Multi-line selection partially evicted from top stays consistent between highlight & clipboard
    scr.st.view_offset = 0;
    screen::set_sel_abs(scr, screen::SEL_CHAR, 2, 1, 4, 3);
    parser::feed_slice(par, scr, pal, "\r\nx1\r\nx2");
    // 2 more lines dropped -> y0 clamped to (0, 0), y1 resolved to (4, 1) ("row09")
    assert(scr.st.sel_active);
    assert(screen::sel_abs_y0(scr) < 0 && screen::sel_abs_y1(scr) == 1);
    screen::scroll_viewport(scr, 8);
    assert(screen::is_selected(scr, 0, 0) && screen::is_selected(scr, 4, 1) && !screen::is_selected(scr, 0, 2));
    screen::extract_selection(scr, out);
    assert(out.len > 0 && out[out.len - 1] == '9'); // ends at '9' of row09

    // Evicting past end cancels selection cleanly
    parser::feed_slice(par, scr, pal, "\r\na\r\nb\r\nc\r\nd\r\ne\r\nf");
    assert(!screen::is_selected(scr, 0, 0));
    assert(!scr.st.sel_active);

    // 2. Selection & scrolled viewport survive resize and font zoom reflow
    var rscr = screen::Screen { .. };
    screen::init(rscr, 40, 8, pal.fg, pal.bg, 50, 0);
    var rpar = parser::Parser { .. };
    parser::feed_slice(rpar, rscr, pal, "alpha0\r\nhello-wrapped-token-0123456789 end\r\nbeta1\r\nbeta2\r\nbeta3\r\nbeta4\r\nbeta5\r\nbeta6\r\nbeta7\r\nprompt$ ");
    assert(rscr.st.sb_count == 2);
    // Scroll up 1 line to look at hello-wrapped-token... on row 0 (abs_line = 1)
    screen::scroll_viewport(rscr, 1);
    assert(screen::visible_cell(rscr, 0, 0).cp == 'h');
    // Select "wrapped-token-0123456789" (cols 6..29 on abs_line 1)
    screen::set_sel_abs(rscr, screen::SEL_CHAR, 6, 1, 29, 1);
    screen::extract_selection(rscr, out);
    assert(eq_bytes(out, "wrapped-token-0123456789"));

    // Shrink width (zoom in / narrow split): 40x8 -> 16x6
    screen::resize(rscr, 16, 6);
    assert(rscr.st.sel_active);
    assert(rscr.st.view_offset > 0);
    assert(screen::visible_cell(rscr, 0, 0).cp == 'h');
    screen::extract_selection(rscr, out);
    assert(eq_bytes(out, "wrapped-token-0123456789"));

    // Expand width (zoom out / maximize): 16x6 -> 60x14 preserves selection & text
    screen::resize(rscr, 60, 14);
    assert(rscr.st.sel_active);
    screen::extract_selection(rscr, out);
    assert(eq_bytes(out, "wrapped-token-0123456789"));

    // 3. Double-click backward drag keeps initial word selected, wide chars copy intact, ED2 preserves scrollback sel
    var wscr = screen::Screen { .. };
    screen::init(wscr, 40, 5, pal.fg, pal.bg, 20, 0);
    var wpar = parser::Parser { .. };
    parser::feed_slice(wpar, wscr, pal, "first line\r\nsecond middle_word tail\r\nemoji \xe4\xb8\xad\xe6\x96\x87 end");
    screen::select_word(wscr, 10, 1, false); // "middle_word" (cols 7..17)
    screen::extract_selection(wscr, out);
    assert(eq_bytes(out, "middle_word"));
    // Drag backward up onto "first" (col 1, abs_y 0) -> "middle_word" must remain selected!
    screen::update_drag_abs(wscr, 1, 0);
    screen::extract_selection(wscr, out);
    assert(eq_bytes(out, "first line\nsecond middle_word"));

    // Double-clicking on trailing continuation cell of wide CJK char selects full "中文"
    screen::select_word(wscr, 7, 2, false);
    screen::extract_selection(wscr, out);
    assert(eq_bytes(out, "中文"));

    // ED 2 (\x1b[2J) preserves scrollback selection above live screen, ED 3 (\x1b[3J) clears it
    parser::feed_slice(wpar, wscr, pal, "\r\nL3\r\nL4\r\nL5"); // shifts "first line" into scrollback (abs 0)
    screen::set_sel_abs(wscr, screen::SEL_CHAR, 0, 0, 4, 0);
    parser::feed_slice(wpar, wscr, pal, "\x1b[2J");
    assert(wscr.st.sel_active);
    screen::extract_selection(wscr, out);
    assert(eq_bytes(out, "first"));
    parser::feed_slice(wpar, wscr, pal, "\x1b[3J");
    assert(!wscr.st.sel_active);

    // 4. OSC 133 select_last_command_output uses live cursor even while scrolled up
    var pscr = screen::Screen { .. };
    screen::init(pscr, 40, 4, pal.fg, pal.bg, 20, 0);
    var ppar = parser::Parser { .. };
    parser::feed_slice(ppar, pscr, pal, "\x1b]133;A\x07$ cmd1\r\naaa\r\nbbb\r\n\x1b]133;A\x07$ cmd2\r\nccc\r\nddd\r\n\x1b]133;A\x07$ ");
    screen::scroll_viewport(pscr, 2);
    assert(screen::select_last_command_output(pscr));
    screen::extract_selection(pscr, out);
    assert(eq_bytes(out, "ccc\nddd"));

    // 5. Bare modifier keys never trigger scroll-on-key viewport jumps; partial scroll region keeps line_id
    assert(input::is_modifier_key(0xFFE1) && input::is_modifier_key(0xFFE3) && !input::is_modifier_key('a'));
    var mscr = screen::Screen { .. };
    screen::init(mscr, 30, 5, pal.fg, pal.bg, 10, 0);
    var mpar = parser::Parser { .. };
    parser::feed_slice(mpar, mscr, pal, "top_hdr\r\nreg_row1\r\nreg_row2\r\nreg_row3\r\nbot_ftr");
    screen::set_sel_abs(mscr, screen::SEL_CHAR, 0, 2, 7, 2); // "reg_row2"
    let reg_id = mscr.st.sel_id0;
    parser::feed_slice(mpar, mscr, pal, "\x1b[2;4r\x1b[4;1H\n"); // scroll rows 2..4 up by 1
    assert(mscr.st.sel_active && mscr.st.sel_id0 == reg_id);
    assert(screen::sel_abs_y0(mscr) == 1);
    assert(screen::is_selected(mscr, 0, 1) && screen::is_selected(mscr, 7, 1));
    screen::extract_selection(mscr, out);
    assert(eq_bytes(out, "reg_row2"));
}

fn test_deep_scrollback_offscreen_persistence() {
    var pal = colors::default_palette();
    var out: u8[>..] = [];

    // Deep scrollback buffer (80x24, sb_cap=2000): emit 1500 lines (>60 screens)
    var scr = screen::Screen { .. };
    screen::init(scr, 80, 24, pal.fg, pal.bg, 2000, 0);
    var par = parser::Parser { .. };

    for i in 0..1500 {
        var line: u8[>..] = [];
        if i > 0 { line.append("\r\n"); }
        line.append("deep_line_");
        let n = i;
        line.push(('0' + ((n / 1000) % 10)) as! u8);
        line.push(('0' + ((n / 100) % 10)) as! u8);
        line.push(('0' + ((n / 10) % 10)) as! u8);
        line.push(('0' + (n % 10)) as! u8);
        line.append("_payload");
        parser::feed_slice(par, scr, pal, line);
    }
    assert(scr.st.sb_count == 1476); // 1500 - 24 live rows = 1476 in scrollback
    assert(scr.st.sb_dropped == 0);

    // 1. Scroll up to lines 420..422 and select multi-line span across them
    // abs_line 420 at visible row 5 -> view_offset = 1476 - (420 - 5) = 1061
    screen::scroll_viewport(scr, 1061);
    assert(scr.st.view_offset == 1061);
    assert(screen::visible_cell(scr, 10, 5).cp == '0'); // "deep_line_0420_payload"
    assert(screen::visible_cell(scr, 12, 5).cp == '2');
    assert(screen::visible_cell(scr, 13, 5).cp == '0');

    let abs420 = screen::visible_row_to_abs(scr, 5);
    let abs422 = screen::visible_row_to_abs(scr, 7);
    assert(abs420 == 420 && abs422 == 422);
    screen::set_sel_abs(scr, screen::SEL_CHAR, 10, abs420, 13, abs422);
    let id420 = scr.st.sel_id0;
    let id422 = scr.st.sel_id1;
    let expected = "0420_payload\ndeep_line_0421_payload\ndeep_line_0422";
    screen::extract_selection(scr, out);
    assert(eq_bytes(out, expected));

    // 2. Scroll completely BEYOND viewport upward to top of scrollback (lines 0..23 visible)
    screen::scroll_viewport(scr, 1000);
    assert(scr.st.view_offset == 1476);
    assert(scr.st.sel_active && scr.st.sel_id0 == id420 && scr.st.sel_id1 == id422);
    for r in 0..24 {
        assert(!screen::is_selected(scr, 10, r as i32));
    }
    // Clipboard content MUST stay intact even while completely offscreen below viewport
    screen::extract_selection(scr, out);
    assert(eq_bytes(out, expected));

    // 3. Scroll completely BEYOND viewport downward to bottom (live lines 1476..1499 visible)
    screen::scroll_viewport(scr, -2000);
    assert(scr.st.view_offset == 0);
    assert(scr.st.sel_active && scr.st.sel_id0 == id420 && scr.st.sel_id1 == id422);
    for r in 0..24 {
        assert(!screen::is_selected(scr, 10, r as i32));
    }
    // Clipboard content MUST stay intact even while completely offscreen above viewport
    screen::extract_selection(scr, out);
    assert(eq_bytes(out, expected));

    // 4. Emit 300 MORE lines while selection is offscreen (still within sb_cap=2000, then push into live!)
    for i in 1500..1800 {
        parser::feed_slice(par, scr, pal, "\r\nextra_streamed_line");
    }
    assert(scr.st.sb_count == 1776);
    assert(scr.st.sel_active && scr.st.sel_id0 == id420 && scr.st.sel_id1 == id422);
    screen::extract_selection(scr, out);
    assert(eq_bytes(out, expected));

    // Scroll back to abs_line 420 at visible row 5 (view_offset = 1776 - 415 = 1361)
    screen::scroll_viewport(scr, 1361);
    assert(scr.st.view_offset == 1361);
    assert(!screen::is_selected(scr, 9, 5));
    assert(screen::is_selected(scr, 10, 5) && screen::is_selected(scr, 21, 5));
    assert(screen::is_selected(scr, 0, 6) && screen::is_selected(scr, 21, 6));
    assert(screen::is_selected(scr, 0, 7) && screen::is_selected(scr, 13, 7));
    assert(!screen::is_selected(scr, 14, 7));
    screen::extract_selection(scr, out);
    assert(eq_bytes(out, expected));

    // 5. Scroll away again, zoom/resize while offscreen, then scroll back -> highlight & clipboard preserved!
    screen::scroll_viewport(scr, -1361);
    assert(scr.st.view_offset == 0);
    screen::resize(scr, 40, 16);
    assert(scr.st.sel_active);
    screen::extract_selection(scr, out);
    assert(eq_bytes(out, expected));
    let new_y420 = screen::sel_abs_y0(scr);
    assert(new_y420 >= 0 && new_y420 < scr.st.sb_count);
    let back_off = scr.st.sb_count - new_y420;
    screen::scroll_viewport(scr, back_off);
    assert(screen::is_selected(scr, 10, 0));
    assert(!screen::is_selected(scr, 9, 0));
    screen::extract_selection(scr, out);
    assert(eq_bytes(out, expected));

    // 6. Partial scroll region rows pushed into deep scrollback remain reliably findable
    var pscr = screen::Screen { .. };
    screen::init(pscr, 40, 5, pal.fg, pal.bg, 100, 0);
    var ppar = parser::Parser { .. };
    parser::feed_slice(ppar, pscr, pal, "L0\r\nL1\r\nL2\r\nL3\r\nL4");
    parser::feed_slice(ppar, pscr, pal, "\x1b[2;4r\x1b[4;1H\n"); // reorders live_line_ids
    parser::feed_slice(ppar, pscr, pal, "\x1b[r\x1b[5;1H\r\ntarget_nonmono\r\na1\r\na2\r\na3\r\na4\r\na5");
    assert(pscr.st.sb_count >= 6);
    // Select "target_nonmono" in scrollback even though earlier rows had partial-region IDs
    let tgt_abs = pscr.st.sb_count - 1;
    assert(screen::history_cell(pscr, tgt_abs, 0).cp == 't');
    screen::set_sel_abs(pscr, screen::SEL_CHAR, 0, tgt_abs, 13, tgt_abs);
    screen::scroll_viewport(pscr, 4);
    screen::scroll_viewport(pscr, -4);
    assert(pscr.st.sel_active);
    screen::extract_selection(pscr, out);
    assert(eq_bytes(out, "target_nonmono"));
}

fn test_engine_scroll_down_alt_screen_and_live_invalidation() {
    let pal = colors::default_palette();
    var out: u8[>..] = [];

    // 1. Full-screen scroll_down (\x1b[2T) + subsequent scrollback push must keep monotonic tracking safe
    var s1 = screen::Screen { .. };
    screen::init(s1, 60, 10, pal.fg, pal.bg, 500, 0);
    var p1 = parser::Parser { .. };
    parser::init(p1, false);
    for n in 1..19 {
        var line: u8[>..] = [];
        line.append("Row ");
        line.push(('0' + (n / 10)) as! u8);
        line.push(('0' + (n % 10)) as! u8);
        line.append(" payload\r\n");
        parser::feed_slice(p1, s1, pal, line);
    }
    let abs_live = s1.st.sb_count + 4;
    screen::set_sel_abs(s1, screen::SEL_CHAR, 0, abs_live, 13, abs_live);
    var orig: u8[>..] = [];
    screen::extract_selection(s1, orig);
    assert(s1.st.sel_active && orig.len > 0);
    parser::feed_slice(p1, s1, pal, "\x1b[2T");
    for n in 19..80 {
        var line: u8[>..] = [];
        line.append("More ");
        line.push(('0' + (n / 10)) as! u8);
        line.push(('0' + (n % 10)) as! u8);
        line.append("\r\n");
        parser::feed_slice(p1, s1, pal, line);
    }
    assert(s1.st.sel_active);
    assert(!s1.st.sb_ids_monotonic);
    assert(screen::sel_abs_y0(s1) >= 0);
    screen::extract_selection(s1, out);
    assert(eq_bytes(out, orig));

    // Scroll far offscreen below (top of scrollback) and offscreen above (live bottom), then back
    let target_abs = screen::sel_abs_y0(s1);
    screen::scroll_viewport(s1, s1.st.sb_count);
    assert(screen::abs_to_visible_row(s1, target_abs) >= s1.st.rows);
    assert(s1.st.sel_active);
    screen::scroll_viewport(s1, -s1.st.sb_count);
    assert(screen::abs_to_visible_row(s1, target_abs) < 0);
    assert(s1.st.sel_active);
    let delta_to_view = s1.st.sb_count - target_abs + 2;
    screen::scroll_viewport(s1, delta_to_view);
    let vr = screen::abs_to_visible_row(s1, target_abs);
    assert(vr >= 0 && vr < s1.st.rows);
    assert(screen::is_selected(s1, 0, vr) && screen::is_selected(s1, 13, vr));
    screen::extract_selection(s1, out);
    assert(eq_bytes(out, orig));

    // 2. Entering and leaving alternate screen (Micro/OpenCode/Antigravity CLI) preserves primary selection
    parser::feed_slice(p1, s1, pal, "\x1b[?1049h\x1b[?1002h\x1b[?1003h\x1b[?1006h\x1b[2JTUI screen\r\n");
    assert(s1.st.alt_screen && !s1.st.sel_active);
    parser::feed_slice(p1, s1, pal, "\x1b[?1049l");
    assert(!s1.st.alt_screen && s1.st.sel_active);
    screen::extract_selection(s1, out);
    assert(eq_bytes(out, orig));

    // 3. Alt-screen mouse-tracking app updates:
    //    - Unrelated row/spinner writes preserve selection
    //    - Identical text repaint preserves selection
    //    - Overwriting selected cells with different text clears stale highlight
    var s2 = screen::Screen { .. };
    screen::init(s2, 60, 12, pal.fg, pal.bg, 500, 0);
    var p2 = parser::Parser { .. };
    parser::init(p2, false);
    parser::feed_slice(p2, s2, pal, "\x1b[?1049h\x1b[2J\x1b[5;1HLine 005: micro text\x1b[12;1Hstatus: idle");
    screen::set_sel_abs(s2, screen::SEL_CHAR, 0, 4, 15, 4);
    screen::extract_selection(s2, out);
    assert(s2.st.sel_active && eq_bytes(out, "Line 005: micro"));

    // Spinner/status bar update on row 11 must NOT clear row 4 selection
    parser::feed_slice(p2, s2, pal, "\x1b[12;9Hspin");
    assert(s2.st.sel_active);
    screen::extract_selection(s2, out);
    assert(eq_bytes(out, "Line 005: micro"));

    // Identical repaint over row 4 must NOT clear row 4 selection
    parser::feed_slice(p2, s2, pal, "\x1b[5;1HLine 005: micro text");
    assert(s2.st.sel_active && screen::is_selected(s2, 2, 4));

    // Scrolling content via CUP overwrite with DIFFERENT text must clear stale highlight
    parser::feed_slice(p2, s2, pal, "\x1b[5;1HLine 055: OTHER TEXT");
    assert(!s2.st.sel_active);

    // 4. DECSET ?1007 alternate scroll mode tracking
    parser::feed_slice(p2, s2, pal, "\x1b[?1007l");
    assert(!s2.st.alt_scroll_mode);
    parser::feed_slice(p2, s2, pal, "\x1b[?1007h");
    assert(s2.st.alt_scroll_mode);
}

fn test_reset_sgr_and_fastfetch_stream_continuity() {
    var pal = colors::default_palette();
    var scr = screen::Screen { .. };
    screen::init(scr, 40, 4, pal.fg, pal.bg, 20, 0);
    var par = parser::Parser { .. };

    // Fastfetch and other tools start chunks with ESC[m (empty SGR reset).
    // It must not drop the remainder of the input slice.
    parser::feed_slice(par, scr, pal, "\x1b[mHello\x1b[0m World\r\n\x1b[m\x1b[38;2;1;2;3mColor\r\n");
    assert(screen::visible_cell(scr, 0, 0).cp == 'H');
    assert(screen::visible_cell(scr, 6, 0).cp == 'W');
    assert(screen::visible_cell(scr, 0, 1).cp == 'C');
    assert(screen::visible_cell(scr, 0, 1).fg == 0x010203);
    assert(scr.st.cx == 0 && scr.st.cy == 2);

    // CSI G value positioning (fastfetch uses it for aligned values).
    scr.st.cx = 0; scr.st.cy = 2;
    parser::feed_slice(par, scr, pal, "\x1b[10GVal");
    assert(screen::visible_cell(scr, 9, 2).cp == 'V');
    assert(screen::visible_cell(scr, 11, 2).cp == 'l');
}

fn test_color_glyph_emoji_and_premultiplied_blend() {
    // BGRA color bitmap sampling must use a byte stride, not a pixel stride.
    let bmp = sys::calloc(4, 8);
    assert(bmp != 0);
    sys::wr_u32(bmp, 0, 0x80112233);
    sys::wr_u32(bmp, 4, 0x80445566);
    sys::wr_u32(bmp, 8, 0x11223344);
    sys::wr_u32(bmp, 12, 0xAACCEEFF);
    assert(render::color_pixel(bmp, 8, 1, 1) == 0xAACCEEFF);
    assert(render::color_pixel(bmp, 8, 0, 1) == 0x11223344);
    sys::free(bmp);

    // Use the default terminal font conditions so glyph lookup is active.
    let r = font::init("JetBrains Mono", 10, 96, 0);
    assert(r == 0);
    let cps: u32[5] = [0x1F4C1, 0x1F381, 0x1F4CB, 0x2764, 0x2B50];
    for i in 0..5 {
        let g = font::get_glyph(cps[i], 0);
        assert(g != 0);
        assert(sys::rd_i32(g, 0) > 0 && sys::rd_i32(g, 4) > 0);
        assert(sys::rd_u8(g, 24) == 1); // color glyph (BGRA)
        assert(sys::rd_u64(g, 32) != 0);
    }
    // Nerd/Freebuff PUA icons resolve through Fontconfig charset fallback to
    // an outline font (Font Awesome), not a solid Nerd Font block.
    let pua: u32[4] = [0xF07B, 0xF06B, 0xF0EA, 0xF024B];
    for i in 0..4 {
        let g = font::get_glyph(pua[i], 0);
        assert(g != 0);
        let gw = sys::rd_i32(g, 0);
        let gh = sys::rd_i32(g, 4);
        let stride = sys::rd_i32(g, 8);
        let gp = sys::rd_u64(g, 32);
        assert(gw > 0 && gh > 0 && gp != 0);
        var zero = 0;
        var solid = 0;
        let total = stride * gh;
        var k = 0;
        while k < total {
            if sys::rd_u8(gp, k) == 0 { zero += 1; } else { solid += 1; }
            k += 1;
        }
        assert(zero > 0 && solid > 0);
    }
    font::close();

    // FreeType color bitmaps are premultiplied BGRA: over white, a 50% alpha
    // source (B=20,G=40,R=60,A=128) must lighten to (R=187,G=167,B=147).
    assert(render::blend_premul_pixel(0x803C2814, 0xFFFFFFFF) == 0xFFBBA793);
    assert(render::blend_premul_pixel(0xFF112233, 0xFFFFFFFF) == 0xFF112233);
    assert(render::blend_premul_pixel(0x00000000, 0xFF445566) == 0xFF445566);
}

fn test_titlebar_hit_testing() {
    let w: i32 = 1024;
    let th: i32 = 28;
    assert(renderer::hit_test_title_button(-1, 10, w, th) == renderer::BTN_NONE);
    assert(renderer::hit_test_title_button(0, -1, w, th) == renderer::BTN_NONE);
    assert(renderer::hit_test_title_button(0, th, w, th) == renderer::BTN_NONE);
    assert(renderer::hit_test_title_button(w, 10, w, th) == renderer::BTN_NONE);
    assert(renderer::hit_test_title_button(0, 0, w, th) == renderer::BTN_NONE);
    assert(renderer::hit_test_title_button(w - 3 * 38 - 1, 14, w, th) == renderer::BTN_NONE);
    assert(renderer::hit_test_title_button(w - 3 * 38, 0, w, th) == renderer::BTN_MIN);
    assert(renderer::hit_test_title_button(w - 3 * 38, th - 1, w, th) == renderer::BTN_MIN);
    assert(renderer::hit_test_title_button(w - 2 * 38 - 1, 14, w, th) == renderer::BTN_MIN);
    assert(renderer::hit_test_title_button(w - 2 * 38, 14, w, th) == renderer::BTN_MAX);
    assert(renderer::hit_test_title_button(w - 38 - 1, 14, w, th) == renderer::BTN_MAX);
    assert(renderer::hit_test_title_button(w - 38, 0, w, th) == renderer::BTN_CLOSE);
    assert(renderer::hit_test_title_button(w - 1, th - 1, w, th) == renderer::BTN_CLOSE);
    // All three controls are reachable at the logical edge regardless of DPI.
    assert(renderer::hit_test_title_button(w - 3 * 38 + 10, 10, w, th) == renderer::BTN_MIN);
    assert(renderer::hit_test_title_button(w - 2 * 38 + 10, 10, w, th) == renderer::BTN_MAX);
    assert(renderer::hit_test_title_button(w - 38 + 10, 10, w, th) == renderer::BTN_CLOSE);
}

fn test_cursor_scale_and_hotspots() {
    // Theme cursor buffers loaded at size*scale use buffer_scale and divide
    // the buffer-pixel hotspot into surface-local coordinates.
    assert(wl::cursor_scaled_hotspot(4, 2) == 2);
    assert(wl::cursor_scaled_hotspot(5, 2) == 2);
    assert(wl::cursor_scaled_hotspot(7, 1) == 7);
    assert(wl::cursor_scaled_hotspot(9, 0) == 9);
    assert(wl::cursor_buffer_scale_for(48, 48, 2) == 2);
    assert(wl::cursor_buffer_scale_for(45, 45, 2) == 1);
    assert(wl::cursor_buffer_scale_for(96, 96, 3) == 3);
    assert(wl::cursor_buffer_scale_for(48, 48, 1) == 1);
    // Built-in fallback hotspots stay in logical pixels at 2x scale.
    let hx0, hy0 = wl::cursor_builtin_hotspot(0, 48, 2);
    assert(hx0 == 11 && hy0 == 12);
    let hx1, hy1 = wl::cursor_builtin_hotspot(1, 48, 2);
    assert(hx1 == 2 && hy1 == 2);
    let hx2, hy2 = wl::cursor_builtin_hotspot(2, 48, 2);
    assert(hx2 == 8 && hy2 == 5);
}

fn test_zoom_glyph_cache_invalidation() {
    assert(font::init("JetBrains Mono", 10, 96, 0) == 0);
    let w10 = font::cell_width();
    let h10 = font::cell_height();
    let gen10 = font::generation();
    let g10 = font::get_glyph('M', 0);
    assert(g10 != 0);
    let gw10 = sys::rd_i32(g10, 0);
    let gh10 = sys::rd_i32(g10, 4);
    assert(gw10 > 0 && gh10 > 0);

    // First zoom must not return the cached 10pt embedded ASCII glyph.
    assert(font::resize(20, 96) == 0);
    assert(font::generation() != gen10);
    assert(font::cell_width() > w10);
    let g20 = font::get_glyph('M', 0);
    assert(g20 != 0);
    assert(sys::rd_i32(g20, 0) > gw10 || sys::rd_i32(g20, 4) > gh10);

    // Rapid zoom must keep metrics and raster sizes consistent for every step.
    let sizes: i32[8] = [6, 9, 12, 18, 24, 14, 10, 32];
    var prev_gen = font::generation();
    for i in 0..8 {
        assert(font::resize(sizes[i], 96) == 0);
        assert(font::generation() != prev_gen);
        prev_gen = font::generation();
        assert(font::cell_width() > 0 && font::cell_height() > 0);
        let g = font::get_glyph('M', 0);
        assert(g != 0);
        assert(sys::rd_i32(g, 0) > 0 && sys::rd_i32(g, 4) > 0);
    }

    // Return to the original size: embedded metrics and glyph must match exactly.
    assert(font::resize(10, 96) == 0);
    assert(font::cell_width() == w10 && font::cell_height() == h10);
    let gb = font::get_glyph('M', 0);
    assert(gb != 0);
    assert(sys::rd_i32(gb, 0) == gw10 && sys::rd_i32(gb, 4) == gh10);
    font::close();
}

fn test_render_paint_cache_invalidation() {
    renderer::paint_prepare(80, 24, 8, 16, 1);
    renderer::paint_set(0, 0, 80);
    assert(renderer::paint_get(0, 0, 80));
    renderer::paint_prepare(80, 24, 8, 16, 1);
    assert(renderer::paint_get(0, 0, 80));
    // Cell metric change (zoom) must invalidate cached painted-cell bits.
    renderer::paint_prepare(80, 24, 9, 18, 1);
    assert(!renderer::paint_get(0, 0, 80));
    renderer::paint_set(0, 0, 80);
    renderer::paint_prepare(80, 24, 9, 18, 2);
    assert(!renderer::paint_get(0, 0, 80));
    renderer::paint_set(1, 1, 80);
    renderer::paint_reset();
    assert(!renderer::paint_get(1, 1, 80));
}

fn test_sgr_mouse_encoding_and_drag_codes() {
    var pal = colors::default_palette();
    var scr = screen::Screen { .. };
    screen::init(scr, 20, 5, pal.fg, pal.bg, 20, 0);
    var par = parser::Parser { .. };
    var out: u8[>..] = [];

    // Application mouse mode off: no output.
    input::encode_mouse(out, scr, 0, 2, 3, true);
    assert(out.len == 0);

    // DEC mouse tracking modes are independent (crossterm/ratatui send all).
    parser::feed_slice(par, scr, pal, "\x1b[?1000h\x1b[?1002h\x1b[?1003h");
    assert(scr.st.mouse_mode == 1003);
    parser::feed_slice(par, scr, pal, "\x1b[?1003l");
    assert(scr.st.mouse_mode == 1002);
    parser::feed_slice(par, scr, pal, "\x1b[?1000h\x1b[?1002l");
    assert(scr.st.mouse_mode == 1000);
    parser::feed_slice(par, scr, pal, "\x1b[?1000l");
    assert(scr.st.mouse_mode == 0);
    scr.st.mouse_mode = 1002;
    scr.st.mouse_sgr = true;
    input::encode_mouse(out, scr, 0, 2, 3, true);
    assert(eq_bytes(out, "\x1b[<0;3;4M"));
    // Drag motion carries button + 32 and uses final 'M'.
    input::encode_mouse(out, scr, 32, 4, 3, true);
    assert(eq_bytes(out, "\x1b[<32;5;4M"));
    input::encode_mouse(out, scr, 0, 4, 3, false);
    assert(eq_bytes(out, "\x1b[<0;5;4m"));
    // Any-motion mode without a button uses code 35.
    input::encode_mouse(out, scr, 35, 1, 2, true);
    assert(eq_bytes(out, "\x1b[<35;2;3M"));

    // SGR-Pixels (1016): pixel coordinates, clamped to non-negative.
    parser::feed_slice(par, scr, pal, "\x1b[?1016h");
    assert(scr.st.mouse_pixels);
    input::encode_mouse_xy(out, scr, 0, 2, 3, 17, 25, 0, true);
    assert(eq_bytes(out, "\x1b[<0;18;26M"));
    input::encode_mouse_xy(out, scr, 32, 4, 5, -2, -3, 0, true);
    assert(eq_bytes(out, "\x1b[<32;1;1M"));
    input::encode_mouse_xy(out, scr, 0, 4, 5, 17, 25, 0, false);
    assert(eq_bytes(out, "\x1b[<0;18;26m"));
    parser::feed_slice(par, scr, pal, "\x1b[?1016l");
    input::encode_mouse_xy(out, scr, 0, 2, 3, 17, 25, 0, true);
    assert(eq_bytes(out, "\x1b[<0;3;4M"));

    // Modifier bits for both press and drag.
    input::encode_mouse_xy(out, scr, 0, 2, 3, 0, 0, ffi::MOD_CTRL, true);
    assert(eq_bytes(out, "\x1b[<16;3;4M"));
    input::encode_mouse_xy(out, scr, 32, 2, 3, 0, 0, ffi::MOD_SHIFT | ffi::MOD_ALT, true);
    assert(eq_bytes(out, "\x1b[<44;3;4M"));

    // Legacy X10 encoding: press, drag motion, release.
    scr.st.mouse_sgr = false;
    input::encode_mouse(out, scr, 0, 2, 3, true);
    assert(out.len == 6 && out[0] == 0x1B && out[1] == '[' && out[2] == 'M' && out[3] == 32 && out[4] == 35 && out[5] == 36);
    input::encode_mouse(out, scr, 32, 3, 3, true);
    assert(out.len == 6 && out[3] == 64 && out[4] == 36 && out[5] == 36);
    input::encode_mouse(out, scr, 0, 3, 3, false);
    assert(out.len == 6 && out[3] == 35 && out[4] == 36 && out[5] == 36);
}

fn test_fastfetch_colored_stream_and_scrollback() {
    var pal = colors::default_palette();
    var scr = screen::Screen { .. };
    screen::init(scr, 127, 33, pal.fg, pal.bg, 100, 0);
    var par = parser::Parser { .. };

    // Representative colored Fastfetch stream: 35 CRLF lines, 24-bit SGR,
    // section bars, and CSI 59G column alignment at 127x33.
    var line: u8[>..] = [];
    var all: u8[>..] = [];
    for row in 0..35 {
        line.clear();
        line.append("\x1b[m\x1b[38;2;23;147;209m'ooo'\x1b[m\x1b[59G\x1b[38;2;233;233;237m");
        if row == 5 {
            line.append("\x1b[38;2;117;191;255m━━━\x1b[38;2;52;52;59m───\x1b[m 36%");
        } else {
            line.append("value-");
            line.push((48 + ((row / 10) % 10)) as! u8);
            line.push((48 + (row % 10)) as! u8);
        }
        line.append("\r\n");
        all.append(line[..]);
    }
    parser::feed_slice(par, scr, pal, all[..]);

    // 35 lines in a 33-row grid scroll 3 lines into scrollback: live row 0 is
    // output line 3, live row 2 is output line 5 (the section bar).
    assert(scr.st.sb_count >= 3);
    let c0 = screen::visible_cell(scr, 58, 0); // text after CSI 59G = col 58 (0-based)
    assert(c0.cp == 'v');
    assert(c0.fg == 0xE9E9ED);
    assert(screen::visible_cell(scr, 0, 0).cp == 39);
    let bar = screen::visible_cell(scr, 58, 2);
    assert(bar.cp == 0x2501);
    assert(bar.fg == 0x75BFFF);
    let bar_gray = screen::visible_cell(scr, 61, 2);
    assert(bar_gray.cp == 0x2500);
    assert(bar_gray.fg == 0x34343B);
    let pct = screen::visible_cell(scr, 65, 2);
    assert(pct.cp == '3');
    // Scrollback holds the first three lines intact.
    screen::scroll_viewport(scr, 3);
    assert(screen::visible_cell(scr, 0, 0).cp == 39);
    assert(screen::visible_cell(scr, 58, 0).cp == 'v');
    screen::scroll_viewport(scr, -3);
}

fn main() {
    test_utf8_decoding();
    test_osc7_and_osc133_prompt_jumps();
    test_search_url_and_unicode_modes();
    test_mouse_selection_modes();
    test_shortcuts_and_goosy_ini();
    test_fastfetch_alignment_and_box_drawing();
    test_underlines_hyperlinks_and_reflow();
    test_agy_escape_sequences_and_state();
    test_rendering_glitches_and_unicode_width();
    test_crlf_paste_and_resize_preservation();
    test_kitty_keyboard_protocol();
    test_command_output_selection_and_combining();
    test_selection_scroll_and_multiscreen();
    test_maximize_restore_preservation();
    test_autoscroll_and_upward_line_selection();
    test_sidebar_exact_character_selection();
    test_antigravity_link_opening();
    test_osc_utf8_title_and_zoom_reflow();
    test_selection_anchoring_output_resize_zoom();
    test_deep_scrollback_offscreen_persistence();
    test_engine_scroll_down_alt_screen_and_live_invalidation();
    test_reset_sgr_and_fastfetch_stream_continuity();
    test_color_glyph_emoji_and_premultiplied_blend();
    test_titlebar_hit_testing();
    test_cursor_scale_and_hotspots();
    test_zoom_glyph_cache_invalidation();
    test_render_paint_cache_invalidation();
    test_sgr_mouse_encoding_and_drag_codes();
    test_fastfetch_colored_stream_and_scrollback();
    print("goosy: all Goose unit tests passed");
}
