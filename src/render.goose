// Goosy — Pure Goose software renderer (Pixman-compatible output, direct wl_shm).
// Replaces native/goosy_render.c and native/goosy_render_pixman.c.

namespace render;

import src.sys;
import src.font;
import src.image;
import src.icon;
import src.wayland;

extern "libc.so.6" {
    fn malloc(n: u64) -> u64;
    fn free(p: u64);
    fn getenv(name: u64) -> u64;
    fn fopen(path: u64, mode: u64) -> u64;
    fn fwrite(buf: u64, size: u64, n: u64, f: u64) -> u64;
    fn fclose(f: u64) -> i32;
    fn memcpy_c(dst: u64, src: u64, n: u64) -> u64 = "memcpy";
}

let RENDERER_VULKAN: i32 = 1;
let RENDERER_OPENGL: i32 = 2;
let RENDERER_PIXMAN: i32 = 3;

var g_buf: u64 = 0;
var g_px: u64 = 0;
var g_stride: i32 = 0;
var g_w: i32 = 0;
var g_h: i32 = 0;
var g_dx0: i32 = 0;
var g_dy0: i32 = 0;
var g_dx1: i32 = 0;
var g_dy1: i32 = 0;
var g_dmg: bool = false;
var g_type: i32 = RENDERER_PIXMAN;

fn init(pref: i32) -> i32 {
    g_type = RENDERER_PIXMAN;
    g_w = 0; g_h = 0; g_stride = 0;
    g_dmg = false;
    g_dx0 = 0; g_dy0 = 0; g_dx1 = 0; g_dy1 = 0;
    return 0;
}
fn active_type() -> i32 { return g_type; }
fn invalidate() {
    g_w = 0; g_h = 0; g_stride = 0;
    g_dmg = false;
    g_dx0 = 0; g_dy0 = 0; g_dx1 = 0; g_dy1 = 0;
}
fn resize(w: i32, h: i32, scale: i32) { invalidate(); }
fn close() {
    invalidate();
    image::clear();
}

fn damage(x: i32, y: i32, w: i32, h: i32) {
    if g_px == 0 || w <= 0 || h <= 0 { return; }
    var x0 = if x < 0 { 0 } else { x };
    var y0 = if y < 0 { 0 } else { y };
    var x1 = if x + w > g_w { g_w } else { x + w };
    var y1 = if y + h > g_h { g_h } else { y + h };
    if x0 >= x1 || y0 >= y1 { return; }
    if !g_dmg {
        g_dx0 = x0; g_dy0 = y0; g_dx1 = x1; g_dy1 = y1; g_dmg = true;
    } else {
        if x0 < g_dx0 { g_dx0 = x0; }
        if y0 < g_dy0 { g_dy0 = y0; }
        if x1 > g_dx1 { g_dx1 = x1; }
        if y1 > g_dy1 { g_dy1 = y1; }
    }
}

fn begin(bg: u32) -> i32 {
    g_buf = wl::acquire_buffer();
    if g_buf == 0 { return -1; }
    g_px = sys::rd_u64(g_buf, 8);
    if g_px == 0 { return -1; }
    g_w = sys::rd_i32(g_buf, 16);
    g_h = sys::rd_i32(g_buf, 20);
    g_stride = sys::rd_i32(g_buf, 24) / 4;
    g_dmg = false;
    return 0;
}

fn fill_rect(x: i32, y: i32, w: i32, h: i32, rgb: u32) {
    if g_px == 0 || w <= 0 || h <= 0 { return; }
    var x0 = if x < 0 { 0 } else { x };
    var y0 = if y < 0 { 0 } else { y };
    var x1 = if x + w > g_w { g_w } else { x + w };
    var y1 = if y + h > g_h { g_h } else { y + h };
    if x0 >= x1 || y0 >= y1 { return; }
    let fw = x1 - x0;
    let fh = y1 - y0;
    let val = 0xFF000000 | (rgb & 0x00FFFFFF);
    let val64 = ((val as u64) << 32) | (val as u64);
    if x0 == 0 && fw == g_stride {
        let total = (fw as i64) * (fh as i64);
        let dst = g_px + ((y0 as i64) * (g_stride as i64) * 4) as u64;
        var i: i64 = 0;
        while i + 2 <= total {
            sys::wr_u64(dst, i * 4, val64);
            i += 2;
        }
        if i < total { sys::wr_u32(dst, i * 4, val); }
    } else {
        var r: i32 = 0;
        while r < fh {
            let row = g_px + ((((y0 + r) as i64) * (g_stride as i64) + (x0 as i64)) * 4) as u64;
            var c: i32 = 0;
            while c + 2 <= fw {
                sys::wr_u64(row, (c as i64) * 4, val64);
                c += 2;
            }
            if c < fw { sys::wr_u32(row, (c as i64) * 4, val); }
            r += 1;
        }
    }
    damage(x0, y0, fw, fh);
}

