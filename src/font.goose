// Goosy — Pure Goose FreeType + Fontconfig + HarfBuzz font engine.
// Replaces native/goosy_font.c. Glyphs live in a bounded C-memory cache.

namespace font;

import src.sys;
import src.posix;
import src.fc;
import src.hb;
import src.ft;


extern "libc.so.6" {
    fn malloc(n: u64) -> u64;
    fn calloc(n: u64, sz: u64) -> u64;
    fn free(p: u64);
    fn memcpy_c(dst: u64, src: u64, n: u64) -> u64 = "memcpy";
    fn memset_c(dst: u64, c: i32, n: u64) -> u64 = "memset";
    fn madvise(addr: u64, len: u64, advice: i32) -> i32;
    fn open(path: u64, flags: i32) -> i32;
    fn pread(fd: i32, buf: u8 &, count: u64, off: i64) -> i64;
    fn close(fd: i32) -> i32;
}

let CACHE_CAP: i32 = 4096;
let ENTRY_SIZE: i64 = 64;
let GLYPH_OFF: i64 = 16;
let MAX_FALLBACK: i32 = 16;
let FT_LOAD_RENDER: i32 = 4;
let FT_LOAD_COLOR: i32 = 1048576;
let FT_PIXEL_MODE_BGRA: u8 = 7;
let FT_FACE_FLAG_COLOR: i32 = 16384;
let FT_FACE_FLAG_FIXED_SIZES: i32 = 2;
let FC_MATCH_PATTERN: i32 = 0;
let HB_DIRECTION_RTL: i32 = 5;
let HB_SCRIPT_ARABIC: u32 = 1098015074;

var g_ft: u64 = 0;
var g_face: u64 = 0;
var g_face_bold: u64 = 0;
var g_face_ital: u64 = 0;
var g_face_emoji: u64 = 0;
var g_face_ui: u64 = 0;
var g_hb: u64 = 0;
var g_cache: u64 = 0;
var g_ascii: u64 = 0;
var g_fb: u64 = 0;
var g_fb_count: i32 = 0;
var g_family: u64 = 0;
var g_size_pt: i32 = 11;
var g_dpi: i32 = 96;
var g_line_space: i32 = 0;
var g_cell_w: i32 = 8;
var g_cell_h: i32 = 16;
var g_baseline: i32 = 12;
var g_ui_cell_w: i32 = 8;
var g_ui_cell_h: i32 = 18;
var g_ui_baseline: i32 = 14;
var g_gen: u32 = 1;
var g_fc_init: bool = false;
var g_mono: bool = true;
var g_lig: u64 = 0;
var g_lig_bmp: u64 = 0;
var g_fast_mono: bool = false;

fn is_wide(cp: u32) -> bool {
    if cp < 0x1100 { return false; }
    if (cp >= 0x1100 && cp <= 0x115F) { return true; }
    if (cp >= 0x2E80 && cp <= 0x303E) { return true; }
    if (cp >= 0x3040 && cp <= 0xA4CF) { return true; }
    if (cp >= 0xAC00 && cp <= 0xD7A3) { return true; }
    if (cp >= 0xF900 && cp <= 0xFAFF) { return true; }
    if (cp >= 0xFE10 && cp <= 0xFE19) { return true; }
    if (cp >= 0xFE30 && cp <= 0xFE6F) { return true; }
    if (cp >= 0xFF00 && cp <= 0xFF60) { return true; }
    if (cp >= 0xFFE0 && cp <= 0xFFE6) { return true; }
    if (cp >= 0x1F000 && cp <= 0x1FAFF) { return true; }
    if (cp >= 0x20000 && cp <= 0x3FFFD) { return true; }
    if cp == 0x231A || cp == 0x231B || cp == 0x23F0 || cp == 0x23F3 { return true; }
    if cp >= 0x23E9 && cp <= 0x23EC { return true; }
    if cp == 0x2329 || cp == 0x232A { return true; }
    if cp >= 0x25FD && cp <= 0x25FE { return true; }
    if cp >= 0x2614 && cp <= 0x2615 { return true; }
    if cp >= 0x2648 && cp <= 0x2653 { return true; }
    if cp == 0x267F || cp == 0x2693 || cp == 0x26A1 { return true; }
    if cp >= 0x26AA && cp <= 0x26AB { return true; }
    if cp >= 0x26BD && cp <= 0x26BE { return true; }
    if cp >= 0x26C4 && cp <= 0x26C5 { return true; }
    if cp == 0x26CE || cp == 0x26D4 || cp == 0x26EA { return true; }
    if cp >= 0x26F2 && cp <= 0x26F3 { return true; }
    if cp == 0x26F5 || cp == 0x26FA || cp == 0x26FD { return true; }
    if cp == 0x2702 || cp == 0x2705 { return true; }
    if cp >= 0x2708 && cp <= 0x270D { return true; }
    if cp == 0x270F || cp == 0x2712 || cp == 0x2714 || cp == 0x2716 { return true; }
    if cp == 0x271D || cp == 0x2721 || cp == 0x2728 { return true; }
    if cp >= 0x2733 && cp <= 0x2734 { return true; }
    if cp == 0x2744 || cp == 0x2747 || cp == 0x274C || cp == 0x274E { return true; }
    if cp >= 0x2753 && cp <= 0x2755 { return true; }
    if cp == 0x2757 || (cp >= 0x2763 && cp <= 0x2764) { return true; }
    if cp >= 0x2795 && cp <= 0x2797 { return true; }
    if cp == 0x27A1 || cp == 0x27B0 || cp == 0x27BF { return true; }
    if cp >= 0x2934 && cp <= 0x2935 { return true; }
    if cp >= 0x2B05 && cp <= 0x2B07 { return true; }
    if cp >= 0x2B1B && cp <= 0x2B1C { return true; }
    if cp == 0x2B50 || cp == 0x2B55 { return true; }
    return false;
}

