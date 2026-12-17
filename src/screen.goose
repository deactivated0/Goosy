// Goosy — Terminal Screen Grid, Alternate Buffer, Bounded Scrollback,
// Selection Modes (Char, Block, Word, Quote, Line), OSC 7 CWD & OSC 133 Prompts

namespace screen;

import src.colors;
import src.utf8;

let ATTR_BOLD: u16      = 1;
let ATTR_ITALIC: u16    = 2;
let ATTR_UNDERLINE: u16 = 4;
let ATTR_BLINK: u16     = 8;
let ATTR_INVERSE: u16   = 16;
let ATTR_STRIKE: u16    = 32;
let ATTR_DIM: u16       = 64;
let ATTR_HIDDEN: u16    = 128;

let UL_NONE: u8   = 0;
let UL_SINGLE: u8 = 1;
let UL_DOUBLE: u8 = 2;
let UL_CURLY: u8  = 3;
let UL_DOTTED: u8 = 4;
let UL_DASHED: u8 = 5;

let CELL_WIDE_CONT: u8  = 1;

let SEL_CHAR: i32  = 0;
let SEL_BLOCK: i32 = 1;
let SEL_WORD: i32  = 2;
let SEL_QUOTE: i32 = 3;
let SEL_LINE: i32  = 4;

let MAX_COLS: i32 = 512;
let MAX_ROWS: i32 = 256;

struct Cell {
    cp: u32 = 0x20,
    combining: u32 = 0,
    fg: u32 = 0xEAEAEA,
    bg: u32 = 0x000000,
    attrs: u16 = 0,
    width: u8 = 1,
    flags: u8 = 0,
    ul_style: u8 = 0,
    ul_color: u32 = 0,
    link_id: u32 = 0,
}

// Compact 16-byte internal cell; rare extras (combining, underline color and
// link id) live in a small interned table referenced by w3.
struct PCell {
    w0: u32 = 0x00200020,
    w1: u32 = 0,
    w2: u32 = 0,
    w3: u32 = 0,
}

var g_ex_comb: u32[>..] = [];
var g_ex_ulc: u32[>..] = [];
var g_ex_link: u32[>..] = [];
var g_ex_lc: u32 = 0;
var g_ex_lu: u32 = 0;
var g_ex_ll: u32 = 0;
var g_ex_lid: u32 = 0;

fn intern_extra(comb: u32, ulc: u32, link: u32) -> u32 {
    if comb == 0 && ulc == 0 && link == 0 { return 0; }
    if g_ex_lid != 0 && comb == g_ex_lc && ulc == g_ex_lu && link == g_ex_ll { return g_ex_lid; }
    var i: i64 = 0;
    while i < g_ex_comb.len {
        if g_ex_comb[i] == comb && g_ex_ulc[i] == ulc && g_ex_link[i] == link { return (i + 1) as u32; }
        i += 1;
    }
    g_ex_comb.push(comb);
    g_ex_ulc.push(ulc);
    g_ex_link.push(link);
    let id = g_ex_comb.len as u32;
    g_ex_lc = comb; g_ex_lu = ulc; g_ex_ll = link; g_ex_lid = id;
    return id;
}

inline fn pc_extra(c: PCell) -> u32 { return c.w3; }
inline fn pc_cp(c: PCell) -> u32 { return c.w0 & 0x1FFFFF; }
inline fn pc_width(c: PCell) -> u8 { return ((c.w0 >> 21) & 3) as! u8; }
inline fn pc_flags(c: PCell) -> u8 { return ((c.w0 >> 23) & 1) as! u8; }
inline fn pc_attrs(c: PCell) -> u16 { return ((c.w0 >> 24) & 0xFF) as! u16; }
inline fn pc_fg(c: PCell) -> u32 { return c.w1 & 0xFFFFFF; }
inline fn pc_ul_style(c: PCell) -> u8 { return ((c.w1 >> 24) & 7) as! u8; }
inline fn pc_bg(c: PCell) -> u32 { return c.w2 & 0xFFFFFF; }
inline fn pc_combining(c: PCell) -> u32 {
    let ex = c.w3;
    if ex == 0 { return 0; }
    let idx = (ex - 1) as i64;
    if idx >= g_ex_comb.len { return 0; }
    return g_ex_comb[idx];
}
inline fn pc_ul_color(c: PCell) -> u32 {
    let ex = c.w3;
    if ex == 0 { return 0; }
    let idx = (ex - 1) as i64;
    if idx >= g_ex_ulc.len { return 0; }
    return g_ex_ulc[idx];
}
inline fn pc_link(c: PCell) -> u32 {
    let ex = c.w3;
    if ex == 0 { return 0; }
    let idx = (ex - 1) as i64;
    if idx >= g_ex_link.len { return 0; }
    return g_ex_link[idx];
}

inline fn pc_from_cell(c: Cell) -> PCell {
    return PCell {
        w0: (c.cp & 0x1FFFFF) | (((c.width as u32) & 3) << 21) |
            (((c.flags as u32) & 1) << 23) | (((c.attrs as u32) & 0xFF) << 24),
        w1: (c.fg & 0xFFFFFF) | (((c.ul_style as u32) & 7) << 24),
        w2: c.bg & 0xFFFFFF,
        w3: intern_extra(c.combining, c.ul_color, c.link_id),
    };
}

inline fn pc_unpack(c: PCell) -> Cell {
    return Cell {
        cp: pc_cp(c), combining: pc_combining(c), fg: pc_fg(c), bg: pc_bg(c),
        attrs: pc_attrs(c), width: pc_width(c), flags: pc_flags(c),
        ul_style: pc_ul_style(c), ul_color: pc_ul_color(c), link_id: pc_link(c),
    };
}

inline fn blank_pcell_fb(fg: u32, bg: u32) -> PCell {
    return PCell {
        w0: 0x00200020,
        w1: fg & 0xFFFFFF,
        w2: bg & 0xFFFFFF,
        w3: 0,
    };
}

inline fn blank_pcell(s: Screen&) -> PCell {
    return blank_pcell_fb(s.st.default_fg, s.st.default_bg);
}

extern "libc.so.6" {
    fn screen_memcpy(dst: u64, src: u64, n: u64) -> u64 = "memcpy";
    fn screen_memmove(dst: u64, src: u64, n: u64) -> u64 = "memmove";
    fn screen_memchr(s: const PCell &, ch: i32, n: u64) -> u64 = "memchr";
}

let CELL_BYTES: u64 = 16;

var g_fill_row: PCell[>..] = [];
var g_fill_ptr: u64 = 0;
var g_fill_fg: u32 = 0xFFFFFFFF;
var g_fill_bg: u32 = 0xFFFFFFFF;

inline fn cell_ptr_at(cells: PCell[:], idx: i64) -> u64 {
    if idx < 0 || idx >= cells.len { return 0; }
    let b = (pc_cp(cells[idx]) & 0xFF) as i32;
    return screen_memchr(cells[idx], b, 1);
}

struct SavedSel {
    active: bool = false,
    mode: i32 = 0,
    id0: i64 = 0,
    x0: i32 = 0,
    id1: i64 = 0,
    x1: i32 = 0,
    anchor_id0: i64 = 0,
    anchor_x0: i32 = 0,
    anchor_id1: i64 = 0,
    anchor_x1: i32 = 0,
}

struct ScreenState {
    cols: i32 = 80,
    rows: i32 = 24,
    grid_offset: i32 = 0,
    cx: i32 = 0,
    cy: i32 = 0,
    saved_cx: i32 = 0,
    saved_cy: i32 = 0,
    saved_fg: u32 = 0xEAEAEA,
    saved_bg: u32 = 0x000000,
    saved_attrs: u16 = 0,
    saved_ul_style: u8 = 0,
    saved_ul_color: u32 = 0,
    saved_autowrap: bool = true,
    saved_origin_mode: bool = false,
    alt_saved_cx: i32 = 0,
    alt_saved_cy: i32 = 0,
    alt_saved_fg: u32 = 0xEAEAEA,
    alt_saved_bg: u32 = 0x000000,
    alt_saved_attrs: u16 = 0,
    alt_saved_ul_style: u8 = 0,
    alt_saved_ul_color: u32 = 0,
    alt_saved_autowrap: bool = true,
    alt_saved_origin_mode: bool = false,
    wrap_pending: bool = false,
    scroll_top: i32 = 0,
    scroll_bottom: i32 = 23,
    cur_fg: u32 = 0xEAEAEA,
    cur_bg: u32 = 0x000000,
    cur_attrs: u16 = 0,
    cur_ul_style: u8 = 0,
    cur_ul_color: u32 = 0,
    cur_link_id: u32 = 0,
    has_wide_cells: bool = false,
    default_fg: u32 = 0xEAEAEA,
    default_bg: u32 = 0x000000,
    alt_screen: bool = false,
    cursor_visible: bool = true,
    cursor_style: i32 = 0,
    app_cursor: bool = false,
    bracketed_paste: bool = false,
    autowrap: bool = true,
    origin_mode: bool = false,
    mouse_mode: i32 = 0,
    mouse_sgr: bool = false,
    mouse_pixels: bool = false,
    mouse_modes: u8 = 0,
    alt_scroll_mode: bool = true,
    kitty_keyboard_flags: i32 = 0,
    kitty_keyboard_stack: i32[..16] = [],
    full_redraw_frames: i32 = 2,
    title_dirty: bool = false,
    title: u8[..256] = "Goosy",
    cwd: u8[..512] = "",
    sb_cap_lines: i32 = 4000,
    sb_cols: i32 = 80,
    sb_head: i32 = 0,
    sb_count: i32 = 0,
    sb_dropped: i64 = 0,
    sb_ids_monotonic: bool = true,
    live_ids_reordered: bool = false,
    next_line_id: i64 = 1,
    view_offset: i32 = 0,
    // Selection state anchored to stable scrollback/live line IDs and columns
    sel_active: bool = false,
    sel_mode: i32 = 0, // SEL_CHAR, SEL_BLOCK, SEL_WORD, SEL_QUOTE, SEL_LINE
    sel_id0: i64 = 0,
    sel_x0: i32 = 0,
    sel_id1: i64 = 0,
    sel_x1: i32 = 0,
    sel_anchor_id0: i64 = 0,
    sel_anchor_x0: i32 = 0,
    sel_anchor_id1: i64 = 0,
    sel_anchor_x1: i32 = 0,
    sel_cache_valid: bool = false,
    sel_cache_mode: i32 = -1,
    sel_cache_x0: i32 = 0,
    sel_cache_y0: i32 = 0,
    sel_cache_x1: i32 = 0,
    sel_cache_y1: i32 = 0,
    sel_cache_left: i32 = 0,
    sel_cache_right: i32 = 0,
    // Saved per-buffer selection state across alternate screen transitions
    pri_sel: SavedSel = SavedSel { .. },
    alt_sel: SavedSel = SavedSel { .. },
    ring_rows: i32 = 0,
    saved_grid_offset: i32 = 0,
}

root struct Screen {
    st: ScreenState = ScreenState { .. },

    // Resizable arrays owned by the root struct
    cells: PCell[>..] = [],
    live_line_ids: i64[>..] = [],
    alt_line_ids: i64[>..] = [],
    sb_line_ids: i64[>..] = [],
    dirty_rows: u8[>..] = [],
    tab_stops: u8[>..] = [],
    prompt_rows: u8[>..] = [],
    sb_prompt_rows: u8[>..] = [],
    wrapped_rows: u8[>..] = [],
    plain_rows: u8[>..] = [],
    row_blank: u8[>..] = [],
    row_used: u16[>..] = [],
    sb_wrapped_rows: u8[>..] = [],
    hyperlinks: u8[>..] = [],
    hyperlink_offsets: i32[>..] = [],
    hyperlink_lengths: i32[>..] = [],
    reply_buf: u8[>..] = [],
}

fn add_hyperlink(s: Screen&, url: const u8[:]) -> u32 {
    if url.len == 0 { return 0; }
    let id = (s.hyperlink_offsets.len as u32) + 1;
    let off = s.hyperlinks.len as i32;
    s.hyperlink_offsets.push(off);
    s.hyperlink_lengths.push(url.len as i32);
    for i in 0..url.len { s.hyperlinks.push(url[i]); }
    return id;
}

fn get_hyperlink(s: Screen&, id: u32, out: u8[>..]&) -> bool {
    out.clear();
    if id == 0 { return false; }
    let idx = (id - 1) as i64;
    if idx < 0 || idx >= s.hyperlink_offsets.len { return false; }
    let off = s.hyperlink_offsets[idx] as i64;
    let len = s.hyperlink_lengths[idx] as i64;
    if off < 0 || off + len > s.hyperlinks.len { return false; }
    for i in 0..len { out.push(s.hyperlinks[off + i]); }
    return true;
}

fn blank_cell_fb(fg: u32, bg: u32) -> Cell {
    return Cell { cp: 0x20, combining: 0, fg: fg, bg: bg, attrs: 0, width: 1, flags: 0, ul_style: 0, ul_color: 0, link_id: 0 };
}






inline fn cells_fill(cells: PCell[:], start_idx: i64, count: i64, fg: u32, bg: u32) {
    if count <= 0 || start_idx < 0 || start_idx + count > cells.len { return; }
    if count >= 8 {
        var tlen = count;
        if tlen > 512 { tlen = 512; }
        if g_fill_fg != fg || g_fill_bg != bg {
            g_fill_row.clear();
            g_fill_fg = fg;
            g_fill_bg = bg;
            g_fill_ptr = 0;
        }
        if g_fill_row.len < tlen {
            let blank = blank_pcell_fb(fg, bg);
            while g_fill_row.len < tlen { g_fill_row.push(blank); }
            g_fill_ptr = cell_ptr_at(g_fill_row[..], 0);
        }
        if g_fill_ptr != 0 {
            var off = start_idx;
            var rem = count;
            while rem > 0 {
                var n = rem;
                if n > tlen { n = tlen; }
                let dp = cell_ptr_at(cells, off);
                if dp == 0 { break; }
                screen_memcpy(dp, g_fill_ptr, (n as u64) * CELL_BYTES);
                off += n;
                rem -= n;
            }
            if rem <= 0 { return; }
        }
    }
    let blank = blank_pcell_fb(fg, bg);
    var i: i64 = 0;
    while i < count { cells[start_idx + i] = blank; i += 1; }
}


fn push_kitty_keyboard(s: Screen&, flags: i32) {
    if s.st.kitty_keyboard_stack.len < 16 {
        s.st.kitty_keyboard_stack.push(s.st.kitty_keyboard_flags);
    }
    s.st.kitty_keyboard_flags = flags;
}

fn pop_kitty_keyboard(s: Screen&, count: i32) {
    var n = if count <= 0 { 1 } else { count };
    while n > 0 && s.st.kitty_keyboard_stack.len > 0 {
        s.st.kitty_keyboard_flags = s.st.kitty_keyboard_stack.pop();
        n -= 1;
    }
    if s.st.kitty_keyboard_stack.len == 0 && n > 0 {
        s.st.kitty_keyboard_flags = 0;
    }
}

inline fn ring_mod_val(x: i32, m: i32) -> i32 {
    let r = x % m;
    return if r < 0 { r + m } else { r };
}

inline fn ring_mod(s: Screen&, x: i32) -> i32 {
    let m = if s.st.alt_screen { s.st.rows } else if s.st.ring_rows > 0 { s.st.ring_rows } else { s.st.rows };
    return ring_mod_val(x, m);
}

inline fn phys_row(s: Screen&, r: i32) -> i32 {
    if s.st.rows <= 0 { return 0; }
    if s.st.alt_screen {
        var ax = s.st.grid_offset + r;
        if ax >= s.st.rows { ax -= s.st.rows; }
        return s.st.ring_rows + ax;
    }
    let m = if s.st.ring_rows > 0 { s.st.ring_rows } else { s.st.rows };
    var x = s.st.grid_offset + r;
    if x >= m { x -= m; }
    return x;
}

fn normalize_grid(s: Screen&) {
    // Unified ring maps logical rows through phys_row; no compaction needed.
}

inline fn blank_cell(s: Screen&) -> Cell {
    return Cell {
        cp: 0x20, combining: 0, fg: s.st.default_fg, bg: s.st.default_bg,
        attrs: 0, width: 1, flags: 0,
        ul_style: 0, ul_color: 0, link_id: 0,
    };
}

inline fn erase_cell(s: Screen&) -> Cell {
    return Cell {
        cp: 0x20, combining: 0, fg: s.st.cur_fg, bg: s.st.cur_bg,
        attrs: 0, width: 1, flags: 0,
        ul_style: 0, ul_color: 0, link_id: 0,
    };
}

inline fn mark_row_dirty(s: Screen&, row: i32) {
    s.st.sel_cache_valid = false;
    if row >= 0 && row < s.st.rows && row < s.dirty_rows.len {
        s.dirty_rows[row] = 2;
    }
}

inline fn mark_live_row_dirty(s: Screen&, live_row: i32) {
    let vis_r = if s.st.alt_screen || s.st.view_offset == 0 { live_row } else { live_row + s.st.view_offset };
    mark_row_dirty(s, vis_r);
}

fn mark_all_dirty(s: Screen&) {
    s.st.sel_cache_valid = false;
    s.st.full_redraw_frames = 2;
    for r in 0..s.st.rows {
        if r < s.dirty_rows.len { s.dirty_rows[r] = 2; }
    }
}

