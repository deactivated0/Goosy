// Goosy — Pure Goose inline graphics (Sixel + Kitty) with libpng decoding.
// Replaces native/goosy_image.c.

namespace image;

import src.sys;
import src.posix;
import src.png;

extern "libc.so.6" {
    fn malloc(n: u64) -> u64;
    fn calloc(n: u64, sz: u64) -> u64;
    fn realloc(p: u64, n: u64) -> u64;
    fn free(p: u64);
    fn memcpy_c(dst: u64, src: u64, n: u64) -> u64 = "memcpy";
    fn memset_c(dst: u64, c: i32, n: u64) -> u64 = "memset";
}

let MAX_IMAGES: i32 = 128;
let MAX_W: i32 = 4096;
let MAX_H: i32 = 4096;
let MAX_PIXELS: i64 = 16 * 1024 * 1024;
let IMG_STRIDE: i64 = 48;
let MAX_CHUNK: i64 = 32 * 1024 * 1024;
let PNG_FORMAT_RGBA: i32 = 3;
let PNG_IMAGE_VERSION: i32 = 1;

var g_images: u64 = 0;
var g_count: i32 = 0;
var g_next_id: u32 = 1;
var g_chunk: u64 = 0;
var g_chunk_payload: u64 = 0;
var g_chunk_len: i64 = 0;
var g_chunk_cap: i64 = 0;
var g_chunk_active: bool = false;
var g_chunk_id: u32 = 0;
var g_chunk_format: i32 = 32;
var g_chunk_w: i32 = 0;
var g_chunk_h: i32 = 0;
var g_chunk_col: i32 = 0;
var g_chunk_row: i32 = 0;

fn ensure() {
    if g_images == 0 { g_images = calloc(MAX_IMAGES as u64, IMG_STRIDE as u64); }
    if g_chunk == 0 { g_chunk = calloc(1, 64); }
}

fn slot(i: i32) -> u64 { return g_images + ((i as i64) * IMG_STRIDE) as u64; }
fn free_slot(i: i32) {
    if i < 0 || i >= g_count { return; }
    let s = slot(i);
    let px = sys::rd_u64(s, 32);
    if px != 0 { free(px); sys::wr_u64(s, 32, 0); }
}
fn clear() {
    ensure();
    var i: i32 = 0;
    while i < g_count { free_slot(i); i += 1; }
    g_count = 0;
    reset_chunk();
}
fn reset_chunk() {
    if g_chunk_payload != 0 { free(g_chunk_payload); g_chunk_payload = 0; }
    g_chunk_len = 0;
    g_chunk_cap = 0;
    g_chunk_active = false;
    g_chunk_id = 0;
    g_chunk_format = 32;
    g_chunk_w = 0;
    g_chunk_h = 0;
    g_chunk_col = 0;
    g_chunk_row = 0;
}
inline fn has_any() -> bool { return g_count > 0; }

fn scroll(evicted: i32) {
    if evicted <= 0 || g_count == 0 { return; }
    var w: i32 = 0;
    var i: i32 = 0;
    while i < g_count {
        let s = slot(i);
        let r = sys::rd_i32(s, 20) - evicted;
        sys::wr_i32(s, 20, r);
        if r + 100 < 0 {
            free_slot(i);
        } else {
            if w != i {
                let d = slot(w);
                var k: i64 = 0;
                while k < IMG_STRIDE { sys::wr_u8(d, k, sys::rd_u8(s, k)); k += 1; }
            }
            w += 1;
        }
        i += 1;
    }
    g_count = w;
}
fn add_image(user_id: u32, col: i32, abs_row: i32, w: i32, h: i32, pixels: u64, cell_h: i32) -> i32 {
    if pixels == 0 || w <= 0 || h <= 0 { return 0; }
    ensure();
    var idx: i32 = -1;
    if user_id > 0 {
        var i: i32 = 0;
        while i < g_count {
            if sys::rd_u32(slot(i), 4) == user_id { free_slot(i); idx = i; break; }
            i += 1;
        }
    }
    if idx < 0 {
        if g_count >= MAX_IMAGES {
            free_slot(0);
            var i: i32 = 1;
            while i < MAX_IMAGES {
                let d = slot(i - 1);
                let s = slot(i);
                var k: i64 = 0;
                while k < IMG_STRIDE { sys::wr_u8(d, k, sys::rd_u8(s, k)); k += 1; }
                i += 1;
            }
            g_count = MAX_IMAGES - 1;
        }
        idx = g_count;
        g_count += 1;
    }
    let s = slot(idx);
    sys::wr_u32(s, 0, g_next_id);
    g_next_id += 1;
    sys::wr_u32(s, 4, user_id);
    sys::wr_i32(s, 8, col);
    sys::wr_i32(s, 12, w);
    sys::wr_i32(s, 16, h);
    sys::wr_i32(s, 20, abs_row);
    sys::wr_u64(s, 32, pixels);
    let ch = if cell_h > 0 { cell_h } else { 16 };
    return (h + ch - 1) / ch;
}