fn be16(buf: const u8[:], off: i64) -> i32 {
    return ((buf[off] as i32) << 8) | (buf[off + 1] as i32);
}
fn be16s(buf: const u8[:], off: i64) -> i32 {
    let v = be16(buf, off);
    return if v >= 32768 { v - 65536 } else { v };
}
fn be32(buf: const u8[:], off: i64) -> i64 {
    return ((buf[off] as i64) << 24) | ((buf[off + 1] as i64) << 16) |
           ((buf[off + 2] as i64) << 8) | (buf[off + 3] as i64);
}
fn tag_is(buf: const u8[:], off: i64, a: u8, b: u8, c: u8, d: u8) -> bool {
    return buf[off] == a && buf[off + 1] == b && buf[off + 2] == c && buf[off + 3] == d;
}

// Read only the SFNT directory and the head/hhea/hmtx tables. This computes
// the same 26.6 cell metrics FreeType reports for the monospace primary font,
// without loading libfreetype or its dependency graph during startup.
fn direct_metrics_ttf(path: const u8[:], size_pt: i32, dpi: i32, line_space: i32,
                      out_w: i32&, out_h: i32&, out_bl: i32&) -> bool {
    var cbuf: u8[>..] = [];
    var i: i64 = 0;
    while i < path.len { cbuf.push(path[i]); i += 1; }
    cbuf.push(0);
    let pc = sys::slice_to_cstr(cbuf[..]);
    if pc == 0 { return false; }
    let fd = open(pc, 0);
    free(pc);
    if fd < 0 { return false; }
    var dir: u8[512] = [0; 512];
    let nh = pread(fd, dir[0], 12, 0);
    if nh != 12 { close(fd); return false; }
    let nt = be16(dir[..], 4);
    if nt <= 0 || nt > 24 { close(fd); return false; }
    let dlen = 12 + nt * 16;
    if pread(fd, dir[0], dlen as u64, 0) != dlen { close(fd); return false; }
    var head_off: i64 = -1;
    var hhea_off: i64 = -1;
    var hmtx_off: i64 = -1;
    var k: i32 = 0;
    while k < nt {
        let ro = 12 + (k as i64) * 16;
        let off = be32(dir[..], ro + 8);
        if tag_is(dir[..], ro, 'h', 'e', 'a', 'd') { head_off = off; }
        else if tag_is(dir[..], ro, 'h', 'h', 'e', 'a') { hhea_off = off; }
        else if tag_is(dir[..], ro, 'h', 'm', 't', 'x') { hmtx_off = off; }
        k += 1;
    }
    if head_off < 0 || hhea_off < 0 || hmtx_off < 0 { close(fd); return false; }
    var hd: u8[54] = [0; 54];
    var hh: u8[36] = [0; 36];
    var mt: u8[4] = [0; 4];
    if pread(fd, hd[0], 54, head_off) != 54 || pread(fd, hh[0], 36, hhea_off) != 36 ||
       pread(fd, mt[0], 4, hmtx_off) != 4 {
        close(fd);
        return false;
    }
    close(fd);
    let upem = be16(hd[..], 18) as i64;
    if upem <= 0 { return false; }
    let asc_u = be16s(hh[..], 4) as i64;
    let desc_u = -(be16s(hh[..], 6) as i64);
    let gap_u = be16s(hh[..], 8) as i64;
    let adv_u = be16(mt[..], 0) as i64;
    if adv_u <= 0 || asc_u <= 0 { return false; }
    let scaled = ((size_pt as i64) * 64 * (dpi as i64)) / 72;
    let den = upem * 64;
    let asc = ((asc_u * scaled + den - 1) / den) as i32;
    let desc = ((desc_u * scaled + den - 1) / den) as i32;
    let gap = if gap_u > 0 { ((gap_u * scaled + den - 1) / den) as i32 } else { 0 };
    let adv = (((adv_u * scaled + upem * 32) / den)) as i32;
    if adv <= 0 { return false; }
    var h = asc + desc + gap;
    if h < asc + desc { h = asc + desc; }
    let cw = adv;
    let ch = h + line_space;
    let extra = ch - (asc + desc);
    let top_pad = if extra > 0 { extra / 2 } else { 0 };
    out_w = cw;
    out_h = ch;
    out_bl = asc + top_pad;
    return true;
}

fn apply_size(face: u64, size_pt: i32, dpi: i32, target_h: i32) {
    if face == 0 { return; }
    let flags = sys::rd_i32(face, 16);
    let n = sys::rd_i32(face, 56);
    if (flags & FT_FACE_FLAG_FIXED_SIZES) != 0 && n > 0 {
        let arr = sys::rd_u64(face, 64);
        var best: i32 = 0;
        var best_diff: i32 = 999999;
        var i: i32 = 0;
        while i < n {
            let h = sys::rd_i16(arr, (i as i64) * 32) as i32;
            let diff = if h > target_h { h - target_h } else { target_h - h };
            if diff < best_diff { best_diff = diff; best = i; }
            i += 1;
        }
        let _ = ft::FT_Select_Size(face, best);
    } else {
        let _ = ft::FT_Set_Char_Size(face, 0, (size_pt as i64) * 64, dpi as u32, dpi as u32);
    }
}