fn clear_dirty(s: Screen&) {
    if s.st.full_redraw_frames > 0 { s.st.full_redraw_frames -= 1; }
    for r in 0..s.st.rows {
        if r < s.dirty_rows.len && s.dirty_rows[r] > 0 {
            s.dirty_rows[r] -= 1;
        }
    }
}

fn reset_tabs(s: Screen&) {
    s.tab_stops.clear();
    for c in 0..s.st.cols {
        let stop: u8 = if (c % 8) == 0 && c > 0 { 1 } else { 0 };
        s.tab_stops.push(stop);
    }
}

fn init(s: Screen&, cols: i32, rows: i32, fg: u32, bg: u32, sb_lines: i32, cursor_style: i32) {
    let c = if cols < 2 { 2 } else if cols > MAX_COLS { MAX_COLS } else { cols };
    let r = if rows < 2 { 2 } else if rows > MAX_ROWS { MAX_ROWS } else { rows };
    s.st.cols = c; s.st.rows = r;
    s.st.cx = 0; s.st.cy = 0;
    s.st.saved_cx = 0; s.st.saved_cy = 0;
    s.st.saved_fg = fg; s.st.saved_bg = bg; s.st.saved_attrs = 0;
    s.st.saved_ul_style = 0; s.st.saved_ul_color = 0;
    s.st.saved_autowrap = true; s.st.saved_origin_mode = false;
    s.st.alt_saved_cx = 0; s.st.alt_saved_cy = 0;
    s.st.alt_saved_fg = fg; s.st.alt_saved_bg = bg; s.st.alt_saved_attrs = 0;
    s.st.alt_saved_ul_style = 0; s.st.alt_saved_ul_color = 0;
    s.st.alt_saved_autowrap = true; s.st.alt_saved_origin_mode = false;
    s.st.wrap_pending = false;
    s.st.scroll_top = 0; s.st.scroll_bottom = r - 1;
    s.st.default_fg = fg; s.st.default_bg = bg;
    s.st.cur_fg = fg; s.st.cur_bg = bg; s.st.cur_attrs = 0;
    s.st.cur_ul_style = 0; s.st.cur_ul_color = 0; s.st.cur_link_id = 0;
    s.st.has_wide_cells = false;
    s.st.cursor_style = cursor_style;
    s.st.cursor_visible = true;
    s.st.alt_screen = false;
    s.st.app_cursor = false;
    s.st.bracketed_paste = false;
    s.st.autowrap = true;
    s.st.origin_mode = false;
    s.st.mouse_mode = 0;
    s.st.mouse_sgr = false;
    s.st.mouse_pixels = false;
    s.st.mouse_modes = 0;
    s.st.alt_scroll_mode = true;
    s.st.kitty_keyboard_flags = 0;
    s.st.kitty_keyboard_stack.clear();
    s.st.sel_active = false;
    s.st.sel_cache_valid = false;
    s.st.pri_sel.active = false;
    s.st.alt_sel.active = false;

    let total = ((r as i64) * c) * 2;
    let b = blank_pcell(s);
    s.cells.clear();
    for _ in 0..total {
        s.cells.push(b);
    }

    s.dirty_rows.clear();
    s.prompt_rows.clear();
    s.wrapped_rows.clear();
    s.plain_rows.clear();
    s.row_blank.clear();
    s.row_used.clear();
    s.live_line_ids.clear();
    s.alt_line_ids.clear();
    s.st.next_line_id = 1;
    for _ in 0..r {
        s.prompt_rows.push(0);
        s.wrapped_rows.push(0);
        s.plain_rows.push(1);
        s.row_blank.push(0);
        s.row_used.push(0);
        s.live_line_ids.push(0);
    }
    for _ in 0..r {
        s.dirty_rows.push(2);
    }
    for r0 in 0..r {
        s.live_line_ids[r0] = s.st.next_line_id;
        s.st.next_line_id += 1;
    }
    reset_tabs(s);

    s.hyperlinks.clear();
    s.hyperlink_offsets.clear();
    s.hyperlink_lengths.clear();

    let cap = if sb_lines < 0 { 0 } else if sb_lines > 100000 { 100000 } else { sb_lines };
    s.st.sb_cap_lines = cap;
    s.st.ring_rows = r;
    s.st.grid_offset = 0;
    s.st.saved_grid_offset = 0;
    s.st.sb_cols = c;
    s.st.sb_head = 0;
    s.st.sb_count = 0;
    s.st.sb_dropped = 0;
    s.st.sb_ids_monotonic = true;
    s.st.live_ids_reordered = false;
    s.st.view_offset = 0;
    s.sb_prompt_rows.clear();
    s.sb_wrapped_rows.clear();
    s.sb_line_ids.clear();
    s.st.grid_offset = 0;
    // On-demand allocation: avoid allocating up to 100,000 blank rows at startup.
    // Rows are grown dynamically in push_scrollback_row, saving ~20 MB idle RSS and cutting startup time.
    s.st.full_redraw_frames = 2;
}

fn clamp_cursor(s: Screen&) {
    if s.st.cx < 0 { s.st.cx = 0; }
    if s.st.cx >= s.st.cols { s.st.cx = s.st.cols - 1; }
    let min_y = if s.st.origin_mode { s.st.scroll_top } else { 0 };
    let max_y = if s.st.origin_mode { s.st.scroll_bottom } else { s.st.rows - 1 };
    if s.st.cy < min_y { s.st.cy = min_y; }
    if s.st.cy > max_y { s.st.cy = max_y; }
}

fn save_cursor(s: Screen&) {
    s.st.saved_cx = s.st.cx;
    s.st.saved_cy = s.st.cy;
    s.st.saved_fg = s.st.cur_fg;
    s.st.saved_bg = s.st.cur_bg;
    s.st.saved_attrs = s.st.cur_attrs;
    s.st.saved_ul_style = s.st.cur_ul_style;
    s.st.saved_ul_color = s.st.cur_ul_color;
    s.st.saved_autowrap = s.st.autowrap;
    s.st.saved_origin_mode = s.st.origin_mode;
}

fn restore_cursor(s: Screen&) {
    s.st.cx = s.st.saved_cx;
    s.st.cy = s.st.saved_cy;
    s.st.cur_fg = s.st.saved_fg;
    s.st.cur_bg = s.st.saved_bg;
    s.st.cur_attrs = s.st.saved_attrs;
    s.st.cur_ul_style = s.st.saved_ul_style;
    s.st.cur_ul_color = s.st.saved_ul_color;
    s.st.autowrap = s.st.saved_autowrap;
    s.st.origin_mode = s.st.saved_origin_mode;
    s.st.wrap_pending = false;
    clamp_cursor(s);
}

fn clean_wide_boundary(s: Screen&, base: i64, col: i32) {
    if col < 0 || col >= s.st.cols { return; }
    let idx = base + col;
    if idx < 0 || idx >= s.cells.len { return; }
    let prow = (base / s.st.cols) as i32;
    materialize_row(s, prow);
    if prow >= 0 && prow < s.plain_rows.len { s.plain_rows[prow] = 0; }
    let pcell = s.cells[idx];
    if pc_flags(pcell) == CELL_WIDE_CONT {
        if col > 0 {
            let left_idx = base + (col - 1);
            if left_idx >= 0 && left_idx < s.cells.len {
                s.cells[left_idx] = pc_from_cell(erase_cell(s));
            }
        }
    } else if pc_width(pcell) == 2 {
        if col + 1 < s.st.cols {
            let right_idx = base + (col + 1);
            if right_idx >= 0 && right_idx < s.cells.len {
                s.cells[right_idx] = pc_from_cell(erase_cell(s));
            }
        }
    }
}

fn set_cursor(s: Screen&, x: i32, y: i32) {
    mark_row_dirty(s, s.st.cy);
    s.st.cx = x; s.st.cy = y;
    s.st.wrap_pending = false;
    clamp_cursor(s);
    mark_row_dirty(s, s.st.cy);
}

fn mark_prompt_row(s: Screen&) {
    if !s.st.alt_screen && s.st.cy >= 0 && s.st.cy < s.st.rows {
        let pr = phys_row(s, s.st.cy);
        if pr < s.prompt_rows.len {
            s.prompt_rows[pr] = 1;
        }
    }
}

fn line_id_at_abs(s: Screen&, abs_line: i32) -> i64 {
    if s.st.alt_screen {
        if abs_line < 0 || abs_line >= s.st.rows { return 0; }
        let pr = phys_row(s, abs_line);
        return if pr < s.live_line_ids.len { s.live_line_ids[pr] } else { 0 };
    }
    if abs_line < 0 || abs_line >= s.st.sb_count + s.st.rows { return 0; }
    if abs_line < s.st.sb_count {
        let lidx = (s.st.sb_head + abs_line) % s.st.sb_cap_lines;
        return if lidx < s.sb_line_ids.len { s.sb_line_ids[lidx] } else { 0 };
    }
    let lr = abs_line - s.st.sb_count;
    let pr = phys_row(s, lr);
    return if pr < s.live_line_ids.len { s.live_line_ids[pr] } else { 0 };
}

fn abs_for_line_id(s: Screen&, id: i64) -> i32 {
    if id <= 0 { return -1; }
    let total = if s.st.alt_screen { s.st.rows } else { s.st.sb_count + s.st.rows };
    if total <= 0 { return -1; }

    // O(1) fast path when line IDs are contiguous from base_id
    let base_id = line_id_at_abs(s, 0);
    if base_id > 0 {
        let diff = id - base_id;
        if diff >= 0 && diff < total {
            let guess = diff as i32;
            if line_id_at_abs(s, guess) == id {
                return guess;
            }
        }
    }

    // Fallback when partial scroll margins altered live row IDs: scan live rows
    let live_off = if s.st.alt_screen { 0 } else { s.st.sb_count };
    for lr in 0..s.st.rows {
        let pr = phys_row(s, lr);
        if pr < s.live_line_ids.len && s.live_line_ids[pr] == id {
            return live_off + lr;
        }
    }

    // Scrollback ID lookup: binary search when strictly monotonic, linear scan otherwise
    if !s.st.alt_screen && s.st.sb_count > 0 {
        if s.st.sb_ids_monotonic {
            var lo: i32 = 0;
            var hi: i32 = s.st.sb_count - 1;
            while lo <= hi {
                let mid = lo + (hi - lo) / 2;
                let mid_id = line_id_at_abs(s, mid);
                if mid_id == id { return mid; }
                if mid_id < id { lo = mid + 1; } else { hi = mid - 1; }
            }
        } else {
            var idx = s.st.sb_count - 1;
            while idx >= 0 {
                if line_id_at_abs(s, idx) == id { return idx; }
                idx -= 1;
            }
        }
    }
    return -1;
}

fn set_sel_abs(s: Screen&, mode: i32, x0: i32, abs_y0: i32, x1: i32, abs_y1: i32) {
    let total = if s.st.alt_screen { s.st.rows } else { s.st.sb_count + s.st.rows };
    var y0 = abs_y0;
    var y1 = abs_y1;
    if y0 < 0 { y0 = 0; }
    if y1 < 0 { y1 = 0; }
    if total > 0 {
        if y0 >= total { y0 = total - 1; }
        if y1 >= total { y1 = total - 1; }
    }
    let id0 = line_id_at_abs(s, y0);
    let id1 = line_id_at_abs(s, y1);
    s.st.sel_active = true;
    s.st.sel_mode = mode;
    s.st.sel_id0 = id0; s.st.sel_x0 = x0;
    s.st.sel_id1 = id1; s.st.sel_x1 = x1;
    s.st.sel_anchor_id0 = id0; s.st.sel_anchor_x0 = x0;
    s.st.sel_anchor_id1 = id1; s.st.sel_anchor_x1 = x1;
    s.st.sel_cache_valid = false;
}

fn sel_abs_y0(s: Screen&) -> i32 {
    return abs_for_line_id(s, s.st.sel_id0);
}

fn sel_abs_y1(s: Screen&) -> i32 {
    return abs_for_line_id(s, s.st.sel_id1);
}

inline fn invalidate_sel_if_missing(s: Screen&) {
    if !s.st.sel_active { return; }
    s.st.sel_cache_valid = false;
    let r0 = abs_for_line_id(s, s.st.sel_id0);
    let r1 = abs_for_line_id(s, s.st.sel_id1);
    if r0 < 0 && r1 < 0 {
        let total = if s.st.alt_screen { s.st.rows } else { s.st.sb_count + s.st.rows };
        let oldest_id = if total > 0 { line_id_at_abs(s, 0) } else { s.st.next_line_id };
        if (s.st.sel_id0 < oldest_id && s.st.sel_id1 < oldest_id) ||
           (s.st.sel_id0 >= oldest_id && s.st.sel_id1 >= oldest_id) {
            s.st.sel_active = false;
        }
    }
}

inline fn on_sb_lines_dropped(s: Screen&, count: i32) {
    if count <= 0 { return; }
    s.st.sb_dropped += count;
    ffi::image_scroll(count);
    if s.st.sel_active && !s.st.alt_screen {
        invalidate_sel_if_missing(s);
    }
}

fn grow_ring(s: Screen&, want_sb: i32) {
    if s.st.alt_screen || s.st.sb_cap_lines <= 0 { return; }
    let max_slots = s.st.rows + s.st.sb_cap_lines;
    if max_slots <= s.st.ring_rows { return; }
    var new_ring = s.st.rows + (((want_sb + 511) / 512) * 512);
    if new_ring > max_slots { new_ring = max_slots; }
    if new_ring < s.st.rows { new_ring = s.st.rows; }
    if new_ring <= s.st.ring_rows { return; }
    let old_ring = s.st.ring_rows;
    let old_off = s.st.grid_offset;
    let sb_n = s.st.sb_count;
    let b = blank_pcell(s);
    let total = ((new_ring + s.st.rows) as i64) * s.st.cols;
    var next: PCell[>..] = [];
    while next.len < total { next.push(b); }
    var a: i32 = 0;
    let rows_copy = sb_n + s.st.rows;
    while a < rows_copy {
        let oldp = ring_mod_val(old_off + a - sb_n, old_ring);
        let oldbase = (oldp as i64) * s.st.cols;
        let newbase = (a as i64) * s.st.cols;
        var c: i32 = 0;
        while c < s.st.cols { next[newbase + c] = s.cells[oldbase + c]; c += 1; }
        a += 1;
    }
    // Preserve alternate-screen region at its new offset.
    var ar: i32 = 0;
    while ar < s.st.rows {
        let ob = ((old_ring + ar) as i64) * s.st.cols;
        let nb = ((new_ring + ar) as i64) * s.st.cols;
        var c: i32 = 0;
        while c < s.st.cols {
            if ob + c < s.cells.len { next[nb + c] = s.cells[ob + c]; }
            c += 1;
        }
        ar += 1;
    }
    let new_off = if sb_n >= new_ring { sb_n % new_ring } else { sb_n };
    var np: u8[>..] = [];
    var nw: u8[>..] = [];
    var npl: u8[>..] = [];
    var ni: i64[>..] = [];
    var nblk: u8[>..] = [];
    var nused: u16[>..] = [];
    let has_alt_meta = s.prompt_rows.len > old_ring;
    let meta_total = if has_alt_meta { new_ring + s.st.rows } else { new_ring };
    let rb_total = new_ring + s.st.rows;
    while np.len < meta_total { np.push(0); nw.push(0); npl.push(1); ni.push(0); }
    while nblk.len < rb_total { nblk.push(0); nused.push(0); }
    var aa: i32 = 0;
    while aa < rows_copy {
        let oldp = ring_mod_val(old_off + aa - sb_n, old_ring);
        if oldp < s.row_blank.len { nblk[aa] = s.row_blank[oldp]; }
        if oldp < s.row_used.len { nused[aa] = s.row_used[oldp]; }
        if oldp < s.plain_rows.len && aa < npl.len { npl[aa] = s.plain_rows[oldp]; }
        aa += 1;
    }
    var ar2: i32 = 0;
    while ar2 < s.st.rows {
        let oldar = old_ring + ar2;
        let newar = new_ring + ar2;
        if oldar < s.row_blank.len && newar < nblk.len { nblk[newar] = s.row_blank[oldar]; }
        if oldar < s.row_used.len && newar < nused.len { nused[newar] = s.row_used[oldar]; }
        ar2 += 1;
    }
    var r: i32 = 0;
    while r < s.st.rows {
        let oldpr = ring_mod_val(old_off + r, old_ring);
        let newpr = ring_mod_val(new_off + r, new_ring);
        if oldpr < s.prompt_rows.len { np[newpr] = s.prompt_rows[oldpr]; }
        if oldpr < s.wrapped_rows.len { nw[newpr] = s.wrapped_rows[oldpr]; }
        if oldpr < s.plain_rows.len { npl[newpr] = s.plain_rows[oldpr]; }
        if oldpr < s.live_line_ids.len { ni[newpr] = s.live_line_ids[oldpr]; }
        if has_alt_meta {
            let oldar = old_ring + r;
            let newar = new_ring + r;
            if oldar < s.prompt_rows.len && newar < np.len { np[newar] = s.prompt_rows[oldar]; }
            if oldar < s.wrapped_rows.len && newar < nw.len { nw[newar] = s.wrapped_rows[oldar]; }
            if oldar < s.plain_rows.len && newar < npl.len { npl[newar] = s.plain_rows[oldar]; }
            if oldar < s.live_line_ids.len && newar < ni.len { ni[newar] = s.live_line_ids[oldar]; }
        }
        r += 1;
    }
    s.cells.clear();
    var i: i64 = 0;
    while i < total { s.cells.push(next[i]); i += 1; }
    s.prompt_rows.clear();
    for i in 0..meta_total { s.prompt_rows.push(np[i]); }
    s.wrapped_rows.clear();
    for i in 0..meta_total { s.wrapped_rows.push(nw[i]); }
    s.plain_rows.clear();
    for i in 0..meta_total { s.plain_rows.push(npl[i]); }
    s.live_line_ids.clear();
    for i in 0..meta_total { s.live_line_ids.push(ni[i]); }
    s.row_blank.clear();
    for i in 0..rb_total { s.row_blank.push(nblk[i]); }
    s.row_used.clear();
    for i in 0..rb_total { s.row_used.push(nused[i]); }
    s.st.ring_rows = new_ring;
    s.st.grid_offset = new_off;
}