fn blend_a8(dx: i32, dy: i32, g: u64, fg: u32) {
    if g_px == 0 || g == 0 { return; }
    let bmp = sys::rd_u64(g, 32);
    let gw = sys::rd_i32(g, 0);
    let gh = sys::rd_i32(g, 4);
    let stride = sys::rd_i32(g, 8);
    if bmp == 0 || gw <= 0 || gh <= 0 { return; }
    var x0 = if dx < 0 { 0 } else { dx };
    var y0 = if dy < 0 { 0 } else { dy };
    var x1 = if dx + gw > g_w { g_w } else { dx + gw };
    var y1 = if dy + gh > g_h { g_h } else { dy + gh };
    if x0 >= x1 || y0 >= y1 { return; }
    let sx0 = x0 - dx;
    let sy0 = y0 - dy;
    let w = x1 - x0;
    let h = y1 - y0;
    let fr = (fg >> 16) & 0xFF;
    let fgc = (fg >> 8) & 0xFF;
    let fb = fg & 0xFF;
    let solid = 0xFF000000 | (fg & 0x00FFFFFF);
    var r: i32 = 0;
    while r < h {
        let drow = g_px + ((((y0 + r) as i64) * (g_stride as i64) + (x0 as i64)) * 4) as u64;
        let srow = bmp + (((sy0 + r) as i64) * (stride as i64) + (sx0 as i64)) as u64;
        var c: i32 = 0;
        while c < w {
            let a = sys::rd_u8(srow, c as i64);
            if a != 0 {
                if a == 255 {
                    sys::wr_u32(drow, (c as i64) * 4, solid);
                } else {
                    let dp = sys::rd_u32(drow, (c as i64) * 4);
                    let ia = 255 - (a as u32);
                    let dr = (dp >> 16) & 0xFF;
                    let dg = (dp >> 8) & 0xFF;
                    let db = dp & 0xFF;
                    let nr = (fr * (a as u32) + dr * ia) / 255;
                    let ng = (fgc * (a as u32) + dg * ia) / 255;
                    let nb = (fb * (a as u32) + db * ia) / 255;
                    sys::wr_u32(drow, (c as i64) * 4, 0xFF000000 | (nr << 16) | (ng << 8) | nb);
                }
            }
            c += 1;
        }
        r += 1;
    }
    damage(x0, y0, w, h);
}

// FreeType color glyphs are premultiplied BGRA. Blend them as premultiplied
// source over the opaque destination: out = src + dst * (1 - a).
fn blend_premul_pixel(src_px: u32, dst_px: u32) -> u32 {
    let a = (src_px >> 24) & 0xFF;
    if a == 0 { return dst_px; }
    if a == 255 { return 0xFF000000 | (src_px & 0x00FFFFFF); }
    let ia = 255 - a;
    let sr = (src_px >> 16) & 0xFF;
    let sg = (src_px >> 8) & 0xFF;
    let sb = src_px & 0xFF;
    let dr = (dst_px >> 16) & 0xFF;
    let dg = (dst_px >> 8) & 0xFF;
    let db = dst_px & 0xFF;
    let nr = sr + (dr * ia) / 255;
    let ng = sg + (dg * ia) / 255;
    let nb = sb + (db * ia) / 255;
    return 0xFF000000 | (nr << 16) | (ng << 8) | nb;
}

fn color_pixel(bmp: u64, stride: i32, x: i32, y: i32) -> u32 {
    return sys::rd_u32(bmp, (y as i64) * (stride as i64) + (x as i64) * 4);
}