fn ensure_fc() {
    if !g_fc_init {
        if fc::init() != 0 { g_fc_init = true; }
    }
}
fn try_path(path: const u8[:], size_pt: i32, dpi: i32, target_h: i32) -> u64 {
    var cbuf: u8[>..] = [];
    var i: i64 = 0;
    while i < path.len { cbuf.push(path[i]); i += 1; }
    cbuf.push(0);
    let p = sys::slice_to_cstr(cbuf[..]);
    if p == 0 { return 0; }
    var face: u64 = 0;
    let r = ft::FT_New_Face(g_ft, p, 0, face);
    free(p);
    if r != 0 || face == 0 { return 0; }
    apply_size(face, size_pt, dpi, target_h);
    return face;
}
fn load_direct_mono(weight: i32, slant: i32, size_pt: i32, dpi: i32, target_h: i32) -> u64 {
    if weight >= 200 {
        let f = try_path("/usr/share/fonts/TTF/JetBrainsMono-Bold.ttf", size_pt, dpi, target_h);
        if f != 0 { return f; }
    }
    if slant >= 100 {
        let f = try_path("/usr/share/fonts/TTF/JetBrainsMono-Italic.ttf", size_pt, dpi, target_h);
        if f != 0 { return f; }
    }
    let f1 = try_path("/usr/share/fonts/TTF/JetBrainsMono-Regular.ttf", size_pt, dpi, target_h);
    if f1 != 0 { return f1; }
    let f2 = try_path("/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf", size_pt, dpi, target_h);
    if f2 != 0 { return f2; }
    let f3 = try_path("/usr/share/fonts/TTF/DejaVuSansMono.ttf", size_pt, dpi, target_h);
    if f3 != 0 { return f3; }
    return 0;
}
fn load_face(family: u64, weight: i32, slant: i32, size_pt: i32, dpi: i32, target_h: i32) -> u64 {
    if g_ft == 0 || family == 0 { return 0; }
    ensure_fc();
    let pbuf = calloc(1, 256);
    if pbuf == 0 { return 0; }
    var n: i64 = 0;
    while n < 200 {
        let c = sys::rd_u8(family, n);
        if c == 0 { break; }
        sys::wr_u8(pbuf, n, c);
        n += 1;
    }
    let suffix = if weight >= 200 && slant >= 100 { ":weight=200:slant=100:scalable=true" }
                 else if weight >= 200 { ":weight=200:scalable=true" }
                 else if slant >= 100 { ":slant=100:scalable=true" }
                 else { ":scalable=true" };
    var k: i64 = 0;
    while k < suffix.len && n < 250 { sys::wr_u8(pbuf, n, suffix[k]); n += 1; k += 1; }
    sys::wr_u8(pbuf, n, 0);
    let pat = fc::name_parse(pbuf);
    free(pbuf);
    if pat == 0 { return 0; }
    let _ = fc::config_substitute(0, pat, FC_MATCH_PATTERN);
    fc::default_substitute(pat);
    var res: i32 = 0;
    let matched = fc::font_match(0, pat, res);
    fc::pattern_destroy(pat);
    if matched == 0 { return 0; }
    let fmt = sys::cstr_alloc("%{file}");
    let file = fc::pattern_format(matched, fmt);
    free(fmt);
    fc::pattern_destroy(matched);
    if file == 0 { return 0; }
    var face: u64 = 0;
    let r = ft::FT_New_Face(g_ft, file, 0, face);
    fc::str_free(file);
    if r != 0 || face == 0 { return 0; }
    apply_size(face, size_pt, dpi, target_h);
    return face;
}

fn compute_metrics(face: u64, line_space: i32, out_w: i32&, out_h: i32&, out_bl: i32&) {
    if face == 0 { return; }
    let _ = ft::FT_Load_Char(face, 'M', 0);
    let slot = sys::rd_u64(face, 152);
    if slot == 0 { return; }
    let lin = sys::rd_i64(slot, 112);
    let hint = sys::rd_i64(slot, 128);
    let adv = if lin > 0 { ((lin + 32768) >> 16) as i32 } else { ((hint + 32) >> 6) as i32 };
    let size = sys::rd_u64(face, 160);
    if size == 0 { return; }
    let asc = ((sys::rd_i64(size, 24 + 24) + 32) >> 6) as i32;
    let desc = ((-sys::rd_i64(size, 24 + 32) + 32) >> 6) as i32;
    var h = ((sys::rd_i64(size, 24 + 40) + 32) >> 6) as i32;
    if h < asc + desc { h = asc + desc; }
    let cw = if adv > 0 { adv } else { 8 };
    let ch = h + line_space;
    let extra = ch - (asc + desc);
    let top_pad = if extra > 0 { extra / 2 } else { 0 };
    out_w = cw;
    out_h = ch;
    out_bl = asc + top_pad;
}

fn update_metrics() {
    compute_metrics(g_face, g_line_space, g_cell_w, g_cell_h, g_baseline);
    if g_face_ui != 0 {
        compute_metrics(g_face_ui, 0, g_ui_cell_w, g_ui_cell_h, g_ui_baseline);
    }
}

fn ensure_ft() -> bool {
    if g_ft != 0 { return true; }
    var t: u64 = 0;
    if ft::FT_Init_FreeType(t) != 0 || t == 0 { return false; }
    g_ft = t;
    return true;
}
fn ensure_face() -> bool {
    if g_face != 0 { return true; }
    if !g_fast_mono || !g_mono { return false; }
    if !ensure_ft() { return false; }
    let f = load_direct_mono(80, 0, g_size_pt, g_dpi, g_cell_h);
    if f == 0 { return false; }
    g_face = f;
    update_metrics();
    return true;
}