inline fn push_scrollback_row(s: Screen&, row: i32) {
    if s.st.alt_screen || s.st.sb_cap_lines <= 0 || row < 0 || row >= s.st.rows { return; }
    var dst_line = s.st.sb_head + s.st.sb_count;
    if dst_line >= s.st.sb_cap_lines { dst_line -= s.st.sb_cap_lines; }
    if s.st.sb_count == s.st.sb_cap_lines {
        s.st.sb_head += 1;
        if s.st.sb_head >= s.st.sb_cap_lines { s.st.sb_head = 0; }
        on_sb_lines_dropped(s, 1);
    } else {
        s.st.sb_count += 1;
    }
    if s.st.view_offset > 0 {
        s.st.view_offset += 1;
        if s.st.view_offset > s.st.sb_count { s.st.view_offset = s.st.sb_count; }
    }
    while s.sb_prompt_rows.len <= dst_line { s.sb_prompt_rows.push(0); }
    while s.sb_wrapped_rows.len <= dst_line { s.sb_wrapped_rows.push(0); }
    while s.sb_line_ids.len <= dst_line { s.sb_line_ids.push(0); }

    let pr = phys_row(s, row);
    let pushed_id = if pr < s.live_line_ids.len { s.live_line_ids[pr] } else { 0 };
    if s.st.sb_count > 1 && s.st.sb_ids_monotonic {
        var prev_idx = dst_line - 1;
        if prev_idx < 0 { prev_idx += s.st.sb_cap_lines; }
        if prev_idx < s.sb_line_ids.len && pushed_id <= s.sb_line_ids[prev_idx] {
            s.st.sb_ids_monotonic = false;
        }
    }
    s.sb_line_ids[dst_line] = pushed_id;
    s.sb_prompt_rows[dst_line] = if pr < s.prompt_rows.len { s.prompt_rows[pr] } else { 0 };
    s.sb_wrapped_rows[dst_line] = if pr < s.wrapped_rows.len { s.wrapped_rows[pr] } else { 0 };
    s.st.sel_cache_valid = false;
}


inline fn copy_row_cells(s: Screen&, src_row: i32, dst_row: i32) {
    materialize_row(s, src_row);
    materialize_row(s, dst_row);
    let src_base = (src_row as i64) * s.st.cols;
    let dst_base = (dst_row as i64) * s.st.cols;
    let sp = cell_ptr_at(s.cells[..], src_base);
    let dp = cell_ptr_at(s.cells[..], dst_base);
    if sp != 0 && dp != 0 {
        screen_memcpy(dp, sp, (s.st.cols as u64) * CELL_BYTES);
    } else {
        var c: i32 = 0;
        while c < s.st.cols { s.cells[dst_base + c] = s.cells[src_base + c]; c += 1; }
    }
    if dst_row >= 0 && src_row >= 0 && dst_row < s.row_blank.len && src_row < s.row_used.len {
        s.row_blank[dst_row] = 0;
        s.row_used[dst_row] = if src_row < s.row_used.len { s.row_used[src_row] } else { 0 };
    }
}

inline fn move_row_meta(s: Screen&, src_row: i32, dst_row: i32) {
    if dst_row >= 0 && src_row >= 0 &&
       dst_row < s.prompt_rows.len && src_row < s.prompt_rows.len {
        s.prompt_rows[dst_row] = s.prompt_rows[src_row];
    }
    if dst_row >= 0 && src_row >= 0 &&
       dst_row < s.wrapped_rows.len && src_row < s.wrapped_rows.len {
        s.wrapped_rows[dst_row] = s.wrapped_rows[src_row];
    }
    if dst_row >= 0 && src_row >= 0 &&
       dst_row < s.plain_rows.len && src_row < s.plain_rows.len {
        s.plain_rows[dst_row] = s.plain_rows[src_row];
    }
    if dst_row >= 0 && src_row >= 0 &&
       dst_row < s.live_line_ids.len && src_row < s.live_line_ids.len {
        s.live_line_ids[dst_row] = s.live_line_ids[src_row];
    }
}

inline fn reset_row_meta(s: Screen&, row: i32) {
    if row >= 0 && row < s.prompt_rows.len { s.prompt_rows[row] = 0; }
    if row >= 0 && row < s.wrapped_rows.len { s.wrapped_rows[row] = 0; }
    if row >= 0 && row < s.live_line_ids.len {
        s.live_line_ids[row] = s.st.next_line_id;
        s.st.next_line_id += 1;
    }
}

fn materialize_row(s: Screen&, pr: i32) {
    if pr < 0 || pr >= s.row_blank.len { return; }
    if s.row_blank[pr] == 0 { return; }
    var used = s.row_used[pr] as i32;
    if used > s.st.cols { used = s.st.cols; }
    if used > 0 {
        cells_fill(s.cells[..], (pr as i64) * s.st.cols, used, s.st.default_fg, s.st.default_bg);
    }
    s.row_blank[pr] = 0;
    s.row_used[pr] = 0;
    if pr < s.plain_rows.len { s.plain_rows[pr] = 1; }
}

fn materialize_live_rows(s: Screen&) {
    for r in 0..s.st.rows {
        let pr = phys_row(s, r);
        if pr >= 0 && pr < s.row_blank.len && s.row_blank[pr] != 0 {
            materialize_row(s, pr);
        }
    }
}

fn materialize_all_rows(s: Screen&) {
    var pr: i32 = 0;
    while pr < s.row_blank.len {
        if s.row_blank[pr] != 0 { materialize_row(s, pr); }
        pr += 1;
    }
}

inline fn clear_or_defer_row(s: Screen&, pr: i32, ec: Cell) {
    let is_default = ec.fg == s.st.default_fg && ec.bg == s.st.default_bg &&
        ec.attrs == 0 && ec.ul_style == 0 && ec.ul_color == 0 && ec.link_id == 0;
    if is_default && pr >= 0 && pr < s.row_blank.len {
        // Defer clearing: keep row_used as upper bound of stale cells.
        // 1 = stale cells are all default style; 2 = stale cells may be mixed style.
        let was_plain = pr < s.plain_rows.len && s.plain_rows[pr] != 0;
        s.row_blank[pr] = if was_plain { 1 } else { 2 };
        if pr < s.plain_rows.len { s.plain_rows[pr] = 1; }
        return;
    }
    cells_fill(s.cells[..], (pr as i64) * s.st.cols, s.st.cols, ec.fg, ec.bg);
    if pr >= 0 && pr < s.row_blank.len {
        s.row_blank[pr] = 0;
        s.row_used[pr] = 0;
    }
    if pr >= 0 && pr < s.plain_rows.len {
        s.plain_rows[pr] = if is_default { 1 } else { 0 };
    }
}

inline fn scroll_up(s: Screen&, top: i32, bottom: i32, n: i32) {
    if n <= 0 || top < 0 || bottom >= s.st.rows || top > bottom { return; }
    let count = if n > (bottom - top + 1) { bottom - top + 1 } else { n };

    if top == 0 && bottom == s.st.rows - 1 {
        if !s.st.alt_screen && s.st.sb_cap_lines > 0 {
            var want = s.st.sb_count + count;
            if want > s.st.sb_cap_lines { want = s.st.sb_cap_lines; }
            if want > s.st.ring_rows - s.st.rows { grow_ring(s, want); }
            for i in 0..count { push_scrollback_row(s, i); }
        }
        let modn = if s.st.alt_screen { s.st.rows } else { s.st.ring_rows };
        var ngo = s.st.grid_offset + count;
        if ngo >= modn { ngo -= modn; }
        if ngo >= modn { ngo = ring_mod_val(ngo, modn); }
        s.st.grid_offset = ngo;
        let ec = erase_cell(s);
        for i in 0..count {
            let log_r = s.st.rows - count + i;
            let pr = phys_row(s, log_r);
            clear_or_defer_row(s, pr, ec);
            reset_row_meta(s, pr);
        }
        s.st.full_redraw_frames = 2;
        invalidate_sel_if_missing(s);
        return;
    }

    s.st.full_redraw_frames = 2;
    let row_count = bottom - count + 1 - top;
    var r: i32 = 0;
    while r < row_count {
        let src = phys_row(s, top + count + r);
        let dst = phys_row(s, top + r);
        copy_row_cells(s, src, dst);
        move_row_meta(s, src, dst);
        r += 1;
    }
    for d in top..(bottom + 1) {
        if d < s.dirty_rows.len { s.dirty_rows[d] = 2; }
    }
    let ec = erase_cell(s);
    let clear_top = bottom - count + 1;
    r = clear_top;
    while r <= bottom {
        let pr = phys_row(s, r);
        clear_or_defer_row(s, pr, ec);
        reset_row_meta(s, pr);
        r += 1;
    }
    s.st.live_ids_reordered = true;
    invalidate_sel_if_missing(s);
}

fn scroll_down(s: Screen&, top: i32, bottom: i32, n: i32) {
    if n <= 0 || top < 0 || bottom >= s.st.rows || top > bottom { return; }
    let count = if n > (bottom - top + 1) { bottom - top + 1 } else { n };
    s.st.full_redraw_frames = 2;
    let row_count = bottom - count + 1 - top;
    var r = row_count - 1;
    while r >= 0 {
        let src = phys_row(s, top + r);
        let dst = phys_row(s, top + count + r);
        copy_row_cells(s, src, dst);
        move_row_meta(s, src, dst);
        r -= 1;
    }
    for d in top..(bottom + 1) {
        if d < s.dirty_rows.len { s.dirty_rows[d] = 2; }
    }
    let ec = erase_cell(s);
    for k in 0..count {
        let pr = phys_row(s, top + k);
        clear_or_defer_row(s, pr, ec);
        reset_row_meta(s, pr);
    }
    s.st.live_ids_reordered = true;
    invalidate_sel_if_missing(s);
}

inline fn linefeed(s: Screen&) {
    s.st.wrap_pending = false;
    if s.st.cy == s.st.scroll_bottom {
        scroll_up(s, s.st.scroll_top, s.st.scroll_bottom, 1);
    } else {
        mark_live_row_dirty(s, s.st.cy);
        if s.st.cy < s.st.rows - 1 {
            s.st.cy += 1;
        }
        mark_live_row_dirty(s, s.st.cy);
    }
}

fn reverse_index(s: Screen&) {
    s.st.wrap_pending = false;
    if s.st.cy == s.st.scroll_top {
        scroll_down(s, s.st.scroll_top, s.st.scroll_bottom, 1);
    } else {
        mark_live_row_dirty(s, s.st.cy);
        if s.st.cy > 0 {
            s.st.cy -= 1;
        }
        mark_live_row_dirty(s, s.st.cy);
    }
}

fn put_codepoint(s: Screen&, cp: u32) {
    let w = utf8::cell_width(cp);
    if w == 0 {
        if utf8::is_combining(cp) {
            let prev_x = if s.st.wrap_pending { s.st.cx } else if s.st.cx > 0 { s.st.cx - 1 } else { 0 };
            let pr = phys_row(s, s.st.cy);
            materialize_row(s, pr);
            if pr >= 0 && pr < s.row_used.len { s.row_used[pr] = s.st.cols as u16; }
            if pr < s.plain_rows.len { s.plain_rows[pr] = 0; }
            let idx = (pr as i64) * s.st.cols + prev_x;
            if idx >= 0 && idx < s.cells.len {
                let oldpc = s.cells[idx];
                var ccell = pc_unpack(oldpc);
                ccell.combining = cp & 0x1FFFFF;
                s.cells[idx] = pc_from_cell(ccell);
                mark_live_row_dirty(s, s.st.cy);
            }
        }
        return;
    }

    if s.st.wrap_pending {
        s.st.wrap_pending = false;
        if s.st.autowrap {
            let pr = phys_row(s, s.st.cy);
            if pr >= 0 && pr < s.wrapped_rows.len {
                s.wrapped_rows[pr] = 1;
            }
            s.st.cx = 0; linefeed(s);
        }
    }

    if w == 2 && s.st.cx == s.st.cols - 1 && s.st.autowrap {
        let pr = phys_row(s, s.st.cy);
        materialize_row(s, pr);
        if pr >= 0 && pr < s.row_used.len { s.row_used[pr] = s.st.cols as u16; }
        let pad_idx = (pr as i64) * s.st.cols + s.st.cx;
        invalidate_sel_if_live_cell_changed(s, s.st.cy, s.st.cx, 0x20);
        if pr < s.plain_rows.len { s.plain_rows[pr] = 0; }
        s.cells[pad_idx] = pc_from_cell(erase_cell(s));
        mark_live_row_dirty(s, s.st.cy);
        if pr >= 0 && pr < s.wrapped_rows.len {
            s.wrapped_rows[pr] = 1;
        }
        s.st.cx = 0;
        linefeed(s);
    }

    let pr = phys_row(s, s.st.cy);
    materialize_row(s, pr);
    if pr >= 0 && pr < s.row_used.len {
        let ru = s.st.cx + w;
        if ru > (s.row_used[pr] as i32) { s.row_used[pr] = ru as u16; }
    }
    let base = (pr as i64) * s.st.cols;
    invalidate_sel_if_live_cell_changed(s, s.st.cy, s.st.cx, cp);
    if pr < s.plain_rows.len { s.plain_rows[pr] = 0; }
    if w == 2 && s.st.cx + 1 < s.st.cols {
        invalidate_sel_if_live_cell_changed(s, s.st.cy, s.st.cx + 1, 0);
    }
    clean_wide_boundary(s, base, s.st.cx);
    if w == 2 {
        clean_wide_boundary(s, base, s.st.cx + 1);
    }
    let idx = base + s.st.cx;
    if w == 2 { s.st.has_wide_cells = true; }
    s.cells[idx] = pc_from_cell(Cell {
        cp: cp, combining: 0, fg: s.st.cur_fg, bg: s.st.cur_bg,
        attrs: s.st.cur_attrs, width: w as! u8, flags: 0,
        ul_style: s.st.cur_ul_style, ul_color: s.st.cur_ul_color, link_id: s.st.cur_link_id,
    });

    if w == 2 && s.st.cx + 1 < s.st.cols {
        s.cells[idx + 1] = pc_from_cell(Cell {
            cp: 0, combining: 0, fg: s.st.cur_fg, bg: s.st.cur_bg,
            attrs: s.st.cur_attrs, width: 0, flags: CELL_WIDE_CONT,
            ul_style: s.st.cur_ul_style, ul_color: s.st.cur_ul_color, link_id: s.st.cur_link_id,
        });
    }

    mark_live_row_dirty(s, s.st.cy);

    if s.st.cx + w >= s.st.cols {
        s.st.cx = s.st.cols - 1;
        if s.st.autowrap { s.st.wrap_pending = true; }
    } else {
        s.st.cx += w;
    }
}