fn blend_color(dx: i32, dy: i32, g: u64, max_w: i32, max_h: i32) {
    if g_px == 0 || g == 0 { return; }
    let bmp = sys::rd_u64(g, 32);
    let gw = sys::rd_i32(g, 0);
    let gh = sys::rd_i32(g, 4);
    let stride = sys::rd_i32(g, 8);
    if bmp == 0 || gw <= 0 || gh <= 0 { return; }
    var ox = dx;
    var oy = dy;
    var dw = gw;
    var dh = gh;
    if gw > max_w || gh > max_h {
        let sx = (gw + max_w - 1) / max_w;
        let sy = (gh + max_h - 1) / max_h;
        let sc = if sx > sy { sx } else { sy };
        dw = gw / sc;
        dh = gh / sc;
        if dw < 1 { dw = 1; }
        if dh < 1 { dh = 1; }
        ox = dx + (max_w - dw) / 2;
        oy = dy + (max_h - dh) / 2;
    }
    var y: i32 = 0;
    while y < dh {
        let ty = oy + y;
        if ty >= 0 && ty < g_h {
            let syy = (y * gh) / dh;
            var x: i32 = 0;
            while x < dw {
                let tx = ox + x;
                if tx >= 0 && tx < g_w {
                    let sxx = (x * gw) / dw;
                    let src = color_pixel(bmp, stride, sxx, syy);
                    let a = (src >> 24) & 0xFF;
                    if a != 0 {
                        let off = ((ty as i64) * (g_stride as i64) + (tx as i64)) * 4;
                        if a == 255 {
                            sys::wr_u32(g_px, off, 0xFF000000 | (src & 0x00FFFFFF));
                        } else {
                            let d = sys::rd_u32(g_px, off);
                            sys::wr_u32(g_px, off, blend_premul_pixel(src, d));
                        }
                    }
                }
                x += 1;
            }
        }
        y += 1;
    }
    damage(ox, oy, dw, dh);
}