fn hexval(c: u8) -> u64 {
    if c >= '0' && c <= '9' { return (c - '0') as u64; }
    if c >= 'a' && c <= 'f' { return (c - 'a' + 10) as u64; }
    if c >= 'A' && c <= 'F' { return (c - 'A' + 10) as u64; }
    return 0;
}
fn drop_fontconfig_cache() {
    var buf: u8[>..] = [];
    var z: i32 = 0;
    while z < 131072 { buf.push(0); z += 1; }
    let n = posix::file_read("/proc/self/maps", buf);
    if n <= 0 { return; }
    var i: i64 = 0;
    while i < n {
        var line_end = i;
        while line_end < n && buf[line_end] != '\n' { line_end += 1; }
        var has = false;
        var k = i;
        while k + 18 < line_end {
            if buf[k] == '/' && buf[k+1] == 'v' && buf[k+2] == 'a' && buf[k+3] == 'r' && buf[k+4] == '/' &&
               buf[k+5] == 'c' && buf[k+6] == 'a' && buf[k+7] == 'c' && buf[k+8] == 'h' && buf[k+9] == 'e' &&
               buf[k+10] == '/' && buf[k+11] == 'f' && buf[k+12] == 'o' && buf[k+13] == 'n' && buf[k+14] == 't' &&
               buf[k+15] == 'c' && buf[k+16] == 'o' && buf[k+17] == 'n' && buf[k+18] == 'f' {
                has = true; break;
            }
            k += 1;
        }
        if has {
            var p = i;
            var a: u64 = 0;
            while p < line_end && buf[p] != '-' { a = a * 16 + hexval(buf[p]); p += 1; }
            p += 1;
            var b: u64 = 0;
            while p < line_end && buf[p] != ' ' { b = b * 16 + hexval(buf[p]); p += 1; }
            if b > a { let _ = madvise(a, b - a, 4); }
        }
        i = line_end + 1;
    }
}

fn init(family: const u8[:], size_pt: i32, dpi: i32, line_spacing_px: i32) -> i32 {
    if g_cache == 0 { g_cache = calloc(CACHE_CAP as u64, ENTRY_SIZE as u64); }
    if g_ascii == 0 { g_ascii = calloc(128 * 4, 8); }
    if g_fb == 0 { g_fb = calloc(MAX_FALLBACK as u64, 8); }
    if g_lig == 0 { g_lig = calloc(1, 64); }
    if g_cache == 0 || g_ascii == 0 || g_fb == 0 || g_lig == 0 { return -1; }
    if family.len > 0 && family.len < 120 {
        let p = calloc(1, 128);
        if p != 0 {
            if g_family != 0 { free(g_family); }
            sys::memcpy(p, family[0], family.len as u64);
            sys::wr_u8(p, family.len, 0);
            g_family = p;
        }
    }
    if g_family == 0 {
        let p = calloc(1, 128);
        if p != 0 {
            sys::memcpy(p, "monospace"[0], 9);
            g_family = p;
        }
    }
    g_size_pt = if size_pt >= 6 && size_pt <= 72 { size_pt } else { 11 };
    g_dpi = if dpi >= 72 && dpi <= 384 { dpi } else { 96 };
    g_line_space = if line_spacing_px >= 0 && line_spacing_px <= 32 { line_spacing_px } else { 0 };
    g_mono = true;
    if family.len > 0 {
        let ism = family.len == 9 && family[0] == 'm' && family[1] == 'o' && family[2] == 'n' && family[3] == 'o' && family[4] == 's' && family[5] == 'p' && family[6] == 'a' && family[7] == 'c' && family[8] == 'e';
        let isjb = family.len == 14 && family[0] == 'J' && family[1] == 'e' && family[2] == 't' && family[3] == 'B' && family[4] == 'r' && family[5] == 'a' && family[6] == 'i' && family[7] == 'n' && family[8] == 's' && family[9] == ' ' && family[10] == 'M' && family[11] == 'o' && family[12] == 'n' && family[13] == 'o';
        g_mono = ism || isjb;
    }
    g_fast_mono = false;
    if g_mono && direct_metrics_ttf("/usr/share/fonts/TTF/JetBrainsMono-Regular.ttf",
                                    g_size_pt, g_dpi, g_line_space,
                                    g_cell_w, g_cell_h, g_baseline) {
        g_fast_mono = true;
        g_face = 0;
        g_gen += 1;
        return 0;
    }
    if !ensure_ft() { return -1; }
    if g_mono { g_face = load_direct_mono(80, 0, g_size_pt, g_dpi, g_cell_h); }
    if g_face == 0 {
        g_face = load_face(g_family, 80, 0, g_size_pt, g_dpi, g_cell_h);
    }
    if g_face == 0 {
        let mono = sys::cstr_alloc("monospace");
        g_face = load_face(mono, 80, 0, g_size_pt, g_dpi, g_cell_h);
        free(mono);
    }
    if g_face == 0 { return -1; }
    update_metrics();
    g_gen += 1;
    if g_fc_init { drop_fontconfig_cache(); }
    return 0;
}

fn resize(size_pt: i32, dpi: i32) -> i32 {
    if size_pt < 6 || size_pt > 72 || dpi < 72 || dpi > 384 { return -1; }
    if g_face == 0 && g_fast_mono {
        g_size_pt = size_pt;
        g_dpi = dpi;
        if !direct_metrics_ttf("/usr/share/fonts/TTF/JetBrainsMono-Regular.ttf",
                               g_size_pt, g_dpi, g_line_space,
                               g_cell_w, g_cell_h, g_baseline) { return -1; }
        if g_face_ui != 0 { compute_metrics(g_face_ui, 0, g_ui_cell_w, g_ui_cell_h, g_ui_baseline); }
        g_gen += 1;
        return 0;
    }
    if g_face == 0 { return -1; }
    let dpi_changed = g_dpi != dpi;
    g_size_pt = size_pt;
    g_dpi = dpi;
    apply_size(g_face, g_size_pt, g_dpi, g_cell_h);
    if dpi_changed && g_face_ui != 0 { apply_size(g_face_ui, 10, g_dpi, g_ui_cell_h); }
    update_metrics();
    apply_size(g_face_bold, g_size_pt, g_dpi, g_cell_h);
    apply_size(g_face_ital, g_size_pt, g_dpi, g_cell_h);
    apply_size(g_face_emoji, g_size_pt, g_dpi, g_cell_h);
    var i: i32 = 0;
    while i < g_fb_count {
        let f = sys::rd_u64(g_fb, (i as i64) * 8);
        apply_size(f, g_size_pt, g_dpi, g_cell_h);
        i += 1;
    }
    if g_hb != 0 { hb::ft_font_changed(g_hb); }
    clear_cache();
    g_gen += 1;
    return 0;
}

