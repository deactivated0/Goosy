// Goosy — Pure Goose libxkbcommon keyboard translation (replaces goosy_xkb.c)

namespace xkb;

import src.sys;

extern "xkbcommon" {
    fn xkb_context_new(flags: i32) -> u64;
    fn xkb_context_unref(ctx: u64);
    fn xkb_keymap_new_from_string(ctx: u64, s: u64, format: i32, flags: i32) -> u64;
    fn xkb_keymap_unref(map: u64);
    fn xkb_state_new(map: u64) -> u64;
    fn xkb_state_unref(state: u64);
    fn xkb_state_update_mask(state: u64, dep: u32, lat: u32, locked: u32,
                             dep_layout: u32, lat_layout: u32, locked_layout: u32) -> i32;
    fn xkb_state_key_get_one_sym(state: u64, key: u32) -> u32;
    fn xkb_state_key_get_utf8(state: u64, key: u32, buf: u8 &, size: u64) -> i32;
    fn xkb_state_mod_index_is_active(state: u64, idx: u32, kind: i32) -> i32;
    fn xkb_keymap_mod_get_index(map: u64, name: const u8 &) -> u32;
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

fn init() -> i32 {
    if g_ctx != 0 { return 0; }
    g_ctx = xkb_context_new(XKB_CONTEXT_NO_FLAGS);
    return if g_ctx != 0 { 0 } else { -1 };
}

fn set_keymap_fd(fd: i32, size: u32) -> i32 {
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
    g_mod_shift = xkb_keymap_mod_get_index(g_map, "Shift\0"[0]);
    g_mod_ctrl = xkb_keymap_mod_get_index(g_map, "Control\0"[0]);
    g_mod_alt = xkb_keymap_mod_get_index(g_map, "Alt\0"[0]);
    g_mod_super = xkb_keymap_mod_get_index(g_map, "Super\0"[0]);
    return 0;
}

fn update_mods(dep: u32, lat: u32, locked: u32, group: u32) {
    if g_state != 0 {
        let _ = xkb_state_update_mask(g_state, dep, lat, locked, 0, 0, group);
    }
}

fn current_mods() -> i32 {
    if g_state == 0 { return 0; }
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
        let n = xkb_state_key_get_utf8(g_state, kc, utf8_buf[0], utf8_buf.len as u64);
        if n > 0 && n < utf8_buf.len { out_utf8_len = n; }
    }
    return true;
}

fn close() {
    if g_state != 0 { xkb_state_unref(g_state); g_state = 0; }
    if g_map != 0 { xkb_keymap_unref(g_map); g_map = 0; }
    if g_ctx != 0 { xkb_context_unref(g_ctx); g_ctx = 0; }
}