fn procedural(px: i32, py: i32, w: i32, h: i32, cp: u32, fg: u32) -> bool {
    if cp < 0x2500 || cp > 0x259F { return false; }
    let t: i32 = if h >= 28 { 2 } else { 1 };
    let th: i32 = t * 2;
    let mx = px + w / 2;
    let my = py + h / 2;
    if cp >= 0x2580 && cp <= 0x259F {
        if cp == 0x2580 { fill_rect(px, py, w, h / 2, fg); return true; }
        if cp == 0x2581 { fill_rect(px, py + h * 7 / 8, w, h - h * 7 / 8, fg); return true; }
        if cp == 0x2582 { fill_rect(px, py + h * 3 / 4, w, h - h * 3 / 4, fg); return true; }
        if cp == 0x2583 { fill_rect(px, py + h * 5 / 8, w, h - h * 5 / 8, fg); return true; }
        if cp == 0x2584 { fill_rect(px, py + h / 2, w, h - h / 2, fg); return true; }
        if cp == 0x2585 { fill_rect(px, py + h * 3 / 8, w, h - h * 3 / 8, fg); return true; }
        if cp == 0x2586 { fill_rect(px, py + h / 4, w, h - h / 4, fg); return true; }
        if cp == 0x2587 { fill_rect(px, py + h / 8, w, h - h / 8, fg); return true; }
        if cp == 0x2588 { fill_rect(px, py, w, h, fg); return true; }
        if cp == 0x2589 { fill_rect(px, py, w * 7 / 8, h, fg); return true; }
        if cp == 0x258A { fill_rect(px, py, w * 3 / 4, h, fg); return true; }
        if cp == 0x258B { fill_rect(px, py, w * 5 / 8, h, fg); return true; }
        if cp == 0x258C { fill_rect(px, py, w / 2, h, fg); return true; }
        if cp == 0x258D { fill_rect(px, py, w * 3 / 8, h, fg); return true; }
        if cp == 0x258E { fill_rect(px, py, w / 4, h, fg); return true; }
        if cp == 0x258F { fill_rect(px, py, w / 8, h, fg); return true; }
        if cp == 0x2590 { fill_rect(px + w / 2, py, w - w / 2, h, fg); return true; }
        if cp == 0x2594 { fill_rect(px, py, w, h / 8, fg); return true; }
        if cp == 0x2595 { fill_rect(px + w * 7 / 8, py, w - w * 7 / 8, h, fg); return true; }
        if cp >= 0x2591 && cp <= 0x2593 {
            let step = if cp == 0x2591 { 4 } else if cp == 0x2592 { 2 } else { 1 };
            var dy: i32 = 0;
            while dy < h {
                var dx: i32 = 0;
                while dx < w {
                    if ((dx + dy) % step) == 0 { fill_rect(px + dx, py + dy, 1, 1, fg); }
                    dx += 1;
                }
                dy += 1;
            }
            return true;
        }
        return false;
    }
    var l: i32 = 0; var r: i32 = 0; var u: i32 = 0; var d: i32 = 0;
    if cp == 0x2500 { l = 1; r = 1; }
    else if cp == 0x2501 { l = 2; r = 2; }
    else if cp == 0x2502 { u = 1; d = 1; }
    else if cp == 0x2503 { u = 2; d = 2; }
    else if cp == 0x250C { r = 1; d = 1; }
    else if cp == 0x250D { r = 2; d = 1; }
    else if cp == 0x250E { r = 1; d = 2; }
    else if cp == 0x250F { r = 2; d = 2; }
    else if cp == 0x2510 { l = 1; d = 1; }
    else if cp == 0x2511 { l = 2; d = 1; }
    else if cp == 0x2512 { l = 1; d = 2; }
    else if cp == 0x2513 { l = 2; d = 2; }
    else if cp == 0x2514 { u = 1; r = 1; }
    else if cp == 0x2515 { u = 1; r = 2; }
    else if cp == 0x2516 { u = 2; r = 1; }
    else if cp == 0x2517 { u = 2; r = 2; }
    else if cp == 0x2518 { u = 1; l = 1; }
    else if cp == 0x2519 { u = 1; l = 2; }
    else if cp == 0x251A { u = 2; l = 1; }
    else if cp == 0x251B { u = 2; l = 2; }
    else if cp == 0x251C { u = 1; d = 1; r = 1; }
    else if cp == 0x251D { u = 1; d = 1; r = 2; }
    else if cp == 0x2520 { u = 2; d = 2; r = 1; }
    else if cp == 0x2523 { u = 2; d = 2; r = 2; }
    else if cp == 0x2524 { u = 1; d = 1; l = 1; }
    else if cp == 0x2525 { u = 1; d = 1; l = 2; }
    else if cp == 0x2528 { u = 2; d = 2; l = 1; }
    else if cp == 0x252B { u = 2; d = 2; l = 2; }
    else if cp == 0x252C { l = 1; r = 1; d = 1; }
    else if cp == 0x252F { l = 2; r = 2; d = 1; }
    else if cp == 0x2530 { l = 1; r = 1; d = 2; }
    else if cp == 0x2533 { l = 2; r = 2; d = 2; }
    else if cp == 0x2534 { l = 1; r = 1; u = 1; }
    else if cp == 0x2537 { l = 2; r = 2; u = 1; }
    else if cp == 0x2538 { l = 1; r = 1; u = 2; }
    else if cp == 0x253B { l = 2; r = 2; u = 2; }
    else if cp == 0x253C { l = 1; r = 1; u = 1; d = 1; }
    else if cp == 0x253F { l = 2; r = 2; u = 1; d = 1; }
    else if cp == 0x2542 { l = 1; r = 1; u = 2; d = 2; }
    else if cp == 0x254B { l = 2; r = 2; u = 2; d = 2; }
    else if cp == 0x2550 { l = 3; r = 3; }
    else if cp == 0x2551 { u = 3; d = 3; }
    else if cp == 0x2554 { r = 3; d = 3; }
    else if cp == 0x2557 { l = 3; d = 3; }
    else if cp == 0x255A { r = 3; u = 3; }
    else if cp == 0x255D { l = 3; u = 3; }
    else if cp == 0x2560 { u = 3; d = 3; r = 3; }
    else if cp == 0x2563 { u = 3; d = 3; l = 3; }
    else if cp == 0x2566 { l = 3; r = 3; d = 3; }
    else if cp == 0x2569 { l = 3; r = 3; u = 3; }
    else if cp == 0x256C { l = 3; r = 3; u = 3; d = 3; }
    else if cp == 0x2574 { l = 1; }
    else if cp == 0x2575 { u = 1; }
    else if cp == 0x2576 { r = 1; }
    else if cp == 0x2577 { d = 1; }
    else if cp == 0x2578 { l = 2; }
    else if cp == 0x2579 { u = 2; }
    else if cp == 0x257A { r = 2; }
    else if cp == 0x257B { d = 2; }
    else { return false; }
    if l != 0 {
        let lw: i32 = if l == 3 { 1 } else if l == 2 { th } else { t };
        if l == 3 {
            fill_rect(px, my - t - 1, mx - px + 1, 1, fg);
            fill_rect(px, my + t, mx - px + 1, 1, fg);
        } else {
            fill_rect(px, my - lw / 2, mx - px + (if r != 0 { 1 } else { 0 }), lw, fg);
        }
    }
    if r != 0 {
        let rw: i32 = if r == 3 { 1 } else if r == 2 { th } else { t };
        if r == 3 {
            fill_rect(mx, my - t - 1, px + w - mx, 1, fg);
            fill_rect(mx, my + t, px + w - mx, 1, fg);
        } else {
            fill_rect(mx - (if l != 0 { 0 } else { rw / 2 }), my - rw / 2, px + w - mx + (if l != 0 { 0 } else { rw / 2 }), rw, fg);
        }
    }
    if u != 0 {
        let uw: i32 = if u == 3 { 1 } else if u == 2 { th } else { t };
        if u == 3 {
            fill_rect(mx - t - 1, py, 1, my - py + 1, fg);
            fill_rect(mx + t, py, 1, my - py + 1, fg);
        } else {
            fill_rect(mx - uw / 2, py, uw, my - py + (if d != 0 { 1 } else { 0 }), fg);
        }
    }
    if d != 0 {
        let dw: i32 = if d == 3 { 1 } else if d == 2 { th } else { t };
        if d == 3 {
            fill_rect(mx - t - 1, my, 1, py + h - my, fg);
            fill_rect(mx + t, my, 1, py + h - my, fg);
        } else {
            fill_rect(mx - dw / 2, my - (if u != 0 { 0 } else { dw / 2 }), dw, py + h - my + (if u != 0 { 0 } else { dw / 2 }), fg);
        }
    }
    return true;
}