fn clear_cache() {
    if g_cache == 0 { return; }
    var i: i32 = 0;
    while i < CACHE_CAP {
        let e = g_cache + ((i as i64) * ENTRY_SIZE) as u64;
        let bmp = sys::rd_u64(e, GLYPH_OFF + 32);
        if bmp != 0 { free(bmp); }
        let _ = memset_c(e, 0, ENTRY_SIZE as u64);
        i += 1;
    }
    if g_ascii != 0 { let _ = memset_c(g_ascii, 0, 128 * 4 * 8); }
}

fn cell_width() -> i32 { return g_cell_w; }
fn cell_height() -> i32 { return g_cell_h; }
fn baseline() -> i32 { return g_baseline; }
fn ui_cell_width() -> i32 { ensure_ui(); return if g_face_ui != 0 { g_ui_cell_w } else { g_cell_w }; }
fn ui_cell_height() -> i32 { ensure_ui(); return if g_face_ui != 0 { g_ui_cell_h } else { g_cell_h }; }
fn ui_baseline() -> i32 { ensure_ui(); return if g_face_ui != 0 { g_ui_baseline } else { g_baseline }; }
fn generation() -> u32 { return g_gen; }
fn is_rtl(cp: u32) -> i32 {
    return if (cp >= 0x0590 && cp <= 0x08FF) || (cp >= 0xFB1D && cp <= 0xFDFF) || (cp >= 0xFE70 && cp <= 0xFEFF) { 1 } else { 0 };
}

fn try_fallback_name(name: const u8[:], cp: u32) -> u64 {
    let np = sys::slice_to_cstr(name);
    let f = load_face(np, 80, 0, g_size_pt, g_dpi, g_cell_h);
    free(np);
    if f == 0 { return 0; }
    if ft::FT_Get_Char_Index(f, cp) != 0 {
        sys::wr_u64(g_fb, (g_fb_count as i64) * 8, f);
        g_fb_count += 1;
        return f;
    }
    let _ = ft::FT_Done_Face(f);
    return 0;
}
fn find_fallback(cp: u32) -> u64 {
    var i: i32 = 0;
    while i < g_fb_count {
        let f = sys::rd_u64(g_fb, (i as i64) * 8);
        if f != 0 && ft::FT_Get_Char_Index(f, cp) != 0 { return f; }
        i += 1;
    }
    if g_fb_count >= MAX_FALLBACK { return 0; }
    let f1 = try_fallback_name("Noto Sans", cp);
    if f1 != 0 { return f1; }
    let f2 = try_fallback_name("DejaVu Sans", cp);
    if f2 != 0 { return f2; }
    let f3 = try_fallback_name("Symbola", cp);
    if f3 != 0 { return f3; }
    let f4 = try_fallback_name("Noto Color Emoji", cp);
    if f4 != 0 { return f4; }
    let f5 = try_fallback_name("Noto Sans Symbols", cp);
    if f5 != 0 { return f5; }
    let f6 = try_fallback_name("Unifont", cp);
    if f6 != 0 { return f6; }
    return 0;
}

fn box_downsample(src: u64, sw: i32, sh: i32, sstride: i32, dw: i32, dh: i32, bpp: i32) -> u64 {
    if sw <= 0 || sh <= 0 || dw <= 0 || dh <= 0 { return 0; }
    let dstride = ((dw * bpp + 3) & (~3)) as i64;
    let dst = calloc(1, (dstride * (dh as i64)) as u64);
    if dst == 0 { return 0; }
    var dy: i32 = 0;
    while dy < dh {
        let sy0 = (dy * sh) / dh;
        var sy1 = ((dy + 1) * sh) / dh;
        if sy1 <= sy0 { sy1 = sy0 + 1; }
        var dx: i32 = 0;
        while dx < dw {
            let sx0 = (dx * sw) / dw;
            var sx1 = ((dx + 1) * sw) / dw;
            if sx1 <= sx0 { sx1 = sx0 + 1; }
            var acc0: i64 = 0;
            var acc1: i64 = 0;
            var acc2: i64 = 0;
            var acc3: i64 = 0;
            var cnt: i64 = 0;
            var sy = sy0;
            while sy < sy1 {
                var sx = sx0;
                while sx < sx1 {
                    let so = (sy as i64) * (sstride as i64) + (sx as i64) * (bpp as i64);
                    if bpp == 4 {
                        acc0 += sys::rd_u8(src, so) as i64;
                        acc1 += sys::rd_u8(src, so + 1) as i64;
                        acc2 += sys::rd_u8(src, so + 2) as i64;
                        acc3 += sys::rd_u8(src, so + 3) as i64;
                    } else {
                        acc0 += sys::rd_u8(src, so) as i64;
                    }
                    cnt += 1;
                    sx += 1;
                }
                sy += 1;
            }
            if cnt > 0 {
                let do = (dy as i64) * dstride + (dx as i64) * (bpp as i64);
                if bpp == 4 {
                    sys::wr_u8(dst, do, (acc0 / cnt) as u8);
                    sys::wr_u8(dst, do + 1, (acc1 / cnt) as u8);
                    sys::wr_u8(dst, do + 2, (acc2 / cnt) as u8);
                    sys::wr_u8(dst, do + 3, (acc3 / cnt) as u8);
                } else {
                    sys::wr_u8(dst, do, (acc0 / cnt) as u8);
                }
            }
            dx += 1;
        }
        dy += 1;
    }
    return dst;
}