fn erase_display(s: Screen&, mode: i32) {
    s.st.wrap_pending = false;
    let ec = erase_cell(s);
    if mode == 0 {
        invalidate_sel_if_live_range_dirty(s, s.st.cy, s.st.cx, s.st.cols - 1);
        for r in (s.st.cy + 1)..s.st.rows {
            invalidate_sel_if_live_range_dirty(s, r, 0, s.st.cols - 1);
        }
        let cur_pr = phys_row(s, s.st.cy);
        materialize_row(s, cur_pr);
        let cur_base = (cur_pr as i64) * s.st.cols;
        clean_wide_boundary(s, cur_base, s.st.cx);
        for c in s.st.cx..s.st.cols { s.cells[cur_base + c] = pc_from_cell(ec); }
        for r in (s.st.cy + 1)..s.st.rows {
            let pr = phys_row(s, r);
            let b = (pr as i64) * s.st.cols;
            for c in 0..s.st.cols { s.cells[b + c] = pc_from_cell(ec); }
            if pr >= 0 && pr < s.row_blank.len { s.row_blank[pr] = 0; s.row_used[pr] = 0; }
        }
        for r in s.st.cy..s.st.rows {
            let pr = phys_row(s, r);
            if pr >= 0 && pr < s.row_blank.len { s.row_blank[pr] = 0; }
            if pr < s.plain_rows.len {
                s.plain_rows[pr] = if ec.fg == s.st.default_fg && ec.bg == s.st.default_bg { 1 } else { 0 };
            }
            if pr >= 0 && pr < s.row_used.len { s.row_used[pr] = s.st.cols as u16; }
            mark_live_row_dirty(s, r);
        }
    } else if mode == 1 {
        for r in 0..s.st.cy {
            invalidate_sel_if_live_range_dirty(s, r, 0, s.st.cols - 1);
        }
        invalidate_sel_if_live_range_dirty(s, s.st.cy, 0, s.st.cx);
        for r in 0..s.st.cy {
            let pr = phys_row(s, r);
            let b = (pr as i64) * s.st.cols;
            for c in 0..s.st.cols { s.cells[b + c] = pc_from_cell(ec); }
            if pr >= 0 && pr < s.row_blank.len { s.row_blank[pr] = 0; s.row_used[pr] = 0; }
            if pr < s.plain_rows.len {
                s.plain_rows[pr] = if ec.fg == s.st.default_fg && ec.bg == s.st.default_bg { 1 } else { 0 };
            }
        }
        let cur_pr = phys_row(s, s.st.cy);
        materialize_row(s, cur_pr);
        let cur_base = (cur_pr as i64) * s.st.cols;
        clean_wide_boundary(s, cur_base, s.st.cx);
        for c in 0..(s.st.cx + 1) { if c < s.st.cols { s.cells[cur_base + c] = pc_from_cell(ec); } }
        if cur_pr >= 0 && cur_pr < s.row_blank.len { s.row_blank[cur_pr] = 0; }
        if cur_pr < s.plain_rows.len {
            s.plain_rows[cur_pr] = if ec.fg == s.st.default_fg && ec.bg == s.st.default_bg { 1 } else { 0 };
        }
        if cur_pr >= 0 && cur_pr < s.row_used.len { s.row_used[cur_pr] = s.st.cols as u16; }
        for r in 0..(s.st.cy + 1) { mark_live_row_dirty(s, r); }
    } else if mode == 2 || mode == 3 {
        for r in 0..s.st.rows {
            let pr = phys_row(s, r);
            cells_fill(s.cells[..], (pr as i64) * s.st.cols, s.st.cols, ec.fg, ec.bg);
            if pr >= 0 && pr < s.row_blank.len { s.row_blank[pr] = 0; s.row_used[pr] = 0; }
            if pr < s.prompt_rows.len { s.prompt_rows[pr] = 0; }
            if pr < s.wrapped_rows.len { s.wrapped_rows[pr] = 0; }
            if pr < s.plain_rows.len {
                s.plain_rows[pr] = if ec.fg == s.st.default_fg && ec.bg == s.st.default_bg { 1 } else { 0 };
            }
            if pr < s.live_line_ids.len {
                s.live_line_ids[pr] = s.st.next_line_id;
                s.st.next_line_id += 1;
            }
        }
        if mode == 3 {
            s.st.sb_head = 0; s.st.sb_count = 0; s.st.sb_dropped = 0; s.st.sb_ids_monotonic = true; s.st.live_ids_reordered = false; s.st.view_offset = 0;
            s.sb_prompt_rows.clear(); s.sb_wrapped_rows.clear(); s.sb_line_ids.clear();
            s.st.sel_active = false;
            s.st.sel_cache_valid = false;
        } else {
            s.st.live_ids_reordered = false;
            invalidate_sel_if_missing(s);
        }
        s.st.full_redraw_frames = 2;
        mark_all_dirty(s);
    }
}

fn erase_line(s: Screen&, mode: i32) {
    s.st.wrap_pending = false;
    let ec = erase_cell(s);
    let elr = phys_row(s, s.st.cy);
    materialize_row(s, elr);
    if elr < s.plain_rows.len {
        s.plain_rows[elr] = if ec.fg == s.st.default_fg && ec.bg == s.st.default_bg { 1 } else { 0 };
    }
    if elr >= 0 && elr < s.row_blank.len { s.row_blank[elr] = 0; }
    if elr >= 0 && elr < s.row_used.len {
        if mode == 2 && ec.fg == s.st.default_fg && ec.bg == s.st.default_bg && ec.attrs == 0 && ec.ul_style == 0 && ec.ul_color == 0 && ec.link_id == 0 { s.row_used[elr] = 0; }
        else { s.row_used[elr] = s.st.cols as u16; }
    }
    let base = (elr as i64) * s.st.cols;
    if mode == 0 {
        invalidate_sel_if_live_range_dirty(s, s.st.cy, s.st.cx, s.st.cols - 1);
        clean_wide_boundary(s, base, s.st.cx);
        for c in s.st.cx..s.st.cols { s.cells[base + c] = pc_from_cell(ec); }
    } else if mode == 1 {
        invalidate_sel_if_live_range_dirty(s, s.st.cy, 0, s.st.cx);
        clean_wide_boundary(s, base, s.st.cx);
        for c in 0..(s.st.cx + 1) { s.cells[base + c] = pc_from_cell(ec); }
    } else if mode == 2 {
        invalidate_sel_if_live_range_dirty(s, s.st.cy, 0, s.st.cols - 1);
        for c in 0..s.st.cols { s.cells[base + c] = pc_from_cell(ec); }
    }
    mark_live_row_dirty(s, s.st.cy);
}

fn insert_lines(s: Screen&, n: i32) {
    if s.st.cy >= s.st.scroll_top && s.st.cy <= s.st.scroll_bottom { scroll_down(s, s.st.cy, s.st.scroll_bottom, n); }
}

fn delete_lines(s: Screen&, n: i32) {
    if s.st.cy >= s.st.scroll_top && s.st.cy <= s.st.scroll_bottom { scroll_up(s, s.st.cy, s.st.scroll_bottom, n); }
}

fn insert_chars(s: Screen&, n: i32) {
    if n <= 0 { return; }
    let count = if n > (s.st.cols - s.st.cx) { s.st.cols - s.st.cx } else { n };
    invalidate_sel_if_live_range_dirty(s, s.st.cy, s.st.cx, s.st.cols - 1);
    let chg_pr = phys_row(s, s.st.cy);
    materialize_row(s, chg_pr);
    if chg_pr >= 0 && chg_pr < s.row_blank.len { s.row_blank[chg_pr] = 0; s.row_used[chg_pr] = s.st.cols as u16; }
    if chg_pr < s.plain_rows.len { s.plain_rows[chg_pr] = 0; }
    let base = (phys_row(s, s.st.cy) as i64) * s.st.cols;
    clean_wide_boundary(s, base, s.st.cx);
    clean_wide_boundary(s, base, s.st.cols - 1);
    var c = s.st.cols - 1;
    while c >= s.st.cx + count {
        s.cells[base + c] = s.cells[base + (c - count)];
        c -= 1;
    }
    let ec = erase_cell(s);
    for c2 in s.st.cx..(s.st.cx + count) { s.cells[base + c2] = pc_from_cell(ec); }
    mark_live_row_dirty(s, s.st.cy);
}

fn delete_chars(s: Screen&, n: i32) {
    if n <= 0 { return; }
    let count = if n > (s.st.cols - s.st.cx) { s.st.cols - s.st.cx } else { n };
    invalidate_sel_if_live_range_dirty(s, s.st.cy, s.st.cx, s.st.cols - 1);
    let chg_pr = phys_row(s, s.st.cy);
    materialize_row(s, chg_pr);
    if chg_pr >= 0 && chg_pr < s.row_blank.len { s.row_blank[chg_pr] = 0; s.row_used[chg_pr] = s.st.cols as u16; }
    if chg_pr < s.plain_rows.len { s.plain_rows[chg_pr] = 0; }
    let base = (phys_row(s, s.st.cy) as i64) * s.st.cols;
    clean_wide_boundary(s, base, s.st.cx);
    clean_wide_boundary(s, base, s.st.cols - count);
    for c in s.st.cx..(s.st.cols - count) {
        s.cells[base + c] = s.cells[base + (c + count)];
    }
    let ec = erase_cell(s);
    for c2 in (s.st.cols - count)..s.st.cols { s.cells[base + c2] = pc_from_cell(ec); }
    mark_live_row_dirty(s, s.st.cy);
}

fn erase_chars(s: Screen&, n: i32) {
    if n <= 0 { return; }
    let count = if n > (s.st.cols - s.st.cx) { s.st.cols - s.st.cx } else { n };
    invalidate_sel_if_live_range_dirty(s, s.st.cy, s.st.cx, s.st.cx + count - 1);
    let chg_pr = phys_row(s, s.st.cy);
    materialize_row(s, chg_pr);
    if chg_pr >= 0 && chg_pr < s.row_blank.len { s.row_blank[chg_pr] = 0; s.row_used[chg_pr] = s.st.cols as u16; }
    if chg_pr < s.plain_rows.len { s.plain_rows[chg_pr] = 0; }
    let base = (phys_row(s, s.st.cy) as i64) * s.st.cols;
    clean_wide_boundary(s, base, s.st.cx);
    clean_wide_boundary(s, base, s.st.cx + count - 1);
    let ec = erase_cell(s);
    for c in s.st.cx..(s.st.cx + count) { s.cells[base + c] = pc_from_cell(ec); }
    mark_live_row_dirty(s, s.st.cy);
}

fn tab_forward(s: Screen&) {
    s.st.wrap_pending = false;
    var c = s.st.cx + 1;
    while c < s.st.cols - 1 {
        if c < s.tab_stops.len && s.tab_stops[c] != 0 { break; }
        c += 1;
    }
    if c >= s.st.cols { c = s.st.cols - 1; }
    s.st.cx = c;
    mark_live_row_dirty(s, s.st.cy);
}

fn swap_buffers(s: Screen&) {
    // Main ring and alternate buffer have separate regions in s.cells; no copy needed.
}

fn save_sel(s: Screen&, to_alt: bool) {
    let snap = SavedSel {
        active: s.st.sel_active,
        mode: s.st.sel_mode,
        id0: s.st.sel_id0, x0: s.st.sel_x0,
        id1: s.st.sel_id1, x1: s.st.sel_x1,
        anchor_id0: s.st.sel_anchor_id0, anchor_x0: s.st.sel_anchor_x0,
        anchor_id1: s.st.sel_anchor_id1, anchor_x1: s.st.sel_anchor_x1,
    };
    if to_alt { s.st.alt_sel = snap; } else { s.st.pri_sel = snap; }
}

fn restore_sel(s: Screen&, from_alt: bool) {
    let snap = if from_alt { s.st.alt_sel } else { s.st.pri_sel };
    let max_c = if s.st.cols > 0 { s.st.cols - 1 } else { 0 };
    s.st.sel_active = snap.active;
    s.st.sel_mode = snap.mode;
    s.st.sel_id0 = snap.id0;
    s.st.sel_x0 = if snap.x0 < 0 { 0 } else if snap.x0 > max_c { max_c } else { snap.x0 };
    s.st.sel_id1 = snap.id1;
    s.st.sel_x1 = if snap.x1 < 0 { 0 } else if snap.x1 > max_c { max_c } else { snap.x1 };
    s.st.sel_anchor_id0 = snap.anchor_id0;
    s.st.sel_anchor_x0 = if snap.anchor_x0 < 0 { 0 } else if snap.anchor_x0 > max_c { max_c } else { snap.anchor_x0 };
    s.st.sel_anchor_id1 = snap.anchor_id1;
    s.st.sel_anchor_x1 = if snap.anchor_x1 < 0 { 0 } else if snap.anchor_x1 > max_c { max_c } else { snap.anchor_x1 };
    s.st.sel_cache_valid = false;
    invalidate_sel_if_missing(s);
}

fn enter_alt_screen(s: Screen&, save_cursor: bool, clear_alt: bool) {
    if s.st.alt_screen { return; }
    if save_cursor {
        s.st.alt_saved_cx = s.st.cx;
        s.st.alt_saved_cy = s.st.cy;
        s.st.alt_saved_fg = s.st.cur_fg;
        s.st.alt_saved_bg = s.st.cur_bg;
        s.st.alt_saved_attrs = s.st.cur_attrs;
        s.st.alt_saved_ul_style = s.st.cur_ul_style;
        s.st.alt_saved_ul_color = s.st.cur_ul_color;
        s.st.alt_saved_autowrap = s.st.autowrap;
        s.st.alt_saved_origin_mode = s.st.origin_mode;
    }
    save_sel(s, false);
    s.st.saved_grid_offset = s.st.grid_offset;
    while s.prompt_rows.len < s.st.ring_rows + s.st.rows { s.prompt_rows.push(0); }
    while s.wrapped_rows.len < s.st.ring_rows + s.st.rows { s.wrapped_rows.push(0); }
    while s.plain_rows.len < s.st.ring_rows + s.st.rows { s.plain_rows.push(0); }
    while s.row_blank.len < s.st.ring_rows + s.st.rows { s.row_blank.push(0); }
    while s.row_used.len < s.st.ring_rows + s.st.rows { s.row_used.push(0); }
    while s.live_line_ids.len < s.st.ring_rows + s.st.rows { s.live_line_ids.push(0); }
    s.st.alt_screen = true;
    s.st.view_offset = 0;
    s.st.grid_offset = 0;
    s.st.scroll_top = 0; s.st.scroll_bottom = s.st.rows - 1;
    if clear_alt {
        s.st.sel_active = false;
        s.st.sel_cache_valid = false;
        s.st.alt_sel.active = false;
        let b = blank_cell(s);
        for r in 0..s.st.rows {
            let pr = phys_row(s, r);
            cells_fill(s.cells[..], (pr as i64) * s.st.cols, s.st.cols, b.fg, b.bg);
            if pr >= 0 && pr < s.row_blank.len { s.row_blank[pr] = 0; s.row_used[pr] = 0; }
            if pr < s.prompt_rows.len { s.prompt_rows[pr] = 0; }
            if pr < s.wrapped_rows.len { s.wrapped_rows[pr] = 0; }
            if pr < s.plain_rows.len { s.plain_rows[pr] = 1; }
            if pr < s.live_line_ids.len {
                s.live_line_ids[pr] = s.st.next_line_id;
                s.st.next_line_id += 1;
            }
        }
        s.st.cx = 0; s.st.cy = 0;
    } else {
        for r in 0..s.st.rows {
            let pr = phys_row(s, r);
            if pr < s.live_line_ids.len && s.live_line_ids[pr] == 0 {
                s.live_line_ids[pr] = s.st.next_line_id;
                s.st.next_line_id += 1;
            }
        }
        restore_sel(s, true);
    }
    mark_all_dirty(s);
}

fn leave_alt_screen(s: Screen&, restore_cursor: bool) {
    if !s.st.alt_screen { return; }
    save_sel(s, true);
    s.st.alt_screen = false;
    s.st.grid_offset = s.st.saved_grid_offset;
    s.st.mouse_mode = 0;
    s.st.mouse_sgr = false;
    s.st.mouse_pixels = false;
    s.st.mouse_modes = 0;
    s.st.kitty_keyboard_flags = 0;
    s.st.kitty_keyboard_stack.clear();
    s.st.scroll_top = 0; s.st.scroll_bottom = s.st.rows - 1;
    if restore_cursor {
        s.st.cx = s.st.alt_saved_cx;
        s.st.cy = s.st.alt_saved_cy;
        s.st.cur_fg = s.st.alt_saved_fg;
        s.st.cur_bg = s.st.alt_saved_bg;
        s.st.cur_attrs = s.st.alt_saved_attrs;
        s.st.cur_ul_style = s.st.alt_saved_ul_style;
        s.st.cur_ul_color = s.st.alt_saved_ul_color;
        s.st.autowrap = s.st.alt_saved_autowrap;
        s.st.origin_mode = s.st.alt_saved_origin_mode;
        s.st.wrap_pending = false;
        clamp_cursor(s);
    }
    restore_sel(s, false);
    mark_all_dirty(s);
}

fn map_offset_to_reflow(len: i32, line_start_row: i32, nc: i32, char_off: i32, clip_eol: bool) -> i32, i32 {
    if len <= 0 {
        return line_start_row, if clip_eol { nc - 1 } else { 0 };
    }
    let subrows = (len + nc - 1) / nc;
    if clip_eol {
        return line_start_row + (subrows - 1), nc - 1;
    }
    if char_off < len {
        return line_start_row + (char_off / nc), char_off % nc;
    }
    let last_sub = subrows - 1;
    var col = len - last_sub * nc;
    if col >= nc { col = nc - 1; }
    if col < 0 { col = 0; }
    return line_start_row + last_sub, col;
}