fn cell_ext(px: i32, py: i32, cell_w: i32, cell_h: i32, cp: u32, combining: u32,
            fg: u32, bg: u32, attrs: u32, span: i32, ul_style: u8, ul_color: u32) {
    if g_px == 0 || cell_w <= 0 || cell_h <= 0 { return; }
    var sp = span;
    if sp < 1 { sp = 1; }
    let total_w = cell_w * sp;
    if bg != 0xFFFFFFFF { fill_rect(px, py, total_w, cell_h, bg); }
    if procedural(px, py, total_w, cell_h, cp, fg) {
    } else if cp > 0x20 {
        let style = (attrs & 0x83) as u8;
        let bl = if (style & 0x80) != 0 { font::ui_baseline() } else { font::baseline() };
        var shaped = false;
        if combining != 0 && (style & 0x80) == 0 {
            var cps: u32[2] = [cp, combining];
            let sh = font::shape_ligature(cps[..], style);
            if sh != 0 && sys::rd_u64(sh, 32) != 0 && sys::rd_i32(sh, 0) > 0 && sys::rd_i32(sh, 4) > 0 {
                blend_a8(px + sys::rd_i32(sh, 12), py + bl - sys::rd_i32(sh, 16), sh, fg);
                shaped = true;
            }
        }
        if !shaped {
            let g = font::get_glyph(cp, style);
            if g != 0 && sys::rd_u64(g, 32) != 0 && sys::rd_i32(g, 0) > 0 && sys::rd_i32(g, 4) > 0 {
                if sys::rd_u8(g, 24) != 0 {
                    blend_color(px + (total_w - sys::rd_i32(g, 0)) / 2, py + (cell_h - sys::rd_i32(g, 4)) / 2, g, total_w, cell_h);
                } else {
                    blend_a8(px + sys::rd_i32(g, 12), py + bl - sys::rd_i32(g, 16), g, fg);
                }
            }
            if combining != 0 {
                let cg = font::get_glyph(combining, style);
                if cg != 0 && sys::rd_u64(cg, 32) != 0 && sys::rd_i32(cg, 0) > 0 && sys::rd_i32(cg, 4) > 0 {
                    blend_a8(px + (total_w - sys::rd_i32(cg, 0)) / 2, py + font::baseline() - sys::rd_i32(cg, 16), cg, fg);
                }
            }
        }
    }
    let line_color = if ul_color != 0 { ul_color } else { fg };
    let base_y = py + font::baseline();
    let line_th: i32 = if cell_h >= 28 { 2 } else { 1 };
    if ul_style == 1 || (attrs & 0x04) != 0 {
        var uy = base_y + 2;
        if uy + line_th > py + cell_h { uy = py + cell_h - line_th; }
        fill_rect(px, uy, total_w, line_th, line_color);
    } else if ul_style == 2 {
        var uy1 = base_y + 1;
        var uy2 = base_y + 3;
        if uy2 + line_th > py + cell_h { uy2 = py + cell_h - line_th; uy1 = uy2 - 2; }
        fill_rect(px, uy1, total_w, line_th, line_color);
        fill_rect(px, uy2, total_w, line_th, line_color);
    } else if ul_style == 3 {
        var uy = base_y + 2;
        if uy + 3 > py + cell_h { uy = py + cell_h - 3; }
        var cx: i32 = 0;
        while cx < total_w {
            let wave: i32 = if cx % 4 < 2 { 0 } else { 2 };
            fill_rect(px + cx, uy + wave, 1, 1, line_color);
            cx += 1;
        }
    } else if ul_style == 4 {
        var uy = base_y + 2;
        if uy + line_th > py + cell_h { uy = py + cell_h - line_th; }
        var cx: i32 = 0;
        while cx < total_w { fill_rect(px + cx, uy, 1, line_th, line_color); cx += 3; }
    } else if ul_style == 5 {
        var uy = base_y + 2;
        if uy + line_th > py + cell_h { uy = py + cell_h - line_th; }
        var cx: i32 = 0;
        while cx < total_w {
            let dw = if cx + 3 <= total_w { 3 } else { total_w - cx };
            fill_rect(px + cx, uy, dw, line_th, line_color);
            cx += 6;
        }
    }
    if (attrs & 0x20) != 0 {
        fill_rect(px, py + cell_h / 2, total_w, line_th, fg);
    }
}