fn clamp_glyph(g: u64, cp: u32, primary: bool, cw: i32, ch: i32, bl: i32) {
    let w = sys::rd_i32(g, 0);
    let h = sys::rd_i32(g, 4);
    let bmp = sys::rd_u64(g, 32);
    if bmp == 0 || w <= 0 || h <= 0 { return; }
    let max_w = if is_wide(cp) { cw * 2 } else { cw };
    let max_h = ch;
    let overhang = if cw >= 6 { 1 } else { 0 };
    let adv = sys::rd_i32(g, 20);
    let minor_ok = (adv <= max_w + overhang && w <= max_w + overhang * 2) ||
                   (cp >= 0x2800 && cp <= 0x28FF && w <= max_w + overhang);
    if h > max_h || (!minor_ok && w > max_w) {
        var sx = w / max_w;
        if w % max_w != 0 { sx += 1; }
        var sy = h / max_h;
        if h % max_h != 0 { sy += 1; }
        var sc = if sx > sy { sx } else { sy };
        if sc < 1 { sc = 1; }
        var nw = w / sc;
        var nh = h / sc;
        if nw < 1 { nw = 1; }
        if nh < 1 { nh = 1; }
        if nw > max_w { nw = max_w; }
        if nh > max_h { nh = max_h; }
        let is_color = sys::rd_u8(g, 24) != 0;
        let bpp = if is_color { 4 } else { 1 };
        let nstride = ((nw * bpp + 3) & (~3)) as i32;
        let nb = box_downsample(bmp, w, h, sys::rd_i32(g, 8), nw, nh, bpp as i32);
        if nb != 0 {
            let old_w = w;
            let old_h = h;
            free(bmp);
            sys::wr_u64(g, 32, nb);
            sys::wr_i32(g, 0, nw);
            sys::wr_i32(g, 4, nh);
            sys::wr_i32(g, 8, nstride);
            if !primary || is_color || old_w > max_w {
                sys::wr_i32(g, 12, (max_w - nw) / 2);
            } else if old_w > 0 {
                sys::wr_i32(g, 12, (sys::rd_i32(g, 12) * nw) / old_w);
            }
            if is_color {
                sys::wr_i32(g, 16, bl - (max_h - nh) / 2);
            } else {
                sys::wr_i32(g, 16, sys::rd_i32(g, 16) - (old_h - nh) / 2);
            }
        }
    } else if !primary && sys::rd_u8(g, 24) == 0 && adv > 0 && adv < max_w && !(cp >= 0x2800 && cp <= 0x28FF) {
        sys::wr_i32(g, 12, sys::rd_i32(g, 12) + (max_w - adv) / 2);
    }
    var by = sys::rd_i32(g, 16);
    if by > bl { by = bl; }
    let gh = sys::rd_i32(g, 4);
    if gh - by > max_h - bl {
        by = gh - (max_h - bl);
        if by > bl { by = bl; }
    }
    sys::wr_i32(g, 16, by);
    var bx = sys::rd_i32(g, 12);
    let hm: i32 = if minor_ok { overhang as i32 } else { 0 };
    if bx + hm < 0 { bx = 0 - hm; }
    let gw = sys::rd_i32(g, 0);
    if bx + gw > max_w + hm {
        bx = (max_w + hm) - gw;
        if bx + hm < 0 { bx = 0 - hm; }
    }
    sys::wr_i32(g, 12, bx);
}

fn ensure_ui() {
    if g_face_ui != 0 { return; }
    if !ensure_face() { return; }
    if g_mono { g_face_ui = load_direct_mono(80, 0, 10, g_dpi, g_ui_cell_h); }
    if g_face_ui == 0 { g_face_ui = load_face(g_family, 80, 0, 10, g_dpi, g_ui_cell_h); }
    if g_face_ui == 0 {
        let mono = sys::cstr_alloc("monospace");
        g_face_ui = load_face(mono, 80, 0, 10, g_dpi, g_ui_cell_h);
        free(mono);
    }
    if g_face_ui != 0 { compute_metrics(g_face_ui, 0, g_ui_cell_w, g_ui_cell_h, g_ui_baseline); }
}
fn ensure_bold() {
    if g_face_bold != 0 { return; }
    if !ensure_face() { return; }
    if g_mono { g_face_bold = load_direct_mono(200, 0, g_size_pt, g_dpi, g_cell_h); }
    if g_face_bold == 0 { g_face_bold = load_face(g_family, 200, 0, g_size_pt, g_dpi, g_cell_h); }
}
fn ensure_ital() {
    if g_face_ital != 0 { return; }
    if !ensure_face() { return; }
    if g_mono { g_face_ital = load_direct_mono(80, 100, g_size_pt, g_dpi, g_cell_h); }
    if g_face_ital == 0 { g_face_ital = load_face(g_family, 80, 100, g_size_pt, g_dpi, g_cell_h); }
}
fn ensure_emoji() {
    if g_face_emoji != 0 { return; }
    if !ensure_face() { return; }
    let emoji = sys::cstr_alloc("emoji");
    g_face_emoji = load_face(emoji, 80, 0, g_size_pt, g_dpi, g_cell_h);
    free(emoji);
}

