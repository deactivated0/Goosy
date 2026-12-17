// Goosy — Pure Goose libxkbcommon keyboard translation (replaces goosy_xkb.c)

namespace xkb;

import src.sys;

// xkbcommon is loaded on the first keymap event, after the Wayland socket is up.
import src.libffi;

extern "libc.so.6" {
    fn dlopen(file: u64, flags: i32) -> u64;
    fn dlsym(h: u64, sym: u64) -> u64;
    fn free(p: u64);
    fn calloc(n: u64, sz: u64) -> u64;
}

var g_xh: u64 = 0;
var g_context_new: u64 = 0;
var g_context_unref: u64 = 0;
var g_keymap_new: u64 = 0;
var g_keymap_unref: u64 = 0;
var g_state_new: u64 = 0;
var g_state_unref: u64 = 0;
var g_update_mask: u64 = 0;
var g_get_one_sym: u64 = 0;
var g_get_utf8: u64 = 0;
var g_mod_active: u64 = 0;
var g_mod_index: u64 = 0;

fn xsym(name: const u8[:]) -> u64 {
    let c = sys::cstr_alloc(name);
    let p = dlsym(g_xh, c);
    free(c);
    return p;
}
fn ensure_xkb() -> bool {
    if g_xh != 0 { return g_context_new != 0; }
    let c = sys::cstr_alloc("libxkbcommon.so.0");
    g_xh = dlopen(c, 2);
    free(c);
    if g_xh == 0 { return false; }
    g_context_new = xsym("xkb_context_new");
    g_context_unref = xsym("xkb_context_unref");
    g_keymap_new = xsym("xkb_keymap_new_from_string");
    g_keymap_unref = xsym("xkb_keymap_unref");
    g_state_new = xsym("xkb_state_new");
    g_state_unref = xsym("xkb_state_unref");
    g_update_mask = xsym("xkb_state_update_mask");
    g_get_one_sym = xsym("xkb_state_key_get_one_sym");
    g_get_utf8 = xsym("xkb_state_key_get_utf8");
    g_mod_active = xsym("xkb_state_mod_index_is_active");
    g_mod_index = xsym("xkb_keymap_mod_get_index");
    return g_context_new != 0;
}
fn xkb_context_new(flags: i32) -> u64 {
    if !ensure_xkb() { return 0; }
    return libffi::call1(g_context_new, false, flags as u64);
}
fn xkb_context_unref(ctx: u64) { if g_context_unref != 0 { let _ = libffi::call1(g_context_unref, true, ctx); } }
fn xkb_keymap_new_from_string(ctx: u64, str: u64, format: i32, flags: i32) -> u64 {
    if g_keymap_new == 0 { return 0; }
    return libffi::call4(g_keymap_new, false, ctx, str, format as u64, flags as u64);
}
fn xkb_keymap_unref(map: u64) { if g_keymap_unref != 0 { let _ = libffi::call1(g_keymap_unref, true, map); } }
fn xkb_state_new(map: u64) -> u64 {
    if g_state_new == 0 { return 0; }
    return libffi::call1(g_state_new, false, map);
}
fn xkb_state_unref(state: u64) { if g_state_unref != 0 { let _ = libffi::call1(g_state_unref, true, state); } }
fn xkb_state_update_mask(state: u64, dep: u32, lat: u32, locked: u32,
                         dep_layout: u32, lat_layout: u32, locked_layout: u32) -> i32 {
    if g_update_mask == 0 { return 0; }
    return libffi::call7(g_update_mask, false, state, dep as u64, lat as u64, locked as u64,
                         dep_layout as u64, lat_layout as u64, locked_layout as u64) as i32;
}
fn xkb_state_key_get_one_sym(state: u64, key: u32) -> u32 {
    if g_get_one_sym == 0 { return 0; }
    return libffi::call2(g_get_one_sym, false, state, key as u64) as u32;
}
fn xkb_state_key_get_utf8(state: u64, key: u32, out: u8[:], size: i32) -> i32 {
    if g_get_utf8 == 0 || size <= 0 { return 0; }
    let tmp = calloc(1, (size + 1) as u64);
    if tmp == 0 { return 0; }
    let r = libffi::call4(g_get_utf8, false, state, key as u64, tmp, size as u64) as i32;
    if r > 0 && size > 0 {
        var i: i32 = 0;
        while i < r && i < size && i < out.len { out[i] = sys::rd_u8(tmp, i as i64); i += 1; }
    }
    free(tmp);
    return r;
}

fn xkb_state_mod_index_is_active(state: u64, idx: u32, kind: i32) -> i32 {
    if g_mod_active == 0 { return 0; }
    return libffi::call3(g_mod_active, false, state, idx as u64, kind as u64) as i32;
}
fn xkb_keymap_mod_get_index(map: u64, name: const u8[:]) -> u32 {
    if g_mod_index == 0 { return XKB_MOD_INVALID; }
    let c = sys::cstr_alloc(name);
    let r = libffi::call2(g_mod_index, false, map, c) as u32;
    free(c);
    return r;
}


extern "libc.so.6" {
    fn mmap(addr: u64, len: u64, prot: i32, flags: i32, fd: i32, off: i64) -> u64;
    fn munmap(addr: u64, len: u64) -> i32;
    fn close(fd: i32) -> i32;
}