fn resize_main_simple(s: Screen&, nc: i32, nr: i32) {
    if s.st.alt_screen { return; }
    materialize_all_rows(s);
    let old_cols = s.st.cols;
    let old_rows = s.st.rows;
    let old_ring = s.st.ring_rows;
    let old_off = s.st.grid_offset;
    let old_sb = s.st.sb_count;
    let old_cap = s.st.sb_cap_lines;
    let b = blank_pcell(s);
    var sbp: u8[>..] = [];
    var sbw: u8[>..] = [];
    var sbid: i64[>..] = [];
    for i in 0..old_sb {
        let idx = (s.st.sb_head + i) % old_cap;
        sbp.push(if idx < s.sb_prompt_rows.len { s.sb_prompt_rows[idx] } else { 0 });
        sbw.push(if idx < s.sb_wrapped_rows.len { s.sb_wrapped_rows[idx] } else { 0 });
        sbid.push(if idx < s.sb_line_ids.len { s.sb_line_ids[idx] } else { 0 });
    }
    var lp: u8[>..] = [];
    var lw: u8[>..] = [];
    var li: i64[>..] = [];
    let minr = if old_rows < nr { old_rows } else { nr };
    for r in 0..minr {
        let pr = ring_mod_val(old_off + r, old_ring);
        lp.push(if pr < s.prompt_rows.len { s.prompt_rows[pr] } else { 0 });
        lw.push(if pr < s.wrapped_rows.len { s.wrapped_rows[pr] } else { 0 });
        li.push(if pr < s.live_line_ids.len { s.live_line_ids[pr] } else { 0 });
    }
    let minc_h = if old_cols < nc { old_cols } else { nc };
    let new_ring = nr + old_sb;
    var next: PCell[>..] = [];
    let total = ((new_ring + nr) as i64) * nc;
    while next.len < total { next.push(b); }
    for i in 0..old_sb {
        let oldp = ring_mod_val(old_off + i - old_sb, old_ring);
        let sb_base = (oldp as i64) * old_cols;
        let db = (i as i64) * nc;
        var c: i32 = 0;
        while c < minc_h {
            if sb_base + c < s.cells.len { next[db + c] = s.cells[sb_base + c]; }
            c += 1;
        }
    }
    for r in 0..minr {
        let oldp = ring_mod_val(old_off + r, old_ring);
        let sr_base = (oldp as i64) * old_cols;
        let db = ((old_sb + r) as i64) * nc;
        var c: i32 = 0;
        while c < minc_h {
            if sr_base + c < s.cells.len { next[db + c] = s.cells[sr_base + c]; }
            c += 1;
        }
    }
    s.cells.clear();
    var k: i64 = 0;
    while k < total { s.cells.push(next[k]); k += 1; }
    s.st.cols = nc; s.st.rows = nr;
    s.st.sb_cols = nc;
    s.st.sb_head = 0;
    s.st.sb_count = old_sb;
    s.st.ring_rows = new_ring;
    s.st.grid_offset = old_sb;
    s.st.saved_grid_offset = old_sb;
    s.prompt_rows.clear(); s.wrapped_rows.clear(); s.live_line_ids.clear(); s.plain_rows.clear();
    s.row_blank.clear(); s.row_used.clear();
    for _ in 0..new_ring { s.prompt_rows.push(0); s.wrapped_rows.push(0); s.live_line_ids.push(0); s.plain_rows.push(0); }
    for _ in 0..(new_ring + nr) { s.row_blank.push(0); s.row_used.push(nc as u16); }
    for r in 0..minr {
        s.prompt_rows[old_sb + r] = lp[r];
        s.wrapped_rows[old_sb + r] = lw[r];
        s.live_line_ids[old_sb + r] = li[r];
    }
    for r in minr..nr {
        s.live_line_ids[old_sb + r] = s.st.next_line_id;
        s.st.next_line_id += 1;
    }
    s.dirty_rows.clear();
    for _ in 0..nr { s.dirty_rows.push(2); }
    s.alt_line_ids.clear();
    for _ in 0..nr { s.alt_line_ids.push(0); }
    s.sb_prompt_rows.clear(); s.sb_wrapped_rows.clear(); s.sb_line_ids.clear();
    for i in 0..old_sb { s.sb_prompt_rows.push(sbp[i]); s.sb_wrapped_rows.push(sbw[i]); s.sb_line_ids.push(sbid[i]); }
    s.st.view_offset = 0;
    s.st.scroll_top = 0; s.st.scroll_bottom = nr - 1;
    clamp_cursor(s);
    s.st.sel_cache_valid = false;
    s.st.full_redraw_frames = 2;
    s.st.sb_ids_monotonic = true;
    s.st.live_ids_reordered = false;
}

fn resize(s: Screen&, new_cols: i32, new_rows: i32) {
    let nc = if new_cols < 2 { 2 } else if new_cols > MAX_COLS { MAX_COLS } else { new_cols };
    let nr = if new_rows < 2 { 2 } else if new_rows > MAX_ROWS { MAX_ROWS } else { new_rows };
    if nc == s.st.cols && nr == s.st.rows { return; }
    if !s.st.alt_screen {
        resize_main(s, nc, nr);
        return;
    }
    if s.st.alt_screen {
        // Snapshot alternate screen, resize main (including scrollback reflow),
        // then recreate the alternate grid with the new size.
        materialize_live_rows(s);
        let sc = s.st.cols;
        let sr = s.st.rows;
        var snap_cells: PCell[>..] = [];
        var snap_wrap: u8[>..] = [];
        var snap_prompt: u8[>..] = [];
        var snap_ids: i64[>..] = [];
        for r in 0..sr {
            let pr = phys_row(s, r);
            let base = (pr as i64) * sc;
            var c: i32 = 0;
            while c < sc {
                if base + c < s.cells.len { snap_cells.push(s.cells[base + c]); }
                else { snap_cells.push(blank_pcell(s)); }
                c += 1;
            }
            snap_wrap.push(if pr < s.wrapped_rows.len { s.wrapped_rows[pr] } else { 0 });
            snap_prompt.push(if pr < s.prompt_rows.len { s.prompt_rows[pr] } else { 0 });
            snap_ids.push(if pr < s.live_line_ids.len { s.live_line_ids[pr] } else { 0 });
        }
        let acx = s.st.cx; let acy = s.st.cy;
        let afg = s.st.cur_fg; let abg = s.st.cur_bg;
        let aattrs = s.st.cur_attrs; let aul_style = s.st.cur_ul_style; let aul_color = s.st.cur_ul_color;
        let awrap = s.st.autowrap; let aorigin = s.st.origin_mode;
        let amouse = s.st.mouse_mode; let asgr = s.st.mouse_sgr;
        let apixels = s.st.mouse_pixels; let amouse_modes = s.st.mouse_modes;
        let akitty = s.st.kitty_keyboard_flags;
        leave_alt_screen(s, true);
        resize_main_simple(s, nc, nr);
        enter_alt_screen(s, true, true);
        let min_r = if sr < nr { sr } else { nr };
        let min_c = if sc < nc { sc } else { nc };
        for r in 0..min_r {
            let pr = phys_row(s, r);
            let srcbase = (r as i64) * sc;
            let dstbase = (pr as i64) * nc;
            var c: i32 = 0;
            while c < min_c {
                if srcbase + c < snap_cells.len && dstbase + c < s.cells.len {
                    s.cells[dstbase + c] = snap_cells[srcbase + c];
                }
                c += 1;
            }
            if pr < s.wrapped_rows.len { s.wrapped_rows[pr] = snap_wrap[r]; }
            if pr < s.prompt_rows.len { s.prompt_rows[pr] = snap_prompt[r]; }
            if pr < s.plain_rows.len { s.plain_rows[pr] = 0; }
            if pr < s.row_blank.len { s.row_blank[pr] = 0; }
            if pr < s.row_used.len { s.row_used[pr] = nc as u16; }
            if pr < s.live_line_ids.len { s.live_line_ids[pr] = snap_ids[r]; }
        }
        s.st.cx = if acx < 0 { 0 } else if acx >= nc { nc - 1 } else { acx };
        s.st.cy = if acy < 0 { 0 } else if acy >= nr { nr - 1 } else { acy };
        s.st.cur_fg = afg; s.st.cur_bg = abg; s.st.cur_attrs = aattrs;
        s.st.cur_ul_style = aul_style; s.st.cur_ul_color = aul_color;
        s.st.autowrap = awrap; s.st.origin_mode = aorigin;
        s.st.mouse_mode = amouse; s.st.mouse_sgr = asgr;
        s.st.mouse_pixels = apixels; s.st.mouse_modes = amouse_modes;
        s.st.kitty_keyboard_flags = akitty;
        mark_all_dirty(s);
        return;
    }
}

fn resize_main(s: Screen&, new_cols: i32, new_rows: i32) {
    let nc = if new_cols < 2 { 2 } else if new_cols > MAX_COLS { MAX_COLS } else { new_cols };
    let nr = if new_rows < 2 { 2 } else if new_rows > MAX_ROWS { MAX_ROWS } else { new_rows };
    if nc == s.st.cols && nr == s.st.rows { return; }
    materialize_all_rows(s);
    normalize_grid(s);

    let b = blank_pcell(s);

// Normal screen reflow:
    // 1. Determine active content boundary on the live screen.
    // Any trailing blank rows strictly below max(cursor_y, last_non_space_row)
    // are empty padding and must NOT be collected into logical lines or pushed into scrollback!
    var max_live_row = s.st.cy;
    if max_live_row < 0 { max_live_row = 0; }
    if max_live_row >= s.st.rows { max_live_row = s.st.rows - 1; }
    for r in (max_live_row + 1)..s.st.rows {
        let pr = phys_row(s, r);
        let base = (pr as i64) * s.st.cols;
        var has_content = false;
        for c in 0..s.st.cols {
            let pcell = s.cells[base + c];
            if pc_cp(pcell) != 0x20 || pc_attrs(pcell) != 0 || pc_combining(pcell) != 0 || pc_link(pcell) != 0 {
                has_content = true;
                break;
            }
        }
        if has_content {
            max_live_row = r;
        }
    }

    let live_lines_count = max_live_row + 1;
    let total_src_lines = s.st.sb_count + live_lines_count;
    let cursor_abs_r = s.st.sb_count + s.st.cy;

    // Track 5 points across reflow: 0=sel0, 1=sel1, 2=anchor0, 3=anchor1, 4=view_top
    let has_sel = s.st.sel_active;
    let has_view = s.st.view_offset > 0;
    let oldest_src_id = if total_src_lines > 0 { line_id_at_abs(s, 0) } else { s.st.next_line_id };
    var pts_on: bool[5] = [has_sel, has_sel, has_sel, has_sel, has_view];
    var pts_x: i32[5] = [s.st.sel_x0, s.st.sel_x1, s.st.sel_anchor_x0, s.st.sel_anchor_x1, 0];
    var pts_y: i32[5] = [
        if has_sel { abs_for_line_id(s, s.st.sel_id0) } else { 0 },
        if has_sel { abs_for_line_id(s, s.st.sel_id1) } else { 0 },
        if has_sel { abs_for_line_id(s, s.st.sel_anchor_id0) } else { 0 },
        if has_sel { abs_for_line_id(s, s.st.sel_anchor_id1) } else { 0 },
        s.st.sb_count - s.st.view_offset,
    ];
    var pts_id: i64[5] = [s.st.sel_id0, s.st.sel_id1, s.st.sel_anchor_id0, s.st.sel_anchor_id1, 0];
    var pts_line: i32[5] = [-1; 5];
    var pts_off: i32[5] = [0; 5];
    var pts_eol: bool[5] = [false; 5];
    var pts_out_r: i32[5] = [0; 5];
    var pts_out_c: i32[5] = [0; 5];
    var sel_blank_only = false;
    if has_sel {
        if (pts_y[0] < 0 && pts_y[1] < 0 && pts_id[0] < oldest_src_id && pts_id[1] < oldest_src_id) ||
           (pts_y[0] >= total_src_lines && pts_y[1] >= total_src_lines) {
            sel_blank_only = true;
        }
        for k in 0..4 {
            if pts_y[k] < 0 {
                if pts_id[k] < oldest_src_id {
                    pts_y[k] = 0;
                    if s.st.sel_mode != SEL_BLOCK { pts_x[k] = 0; }
                } else {
                    pts_y[k] = total_src_lines - 1;
                    if s.st.sel_mode != SEL_BLOCK { pts_x[k] = if pts_y[k] < s.st.sb_count { s.st.sb_cols } else { s.st.cols }; }
                }
            } else if pts_y[k] >= total_src_lines {
                pts_y[k] = total_src_lines - 1;
                if s.st.sel_mode != SEL_BLOCK { pts_x[k] = if pts_y[k] < s.st.sb_count { s.st.sb_cols } else { s.st.cols }; }
            }
        }
    }
    if has_view {
        if pts_y[4] < 0 { pts_y[4] = 0; }
        if pts_y[4] >= total_src_lines { pts_y[4] = total_src_lines - 1; }
    }

    var logical_lines: PCell[>..] = [];
    var line_offsets: i32[>..] = [];
    var line_lengths: i32[>..] = [];
    var line_prompts: u8[>..] = [];

    var cursor_line_idx: i32 = -1;
    var cursor_char_offset: i32 = -1;

    var line_start: i64 = 0;
    var cur_line_len: i32 = 0;
    var cur_line_prompt: u8 = 0;

    for abs_r in 0..total_src_lines {
        let is_sb = abs_r < s.st.sb_count;
        let is_wrapped = if is_sb {
            let lidx = (s.st.sb_head + abs_r) % s.st.sb_cap_lines;
            if lidx < s.sb_wrapped_rows.len { s.sb_wrapped_rows[lidx] } else { 0 }
        } else {
            let lr = abs_r - s.st.sb_count;
            let pr = phys_row(s, lr);
            if pr < s.wrapped_rows.len { s.wrapped_rows[pr] } else { 0 }
        };
        let is_prompt = if is_sb {
            let lidx = (s.st.sb_head + abs_r) % s.st.sb_cap_lines;
            if lidx < s.sb_prompt_rows.len { s.sb_prompt_rows[lidx] } else { 0 }
        } else {
            let lr = abs_r - s.st.sb_count;
            let pr = phys_row(s, lr);
            if pr < s.prompt_rows.len { s.prompt_rows[pr] } else { 0 }
        };
        if cur_line_len == 0 && is_prompt != 0 { cur_line_prompt = 1; }

        let cols_in_row = if is_sb { s.st.sb_cols } else { s.st.cols };
        var row_end: i32 = cols_in_row;
        if is_wrapped == 0 {
            while row_end > 0 {
                let cell = history_cell(s, abs_r, row_end - 1);
                if cell.cp != 0x20 || cell.attrs != 0 || cell.combining != 0 || cell.link_id != 0 {
                    break;
                }
                row_end -= 1;
            }
        }

        // Track selection / viewport anchors falling on this source physical row
        let cur_line_idx = line_lengths.len as i32;
        for k in 0..5 {
            if pts_on[k] && abs_r == pts_y[k] {
                pts_line[k] = cur_line_idx;
                if k < 4 && s.st.sel_mode == SEL_LINE {
                    let is_tail = if k < 2 {
                        (k == 1 && pts_y[1] >= pts_y[0]) || (k == 0 && pts_y[0] > pts_y[1])
                    } else {
                        (k == 3 && pts_y[3] >= pts_y[2]) || (k == 2 && pts_y[2] > pts_y[3])
                    };
                    if is_tail {
                        pts_off[k] = cur_line_len + (if row_end > 0 { row_end - 1 } else { 0 });
                        pts_eol[k] = true;
                    } else {
                        pts_off[k] = cur_line_len;
                        pts_eol[k] = false;
                    }
                } else if k < 4 && s.st.sel_mode == SEL_BLOCK {
                    pts_off[k] = cur_line_len;
                } else {
                    let cx_in = if pts_x[k] < 0 { 0 } else if pts_x[k] >= cols_in_row { cols_in_row - 1 } else { pts_x[k] };
                    let off_c = if cx_in > row_end { row_end } else { cx_in };
                    pts_off[k] = cur_line_len + off_c;
                }
            }
        }

        // If cursor is on this physical line, don't trim past the cursor's column!
        if abs_r == cursor_abs_r {
            let cur_col = if s.st.cx < 0 { 0 } else if s.st.cx >= cols_in_row { cols_in_row - 1 } else { s.st.cx };
            let offset_col = if s.st.wrap_pending && cur_col == cols_in_row - 1 { cols_in_row } else { cur_col };
            if row_end < offset_col { row_end = offset_col; }
            cursor_line_idx = line_lengths.len as i32;
            cursor_char_offset = cur_line_len + offset_col;
        }

        for c in 0..row_end {
            logical_lines.push(pc_from_cell(history_cell(s, abs_r, c)));
            cur_line_len += 1;
        }

        if is_wrapped == 0 || abs_r == total_src_lines - 1 {
            line_offsets.push(line_start as i32);
            line_lengths.push(cur_line_len);
            line_prompts.push(cur_line_prompt);
            line_start = logical_lines.len;
            cur_line_len = 0;
            cur_line_prompt = 0;
        }
    }

    // 2. Reflow logical lines into new column width nc
    var reflowed_rows: PCell[>..] = [];
    var reflowed_wrapped: u8[>..] = [];
    var reflowed_prompts: u8[>..] = [];
    var cursor_reflowed_row: i32 = -1;
    var cursor_reflowed_col: i32 = 0;

    for l in 0..line_lengths.len {
        let off = line_offsets[l] as i64;
        let len = line_lengths[l];
        let pmt = line_prompts[l];
        let line_start_row = reflowed_wrapped.len as i32;

        if l == cursor_line_idx {
            let sub = if cursor_char_offset >= 0 { cursor_char_offset / nc } else { 0 };
            cursor_reflowed_row = line_start_row + sub;
            cursor_reflowed_col = if cursor_char_offset >= 0 { cursor_char_offset % nc } else { 0 };
        }
        for k in 0..5 {
            if pts_on[k] && pts_line[k] == (l as i32) {
                let mr, mc = map_offset_to_reflow(len, line_start_row, nc, pts_off[k], pts_eol[k]);
                pts_out_r[k] = mr;
                pts_out_c[k] = mc;
            }
        }

        if len == 0 {
            for _ in 0..nc { reflowed_rows.push(b); }
            reflowed_wrapped.push(0);
            reflowed_prompts.push(pmt);
            continue;
        }

        var rem = len;
        var src_idx = off;
        var first_subrow = true;
        while rem > 0 {
            let take = if rem < nc { rem } else { nc };
            for c in 0..nc {
                if c < take {
                    reflowed_rows.push(logical_lines[src_idx]);
                    src_idx += 1;
                } else {
                    reflowed_rows.push(b);
                }
            }
            rem -= take;
            reflowed_wrapped.push(if rem > 0 { 1 } else { 0 });
            reflowed_prompts.push(if first_subrow { pmt } else { 0 });
            first_subrow = false;
        }
    }

    if cursor_reflowed_row < 0 {
        cursor_reflowed_row = 0;
        cursor_reflowed_col = 0;
    }
    let max_reflow_idx = if reflowed_wrapped.len > 0 { (reflowed_wrapped.len as i32) - 1 } else { 0 };
    if cursor_reflowed_row > max_reflow_idx {
        cursor_reflowed_row = max_reflow_idx;
        cursor_reflowed_col = nc - 1;
    }
    if cursor_reflowed_col >= nc { cursor_reflowed_col = nc - 1; }
    if cursor_reflowed_col < 0 { cursor_reflowed_col = 0; }

    // 3. Anchoring viewport and scrollback with fresh stable row IDs:
    let total_reflowed = reflowed_wrapped.len as i32;
    var reflowed_ids: i64[>..] = [];
    for _ in 0..total_reflowed {
        reflowed_ids.push(s.st.next_line_id);
        s.st.next_line_id += 1;
    }

    var live_start_row: i32 = 0;
    if total_reflowed > nr {
        live_start_row = total_reflowed - nr;
        if cursor_reflowed_row < live_start_row {
            live_start_row = cursor_reflowed_row;
        }
    }
    let sb_count = live_start_row;

    s.st.cols = nc; s.st.rows = nr;
    s.st.sb_cols = nc;
    s.st.sb_head = 0;
    var dropped_reflow: i32 = 0;
    var sb_take_count: i32 = 0;
    if s.st.sb_cap_lines > 0 && sb_count > 0 {
        let sb_take_start = if sb_count > s.st.sb_cap_lines { sb_count - s.st.sb_cap_lines } else { 0 };
        dropped_reflow = sb_take_start;
        sb_take_count = sb_count - sb_take_start;
    } else if sb_count > 0 {
        dropped_reflow = sb_count;
    }
    let new_ring = nr + sb_take_count;
    s.st.ring_rows = new_ring;
    s.st.grid_offset = sb_take_count;
    s.st.saved_grid_offset = sb_take_count;
    s.st.sb_count = sb_take_count;

    s.cells.clear();
    s.wrapped_rows.clear();
    s.prompt_rows.clear();
    s.plain_rows.clear();
    s.row_blank.clear();
    s.row_used.clear();
    s.dirty_rows.clear();
    s.live_line_ids.clear();
    s.alt_line_ids.clear();
    let meta_total = new_ring;
    for _ in 0..meta_total {
        s.wrapped_rows.push(0);
        s.prompt_rows.push(0);
        s.plain_rows.push(0);
        s.live_line_ids.push(0);
    }
    for _ in 0..(new_ring + nr) {
        s.row_blank.push(0);
        s.row_used.push(nc as u16);
    }
    for _ in 0..nr { s.dirty_rows.push(2); }
    for _ in 0..nr { s.alt_line_ids.push(0); }
    for _ in 0..((nc as i64) * ((new_ring + nr) as i64)) { s.cells.push(b); }

    let live_rows_to_copy = if total_reflowed - live_start_row < nr { total_reflowed - live_start_row } else { nr };
    for r in 0..live_rows_to_copy {
        let src_r = live_start_row + r;
        let src_base = (src_r as i64) * nc;
        let dst_base = ((sb_take_count + r) as i64) * nc;
        for c in 0..nc {
            s.cells[dst_base + c] = reflowed_rows[src_base + c];
        }
        s.wrapped_rows[sb_take_count + r] = reflowed_wrapped[src_r];
        s.prompt_rows[sb_take_count + r] = reflowed_prompts[src_r];
        s.live_line_ids[sb_take_count + r] = reflowed_ids[src_r];
    }
    for r in live_rows_to_copy..nr {
        s.live_line_ids[sb_take_count + r] = s.st.next_line_id;
        s.st.next_line_id += 1;
    }

    s.sb_prompt_rows.clear();
    s.sb_wrapped_rows.clear();
    s.sb_line_ids.clear();
    s.st.sb_ids_monotonic = true;
    s.st.live_ids_reordered = false;
    if sb_take_count > 0 {
        for i in 0..sb_take_count {
            let src_r = dropped_reflow + i;
            let src_base = (src_r as i64) * nc;
            let dst_base = (i as i64) * nc;
            for c in 0..nc {
                s.cells[dst_base + c] = reflowed_rows[src_base + c];
            }
            s.sb_wrapped_rows.push(reflowed_wrapped[src_r]);
            s.sb_prompt_rows.push(reflowed_prompts[src_r]);
            s.sb_line_ids.push(reflowed_ids[src_r]);
        }
    }
    s.st.sb_dropped += dropped_reflow;

    s.st.cy = cursor_reflowed_row - live_start_row;
    s.st.cx = cursor_reflowed_col;
    clamp_cursor(s);
    if s.st.cx > 0 && pc_flags(s.cells[(phys_row(s, s.st.cy) as i64) * nc + s.st.cx]) == CELL_WIDE_CONT {
        s.st.cx -= 1;
    }

    if has_view {
        let new_view_top = pts_out_r[4] - dropped_reflow;
        let clamped_top = if new_view_top < 0 { 0 } else { new_view_top };
        s.st.view_offset = s.st.sb_count - clamped_top;
        if s.st.view_offset < 0 { s.st.view_offset = 0; }
        if s.st.view_offset > s.st.sb_count { s.st.view_offset = s.st.sb_count; }
    } else if s.st.view_offset > s.st.sb_count {
        s.st.view_offset = s.st.sb_count;
    }
    s.st.scroll_top = 0; s.st.scroll_bottom = nr - 1;
    s.st.wrap_pending = false;
    reset_tabs(s);
    if has_sel {
        let max_new = s.st.sb_count + nr - 1;
        var r0 = pts_out_r[0] - dropped_reflow;
        var r1 = pts_out_r[1] - dropped_reflow;
        if sel_blank_only || (r0 < 0 && r1 < 0) || (r0 > max_new && r1 > max_new) {
            s.st.sel_active = false;
        } else {
            var ar0 = pts_out_r[2] - dropped_reflow;
            var ar1 = pts_out_r[3] - dropped_reflow;
            var c0 = if s.st.sel_mode == SEL_BLOCK {
                if pts_x[0] < 0 { 0 } else if pts_x[0] >= nc { nc - 1 } else { pts_x[0] }
            } else { pts_out_c[0] };
            var c1 = if s.st.sel_mode == SEL_BLOCK {
                if pts_x[1] < 0 { 0 } else if pts_x[1] >= nc { nc - 1 } else { pts_x[1] }
            } else { pts_out_c[1] };
            if r0 < 0 { r0 = 0; if s.st.sel_mode != SEL_BLOCK { c0 = 0; } }
            if r1 < 0 { r1 = 0; if s.st.sel_mode != SEL_BLOCK { c1 = 0; } }
            if r0 > max_new { r0 = max_new; if s.st.sel_mode != SEL_BLOCK { c0 = nc - 1; } }
            if r1 > max_new { r1 = max_new; if s.st.sel_mode != SEL_BLOCK { c1 = nc - 1; } }
            if ar0 < 0 { ar0 = 0; } else if ar0 > max_new { ar0 = max_new; }
            if ar1 < 0 { ar1 = 0; } else if ar1 > max_new { ar1 = max_new; }
            s.st.sel_id0 = line_id_at_abs(s, r0); s.st.sel_x0 = c0;
            s.st.sel_id1 = line_id_at_abs(s, r1); s.st.sel_x1 = c1;
            s.st.sel_anchor_id0 = line_id_at_abs(s, ar0);
            s.st.sel_anchor_x0 = if s.st.sel_mode == SEL_BLOCK {
                if pts_x[2] < 0 { 0 } else if pts_x[2] >= nc { nc - 1 } else { pts_x[2] }
            } else { pts_out_c[2] };
            s.st.sel_anchor_id1 = line_id_at_abs(s, ar1);
            s.st.sel_anchor_x1 = if s.st.sel_mode == SEL_BLOCK {
                if pts_x[3] < 0 { 0 } else if pts_x[3] >= nc { nc - 1 } else { pts_x[3] }
            } else { pts_out_c[3] };
        }
    }
    s.st.sel_cache_valid = false;
    s.st.full_redraw_frames = 2;
}