fn get_glyph(cp: u32, style_flags: u8) -> u64 {
    if g_cache == 0 { return 0; }
    if !ensure_face() { return 0; }
    let style = style_flags & 0x83;
    let is_ui = (style & 0x80) != 0;
    let text_style = style & 0x03;
    if is_ui { ensure_ui(); }
    if (text_style & 1) != 0 { ensure_bold(); }
    if (text_style & 2) != 0 { ensure_ital(); }
    if !is_ui && cp < 128 {
        let p = sys::rd_u64(g_ascii, ((cp as i64) * 4 + (text_style as i64)) * 8);
        if p != 0 { return p; }
    }
    let key = ((cp as u64) << 8) | (style as u64);
    var idx = ((key * 2654435761) & ((CACHE_CAP - 1) as u64)) as i32;
    var probe: i32 = 0;
    while probe < 16 {
        let slot = (idx + probe) & (CACHE_CAP - 1);
        let e = g_cache + ((slot as i64) * ENTRY_SIZE) as u64;
        if sys::rd_u8(e, 8) != 0 && sys::rd_u64(e, 0) == key {
            let gp = e + (GLYPH_OFF as u64);
            if !is_ui && cp < 128 { sys::wr_u64(g_ascii, ((cp as i64) * 4 + (text_style as i64)) * 8, gp); }
            return gp;
        }
        if sys::rd_u8(e, 8) == 0 { idx = slot; break; }
        probe += 1;
    }
    let e = g_cache + ((idx as i64) * ENTRY_SIZE) as u64;
    if sys::rd_u8(e, 8) != 0 {
        let old_key = sys::rd_u64(e, 0);
        let old_cp = (old_key >> 8) as u32;
        let old_st = (old_key & 0x83) as u8;
        if (old_st & 0x80) == 0 && old_cp < 128 {
            sys::wr_u64(g_ascii, ((old_cp as i64) * 4 + ((old_st & 3) as i64)) * 8, 0);
        }
        let old_bmp = sys::rd_u64(e, GLYPH_OFF + 32);
        if old_bmp != 0 { free(old_bmp); }
    }
    let _ = memset_c(e, 0, ENTRY_SIZE as u64);
    sys::wr_u64(e, 0, key);
    sys::wr_u8(e, 8, 1);
    let g = e + (GLYPH_OFF as u64);
    let target_pt = if is_ui { 10 } else { g_size_pt };
    let target_cw = if is_ui && g_face_ui != 0 { g_ui_cell_w } else { g_cell_w };
    let target_ch = if is_ui && g_face_ui != 0 { g_ui_cell_h } else { g_cell_h };
    let target_bl = if is_ui && g_face_ui != 0 { g_ui_baseline } else { g_baseline };
    var face = if is_ui && g_face_ui != 0 { g_face_ui } else { g_face };
    if !is_ui {
        if (text_style & 1) != 0 && g_face_bold != 0 { face = g_face_bold; }
        else if (text_style & 2) != 0 && g_face_ital != 0 { face = g_face_ital; }
    }
    let primary_face = face;
    var gid: u32 = 0;
    var flags: i32 = FT_LOAD_RENDER;
    let prefer_emoji = cp >= 0x1F000 && cp <= 0x1FAFF;
    if prefer_emoji { ensure_emoji(); }
    if prefer_emoji && g_face_emoji != 0 {
        let eg = ft::FT_Get_Char_Index(g_face_emoji, cp);
        if eg != 0 { face = g_face_emoji; gid = eg; flags = FT_LOAD_RENDER | FT_LOAD_COLOR; }
    }
    if gid == 0 { gid = ft::FT_Get_Char_Index(face, cp); }
    if gid == 0 {
        let fb = find_fallback(cp);
        if fb != 0 {
            let fg = ft::FT_Get_Char_Index(fb, cp);
            if fg != 0 {
                face = fb;
                gid = fg;
                flags = FT_LOAD_RENDER | (if (sys::rd_i32(fb, 16) & FT_FACE_FLAG_COLOR) != 0 { FT_LOAD_COLOR } else { 0 });
            }
        }
    }
    if gid == 0 && g_face_emoji != 0 {
        let eg = ft::FT_Get_Char_Index(g_face_emoji, cp);
        if eg != 0 { face = g_face_emoji; gid = eg; flags = FT_LOAD_RENDER | FT_LOAD_COLOR; }
    }
    if face == g_face_emoji { apply_size(g_face_emoji, target_pt, g_dpi, target_ch); }
    if (sys::rd_i32(face, 16) & FT_FACE_FLAG_COLOR) != 0 { flags = FT_LOAD_RENDER | FT_LOAD_COLOR; }
    if ft::FT_Load_Glyph(face, gid, flags) != 0 { return g; }
    let slot = sys::rd_u64(face, 152);
    if slot == 0 { return g; }
    let bm = slot + 152;
    let w = sys::rd_u32(bm, 4) as i32;
    let h = sys::rd_u32(bm, 0) as i32;
    let pitch = sys::rd_i32(bm, 8);
    let buf = sys::rd_u64(bm, 16);
    let pmode = sys::rd_u8(bm, 26);
    let is_color = pmode == FT_PIXEL_MODE_BGRA;
    sys::wr_i32(g, 0, w);
    sys::wr_i32(g, 4, h);
    sys::wr_i32(g, 12, sys::rd_i32(slot, 192));
    sys::wr_i32(g, 16, sys::rd_i32(slot, 196));
    sys::wr_i32(g, 20, ((sys::rd_i64(slot, 128) + 32) >> 6) as i32);
    sys::wr_u8(g, 24, if is_color { 1 } else { 0 });
    if w > 0 && h > 0 && buf != 0 {
        let bpp = if is_color { 4 } else { 1 };
        let stride = ((w * bpp + 3) & (~3)) as i32;
        let bytes = (stride as i64) * (h as i64);
        let dst = calloc(1, bytes as u64);
        if dst != 0 {
            var row: i32 = 0;
            while row < h {
                let src = buf + (((row as i64) * (if pitch >= 0 { pitch } else { -pitch }) as i64) as u64);
                let d = dst + ((row as i64) * (stride as i64)) as u64;
                memcpy_c(d, src, (w * bpp) as u64);
                row += 1;
            }
            sys::wr_i32(g, 8, stride);
            sys::wr_u64(g, 32, dst);
            clamp_glyph(g, cp, face == primary_face || face == g_face || face == g_face_bold || face == g_face_ital,
                        target_cw, target_ch, target_bl);
        }
    }
    if !is_ui && cp < 128 { sys::wr_u64(g_ascii, ((cp as i64) * 4 + (text_style as i64)) * 8, g); }
    return g;
}