fn b64(ch: u8) -> u8 {
    if ch >= 'A' && ch <= 'Z' { return ch - 'A'; }
    if ch >= 'a' && ch <= 'z' { return ch - 'a' + 26; }
    if ch >= '0' && ch <= '9' { return ch - '0' + 52; }
    if ch == '+' { return 62; }
    if ch == '/' { return 63; }
    return 0;
}
fn base64_decode(src: u64, len: i64, out_len: i64&) -> u64 {
    if src == 0 || len <= 0 { return 0; }
    let cap = (len * 3) / 4 + 4;
    let out = malloc(cap as u64);
    if out == 0 { return 0; }
    var o: i64 = 0;
    var buf: u32 = 0;
    var bits: i32 = 0;
    var i: i64 = 0;
    while i < len {
        let ch = sys::rd_u8(src, i);
        i += 1;
        if ch == '=' { break; }
        if ch == ' ' || ch == '\n' || ch == '\r' || ch == '\t' { continue; }
        buf = (buf << 6) | (b64(ch) as u32);
        bits += 6;
        if bits >= 8 {
            bits -= 8;
            sys::wr_u8(out, o, ((buf >> bits) & 0xFF) as u8);
            o += 1;
        }
    }
    out_len = o;
    return out;
}

fn decode_png(data: u64, len: i64, out_w: i32&, out_h: i32&) -> u64 {
    if data == 0 || len < 8 { return 0; }
    let img = calloc(1, 104);
    if img == 0 { return 0; }
    sys::wr_i32(img, 8, PNG_IMAGE_VERSION);
    if png::begin_read(img, data, len as u64) == 0 { free(img); return 0; }
    let w = sys::rd_u32(img, 12) as i32;
    let h = sys::rd_u32(img, 16) as i32;
    if w <= 0 || h <= 0 || w > MAX_W || h > MAX_H || (w as i64) * (h as i64) > MAX_PIXELS {
        png::image_free(img);
        free(img);
        return 0;
    }
    sys::wr_i32(img, 20, PNG_FORMAT_RGBA);
    let rgba = malloc(((w as i64) * (h as i64) * 4) as u64);
    if rgba == 0 { png::image_free(img); free(img); return 0; }
    if png::finish_read(img, 0, rgba, 0, 0) == 0 {
        free(rgba);
        png::image_free(img);
        free(img);
        return 0;
    }
    let out = malloc(((w as i64) * (h as i64) * 4) as u64);
    if out == 0 { free(rgba); png::image_free(img); free(img); return 0; }
    var i: i64 = 0;
    let n = (w as i64) * (h as i64);
    while i < n {
        let r = sys::rd_u8(rgba, i * 4);
        let g = sys::rd_u8(rgba, i * 4 + 1);
        let b = sys::rd_u8(rgba, i * 4 + 2);
        let a = sys::rd_u8(rgba, i * 4 + 3);
        sys::wr_u32(out, i * 4, ((a as u32) << 24) | ((r as u32) << 16) | ((g as u32) << 8) | (b as u32));
        i += 1;
    }
    free(rgba);
    png::image_free(img);
    free(img);
    out_w = w;
    out_h = h;
    return out;
}

