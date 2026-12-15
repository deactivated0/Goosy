// Goosy — lazy libpng FFI through libffi (loaded only for Kitty PNG graphics).
namespace png;

import src.sys;
import src.libffi;

extern "libc.so.6" {
    fn dlopen(file: u64, flags: i32) -> u64;
    fn dlsym(h: u64, sym: u64) -> u64;
    fn free(p: u64);
}

var g_h: u64 = 0;
var g_begin: u64 = 0;
var g_finish: u64 = 0;
var g_free: u64 = 0;

fn sym(name: const u8[:]) -> u64 {
    let c = sys::cstr_alloc(name);
    let p = dlsym(g_h, c);
    free(c);
    return p;
}
fn ensure() -> bool {
    if g_h != 0 { return g_begin != 0; }
    let c = sys::cstr_alloc("libpng16.so.16");
    g_h = dlopen(c, 2);
    free(c);
    if g_h == 0 { return false; }
    g_begin = sym("png_image_begin_read_from_memory");
    g_finish = sym("png_image_finish_read");
    g_free = sym("png_image_free");
    return g_begin != 0;
}
fn begin_read(img: u64, data: u64, size: u64) -> i32 {
    if !ensure() { return 0; }
    return libffi::call3(g_begin, false, img, data, size) as i32;
}
fn finish_read(img: u64, bg: u64, buf: u64, stride: i32, colormap: u64) -> i32 {
    return libffi::call5(g_finish, false, img, bg, buf, stride as u64, colormap) as i32;
}
fn image_free(img: u64) {
    if g_free != 0 { let _ = libffi::call1(g_free, true, img); }
}