fn scroll_viewport(s: Screen&, delta: i32) {
    if s.st.alt_screen { return; }
    var next = s.st.view_offset + delta;
    if next < 0 { next = 0; }
    if next > s.st.sb_count { next = s.st.sb_count; }
    if next != s.st.view_offset {
        s.st.view_offset = next;
        mark_all_dirty(s);
    }
}

// Unified absolute history indexing: abs_line in 0 .. (sb_count + rows - 1)
fn total_history_lines(s: Screen&) -> i32 {
    return if s.st.alt_screen { s.st.rows } else { s.st.sb_count + s.st.rows };
}

fn history_cell(s: Screen&, abs_line: i32, col: i32) -> Cell {
    if col < 0 || col >= s.st.cols { return blank_cell(s); }
    if s.st.alt_screen {
        if abs_line < 0 || abs_line >= s.st.rows { return blank_cell(s); }
        let pr = phys_row(s, abs_line);
        if pr >= 0 && pr < s.row_blank.len && s.row_blank[pr] != 0 { return blank_cell(s); }
        return pc_unpack(s.cells[(pr as i64) * s.st.cols + col]);
    }
    if abs_line < 0 || abs_line >= s.st.sb_count + s.st.rows { return blank_cell(s); }
    var pr = s.st.grid_offset + abs_line - s.st.sb_count;
    if pr < 0 { pr += s.st.ring_rows; } else if pr >= s.st.ring_rows { pr -= s.st.ring_rows; }
    if pr >= 0 && pr < s.row_blank.len && s.row_blank[pr] != 0 { return blank_cell(s); }
    let idx = (pr as i64) * s.st.cols + col;
    return if idx >= 0 && idx < s.cells.len { pc_unpack(s.cells[idx]) } else { blank_cell(s) };
}

fn history_is_prompt(s: Screen&, abs_line: i32) -> bool {
    if s.st.alt_screen || abs_line < 0 || abs_line >= s.st.sb_count + s.st.rows { return false; }
    if abs_line < s.st.sb_count {
        let line_idx = (s.st.sb_head + abs_line) % s.st.sb_cap_lines;
        return line_idx < s.sb_prompt_rows.len && s.sb_prompt_rows[line_idx] != 0;
    }
    let live_row = abs_line - s.st.sb_count;
    let pr = phys_row(s, live_row);
    return pr < s.prompt_rows.len && s.prompt_rows[pr] != 0;
}

// Jump to previous currently-not-visible prompt (Ctrl+Shift+Z, requires OSC 133;A)
fn jump_prev_prompt(s: Screen&) -> bool {
    if s.st.alt_screen { return false; }
    let top_visible = s.st.sb_count - s.st.view_offset;
    var line = top_visible - 1;
    while line >= 0 {
        if history_is_prompt(s, line) {
            s.st.view_offset = s.st.sb_count - line;
            if s.st.view_offset > s.st.sb_count { s.st.view_offset = s.st.sb_count; }
            mark_all_dirty(s);
            return true;
        }
        line -= 1;
    }
    return false;
}

// Jump to next prompt (Ctrl+Shift+X, requires OSC 133;A)
fn jump_next_prompt(s: Screen&) -> bool {
    if s.st.alt_screen { return false; }
    let top_visible = s.st.sb_count - s.st.view_offset;
    let total = s.st.sb_count + s.st.rows;
    var line = top_visible + 1;
    while line < total {
        if history_is_prompt(s, line) {
            var next_off = s.st.sb_count - line;
            if next_off < 0 { next_off = 0; }
            s.st.view_offset = next_off;
            mark_all_dirty(s);
            return true;
        }
        line += 1;
    }
    return false;
}

// Select the output of the most recent command between previous prompt and current line
fn select_last_command_output(s: Screen&) -> bool {
    if s.st.alt_screen { return false; }
    var prompt_line: i32 = -1;
    var line: i32 = s.st.sb_count + s.st.cy;
    if history_is_prompt(s, line) {
        line -= 1;
    }
    while line >= 0 {
        if history_is_prompt(s, line) {
            prompt_line = line;
            break;
        }
        line -= 1;
    }
    if prompt_line < 0 { return false; }
    let start_line: i32 = prompt_line + 1;
    var end_line: i32 = s.st.sb_count + s.st.cy;
    if history_is_prompt(s, end_line) {
        end_line -= 1;
    }
    if start_line > end_line { return false; }

    set_sel_abs(s, SEL_LINE, 0, start_line, s.st.cols - 1, end_line);
    mark_all_dirty(s);
    return true;
}

fn visible_row_to_abs(s: Screen&, row: i32) -> i32 {
    return if s.st.alt_screen { row } else { s.st.sb_count - s.st.view_offset + row };
}

fn abs_to_visible_row(s: Screen&, abs_line: i32) -> i32 {
    return if s.st.alt_screen { abs_line } else { abs_line - (s.st.sb_count - s.st.view_offset) };
}

fn visible_cell(s: Screen&, col: i32, row: i32) -> Cell {
    if col < 0 || col >= s.st.cols || row < 0 || row >= s.st.rows { return blank_cell(s); }
    if s.st.view_offset == 0 || s.st.alt_screen {
        let pr = phys_row(s, row);
        if pr >= 0 && pr < s.row_blank.len && s.row_blank[pr] != 0 { return blank_cell(s); }
        return pc_unpack(s.cells[(pr as i64) * s.st.cols + col]);
    }
    let abs_line = s.st.sb_count - s.st.view_offset + row;
    return history_cell(s, abs_line, col);
}

fn prepare_render(s: Screen&) {
    materialize_live_rows(s);
}

fn history_is_wrapped(s: Screen&, abs_line: i32) -> bool {
    let total = total_history_lines(s);
    if abs_line < 0 || abs_line >= total { return false; }
    if s.st.alt_screen {
        let pr = phys_row(s, abs_line);
        return pr >= 0 && pr < s.wrapped_rows.len && s.wrapped_rows[pr] != 0;
    }
    if abs_line < s.st.sb_count {
        let lidx = (s.st.sb_head + abs_line) % s.st.sb_cap_lines;
        return lidx < s.sb_wrapped_rows.len && s.sb_wrapped_rows[lidx] != 0;
    }
    let lr = abs_line - s.st.sb_count;
    let pr = phys_row(s, lr);
    return pr >= 0 && pr < s.wrapped_rows.len && s.wrapped_rows[pr] != 0;
}

fn is_url_char(cp: u32) -> bool {
    if cp <= 0x20 || cp >= 0x7F { return false; }
    if cp == '"' || cp == '\'' || cp == '<' || cp == '>' || cp == '`' ||
       cp == '{' || cp == '}' || cp == '|' || cp == '\\' || cp == '^' {
        return false;
    }
    return true;
}

fn ascii_ci_match(buf: const u8[:], pos: i64, pat: const u8[:]) -> bool {
    if pos < 0 || pos + pat.len > buf.len { return false; }
    for i in 0..pat.len {
        var a = buf[pos + i];
        let b = pat[i];
        if a >= 'A' && a <= 'Z' { a += 32; }
        if a != b { return false; }
    }
    return true;
}

fn starts_url_scheme_at(buf: const u8[:], pos: i64) -> bool {
    return ascii_ci_match(buf, pos, "https://") ||
           ascii_ci_match(buf, pos, "http://")  ||
           ascii_ci_match(buf, pos, "ftp://")   ||
           ascii_ci_match(buf, pos, "file://");
}

fn trim_url_end_bytes(buf: const u8[:], start: i64, raw_end: i64) -> i64 {
    var end = raw_end;
    while end > start {
        let last = buf[end - 1];
        if last == '.' || last == ',' || last == ';' || last == ':' || last == '!' || last == '?' {
            end -= 1;
        } else if last == ')' || last == ']' {
            let open_ch: u8 = if last == ')' { '(' } else { '[' };
            var open_cnt: i32 = 0;
            var close_cnt: i32 = 0;
            for k in start..end {
                if buf[k] == open_ch { open_cnt += 1; }
                else if buf[k] == last { close_cnt += 1; }
            }
            if close_cnt > open_cnt {
                end -= 1;
            } else {
                break;
            }
        } else {
            break;
        }
    }
    return end;
}

fn cell_has_content(c: Cell) -> bool {
    return c.flags == 0 && c.cp > 0x20;
}

fn first_nonblank_col(s: Screen&, abs_line: i32) -> i32 {
    var c: i32 = 0;
    while c < s.st.cols {
        if cell_has_content(history_cell(s, abs_line, c)) { return c; }
        c += 1;
    }
    return -1;
}