fn sixel_decode(data: const u8[:], col: i32, abs_row: i32, cell_w: i32, cell_h: i32) -> i32 {
    if data.len < 2 { return 0; }
    var pal: u32[256] = [0; 256];
    var i: i32 = 0;
    while i < 256 { pal[i] = 0xFF000000 | ((i as u32) * 0x010101); i += 1; }
    let ansi: u32[16] = [0xFF000000, 0xFF000080, 0xFF800000, 0xFF800080, 0xFF008000, 0xFF008080, 0xFF808000, 0xFFC0C0C0,
                         0xFF808080, 0xFF0000FF, 0xFFFF0000, 0xFFFF00FF, 0xFF00FF00, 0xFF00FFFF, 0xFFFFFF00, 0xFFFFFFFF];
    i = 0;
    while i < 16 { pal[i] = ansi[i]; i += 1; }
    var cap_w: i32 = 512;
    var cap_h: i32 = 512;
    var pixels = calloc((cap_w as u64) * (cap_h as u64), 4);
    if pixels == 0 { return 0; }
    var cur_x: i32 = 0;
    var cur_y: i32 = 0;
    var max_x: i32 = 0;
    var max_y: i32 = 0;
    var cur_col: u32 = pal[15];
    var p: i64 = 0;
    while p < data.len && data[p] != 'q' && data[p] != 'Q' { p += 1; }
    if p < data.len { p += 1; }
    while p < data.len {
        let c = data[p];
        p += 1;
        if c == 0 || c == '\n' || c == '\r' { continue; }
        if c == 0x1B || c == 0x9C { break; }
        if c == '#' {
            var par: i32[5] = [0; 5];
            var pi: i32 = 0;
            while p < data.len && ((data[p] >= '0' && data[p] <= '9') || data[p] == ';') {
                if data[p] == ';' { if pi < 4 { pi += 1; } }
                else { par[pi] = par[pi] * 10 + (data[p] - '0'); }
                p += 1;
            }
            let idx = (par[0] & 0xFF) as i32;
            if pi >= 4 && par[1] == 2 {
                let r = (par[2] * 255) / 100;
                let g = (par[3] * 255) / 100;
                let b = (par[4] * 255) / 100;
                pal[idx] = 0xFF000000 | (((r & 0xFF) as u32) << 16) | (((g & 0xFF) as u32) << 8) | (b & 0xFF) as u32;
            }
            cur_col = pal[idx];
        } else if c == '!' {
            var count: i32 = 0;
            while p < data.len && data[p] >= '0' && data[p] <= '9' {
                count = count * 10 + (data[p] - '0');
                if count > MAX_W { count = MAX_W; }
                p += 1;
            }
            if p < data.len && count > 0 {
                let rc = data[p];
                p += 1;
                if rc >= '?' && rc <= '~' {
                    let bits = rc - '?';
                    var r: i32 = 0;
                    while r < count {
                        if cur_x >= cap_w {
                            if cap_w >= MAX_W { break; }
                            var nw = cap_w * 2;
                            if nw > MAX_W { nw = MAX_W; }
                            let np = calloc((nw as u64) * (cap_h as u64), 4);
                            if np == 0 { break; }
                            var y: i32 = 0;
                            while y < cap_h {
                                memcpy_c(np + ((y as i64) * (nw as i64) * 4) as u64,
                                         pixels + ((y as i64) * (cap_w as i64) * 4) as u64,
                                         (cap_w as u64) * 4);
                                y += 1;
                            }
                            free(pixels);
                            pixels = np;
                            cap_w = nw;
                        }
                        var bit: i32 = 0;
                        while bit < 6 {
                            if (bits & (1 << bit)) != 0 {
                                let y = cur_y + bit;
                                if y < cap_h { sys::wr_u32(pixels, ((y as i64) * (cap_w as i64) + (cur_x as i64)) * 4, cur_col); }
                            }
                            bit += 1;
                        }
                        cur_x += 1;
                        r += 1;
                    }
                    if cur_x > max_x { max_x = cur_x; }
                    if cur_y + 6 > max_y { max_y = cur_y + 6; }
                }
            }
        } else if c == '$' {
            cur_x = 0;
        } else if c == '-' {
            cur_x = 0;
            cur_y += 6;
            if cur_y + 6 > cap_h {
                if cap_h >= MAX_H { break; }
                var nh = cap_h * 2;
                if nh > MAX_H { nh = MAX_H; }
                let np = calloc((cap_w as u64) * (nh as u64), 4);
                if np != 0 {
                    memcpy_c(np, pixels, (cap_w as u64) * (cap_h as u64) * 4);
                    free(pixels);
                    pixels = np;
                    cap_h = nh;
                }
            }
        } else if c >= '?' && c <= '~' {
            if cur_x >= cap_w {
                if cap_w >= MAX_W { break; }
                var nw = cap_w * 2;
                if nw > MAX_W { nw = MAX_W; }
                let np = calloc((nw as u64) * (cap_h as u64), 4);
                if np != 0 {
                    var y: i32 = 0;
                    while y < cap_h {
                        memcpy_c(np + ((y as i64) * (nw as i64) * 4) as u64,
                                 pixels + ((y as i64) * (cap_w as i64) * 4) as u64,
                                 (cap_w as u64) * 4);
                        y += 1;
                    }
                    free(pixels);
                    pixels = np;
                    cap_w = nw;
                }
            }
            let bits = c - '?';
            var bit: i32 = 0;
            while bit < 6 {
                if (bits & (1 << bit)) != 0 {
                    let y = cur_y + bit;
                    if y < cap_h { sys::wr_u32(pixels, ((y as i64) * (cap_w as i64) + (cur_x as i64)) * 4, cur_col); }
                }
                bit += 1;
            }
            cur_x += 1;
            if cur_x > max_x { max_x = cur_x; }
            if cur_y + 6 > max_y { max_y = cur_y + 6; }
        }
    }
    if max_x <= 0 || max_y <= 0 || (max_x as i64) * (max_y as i64) > MAX_PIXELS {
        free(pixels);
        return 0;
    }
    let tight = malloc(((max_x as i64) * (max_y as i64) * 4) as u64);
    if tight == 0 { free(pixels); return 0; }
    var y: i32 = 0;
    while y < max_y {
        memcpy_c(tight + ((y as i64) * (max_x as i64) * 4) as u64,
                 pixels + ((y as i64) * (cap_w as i64) * 4) as u64,
                 (max_x as u64) * 4);
        y += 1;
    }
    free(pixels);
    return add_image(0, col, abs_row, max_x, max_y, tight, cell_h);
}