fn shape_ligature(cps: const u32[:], style_flags: u8) -> u64 {
    if cps.len < 2 || cps.len > 4 || g_lig == 0 { return 0; }
    if !ensure_face() { return 0; }
    if g_hb == 0 {
        g_hb = hb::ft_font_create_referenced(g_face);
        if g_hb == 0 { return 0; }
    }
    if (style_flags & 1) != 0 { ensure_bold(); }
    if (style_flags & 2) != 0 { ensure_ital(); }
    var face = g_face;
    if (style_flags & 1) != 0 && g_face_bold != 0 { face = g_face_bold; }
    else if (style_flags & 2) != 0 && g_face_ital != 0 { face = g_face_ital; }
    let buf = hb::buffer_create();
    if buf == 0 { return 0; }
    let cp_ptr = calloc(1, (cps.len as u64) * 4);
    if cp_ptr == 0 { hb::buffer_destroy(buf); return 0; }
    var ci: i64 = 0;
    while ci < cps.len { sys::wr_u32(cp_ptr, ci * 4, cps[ci]); ci += 1; }
    hb::buffer_add_codepoints(buf, cp_ptr, cps.len as i32, 0, cps.len as i32);
    free(cp_ptr);
    if is_rtl(cps[0]) != 0 {
        hb::buffer_set_direction(buf, HB_DIRECTION_RTL);
        hb::buffer_set_script(buf, HB_SCRIPT_ARABIC);
    } else {
        hb::buffer_guess_segment_properties(buf);
    }
    hb::shape(g_hb, buf, 0, 0);
    let count_ptr = calloc(1, 4);
    if count_ptr == 0 { hb::buffer_destroy(buf); return 0; }
    let infos = hb::buffer_get_glyph_infos(buf, count_ptr);
    let count = sys::rd_u32(count_ptr, 0);
    free(count_ptr);
    if count < cps.len as u32 && count > 0 && infos != 0 {
        let gid = sys::rd_u32(infos, 0);
        hb::buffer_destroy(buf);
        if ft::FT_Load_Glyph(face, gid, FT_LOAD_RENDER) == 0 {
            let slot = sys::rd_u64(face, 152);
            if slot == 0 { return 0; }
            let bm = slot + 152;
            let w = sys::rd_u32(bm, 4) as i32;
            let h = sys::rd_u32(bm, 0) as i32;
            let pitch = sys::rd_i32(bm, 8);
            let buf2 = sys::rd_u64(bm, 16);
            let _ = memset_c(g_lig, 0, 64);
            sys::wr_i32(g_lig, 0, w);
            sys::wr_i32(g_lig, 4, h);
            sys::wr_i32(g_lig, 12, sys::rd_i32(slot, 192));
            sys::wr_i32(g_lig, 16, sys::rd_i32(slot, 196));
            sys::wr_i32(g_lig, 20, (sys::rd_i64(slot, 128) >> 6) as i32);
            if w > 0 && h > 0 && buf2 != 0 {
                let stride = ((w + 3) & (~3)) as i32;
                let dst = calloc(1, ((stride as i64) * (h as i64)) as u64);
                if dst != 0 {
                    if g_lig_bmp != 0 { free(g_lig_bmp); }
                    g_lig_bmp = dst;
                    var row: i32 = 0;
                    while row < h {
                        let src = buf2 + (((row as i64) * (if pitch >= 0 { pitch } else { -pitch }) as i64) as u64);
                        memcpy_c(dst + ((row as i64) * (stride as i64)) as u64, src, w as u64);
                        row += 1;
                    }
                    sys::wr_i32(g_lig, 8, stride);
                    sys::wr_u64(g_lig, 32, dst);
                    clamp_glyph(g_lig, cps[0], true, g_cell_w, g_cell_h, g_baseline);
                }
            }
            return g_lig;
        }
        return 0;
    }
    hb::buffer_destroy(buf);
    return 0;
}

fn close() {
    clear_cache();
    var i: i32 = 0;
    while i < g_fb_count {
        let f = sys::rd_u64(g_fb, (i as i64) * 8);
        if f != 0 { let _ = ft::FT_Done_Face(f); }
        i += 1;
    }
    g_fb_count = 0;
    if g_hb != 0 { hb::font_destroy(g_hb); g_hb = 0; }
    if g_face_ui != 0 { let _ = ft::FT_Done_Face(g_face_ui); g_face_ui = 0; }
    if g_face_emoji != 0 { let _ = ft::FT_Done_Face(g_face_emoji); g_face_emoji = 0; }
    if g_face_ital != 0 { let _ = ft::FT_Done_Face(g_face_ital); g_face_ital = 0; }
    if g_face_bold != 0 { let _ = ft::FT_Done_Face(g_face_bold); g_face_bold = 0; }
    if g_face != 0 { let _ = ft::FT_Done_Face(g_face); g_face = 0; }
    if g_ft != 0 { let _ = ft::FT_Done_FreeType(g_ft); g_ft = 0; }
    if g_fc_init { fc::fini(); g_fc_init = false; }
}