fn cell(px: i32, py: i32, cell_w: i32, cell_h: i32, cp: u32, fg: u32, bg: u32, attrs: u32, span: i32) {
    cell_ext(px, py, cell_w, cell_h, cp, 0, fg, bg, attrs, span, 0, 0);
}

fn cursor(px: i32, py: i32, cell_w: i32, cell_h: i32, color: u32, style: i32) {
    if style == 0 {
        fill_rect(px, py, cell_w, cell_h, color);
    } else if style == 1 {
        let th: i32 = if cell_h >= 28 { 2 } else { 1 };
        fill_rect(px, py + cell_h - th, cell_w, th, color);
    } else {
        let th: i32 = if cell_w >= 16 { 2 } else { 1 };
        fill_rect(px, py, th, cell_h, color);
    }
}

fn title_icon(x: i32, y: i32, size_px: i32) -> i32 {
    if size_px <= 0 { return 0; }
    // Pick exactly one pre-rasterized size set; all three sets must not be drawn together.
    var start: i32 = 0;
    var count: i32 = icon::SPAN_16_COUNT;
    var base: i32 = 16;
    if size_px >= 32 {
        start = icon::SPAN_32_START;
        count = icon::SPAN_32_COUNT;
        base = 32;
    } else if size_px >= 24 {
        start = icon::SPAN_24_START;
        count = icon::SPAN_24_COUNT;
        base = 24;
    }
    var i: i32 = 0;
    while i < count {
        let s = icon::SPANS[start + i];
        let sx = (s & 0xFF) as i32;
        let sy = ((s >> 8) & 0xFF) as i32;
        let sw = ((s >> 16) & 0xFF) as i32;
        let argb = ((s >> 24) & 0xFFFFFFFF) as u32;
        let a = (argb >> 24) & 0xFF;
        if a != 0 {
            let dx = x + (sx * size_px) / base;
            let dy = y + (sy * size_px) / base;
            let dw = x + (((sx + sw) * size_px + base - 1) / base) - dx;
            let dh = y + (((sy + 1) * size_px + base - 1) / base) - dy;
            if dw > 0 && dh > 0 {
                if a == 255 {
                    fill_rect(dx, dy, dw, dh, argb & 0xFFFFFF);
                } else {
                    let d = sys::rd_u32(g_px, ((dy as i64) * (g_stride as i64) + (dx as i64)) * 4);
                    let ia = 255 - a;
                    let nr = (((argb >> 16) & 0xFF) * a + ((d >> 16) & 0xFF) * ia) / 255;
                    let ng = (((argb >> 8) & 0xFF) * a + ((d >> 8) & 0xFF) * ia) / 255;
                    let nb = ((argb & 0xFF) * a + (d & 0xFF) * ia) / 255;
                    fill_rect(dx, dy, dw, dh, (nr << 16) | (ng << 8) | nb);
                }
            }
        }
        i += 1;
    }
    return 1;
}