fn kitty_graphics(data: const u8[:], col: i32, abs_row: i32, cell_w: i32, cell_h: i32) -> i32 {
    if data.len < 2 { return 0; }
    var format: i32 = 32;
    var width: i32 = 0;
    var height: i32 = 0;
    var action: i32 = 't';
    var image_id: i32 = 0;
    var more: i32 = 0;
    var del_target: i32 = 0;
    var semi: i64 = -1;
    var i: i64 = 0;
    while i < data.len { if data[i] == ';' { semi = i; break; } i += 1; }
    if semi < 0 { semi = data.len; }
    var p: i64 = 0;
    while p < semi {
        let key = data[p];
        p += 1;
        if p < semi && data[p] == '=' { p += 1; }
        var val: i32 = 0;
        var cv: i32 = 0;
        if p < semi && data[p] >= 'a' && data[p] <= 'z' { cv = data[p]; p += 1; }
        else { while p < semi && data[p] >= '0' && data[p] <= '9' { val = val * 10 + (data[p] - '0'); p += 1; } }
        if key == 'a' { action = if cv != 0 { cv } else { val }; }
        else if key == 'i' { image_id = val; }
        else if key == 'f' { format = val; }
        else if key == 's' { width = val; }
        else if key == 'v' { height = val; }
        else if key == 'm' { more = val; }
        else if key == 'd' { del_target = if cv != 0 { cv } else { val }; }
        while p < semi && data[p] == ',' { p += 1; }
    }
    if action == 'q' {
        let _ = posix::pty_write("\x1b_Gi=0;OK\x1b\\");
        return 0;
    }
    if action == 'd' {
        if del_target == 'i' || (image_id > 0 && del_target != 'a') {
            var w: i32 = 0;
            var k: i32 = 0;
            while k < g_count {
                let s = slot(k);
                if sys::rd_u32(s, 4) == image_id as u32 || sys::rd_u32(s, 0) == image_id as u32 { free_slot(k); }
                else {
                    if w != k {
                        let d = slot(w);
                        var q: i64 = 0;
                        while q < IMG_STRIDE { sys::wr_u8(d, q, sys::rd_u8(s, q)); q += 1; }
                    }
                    w += 1;
                }
                k += 1;
            }
            g_count = w;
        } else { clear(); }
        return 0;
    }
    let payload_len = if semi < data.len { data.len - (semi + 1) } else { 0 };
    var payload: u64 = 0;
    if semi < data.len { payload = sys::slice_to_cstr(data[semi + 1..]); }
    if more == 1 {
        if !g_chunk_active {
            reset_chunk();
            g_chunk_active = true;
            g_chunk_id = image_id as u32;
            g_chunk_format = format;
            g_chunk_w = width;
            g_chunk_h = height;
            g_chunk_col = col;
            g_chunk_row = abs_row;
        }
        if payload_len > 0 {
            let nl = g_chunk_len + payload_len;
            if nl <= MAX_CHUNK {
                if nl > g_chunk_cap {
                    var nc = if g_chunk_cap == 0 { 65536 } else { g_chunk_cap * 2 };
                    while nc < nl { nc *= 2; }
                    let np = realloc(g_chunk_payload, nc as u64);
                    if np != 0 { g_chunk_payload = np; g_chunk_cap = nc; }
                }
                if g_chunk_payload != 0 && g_chunk_cap >= nl {
                    memcpy_c(g_chunk_payload + g_chunk_len as u64, payload as u64, payload_len as u64);
                    g_chunk_len = nl;
                }
            }
        }
        return 0;
    }
    var final_payload: u64 = payload;
    var final_len = payload_len;
    var ccol = col;
    var crow = abs_row;
    if g_chunk_active {
        if payload_len > 0 {
            let nl = g_chunk_len + payload_len;
            if nl <= MAX_CHUNK {
                if nl > g_chunk_cap {
                    let np = realloc(g_chunk_payload, (nl + 1) as u64);
                    if np != 0 { g_chunk_payload = np; g_chunk_cap = nl + 1; }
                }
                if g_chunk_payload != 0 && g_chunk_cap >= nl {
                    memcpy_c(g_chunk_payload + g_chunk_len as u64, payload as u64, payload_len as u64);
                    g_chunk_len = nl;
                }
            }
        }
        final_payload = g_chunk_payload;
        final_len = g_chunk_len;
        if format == 32 && g_chunk_format != 32 { format = g_chunk_format; }
        if width == 0 { width = g_chunk_w; }
        if height == 0 { height = g_chunk_h; }
        if image_id == 0 { image_id = g_chunk_id as i32; }
        ccol = g_chunk_col;
        crow = g_chunk_row;
    }
    if final_payload == 0 || final_len <= 0 { reset_chunk(); return 0; }
    if width > MAX_W || height > MAX_H || (width > 0 && height > 0 && (width as i64) * (height as i64) > MAX_PIXELS) {
        reset_chunk();
        return 0;
    }
    var dec_len: i64 = 0;
    let decoded = base64_decode(final_payload, final_len, dec_len);
    if payload != 0 && payload != g_chunk_payload { free(payload); }
    reset_chunk();
    if decoded == 0 || dec_len <= 0 { return 0; }
    var pixels: u64 = 0;
    var w = width;
    var h = height;
    if format == 100 {
        pixels = decode_png(decoded, dec_len, w, h);
    } else if format == 32 && w > 0 && h > 0 {
        pixels = malloc(((w as i64) * (h as i64) * 4) as u64);
        if pixels != 0 {
            var k: i64 = 0;
            let n = (w as i64) * (h as i64);
            while k < n && k * 4 + 3 < dec_len {
                let r = sys::rd_u8(decoded, k * 4);
                let g = sys::rd_u8(decoded, k * 4 + 1);
                let b = sys::rd_u8(decoded, k * 4 + 2);
                let a = sys::rd_u8(decoded, k * 4 + 3);
                sys::wr_u32(pixels, k * 4, ((a as u32) << 24) | ((r as u32) << 16) | ((g as u32) << 8) | (b as u32));
                k += 1;
            }
        }
    } else if format == 24 && w > 0 && h > 0 {
        pixels = malloc(((w as i64) * (h as i64) * 4) as u64);
        if pixels != 0 {
            var k: i64 = 0;
            let n = (w as i64) * (h as i64);
            while k < n && k * 3 + 2 < dec_len {
                let r = sys::rd_u8(decoded, k * 3);
                let g = sys::rd_u8(decoded, k * 3 + 1);
                let b = sys::rd_u8(decoded, k * 3 + 2);
                sys::wr_u32(pixels, k * 4, 0xFF000000 | ((r as u32) << 16) | ((g as u32) << 8) | (b as u32));
                k += 1;
            }
        }
    }
    free(decoded);
    if pixels == 0 || w <= 0 || h <= 0 { return 0; }
    return add_image(image_id as u32, ccol, crow, w, h, pixels, cell_h);
}