fn last_nonblank_col(s: Screen&, abs_line: i32) -> i32 {
    var c = s.st.cols - 1;
    while c >= 0 {
        if cell_has_content(history_cell(s, abs_line, c)) { return c; }
        c -= 1;
    }
    return -1;
}

// Length of the URL-character run touching the end of the line, ending at the
// last non-blank cell.
fn trailing_url_run_len(s: Screen&, abs_line: i32) -> i32 {
    let last = last_nonblank_col(s, abs_line);
    if last < 0 { return 0; }
    var n: i32 = 0;
    var c = last;
    while c >= 0 {
        let vc = history_cell(s, abs_line, c);
        if vc.flags != 0 || !is_url_char(vc.cp) { break; }
        n += 1;
        c -= 1;
    }
    return n;
}

// A hard-wrapped URL fragment row: an indented line made only of URL
// characters. Some programs (e.g. `agy` printing a 319-char Google sign-in
// link) word-wrap long URLs into several indented rows instead of relying on
// terminal autowrap, so the usual wrapped-row tracking cannot join them.
fn url_continuation_len(s: Screen&, abs_line: i32) -> i32 {
    let first = first_nonblank_col(s, abs_line);
    if first < 0 { return 0; }
    let last = last_nonblank_col(s, abs_line);
    var c = first;
    while c <= last {
        let vc = history_cell(s, abs_line, c);
        if vc.flags != 0 || !is_url_char(vc.cp) { return 0; }
        c += 1;
    }
    let n = last - first + 1;
    // Require indentation: an unindented line that merely starts with URL
    // characters is treated as a new line, not a wrapped fragment.
    if first == 0 || n < 16 { return 0; }
    return n;
}

fn url_continues(s: Screen&, prev_abs: i32, abs_line: i32) -> bool {
    if trailing_url_run_len(s, prev_abs) < 16 { return false; }
    return url_continuation_len(s, abs_line) >= 16;
}

fn url_at_cell(s: Screen&, col: i32, row: i32, out: u8[>..]&) -> bool {
    out.clear();
    if col < 0 || col >= s.st.cols || row < 0 || row >= s.st.rows { return false; }

    let cell = visible_cell(s, col, row);
    if cell.link_id > 0 && get_hyperlink(s, cell.link_id, out) && out.len > 0 {
        return true;
    }
    out.clear();

    let total = total_history_lines(s);
    let abs_target = visible_row_to_abs(s, row);
    if abs_target < 0 || abs_target >= total { return false; }

    var abs_start = abs_target;
    var back_steps: i32 = 0;
    while abs_start > 0 && back_steps < 16 &&
          (history_is_wrapped(s, abs_start - 1) || url_continues(s, abs_start - 1, abs_start)) {
        abs_start -= 1;
        back_steps += 1;
    }
    var abs_end = abs_target;
    var fwd_steps: i32 = 0;
    while abs_end + 1 < total && fwd_steps < 16 &&
          (history_is_wrapped(s, abs_end) || url_continues(s, abs_end, abs_end + 1)) {
        abs_end += 1;
        fwd_steps += 1;
    }

    var flat: u8[>..] = [];
    var target_pos: i64 = -1;
    for r in abs_start..(abs_end + 1) {
        var c0: i32 = 0;
        var c1: i32 = s.st.cols;
        // Rows joined only by hard-wrap keep their indentation and trailing
        // padding; trim it so the fragments concatenate into one token.
        if r > abs_start && !history_is_wrapped(s, r - 1) {
            let f = first_nonblank_col(s, r);
            c0 = if f < 0 { s.st.cols } else { f };
        }
        if r < abs_end && !history_is_wrapped(s, r) {
            let l = last_nonblank_col(s, r);
            c1 = if l < 0 { 0 } else { l + 1 };
        }
        for c in c0..c1 {
            let vc = history_cell(s, r, c);
            let idx = flat.len;
            if r == abs_target && c == col {
                target_pos = idx;
            }
            if vc.flags != 0 {
                flat.push(' ');
            } else if vc.cp >= 0x21 && vc.cp < 0x7F {
                flat.push(vc.cp as! u8);
            } else {
                flat.push(' ');
            }
        }
    }

    if target_pos < 0 || target_pos >= flat.len || !is_url_char(flat[target_pos]) {
        return false;
    }

    var tok_start = target_pos;
    while tok_start > 0 && is_url_char(flat[tok_start - 1]) {
        tok_start -= 1;
    }
    var tok_end = target_pos + 1;
    while tok_end < flat.len && is_url_char(flat[tok_end]) {
        tok_end += 1;
    }

    var p = tok_start;
    while p <= target_pos {
        if starts_url_scheme_at(flat, p) {
            let trimmed_end = trim_url_end_bytes(flat, p, tok_end);
            if trimmed_end - p >= 8 && target_pos >= p && target_pos < trimmed_end {
                let lim = if trimmed_end - p > 4095 { p + 4095 } else { trimmed_end };
                for k in p..lim { out.push(flat[k]); }
                return true;
            }
        }
        p += 1;
    }
    return false;
}

fn has_url_at(s: Screen&, col: i32, row: i32) -> bool {
    var tmp: u8[>..] = [];
    return url_at_cell(s, col, row, tmp);
}

// -------------------------------------------------------------------------
// Word, Quote, Row, Block, Pane & Extend Selection Helpers
// -------------------------------------------------------------------------
fn is_pane_divider_cp(cp: u32) -> bool {
    return cp == 0x2502 || cp == 0x2503 || cp == 0x2506 || cp == 0x2507 ||
           cp == 0x250A || cp == 0x250B || cp == 0x2551 ||
           cp == 0x258E || cp == 0x258F || cp == 0x2595;
}

fn is_pane_border_cp(cp: u32) -> bool {
    if is_pane_divider_cp(cp) { return true; }
    if cp >= 0x250C && cp <= 0x254B { return true; }
    return cp == 0x2554 || cp == 0x2557 || cp == 0x255A || cp == 0x255D ||
           cp == 0x2560 || cp == 0x2563 || cp == 0x2566 || cp == 0x2569 ||
           cp == 0x256C || (cp >= 0x256D && cp <= 0x2570);
}

fn cell_eff_bg(c: Cell) -> u32 {
    return if (c.attrs & ATTR_INVERSE) != 0 { c.fg } else { c.bg };
}

fn col_has_vertical_divider(s: Screen&, col: i32, cy0: i32, cy1: i32) -> bool {
    if col < 0 || col >= s.st.cols || cy1 <= cy0 { return false; }
    var vert_cnt: i32 = 0;
    for r in cy0..(cy1 + 1) {
        let cp = history_cell(s, r, col).cp;
        if !is_pane_border_cp(cp) { return false; }
        if is_pane_divider_cp(cp) { vert_cnt += 1; }
    }
    return vert_cnt >= 2 || (vert_cnt == 1 && (cy1 - cy0) == 1);
}

fn col_has_bg_split(s: Screen&, split: i32, cy0: i32, cy1: i32, on_right_side: bool) -> bool {
    if split <= 0 || split >= s.st.cols || cy1 <= cy0 { return false; }
    if on_right_side {
        if s.st.cols - split < 6 { return false; }
        let panel_bg = cell_eff_bg(history_cell(s, cy0, split));
        for r in cy0..(cy1 + 1) {
            let bg_l = cell_eff_bg(history_cell(s, r, split - 1));
            let bg_r = cell_eff_bg(history_cell(s, r, split));
            if bg_l == bg_r || bg_r != panel_bg { return false; }
            let end_bg = cell_eff_bg(history_cell(s, r, s.st.cols - 1));
            let next_bg = cell_eff_bg(history_cell(s, r, split + 1));
            if end_bg != panel_bg && next_bg != panel_bg { return false; }
        }
        return true;
    }
    if split < 6 { return false; }
    let panel_bg = cell_eff_bg(history_cell(s, cy0, split - 1));
    for r in cy0..(cy1 + 1) {
        let bg_l = cell_eff_bg(history_cell(s, r, split - 1));
        let bg_r = cell_eff_bg(history_cell(s, r, split));
        if bg_l == bg_r || bg_l != panel_bg { return false; }
        let edge0_bg = cell_eff_bg(history_cell(s, r, 0));
        let prev_bg = cell_eff_bg(history_cell(s, r, split - 2));
        if edge0_bg != panel_bg && prev_bg != panel_bg { return false; }
    }
    return true;
}

fn col_is_split(s: Screen&, split: i32, cy0: i32, cy1: i32, on_right_side: bool) -> bool {
    let div_col = if on_right_side { split - 1 } else { split };
    if cy0 < cy1 {
        return col_has_vertical_divider(s, div_col, cy0, cy1) ||
               col_has_bg_split(s, split, cy0, cy1, on_right_side);
    }
    let total = total_history_lines(s);
    if cy0 > 0 && (col_has_vertical_divider(s, div_col, cy0 - 1, cy0) ||
                   col_has_bg_split(s, split, cy0 - 1, cy0, on_right_side)) {
        return true;
    }
    if cy0 + 1 < total && (col_has_vertical_divider(s, div_col, cy0, cy0 + 1) ||
                           col_has_bg_split(s, split, cy0, cy0 + 1, on_right_side)) {
        return true;
    }
    return false;
}

fn detect_pane_bounds(s: Screen&, y0: i32, y1: i32, x0: i32, x1: i32) -> i32, i32 {
    if s.st.cols < 4 { return 0, s.st.cols - 1; }
    let total = total_history_lines(s);
    if total < 2 { return 0, s.st.cols - 1; }
    var ay0 = if y0 < y1 { y0 } else { y1 };
    var ay1 = if y0 > y1 { y0 } else { y1 };
    if ay0 < 0 { ay0 = 0; }
    if ay1 >= total { ay1 = total - 1; }
    if ay0 > ay1 { return 0, s.st.cols - 1; }

    var min_x = if x0 < x1 { x0 } else { x1 };
    var max_x = if x0 > x1 { x0 } else { x1 };
    if min_x < 0 { min_x = 0; }
    if max_x >= s.st.cols { max_x = s.st.cols - 1; }

    var left_b: i32 = 0;
    var split = min_x;
    while split >= 1 {
        if col_is_split(s, split, ay0, ay1, true) {
            left_b = split;
            break;
        }
        split -= 1;
    }

    var right_b: i32 = s.st.cols - 1;
    var rsplit = max_x + 1;
    while rsplit < s.st.cols {
        if col_is_split(s, rsplit, ay0, ay1, false) {
            right_b = rsplit - 1;
            break;
        }
        rsplit += 1;
    }

    if left_b > min_x { left_b = min_x; }
    if right_b < max_x { right_b = max_x; }
    return left_b, right_b;
}

fn resolve_sel_bounds(s: Screen&) -> bool {
    if !s.st.sel_active { return false; }
    if s.st.sel_cache_valid { return true; }

    let total = total_history_lines(s);
    if total <= 0 {
        s.st.sel_active = false;
        return false;
    }
    let oldest_id = line_id_at_abs(s, 0);
    var y0 = abs_for_line_id(s, s.st.sel_id0);
    var x0 = s.st.sel_x0;
    var y1 = abs_for_line_id(s, s.st.sel_id1);
    var x1 = s.st.sel_x1;

    if y0 < 0 && y1 < 0 {
        let can_span_sb = !s.st.alt_screen && s.st.sb_count > 0 &&
                          ((s.st.sel_id0 < oldest_id && s.st.sel_id1 >= oldest_id) ||
                           (s.st.sel_id1 < oldest_id && s.st.sel_id0 >= oldest_id));
        if !can_span_sb {
            s.st.sel_active = false;
            return false;
        }
        y0 = if s.st.sel_id0 < oldest_id { 0 } else { s.st.sb_count - 1 };
        y1 = if s.st.sel_id1 < oldest_id { 0 } else { s.st.sb_count - 1 };
        if s.st.sel_mode != SEL_BLOCK {
            x0 = if s.st.sel_id0 < oldest_id { 0 } else { s.st.cols - 1 };
            x1 = if s.st.sel_id1 < oldest_id { 0 } else { s.st.cols - 1 };
        }
    }

    var clipped0 = false;
    var clipped1 = false;
    if y0 < 0 {
        if s.st.sel_id0 < oldest_id {
            y0 = 0;
            clipped0 = true;
            if s.st.sel_mode != SEL_BLOCK { x0 = 0; }
        } else if !s.st.alt_screen && s.st.sb_count > 0 && y1 < s.st.sb_count {
            y0 = s.st.sb_count - 1;
            if s.st.sel_mode != SEL_BLOCK { x0 = s.st.cols - 1; }
        } else {
            s.st.sel_active = false;
            return false;
        }
    }
    if y1 < 0 {
        if s.st.sel_id1 < oldest_id {
            y1 = 0;
            clipped1 = true;
            if s.st.sel_mode != SEL_BLOCK { x1 = 0; }
        } else if !s.st.alt_screen && s.st.sb_count > 0 && y0 < s.st.sb_count {
            y1 = s.st.sb_count - 1;
            if s.st.sel_mode != SEL_BLOCK { x1 = s.st.cols - 1; }
        } else {
            s.st.sel_active = false;
            return false;
        }
    }

    if s.st.sel_mode == SEL_BLOCK {
        if y0 > y1 { let ty = y0; y0 = y1; y1 = ty; }
        if x0 > x1 { let tx = x0; x0 = x1; x1 = tx; }
        s.st.sel_cache_left = x0;
        s.st.sel_cache_right = x1;
    } else if s.st.sel_mode == SEL_LINE {
        if y0 > y1 { let ty = y0; y0 = y1; y1 = ty; let tc = x0; x0 = x1; x1 = tc; }
        let lb, rb = detect_pane_bounds(s, y0, y1, x0, x1);
        s.st.sel_cache_left = lb;
        s.st.sel_cache_right = rb;
        x0 = lb;
        x1 = rb;
    } else {
        var c0 = clipped0;
        if y0 > y1 || (y0 == y1 && x0 > x1) {
            let ty = y0; y0 = y1; y1 = ty;
            let tx = x0; x0 = x1; x1 = tx;
            c0 = clipped1;
        }
        var lb: i32 = 0;
        var rb: i32 = s.st.cols - 1;
        if y0 != y1 {
            lb, rb = detect_pane_bounds(s, y0, y1, x0, x1);
        }
        if c0 { x0 = lb; }
        s.st.sel_cache_left = lb;
        s.st.sel_cache_right = rb;
    }

    s.st.sel_cache_valid = true;
    s.st.sel_cache_mode = s.st.sel_mode;
    s.st.sel_cache_x0 = x0; s.st.sel_cache_y0 = y0;
    s.st.sel_cache_x1 = x1; s.st.sel_cache_y1 = y1;
    return true;
}

fn is_word_sep(cp: u32, whitespace_only: bool) -> bool {
    if cp == 0 || cp == 0x20 || cp == 0x09 { return true; }
    if (cp >= 0x2500 && cp <= 0x257F) || (cp >= 0x2588 && cp <= 0x259F) { return true; }
    if whitespace_only { return false; }
    return cp == '.' || cp == ',' || cp == '(' || cp == ')' ||
           cp == '[' || cp == ']' || cp == '{' || cp == '}' ||
           cp == ':' || cp == ';' || cp == '"' || cp == '\'' ||
           cp == '`' || cp == '<' || cp == '>' || cp == '|' ||
           cp == '!' || cp == '?';
}

fn cell_is_word_sep(s: Screen&, abs_y: i32, col: i32, whitespace_only: bool) -> bool {
    let c = history_cell(s, abs_y, col);
    if c.flags == CELL_WIDE_CONT && col > 0 {
        return is_word_sep(history_cell(s, abs_y, col - 1).cp, whitespace_only);
    }
    return is_word_sep(c.cp, whitespace_only);
}

fn word_bounds_at(s: Screen&, abs_y: i32, col: i32, left_b: i32, right_b: i32, whitespace_only: bool) -> i32, i32 {
    let sep = cell_is_word_sep(s, abs_y, col, whitespace_only);
    var c0 = col;
    while c0 > left_b && cell_is_word_sep(s, abs_y, c0 - 1, whitespace_only) == sep {
        c0 -= 1;
    }
    var c1 = col;
    while c1 < right_b && cell_is_word_sep(s, abs_y, c1 + 1, whitespace_only) == sep {
        c1 += 1;
    }
    if history_cell(s, abs_y, c0).flags == CELL_WIDE_CONT && c0 > left_b { c0 -= 1; }
    if history_cell(s, abs_y, c1).width == 2 && c1 + 1 <= right_b { c1 += 1; }
    return c0, c1;
}

fn snap_wide_col(s: Screen&, abs_y: i32, col: i32, is_start: bool) -> i32 {
    let c = history_cell(s, abs_y, col);
    if is_start && c.flags == CELL_WIDE_CONT && col > 0 { return col - 1; }
    if !is_start && c.width == 2 && col + 1 < s.st.cols { return col + 1; }
    return col;
}

fn select_word(s: Screen&, col: i32, row: i32, whitespace_only: bool) {
    let abs_y = visible_row_to_abs(s, row);
    let left_b, right_b = detect_pane_bounds(s, abs_y, abs_y, col, col);
    let c0, c1 = word_bounds_at(s, abs_y, col, left_b, right_b, whitespace_only);
    set_sel_abs(s, SEL_WORD, c0, abs_y, c1, abs_y);
    mark_all_dirty(s);
}