let XKB_MOD_INVALID: u32 = 0xFFFFFFFF;
let XKB_STATE_MODS_EFFECTIVE: i32 = 1;
let XKB_KEYMAP_FORMAT_TEXT_V1: i32 = 1;
let XKB_KEYMAP_COMPILE_NO_FLAGS: i32 = 0;
let XKB_CONTEXT_NO_FLAGS: i32 = 0;
let PROT_READ: i32 = 1;
let MAP_PRIVATE: i32 = 2;

var g_ctx: u64 = 0;
var g_map: u64 = 0;
var g_state: u64 = 0;
var g_mod_shift: u32 = XKB_MOD_INVALID;
var g_mod_ctrl: u32 = XKB_MOD_INVALID;
var g_mod_alt: u32 = XKB_MOD_INVALID;
var g_mod_super: u32 = XKB_MOD_INVALID;
// Modifier state can arrive before the keymap is parsed. Keep it until then.
var g_pend_valid: bool = false;
var g_pend_dep: u32 = 0;
var g_pend_lat: u32 = 0;
var g_pend_locked: u32 = 0;
var g_pend_group: u32 = 0;

fn init() -> i32 {
    if g_ctx != 0 { return 0; }
    g_ctx = xkb_context_new(XKB_CONTEXT_NO_FLAGS);
    return if g_ctx != 0 { 0 } else { -1 };
}

fn set_keymap_fd(fd: i32, size: u32) -> i32 {
    if g_ctx == 0 { let _ = init(); }
    if g_ctx == 0 || fd < 0 || size == 0 || size > 16 * 1024 * 1024 {
        if fd >= 0 { close(fd); }
        return -1;
    }
    let p = mmap(0, size as u64, PROT_READ, MAP_PRIVATE, fd, 0);
    close(fd);
    if p == 0xFFFFFFFFFFFFFFFF { return -1; }
    let keymap = xkb_keymap_new_from_string(g_ctx, p, XKB_KEYMAP_FORMAT_TEXT_V1, XKB_KEYMAP_COMPILE_NO_FLAGS);
    munmap(p, size as u64);
    if keymap == 0 { return -1; }
    let state = xkb_state_new(keymap);
    if state == 0 { xkb_keymap_unref(keymap); return -1; }
    if g_state != 0 { xkb_state_unref(g_state); }
    if g_map != 0 { xkb_keymap_unref(g_map); }
    g_map = keymap;
    g_state = state;
    g_mod_shift = xkb_keymap_mod_get_index(g_map, "Shift");
    g_mod_ctrl = xkb_keymap_mod_get_index(g_map, "Control");
    g_mod_alt = xkb_keymap_mod_get_index(g_map, "Alt");
    g_mod_super = xkb_keymap_mod_get_index(g_map, "Super");
    if g_pend_valid {
        let _ = xkb_state_update_mask(g_state, g_pend_dep, g_pend_lat, g_pend_locked, 0, 0, g_pend_group);
    }
    return 0;
}

fn update_mods(dep: u32, lat: u32, locked: u32, group: u32) {
    g_pend_valid = true;
    g_pend_dep = dep; g_pend_lat = lat; g_pend_locked = locked; g_pend_group = group;
    if g_state != 0 {
        let _ = xkb_state_update_mask(g_state, dep, lat, locked, 0, 0, group);
    }
}

fn current_mods() -> i32 {
    if g_state == 0 {
        // Before the first key parses the keymap, use standard evdev masks.
        let bits = g_pend_dep | g_pend_lat;
        var m0: i32 = 0;
        if (bits & 1) != 0 { m0 |= 1; }
        if (bits & 4) != 0 { m0 |= 2; }
        if (bits & 8) != 0 { m0 |= 4; }
        if (bits & 64) != 0 { m0 |= 8; }
        return m0;
    }
    var m: i32 = 0;
    if g_mod_shift != XKB_MOD_INVALID && xkb_state_mod_index_is_active(g_state, g_mod_shift, XKB_STATE_MODS_EFFECTIVE) > 0 { m |= 1; }
    if g_mod_ctrl != XKB_MOD_INVALID && xkb_state_mod_index_is_active(g_state, g_mod_ctrl, XKB_STATE_MODS_EFFECTIVE) > 0 { m |= 2; }
    if g_mod_alt != XKB_MOD_INVALID && xkb_state_mod_index_is_active(g_state, g_mod_alt, XKB_STATE_MODS_EFFECTIVE) > 0 { m |= 4; }
    if g_mod_super != XKB_MOD_INVALID && xkb_state_mod_index_is_active(g_state, g_mod_super, XKB_STATE_MODS_EFFECTIVE) > 0 { m |= 8; }
    return m;
}

fn translate_key(keycode: u32, pressed: bool, out_keysym: u32&, out_mods: i32&,
                 utf8_buf: u8[:], out_utf8_len: i32&) -> bool {
    if g_state == 0 || !pressed { return false; }
    let kc = keycode + 8;
    let sym = xkb_state_key_get_one_sym(g_state, kc);
    out_keysym = sym;
    out_mods = current_mods();
    out_utf8_len = 0;
    if utf8_buf.len > 0 {
        let n = xkb_state_key_get_utf8(g_state, kc, utf8_buf, utf8_buf.len as i32);
        if n > 0 && n < utf8_buf.len { out_utf8_len = n; }
    }
    return true;
}

fn close() {
    if g_state != 0 { xkb_state_unref(g_state); g_state = 0; }
    if g_map != 0 { xkb_keymap_unref(g_map); g_map = 0; }
    if g_ctx != 0 { xkb_context_unref(g_ctx); g_ctx = 0; }
}