fn images(pad_px: i32, title_h: i32, view_top: i32, rows: i32, cols: i32, cell_w: i32, cell_h: i32) {
    image::render(g_px, g_stride, g_w, g_h, pad_px, title_h, view_top, rows, cols, cell_w, cell_h);
}

fn write_dims(w: i32, h: i32) {
    let path = sys::cstr_alloc("/tmp/goosy_cap_dims.txt");
    let mode = sys::cstr_alloc("wb");
    let f = fopen(path, mode);
    free(path); free(mode);
    if f == 0 { return; }
    let b = malloc(32);
    if b == 0 { let _ = fclose(f); return; }
    var pos: i64 = 0;
    var v = w;
    var digs: u8[16] = [0; 16];
    var n: i32 = 0;
    if v == 0 { digs[n] = '0'; n += 1; }
    while v > 0 { digs[n] = ('0' as u8) + ((v % 10) as u8); v = v / 10; n += 1; }
    var k = n - 1;
    while k >= 0 { sys::wr_u8(b, pos, digs[k]); pos += 1; k -= 1; }
    sys::wr_u8(b, pos, ' '); pos += 1;
    v = h;
    n = 0;
    if v == 0 { digs[n] = '0'; n += 1; }
    while v > 0 { digs[n] = ('0' as u8) + ((v % 10) as u8); v = v / 10; n += 1; }
    k = n - 1;
    while k >= 0 { sys::wr_u8(b, pos, digs[k]); pos += 1; k -= 1; }
    sys::wr_u8(b, pos, '\n'); pos += 1;
    let _ = fwrite(b, 1, pos as u64, f);
    let _ = fclose(f);
    free(b);
}

fn end(request_frame: bool) {
    if g_buf != 0 {
        let envn = sys::cstr_alloc("GOOSY_CAPTURE_PATH");
        let cap = getenv(envn);
        free(envn);
        if cap != 0 && g_px != 0 {
            let mode = sys::cstr_alloc("wb");
            let f = fopen(cap, mode);
            free(mode);
            if f != 0 {
                let bytes = (g_stride as u64) * 4 * (g_h as u64);
                let _ = fwrite(g_px, 1, bytes, f);
                let _ = fclose(f);
                write_dims(g_w, g_h);
            }
        }
        let dx = if g_dmg { g_dx0 } else { 0 };
        let dy = if g_dmg { g_dy0 } else { 0 };
        let dw = if g_dmg { g_dx1 - g_dx0 } else { g_w };
        let dh = if g_dmg { g_dy1 - g_dy0 } else { g_h };
        wl::commit_damage(g_buf, dx, dy, dw, dh, request_frame);
        g_buf = 0;
    }
    g_px = 0;
    g_dmg = false;
}