fn select_line_at(s: Screen&, col: i32, row: i32) {
    let abs_y = visible_row_to_abs(s, row);
    let left_b, right_b = detect_pane_bounds(s, abs_y, abs_y, col, col);
    set_sel_abs(s, SEL_LINE, left_b, abs_y, right_b, abs_y);
    mark_all_dirty(s);
}

fn select_line(s: Screen&, row: i32) {
    let abs_y = visible_row_to_abs(s, row);
    set_sel_abs(s, SEL_LINE, 0, abs_y, s.st.cols - 1, abs_y);
    mark_all_dirty(s);
}

// Triple-click: select inside enclosing quotes (", ', `), or pane row if not inside quotes.
fn select_quote_or_line(s: Screen&, col: i32, row: i32) {
    let abs_y = visible_row_to_abs(s, row);
    let left_b, right_b = detect_pane_bounds(s, abs_y, abs_y, col, col);
    var left_q: i32 = -1;
    var qchar: u32 = 0;
    var c = col;
    while c >= left_b {
        let cp = history_cell(s, abs_y, c).cp;
        if cp == '"' || cp == '\'' || cp == '`' {
            left_q = c;
            qchar = cp;
            break;
        }
        c -= 1;
    }
    if left_q >= left_b {
        var right_q: i32 = -1;
        var c2 = col + 1;
        while c2 <= right_b {
            if history_cell(s, abs_y, c2).cp == qchar {
                right_q = c2;
                break;
            }
            c2 += 1;
        }
        if right_q > left_q + 1 {
            set_sel_abs(s, SEL_QUOTE, left_q + 1, abs_y, right_q - 1, abs_y);
            mark_all_dirty(s);
            return;
        }
    }
    select_line_at(s, col, row);
}

fn resolve_anchor_pair(s: Screen&) -> i32, i32, i32, i32 {
    let total = total_history_lines(s);
    let max_y = if total > 0 { total - 1 } else { 0 };
    let oldest_id = if total > 0 { line_id_at_abs(s, 0) } else { s.st.next_line_id };
    var ay0 = abs_for_line_id(s, s.st.sel_anchor_id0);
    var ax0 = s.st.sel_anchor_x0;
    var ay1 = abs_for_line_id(s, s.st.sel_anchor_id1);
    var ax1 = s.st.sel_anchor_x1;
    if ay0 < 0 {
        if s.st.sel_anchor_id0 < oldest_id {
            ay0 = 0; if s.st.sel_mode != SEL_BLOCK { ax0 = 0; }
        } else if !s.st.alt_screen && s.st.sb_count > 0 {
            ay0 = s.st.sb_count - 1; if s.st.sel_mode != SEL_BLOCK { ax0 = s.st.cols - 1; }
        } else {
            ay0 = max_y; if s.st.sel_mode != SEL_BLOCK { ax0 = s.st.cols - 1; }
        }
    }
    if ay1 < 0 {
        if s.st.sel_anchor_id1 < oldest_id {
            ay1 = 0; if s.st.sel_mode != SEL_BLOCK { ax1 = 0; }
        } else if !s.st.alt_screen && s.st.sb_count > 0 {
            ay1 = s.st.sb_count - 1; if s.st.sel_mode != SEL_BLOCK { ax1 = s.st.cols - 1; }
        } else {
            ay1 = max_y; if s.st.sel_mode != SEL_BLOCK { ax1 = s.st.cols - 1; }
        }
    }
    if ay0 > max_y { ay0 = max_y; }
    if ay1 > max_y { ay1 = max_y; }
    return ax0, ay0, ax1, ay1;
}

fn update_drag_abs(s: Screen&, col: i32, abs_r: i32) {
    if !s.st.sel_active { return; }
    let ax0, ay0, ax1, ay1 = resolve_anchor_pair(s);
    let id_r = line_id_at_abs(s, abs_r);
    if s.st.sel_mode == SEL_WORD {
        let lb, rb = detect_pane_bounds(s, ay0, abs_r, ax0, col);
        let c0, c1 = word_bounds_at(s, abs_r, col, lb, rb, false);
        if abs_r < ay0 || (abs_r == ay0 && col < ax0) {
            s.st.sel_x0 = ax1; s.st.sel_id0 = line_id_at_abs(s, ay1);
            s.st.sel_x1 = c0; s.st.sel_id1 = id_r;
        } else {
            s.st.sel_x0 = ax0; s.st.sel_id0 = line_id_at_abs(s, ay0);
            s.st.sel_x1 = c1; s.st.sel_id1 = id_r;
        }
    } else if s.st.sel_mode == SEL_LINE {
        let lb, rb = detect_pane_bounds(s, ay0, abs_r, ax0, col);
        if abs_r < ay0 {
            s.st.sel_x0 = rb; s.st.sel_id0 = line_id_at_abs(s, ay1);
            s.st.sel_x1 = lb; s.st.sel_id1 = id_r;
        } else {
            s.st.sel_x0 = lb; s.st.sel_id0 = line_id_at_abs(s, ay0);
            s.st.sel_x1 = rb; s.st.sel_id1 = id_r;
        }
    } else if s.st.sel_mode == SEL_QUOTE {
        if abs_r < ay0 || (abs_r == ay0 && col < ax0) {
            s.st.sel_x0 = ax1; s.st.sel_id0 = line_id_at_abs(s, ay1);
            s.st.sel_x1 = snap_wide_col(s, abs_r, col, true); s.st.sel_id1 = id_r;
        } else if abs_r > ay1 || (abs_r == ay1 && col > ax1) {
            s.st.sel_x0 = ax0; s.st.sel_id0 = line_id_at_abs(s, ay0);
            s.st.sel_x1 = snap_wide_col(s, abs_r, col, false); s.st.sel_id1 = id_r;
        } else {
            s.st.sel_x0 = ax0; s.st.sel_id0 = line_id_at_abs(s, ay0);
            s.st.sel_x1 = ax1; s.st.sel_id1 = line_id_at_abs(s, ay1);
        }
    } else if s.st.sel_mode == SEL_BLOCK {
        s.st.sel_x1 = col;
        s.st.sel_id1 = id_r;
    } else {
        let is_back = abs_r < ay0 || (abs_r == ay0 && col < ax0);
        s.st.sel_x0 = snap_wide_col(s, ay0, ax0, !is_back);
        s.st.sel_id0 = line_id_at_abs(s, ay0);
        s.st.sel_x1 = snap_wide_col(s, abs_r, col, is_back);
        s.st.sel_id1 = id_r;
    }
    mark_all_dirty(s);
}

// Right-click / Ctrl+Right-click: extend current selection
fn extend_selection(s: Screen&, col: i32, row: i32, force_char: bool) {
    let abs_y = visible_row_to_abs(s, row);
    if !s.st.sel_active {
        let sc = snap_wide_col(s, abs_y, col, true);
        set_sel_abs(s, SEL_CHAR, sc, abs_y, sc, abs_y);
        mark_all_dirty(s);
        return;
    }
    if force_char {
        s.st.sel_mode = SEL_CHAR;
    }
    var ax0, ay0, ax1, ay1 = resolve_anchor_pair(s);
    if s.st.sel_mode == SEL_LINE && !force_char {
        let a_min = if ay0 < ay1 { ay0 } else { ay1 };
        let a_max = if ay0 > ay1 { ay0 } else { ay1 };
        if abs_y < a_min {
            s.st.sel_id0 = line_id_at_abs(s, abs_y); s.st.sel_x0 = 0;
            s.st.sel_id1 = line_id_at_abs(s, a_max); s.st.sel_x1 = s.st.cols - 1;
        } else {
            s.st.sel_id0 = line_id_at_abs(s, a_min); s.st.sel_x0 = 0;
            s.st.sel_id1 = line_id_at_abs(s, abs_y); s.st.sel_x1 = s.st.cols - 1;
        }
    } else {
        if ay0 > ay1 || (ay0 == ay1 && ax0 > ax1) {
            let ty = ay0; ay0 = ay1; ay1 = ty;
            let tx = ax0; ax0 = ax1; ax1 = tx;
        }
        let id_y = line_id_at_abs(s, abs_y);
        if abs_y < ay0 || (abs_y == ay0 && col < ax0) {
            s.st.sel_x0 = ax1; s.st.sel_id0 = line_id_at_abs(s, ay1);
            s.st.sel_x1 = snap_wide_col(s, abs_y, col, true); s.st.sel_id1 = id_y;
        } else {
            s.st.sel_x0 = ax0; s.st.sel_id0 = line_id_at_abs(s, ay0);
            s.st.sel_x1 = snap_wide_col(s, abs_y, col, false); s.st.sel_id1 = id_y;
        }
    }
    mark_all_dirty(s);
}

fn is_abs_cell_selected(s: Screen&, abs_row: i32, col: i32) -> bool {
    guard resolve_sel_bounds(s) else { return false; }
    if s.st.sel_mode == SEL_BLOCK {
        return col >= s.st.sel_cache_left && col <= s.st.sel_cache_right &&
               abs_row >= s.st.sel_cache_y0 && abs_row <= s.st.sel_cache_y1;
    }
    if s.st.sel_mode == SEL_LINE {
        if abs_row < s.st.sel_cache_y0 || abs_row > s.st.sel_cache_y1 { return false; }
        return col >= s.st.sel_cache_left && col <= s.st.sel_cache_right;
    }
    let y0 = s.st.sel_cache_y0; let x0 = s.st.sel_cache_x0;
    let y1 = s.st.sel_cache_y1; let x1 = s.st.sel_cache_x1;
    if abs_row < y0 || abs_row > y1 { return false; }
    if y0 == y1 {
        return col >= x0 && col <= x1;
    }
    if col < s.st.sel_cache_left || col > s.st.sel_cache_right { return false; }
    if abs_row == y0 && col < x0 { return false; }
    if abs_row == y1 && col > x1 { return false; }
    return true;
}

fn is_selected(s: Screen&, col: i32, row: i32) -> bool {
    return is_abs_cell_selected(s, visible_row_to_abs(s, row), col);
}

inline fn sel_overlaps_live(s: Screen&) -> bool {
    if !s.st.sel_active { return false; }
    if s.st.alt_screen { return true; }
    guard resolve_sel_bounds(s) else { return false; }
    return s.st.sel_cache_y1 >= s.st.sb_count;
}

fn invalidate_sel_if_live_cell_changed(s: Screen&, live_row: i32, col: i32, new_cp: u32) {
    if !s.st.sel_active || live_row < 0 || live_row >= s.st.rows || col < 0 || col >= s.st.cols { return; }
    guard resolve_sel_bounds(s) else { return; }
    let abs_r = if s.st.alt_screen { live_row } else { s.st.sb_count + live_row };
    if abs_r < s.st.sel_cache_y0 || abs_r > s.st.sel_cache_y1 { return; }
    if !is_abs_cell_selected(s, abs_r, col) { return; }
    let pr = phys_row(s, live_row);
    let old_cell = if pr >= 0 && pr < s.row_blank.len && s.row_blank[pr] != 0 { blank_cell(s) } else { pc_unpack(s.cells[(pr as i64) * s.st.cols + col]) };
    let old_cp = if old_cell.cp == 0 { 0x20 } else { old_cell.cp };
    let eff_new = if new_cp == 0 { 0x20 } else { new_cp };
    if old_cell.flags == CELL_WIDE_CONT || eff_new != old_cp {
        s.st.sel_active = false;
        s.st.sel_cache_valid = false;
        mark_all_dirty(s);
    }
}

fn invalidate_sel_if_live_range_dirty(s: Screen&, live_row: i32, c0: i32, c1: i32) {
    if !s.st.sel_active || live_row < 0 || live_row >= s.st.rows { return; }
    guard resolve_sel_bounds(s) else { return; }
    let abs_r = if s.st.alt_screen { live_row } else { s.st.sb_count + live_row };
    if abs_r < s.st.sel_cache_y0 || abs_r > s.st.sel_cache_y1 { return; }
    let start_c = if c0 < 0 { 0 } else { c0 };
    let end_c = if c1 >= s.st.cols { s.st.cols - 1 } else { c1 };
    if start_c > end_c { return; }
    let pr = phys_row(s, live_row);
    materialize_row(s, pr);
    let base = (pr as i64) * s.st.cols;
    for c in start_c..(end_c + 1) {
        if is_abs_cell_selected(s, abs_r, c) {
            let pcell = s.cells[base + c];
            let cell = pc_unpack(pcell);
            if (cell.cp != 0 && cell.cp != 0x20) || pc_flags(pcell) == CELL_WIDE_CONT {
                s.st.sel_active = false;
                s.st.sel_cache_valid = false;
                mark_all_dirty(s);
                return;
            }
        }
    }
}

// Compute bidirectional distance-based auto-scroll speed (lines_delta, interval_ms).
// Returns (0, -1) when pointer is outside auto-scroll edge zones.
fn calc_autoscroll(py_px: i32, content_top: i32, content_bottom: i32, win_h: i32,
                   cell_h: i32, scale: i32, press_y_px: i32, already_scrolling: bool) -> i32, i32 {
    let sc = if scale > 0 { scale } else { 1 };
    let third_h = if cell_h > 0 { cell_h / 3 } else { 4 * sc };
    let edge_px = if third_h > 4 * sc { third_h } else { 4 * sc };

    let top_trigger = content_top + edge_px;
    let bot_edge = if content_bottom < win_h { content_bottom } else { win_h };
    let bot_trigger = bot_edge - edge_px;

    var dir: i32 = 0;
    var dist_px: i32 = 0;

    if py_px <= top_trigger {
        if press_y_px > top_trigger || py_px < content_top || py_px < press_y_px - 2 * sc || already_scrolling {
            dir = 1;
            dist_px = top_trigger - py_px;
        }
    } else if py_px >= bot_trigger {
        if press_y_px < bot_trigger || py_px >= bot_edge || py_px > press_y_px + 2 * sc || already_scrolling {
            dir = -1;
            dist_px = py_px - bot_trigger;
        }
    }

    if dir == 0 {
        return 0, -1;
    }

    if dist_px < 0 { dist_px = 0; }
    let dist_log = dist_px / sc;

    if dist_log < 10 {
        return dir, 55;
    } else if dist_log < 28 {
        return dir, 28;
    } else if dist_log < 65 {
        return dir * 2, 18;
    } else if dist_log < 130 {
        return dir * 4, 16;
    }
    return dir * 8, 16;
}

fn extract_selection(s: Screen&, out: u8[>..]&) {
    out.clear();
    guard resolve_sel_bounds(s) else { return; }

    var y0 = s.st.sel_cache_y0; var x0 = s.st.sel_cache_x0;
    var y1 = s.st.sel_cache_y1; var x1 = s.st.sel_cache_x1;
    let pane_left = s.st.sel_cache_left;
    let pane_right = s.st.sel_cache_right;
    let total_lines = total_history_lines(s);
    if y0 < 0 {
        y0 = 0;
        if s.st.sel_mode != SEL_BLOCK { x0 = pane_left; }
    }
    if y1 >= total_lines {
        y1 = total_lines - 1;
        if s.st.sel_mode != SEL_BLOCK { x1 = pane_right; }
    }
    if y0 > y1 { return; }

    if s.st.sel_mode == SEL_BLOCK {
        let min_x = pane_left;
        let max_x = pane_right;
        let min_y = y0;
        let max_y = y1;
        for r in min_y..(max_y + 1) {
            var last_ns = min_x - 1;
            for c in min_x..(max_x + 1) {
                let cell = history_cell(s, r, c);
                if cell.flags == 0 && cell.cp != 0x20 && cell.cp != 0 { last_ns = c; }
            }
            if last_ns >= min_x {
                for c in min_x..(last_ns + 1) {
                    let cell = history_cell(s, r, c);
                    if cell.flags == CELL_WIDE_CONT { continue; }
                    utf8::encode_to(out, if cell.cp == 0 { 0x20 } else { cell.cp });
                }
            }
            if r < max_y { out.push('\n'); }
        }
        return;
    }

    for r in y0..(y1 + 1) {
        let c_start = if r == y0 { x0 } else { pane_left };
        let c_end   = if r == y1 { x1 } else { pane_right };
        var last_nonspace = c_start - 1;
        for c in c_start..(c_end + 1) {
            let cell = history_cell(s, r, c);
            if cell.flags == 0 && cell.cp != 0x20 && cell.cp != 0 { last_nonspace = c; }
        }
        if last_nonspace >= c_start {
            for c in c_start..(last_nonspace + 1) {
                let cell = history_cell(s, r, c);
                if cell.flags == CELL_WIDE_CONT { continue; }
                utf8::encode_to(out, if cell.cp == 0 { 0x20 } else { cell.cp });
                if cell.combining != 0 { utf8::encode_to(out, cell.combining); }
            }
        }
        if r < y1 {
            let is_wrapped = if s.st.alt_screen {
                false
            } else if r < s.st.sb_count {
                let lidx = (s.st.sb_head + r) % s.st.sb_cap_lines;
                lidx < s.sb_wrapped_rows.len && s.sb_wrapped_rows[lidx] != 0
            } else {
                let lr = r - s.st.sb_count;
                let pr = phys_row(s, lr);
                pr < s.wrapped_rows.len && s.wrapped_rows[pr] != 0
            };
            if !is_wrapped {
                out.push('\n');
            }
        }
    }
}