fn render(dest: u64, stride: i32, dw: i32, dh: i32, pad_px: i32, title_h: i32,
          view_top: i32, rows: i32, cols: i32, cell_w: i32, cell_h: i32) {
    if dest == 0 || g_count == 0 { return; }
    let view_bot = view_top + rows;
    var i: i32 = 0;
    while i < g_count {
        let s = slot(i);
        let px = sys::rd_u64(s, 32);
        let w = sys::rd_i32(s, 12);
        let h = sys::rd_i32(s, 16);
        let r = sys::rd_i32(s, 20);
        if px == 0 || w <= 0 || h <= 0 { i += 1; continue; }
        let img_rows = (h + cell_h - 1) / cell_h;
        if r + img_rows < view_top || r > view_bot { i += 1; continue; }
        let dx = pad_px + sys::rd_i32(s, 8) * cell_w;
        let dy = title_h + pad_px + (r - view_top) * cell_h;
        var y: i32 = 0;
        while y < h {
            let ty = dy + y;
            if ty >= 0 && ty < dh {
                var x: i32 = 0;
                while x < w {
                    let tx = dx + x;
                    if tx >= 0 && tx < dw {
                        let src = sys::rd_u32(px, ((y as i64) * (w as i64) + (x as i64)) * 4);
                        let a = (src >> 24) & 0xFF;
                        if a == 255 {
                            sys::wr_u32(dest, ((ty as i64) * (stride as i64) + (tx as i64)) * 4, src);
                        } else if a != 0 {
                            let d = sys::rd_u32(dest, ((ty as i64) * (stride as i64) + (tx as i64)) * 4);
                            let ia = 255 - a;
                            let r2 = (((src >> 16) & 0xFF) * a + ((d >> 16) & 0xFF) * ia) / 255;
                            let g2 = (((src >> 8) & 0xFF) * a + ((d >> 8) & 0xFF) * ia) / 255;
                            let b2 = ((src & 0xFF) * a + (d & 0xFF) * ia) / 255;
                            sys::wr_u32(dest, ((ty as i64) * (stride as i64) + (tx as i64)) * 4,
                                        0xFF000000 | (r2 << 16) | (g2 << 8) | b2);
                        }
                    }
                    x += 1;
                }
            }
            y += 1;
        }
        i += 1;
    }
}
