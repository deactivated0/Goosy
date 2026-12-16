// Goosy — lazy HarfBuzz FFI through libffi.
// HarfBuzz is loaded only when combining text shaping is first needed.
namespace hb;

import src.sys;
import src.libffi;

extern "libc.so.6" {
    fn dlopen(file: u64, flags: i32) -> u64;
    fn dlsym(h: u64, sym: u64) -> u64;
    fn free(p: u64);
}

var g_h: u64 = 0;
var g_buffer_create: u64 = 0;
var g_buffer_destroy: u64 = 0;
var g_buffer_add: u64 = 0;
var g_buffer_guess: u64 = 0;
var g_buffer_set_dir: u64 = 0;
var g_buffer_set_script: u64 = 0;
var g_shape: u64 = 0;
var g_get_infos: u64 = 0;
var g_ft_font_create: u64 = 0;
var g_ft_font_changed: u64 = 0;
var g_font_destroy: u64 = 0;

fn sym(name: const u8[:]) -> u64 {
    let c = sys::cstr_alloc(name);
    let p = dlsym(g_h, c);
    free(c);
    return p;
}

fn ensure() -> bool {
    if g_h != 0 { return g_shape != 0; }
    let c = sys::cstr_alloc("libharfbuzz.so");
    g_h = dlopen(c, 2);
    free(c);
    if g_h == 0 {
        let c2 = sys::cstr_alloc("libharfbuzz.so.0");
        g_h = dlopen(c2, 2);
        free(c2);
    }
    if g_h == 0 { return false; }
    g_buffer_create = sym("hb_buffer_create");
    g_buffer_destroy = sym("hb_buffer_destroy");
    g_buffer_add = sym("hb_buffer_add_codepoints");
    g_buffer_guess = sym("hb_buffer_guess_segment_properties");
    g_buffer_set_dir = sym("hb_buffer_set_direction");
    g_buffer_set_script = sym("hb_buffer_set_script");
    g_shape = sym("hb_shape");
    g_get_infos = sym("hb_buffer_get_glyph_infos");
    g_ft_font_create = sym("hb_ft_font_create_referenced");
    g_ft_font_changed = sym("hb_ft_font_changed");
    g_font_destroy = sym("hb_font_destroy");
    return g_shape != 0 && g_get_infos != 0 && g_ft_font_create != 0;
}

fn buffer_create() -> u64 {
    if !ensure() { return 0; }
    return libffi::call0(g_buffer_create, false);
}
fn buffer_destroy(buf: u64) {
    if buf != 0 && g_buffer_destroy != 0 { let _ = libffi::call1(g_buffer_destroy, true, buf); }
}
fn buffer_add_codepoints(buf: u64, cp_ptr: u64, len: i32, off: u32, item_len: i32) {
    if g_buffer_add != 0 {
        let _ = libffi::call5(g_buffer_add, true, buf, cp_ptr, len as u64, off as u64, item_len as u64);
    }
}
fn buffer_guess_segment_properties(buf: u64) {
    if g_buffer_guess != 0 { let _ = libffi::call1(g_buffer_guess, true, buf); }
}
fn buffer_set_direction(buf: u64, dir: i32) {
    if g_buffer_set_dir != 0 { let _ = libffi::call2(g_buffer_set_dir, true, buf, dir as u64); }
}
fn buffer_set_script(buf: u64, script: u32) {
    if g_buffer_set_script != 0 { let _ = libffi::call2(g_buffer_set_script, true, buf, script as u64); }
}
fn shape(font: u64, buf: u64, features: u64, num: u32) {
    if g_shape != 0 { let _ = libffi::call4(g_shape, true, font, buf, features, num as u64); }
}
fn buffer_get_glyph_infos(buf: u64, count_ptr: u64) -> u64 {
    if g_get_infos == 0 { return 0; }
    return libffi::call2(g_get_infos, false, buf, count_ptr);
}
fn ft_font_create_referenced(face: u64) -> u64 {
    if !ensure() { return 0; }
    return libffi::call1(g_ft_font_create, false, face);
}
fn ft_font_changed(font: u64) {
    if g_ft_font_changed != 0 { let _ = libffi::call1(g_ft_font_changed, true, font); }
}
fn font_destroy(font: u64) {
    if g_font_destroy != 0 { let _ = libffi::call1(g_font_destroy, true, font); }
}
