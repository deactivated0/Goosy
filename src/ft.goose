// Goosy — lazy FreeType FFI. Loads libfreetype only when glyphs/metrics
// actually need it, so startup only parses font metrics and does not pull
// FreeType's PNG/zlib/brotli/FreeType-HarfBuzz graph into the process.

namespace ft;

import src.sys;
import src.libffi;

extern "libc.so.6" {
    fn dlopen(file: u64, flags: i32) -> u64;
    fn dlsym(h: u64, sym: u64) -> u64;
    fn free(p: u64);
    fn calloc(n: u64, sz: u64) -> u64;
}

var g_h: u64 = 0;
var g_init: u64 = 0;
var g_done_ft: u64 = 0;
var g_new_face: u64 = 0;
var g_done_face: u64 = 0;
var g_set_char_size: u64 = 0;
var g_select_size: u64 = 0;
var g_get_char_index: u64 = 0;
var g_load_glyph: u64 = 0;
var g_load_char: u64 = 0;

fn sym(name: const u8[:]) -> u64 {
    let c = sys::cstr_alloc(name);
    let p = dlsym(g_h, c);
    free(c);
    return p;
}

fn ensure() -> bool {
    if g_h != 0 { return g_init != 0; }
    let c = sys::cstr_alloc("libfreetype.so.6");
    g_h = dlopen(c, 2);
    free(c);
    if g_h == 0 { return false; }
    g_init = sym("FT_Init_FreeType");
    g_done_ft = sym("FT_Done_FreeType");
    g_new_face = sym("FT_New_Face");
    g_done_face = sym("FT_Done_Face");
    g_set_char_size = sym("FT_Set_Char_Size");
    g_select_size = sym("FT_Select_Size");
    g_get_char_index = sym("FT_Get_Char_Index");
    g_load_glyph = sym("FT_Load_Glyph");
    g_load_char = sym("FT_Load_Char");
    return g_init != 0 && g_new_face != 0 && g_load_glyph != 0;
}

fn FT_Init_FreeType(lib: u64&) -> i32 {
    if !ensure() { return -1; }
    let rp = calloc(1, 8);
    if rp == 0 { return -1; }
    let r = libffi::call1(g_init, false, rp) as i32;
    lib = sys::rd_u64(rp, 0);
    free(rp);
    return r;
}

fn FT_Done_FreeType(lib: u64) -> i32 {
    if g_done_ft == 0 { return 0; }
    return libffi::call1(g_done_ft, false, lib) as i32;
}

fn FT_New_Face(lib: u64, path: u64, index: i64, face: u64&) -> i32 {
    if !ensure() { return -1; }
    let rp = calloc(1, 8);
    if rp == 0 { return -1; }
    let r = libffi::call4(g_new_face, false, lib, path, index as u64, rp) as i32;
    face = sys::rd_u64(rp, 0);
    free(rp);
    return r;
}

fn FT_Done_Face(face: u64) -> i32 {
    if g_done_face == 0 { return 0; }
    return libffi::call1(g_done_face, false, face) as i32;
}

fn FT_Set_Char_Size(face: u64, cw: i64, ch: i64, hres: u32, vres: u32) -> i32 {
    if g_set_char_size == 0 { return -1; }
    return libffi::call5(g_set_char_size, false, face, cw as u64, ch as u64, hres as u64, vres as u64) as i32;
}

fn FT_Select_Size(face: u64, idx: i32) -> i32 {
    if g_select_size == 0 { return -1; }
    return libffi::call2(g_select_size, false, face, idx as u64) as i32;
}

fn FT_Get_Char_Index(face: u64, cp: u64) -> u32 {
    if g_get_char_index == 0 { return 0; }
    return libffi::call2(g_get_char_index, false, face, cp) as u32;
}

fn FT_Load_Glyph(face: u64, gid: u32, flags: i32) -> i32 {
    if g_load_glyph == 0 { return -1; }
    return libffi::call3(g_load_glyph, false, face, gid as u64, flags as u64) as i32;
}

fn FT_Load_Char(face: u64, ch: u64, flags: i32) -> i32 {
    if g_load_char == 0 { return -1; }
    return libffi::call3(g_load_char, false, face, ch, flags as u64) as i32;
}
