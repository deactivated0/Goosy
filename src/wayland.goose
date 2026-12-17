// Goosy — Pure Goose Wayland client: xdg-shell, wl_shm, input, clipboard,
// primary selection, fractional scale, viewporter, cursor themes.
// Replaces native/goosy_wayland.c and all generated protocol C.

namespace wl;

import src.sys;
import src.posix;
import src.xkb;
import src.wlproto;
import src.libffi;

extern "wayland-client" {
    fn wl_display_connect(name: u64) -> u64;
    fn wl_display_disconnect(d: u64);
    fn wl_display_get_fd(d: u64) -> i32;
    fn wl_display_dispatch_pending(d: u64) -> i32;
    fn wl_display_prepare_read(d: u64) -> i32;
    fn wl_display_cancel_read(d: u64);
    fn wl_display_read_events(d: u64) -> i32;
    fn wl_display_flush(d: u64) -> i32;
    fn wl_display_roundtrip(d: u64) -> i32;
    fn wl_proxy_add_listener(proxy: u64, listener: u64, data: u64) -> i32;
    fn wl_proxy_get_version(proxy: u64) -> u32;
    fn wl_proxy_destroy(proxy: u64);
    fn wl_proxy_marshal_array_flags(proxy: u64, opcode: u32, iface: u64, version: u32,
                                    flags: u32, args: const u64 &) -> u64;
    fn wl_proxy_marshal_array_flags_p(proxy: u64, opcode: u32, iface: u64, version: u32,
                                      flags: u32, args: u64) -> u64 = "wl_proxy_marshal_array_flags";
}


extern "libc.so.6" {
    fn malloc(n: u64) -> u64;
    fn calloc(n: u64, sz: u64) -> u64;
    fn free(p: u64);
    fn memcpy_c(dst: u64, src: u64, n: u64) -> u64 = "memcpy";
    fn memmove_c(dst: u64, src: u64, n: u64) -> u64 = "memmove";
    fn memset_c(dst: u64, c: i32, n: u64) -> u64 = "memset";
    fn read_c(fd: i32, buf: u64, n: u64) -> i64 = "read";
    fn write_c(fd: i32, buf: u64, n: u64) -> i64 = "write";
    fn close(fd: i32) -> i32;
    fn fcntl(fd: i32, cmd: i32, arg: i32) -> i32;
    fn pipe2(fds: u64, flags: i32) -> i32;
    fn memfd_create(name: u64, flags: u32) -> i32;
    fn ftruncate(fd: i32, len: i64) -> i32;
    fn mmap(addr: u64, len: u64, prot: i32, flags: i32, fd: i32, off: i64) -> u64;
    fn munmap(addr: u64, len: u64) -> i32;
    fn getenv(name: u64) -> u64;
    fn __errno_location() -> u64;
    fn dlopen(file: u64, flags: i32) -> u64;
    fn dlsym(h: u64, sym: u64) -> u64;
}

// ---- constants ----
let EV_NONE: i32 = 0;
let EV_CLOSE: i32 = 1;
let EV_CONFIGURE: i32 = 2;
let EV_FRAME_DONE: i32 = 3;
let EV_KEY: i32 = 4;
let EV_POINTER_MOTION: i32 = 5;
let EV_POINTER_BUTTON: i32 = 6;
let EV_POINTER_AXIS: i32 = 7;
let EV_FOCUS: i32 = 8;
let EV_CLIPBOARD_DATA: i32 = 9;
let EV_PRIMARY_DATA: i32 = 10;
let EV_TOUCH_DOWN: i32 = 11;
let EV_TOUCH_UP: i32 = 12;
let EV_TOUCH_MOTION: i32 = 13;
let EV_RAW_KEY: i32 = 100;
let EV_RAW_MODS: i32 = 101;

let MIME_UTF8_CHARSET: u32 = 1;
let MIME_UTF8_STRING: u32 = 2;
let MIME_TEXT_PLAIN: u32 = 4;
let MIME_URI_LIST: u32 = 8;
let CLIP_MAX: i64 = 256 * 1024;
let MAX_DIM: i32 = 8192;
let EVQ_CAP: i32 = 256;
let EVQ_STRIDE: i64 = 48;
let MAX_OFFERS: i32 = 16;
let MAX_CLIP_OUT: i32 = 4;

let WL_MARSHAL_FLAG_DESTROY: u32 = 1;
let WL_SHM_FORMAT_XRGB8888: u32 = 1;
let WL_KEYBOARD_KEYMAP_FORMAT_XKB_V1: u32 = 1;
let WL_KEYBOARD_KEY_STATE_PRESSED: u32 = 1;
let WL_POINTER_BUTTON_STATE_PRESSED: u32 = 1;
let WL_POINTER_AXIS_VERTICAL_SCROLL: u32 = 0;
let WL_SEAT_CAPABILITY_POINTER: u32 = 1;
let WL_SEAT_CAPABILITY_KEYBOARD: u32 = 2;
let WL_SEAT_CAPABILITY_TOUCH: u32 = 4;
let XDG_TOPLEVEL_STATE_MAXIMIZED: u32 = 1;
let XDG_TOPLEVEL_STATE_FULLSCREEN: u32 = 2;
let XDG_TOPLEVEL_STATE_ACTIVATED: u32 = 4;
let ZXDG_MODE_CLIENT_SIDE: u32 = 1;
let ZXDG_MODE_SERVER_SIDE: u32 = 2;
let O_NONBLOCK: i32 = 0x800;
let O_CLOEXEC: i32 = 0x80000;
let F_GETFL: i32 = 3;
let F_SETFL: i32 = 4;
let EPOLLIN: u32 = 1;
let EPOLLOUT: u32 = 4;
let EPOLLRDHUP: u32 = 0x2000;
let EPOLLHUP: u32 = 16;
let MFD_CLOEXEC: u32 = 1;
let PROT_READ: i32 = 1;
let PROT_WRITE: i32 = 2;
let MAP_SHARED: i32 = 1;
let CLIP_STALL_IDLE_NS: i64 = 350000000;
let CLIP_STALL_EMPTY_NS: i64 = 1500000000;
let CLIP_OUT_TIMEOUT_NS: i64 = 3000000000;

// ---- state layout (foreign memory) ----
let S_DISPLAY: i64 = 0;
let S_REGISTRY: i64 = 8;
let S_COMPOSITOR: i64 = 16;
let S_SHM: i64 = 24;
let S_WM_BASE: i64 = 32;
let S_SEAT: i64 = 40;
let S_KEYBOARD: i64 = 48;
let S_POINTER: i64 = 56;
let S_TOUCH: i64 = 64;
let S_DDM: i64 = 72;
let S_DATA_DEV: i64 = 80;
let S_CLIP_SRC: i64 = 88;
let S_CLIP_OFFER: i64 = 96;
let S_SURFACE: i64 = 104;
let S_XDG_SURF: i64 = 112;
let S_TOPLEVEL: i64 = 120;
let S_FRAME_CB: i64 = 128;
let S_DECO_MGR: i64 = 136;
let S_TOPLEVEL_DECO: i64 = 144;
let S_PRIM_MGR: i64 = 152;
let S_PRIM_DEV: i64 = 160;
let S_PRIM_SRC: i64 = 168;
let S_PRIM_OFFER: i64 = 176;
let S_FRACT_MGR: i64 = 184;
let S_FRACT_SCALE: i64 = 192;
let S_VIEWPORTER: i64 = 200;
let S_VIEWPORT: i64 = 208;
let S_CURSOR_THEME: i64 = 216;
let S_CURSOR_SURFACE: i64 = 224;
let S_CLIP_COPY: i64 = 232;
let S_CLIP_COPY_LEN: i64 = 240;
let S_CLIP_PASTE: i64 = 248;
let S_CLIP_PASTE_LEN: i64 = 256;
let S_PRIM_COPY: i64 = 264;
let S_PRIM_COPY_LEN: i64 = 272;
let S_PRIM_PASTE: i64 = 280;
let S_PRIM_PASTE_LEN: i64 = 288;
let S_WIDTH: i64 = 296;
let S_HEIGHT: i64 = 300;
let S_SCALE: i64 = 304;
let S_DECO_PREF: i64 = 308;
let S_NEG_DECO: i64 = 312;
let S_PREF_SCALE: i64 = 316;
let S_CURSOR_SHAPE: i64 = 320;
let S_IS_MAX: i64 = 324;
let S_IS_FULL: i64 = 328;
let S_IS_ACT: i64 = 332;
let S_CONFIGURED: i64 = 336;
let S_FRAME_READY: i64 = 340;
let S_LAST_SERIAL: i64 = 344;
let S_REPEAT_RATE: i64 = 348;
let S_REPEAT_DELAY: i64 = 352;
let S_REPEAT_KEY: i64 = 356;
let S_EV_HEAD: i64 = 360;
let S_EV_TAIL: i64 = 364;
let S_EV_CUR: i64 = 368;
let S_EV_Q: i64 = 416;
let S_PENDING_KEYMAP_FD: i64 = 12704;
let S_PENDING_KEYMAP_SIZE: i64 = 12708;
let S_PENDING_KEYMAP_FLAG: i64 = 12712;
let S_PENDING_CAPS: i64 = 12716;
let S_PENDING_ACK: i64 = 12720;
let S_PENDING_PING: i64 = 12724;
let S_PENDING_FRAME_CB: i64 = 12728;
let S_PENDING_MODS: i64 = 12736;
let S_AXIS_ACCUM: i64 = 12752;
let S_OFFERS: i64 = 12760;
let S_OFFER_EVICT: i64 = 13016;
let S_CLIP_OUT: i64 = 13024;
let S_CLIP_IN: i64 = 13216;
let S_PRIM_IN: i64 = 13288;
let S_BUF0: i64 = 13360;
let S_BUF1: i64 = 13408;
let S_LISTENERS: i64 = 13456;
let S_GLOBALS: i64 = 13968;
let S_GLOBAL_COUNT: i64 = 16528;
let S_PENDING_DESTROY: i64 = 16536;
let S_PENDING_DESTROY2: i64 = 16544;
let S_PENDING_DESTROY3: i64 = 16552;
let S_PENDING_DESTROY4: i64 = 16560;
let S_STATE_SIZE: u64 = 32768;

// listener table offsets
let L_REG_GLOBAL: i64 = 0;
let L_REG_REMOVE: i64 = 8;
let L_WM_PING: i64 = 16;
let L_XDG_SURF_CONF: i64 = 24;
let L_TOP_CONF: i64 = 32;
let L_TOP_CLOSE: i64 = 40;
let L_TOP_BOUNDS: i64 = 48;
let L_TOP_CAPS: i64 = 56;
let L_SEAT_CAPS: i64 = 64;
let L_SEAT_NAME: i64 = 72;
let L_KB_KEYMAP: i64 = 80;
let L_KB_ENTER: i64 = 88;
let L_KB_LEAVE: i64 = 96;
let L_KB_KEY: i64 = 104;
let L_KB_MODS: i64 = 112;
let L_KB_REPEAT: i64 = 120;
let L_PTR_ENTER: i64 = 128;
let L_PTR_LEAVE: i64 = 136;
let L_PTR_MOTION: i64 = 144;
let L_PTR_BUTTON: i64 = 152;
let L_PTR_AXIS: i64 = 160;
let L_PTR_FRAME: i64 = 168;
let L_PTR_AXIS_SRC: i64 = 176;
let L_PTR_AXIS_STOP: i64 = 184;
let L_PTR_AXIS_DISC: i64 = 192;
let L_PTR_AXIS_V120: i64 = 200;
let L_PTR_AXIS_DIR: i64 = 208;
let L_PTR_WARP: i64 = 216;
let L_TOUCH_DOWN: i64 = 224;
let L_TOUCH_UP: i64 = 232;
let L_TOUCH_MOTION: i64 = 240;
let L_TOUCH_FRAME: i64 = 248;
let L_TOUCH_CANCEL: i64 = 256;
let L_TOUCH_SHAPE: i64 = 264;
let L_TOUCH_ORIENT: i64 = 272;
let L_DOFFER_OFFER: i64 = 280;
let L_DOFFER_SRC_ACT: i64 = 288;
let L_DOFFER_ACT: i64 = 296;
let L_DSRC_TARGET: i64 = 304;
let L_DSRC_SEND: i64 = 312;
let L_DSRC_CANCEL: i64 = 320;
let L_DSRC_DND_DROP: i64 = 328;
let L_DSRC_DND_FIN: i64 = 336;
let L_DSRC_ACTION: i64 = 344;
let L_DDEV_OFFER: i64 = 352;
let L_DDEV_ENTER: i64 = 360;
let L_DDEV_LEAVE: i64 = 368;
let L_DDEV_MOTION: i64 = 376;
let L_DDEV_DROP: i64 = 384;
let L_DDEV_SELECTION: i64 = 392;
let L_BUF_RELEASE: i64 = 400;
let L_CB_DONE: i64 = 408;
let L_DECO_CONF: i64 = 416;
let L_POFFER_OFFER: i64 = 424;
let L_PSRC_SEND: i64 = 432;
let L_PSRC_CANCEL: i64 = 440;
let L_PDEV_OFFER: i64 = 448;
let L_PDEV_SELECTION: i64 = 456;
let L_FRACT_SCALE: i64 = 464;

var g_st: u64 = 0;

fn errno() -> i32 { return sys::rd_i32(__errno_location(), 0); }
fn iface(name: const u8[:]) -> u64 { return wlproto::find(name); }

fn ensure_state() -> u64 {
    if g_st != 0 { return g_st; }
    let st = calloc(1, S_STATE_SIZE);
    if st == 0 { return 0; }
    g_st = st;
    sys::wr_i32(st, S_WIDTH, 800);
    sys::wr_i32(st, S_HEIGHT, 600);
    sys::wr_i32(st, S_SCALE, 1);
    sys::wr_i32(st, S_DECO_PREF, 2);
    sys::wr_u32(st, S_PREF_SCALE, 120);
    sys::wr_i32(st, S_CURSOR_SHAPE, -1);
    sys::wr_i32(st, S_IS_ACT, 1);
    sys::wr_i32(st, S_FRAME_READY, 1);
    sys::wr_i32(st, S_REPEAT_RATE, 25);
    sys::wr_i32(st, S_REPEAT_DELAY, 400);
    // listener table
    let lt = st + (S_LISTENERS as u64);
    sys::wr_u64(lt, L_REG_GLOBAL, sys::sym_addr("goosy_cb_registry_global"));
    sys::wr_u64(lt, L_REG_REMOVE, sys::sym_addr("goosy_cb_registry_remove"));
    sys::wr_u64(lt, L_WM_PING, sys::sym_addr("goosy_cb_wm_ping"));
    sys::wr_u64(lt, L_XDG_SURF_CONF, sys::sym_addr("goosy_cb_xdg_surface_configure"));
    sys::wr_u64(lt, L_TOP_CONF, sys::sym_addr("goosy_cb_xdg_toplevel_configure"));
    sys::wr_u64(lt, L_TOP_CLOSE, sys::sym_addr("goosy_cb_xdg_toplevel_close"));
    sys::wr_u64(lt, L_TOP_BOUNDS, sys::sym_addr("goosy_cb_noop4"));
    sys::wr_u64(lt, L_TOP_CAPS, sys::sym_addr("goosy_cb_noop4"));
    sys::wr_u64(lt, L_SEAT_CAPS, sys::sym_addr("goosy_cb_seat_capabilities"));
    sys::wr_u64(lt, L_SEAT_NAME, sys::sym_addr("goosy_cb_noop3"));
    sys::wr_u64(lt, L_KB_KEYMAP, sys::sym_addr("goosy_cb_kb_keymap"));
    sys::wr_u64(lt, L_KB_ENTER, sys::sym_addr("goosy_cb_kb_enter"));
    sys::wr_u64(lt, L_KB_LEAVE, sys::sym_addr("goosy_cb_kb_leave"));
    sys::wr_u64(lt, L_KB_KEY, sys::sym_addr("goosy_cb_kb_key"));
    sys::wr_u64(lt, L_KB_MODS, sys::sym_addr("goosy_cb_kb_modifiers"));
    sys::wr_u64(lt, L_KB_REPEAT, sys::sym_addr("goosy_cb_kb_repeat_info"));
    sys::wr_u64(lt, L_PTR_ENTER, sys::sym_addr("goosy_cb_ptr_enter"));
    sys::wr_u64(lt, L_PTR_LEAVE, sys::sym_addr("goosy_cb_ptr_leave"));
    sys::wr_u64(lt, L_PTR_MOTION, sys::sym_addr("goosy_cb_ptr_motion"));
    sys::wr_u64(lt, L_PTR_BUTTON, sys::sym_addr("goosy_cb_ptr_button"));
    sys::wr_u64(lt, L_PTR_AXIS, sys::sym_addr("goosy_cb_ptr_axis"));
    sys::wr_u64(lt, L_PTR_FRAME, sys::sym_addr("goosy_cb_noop2"));
    sys::wr_u64(lt, L_PTR_AXIS_SRC, sys::sym_addr("goosy_cb_noop3"));
    sys::wr_u64(lt, L_PTR_AXIS_STOP, sys::sym_addr("goosy_cb_noop4"));
    sys::wr_u64(lt, L_PTR_AXIS_DISC, sys::sym_addr("goosy_cb_noop4"));
    sys::wr_u64(lt, L_PTR_AXIS_V120, sys::sym_addr("goosy_cb_noop4"));
    sys::wr_u64(lt, L_PTR_AXIS_DIR, sys::sym_addr("goosy_cb_noop4"));
    sys::wr_u64(lt, L_PTR_WARP, sys::sym_addr("goosy_cb_noop4"));
    sys::wr_u64(lt, L_TOUCH_DOWN, sys::sym_addr("goosy_cb_touch_down"));
    sys::wr_u64(lt, L_TOUCH_UP, sys::sym_addr("goosy_cb_touch_up"));
    sys::wr_u64(lt, L_TOUCH_MOTION, sys::sym_addr("goosy_cb_touch_motion"));
    sys::wr_u64(lt, L_TOUCH_FRAME, sys::sym_addr("goosy_cb_noop2"));
    sys::wr_u64(lt, L_TOUCH_CANCEL, sys::sym_addr("goosy_cb_noop2"));
    sys::wr_u64(lt, L_TOUCH_SHAPE, sys::sym_addr("goosy_cb_noop5"));
    sys::wr_u64(lt, L_TOUCH_ORIENT, sys::sym_addr("goosy_cb_noop5"));
    sys::wr_u64(lt, L_DOFFER_OFFER, sys::sym_addr("goosy_cb_data_offer_mime"));
    sys::wr_u64(lt, L_DOFFER_SRC_ACT, sys::sym_addr("goosy_cb_noop3"));
    sys::wr_u64(lt, L_DOFFER_ACT, sys::sym_addr("goosy_cb_noop3"));
    sys::wr_u64(lt, L_DSRC_TARGET, sys::sym_addr("goosy_cb_noop3"));
    sys::wr_u64(lt, L_DSRC_SEND, sys::sym_addr("goosy_cb_data_source_send"));
    sys::wr_u64(lt, L_DSRC_CANCEL, sys::sym_addr("goosy_cb_data_source_cancelled"));
    sys::wr_u64(lt, L_DSRC_DND_DROP, sys::sym_addr("goosy_cb_noop2"));
    sys::wr_u64(lt, L_DSRC_DND_FIN, sys::sym_addr("goosy_cb_noop2"));
    sys::wr_u64(lt, L_DSRC_ACTION, sys::sym_addr("goosy_cb_noop3"));
    sys::wr_u64(lt, L_DDEV_OFFER, sys::sym_addr("goosy_cb_data_device_offer"));
    sys::wr_u64(lt, L_DDEV_ENTER, sys::sym_addr("goosy_cb_noop7"));
    sys::wr_u64(lt, L_DDEV_LEAVE, sys::sym_addr("goosy_cb_noop2"));
    sys::wr_u64(lt, L_DDEV_MOTION, sys::sym_addr("goosy_cb_noop5"));
    sys::wr_u64(lt, L_DDEV_DROP, sys::sym_addr("goosy_cb_noop2"));
    sys::wr_u64(lt, L_DDEV_SELECTION, sys::sym_addr("goosy_cb_data_device_selection"));
    sys::wr_u64(lt, L_BUF_RELEASE, sys::sym_addr("goosy_cb_buffer_release"));
    sys::wr_u64(lt, L_CB_DONE, sys::sym_addr("goosy_cb_frame_done"));
    sys::wr_u64(lt, L_DECO_CONF, sys::sym_addr("goosy_cb_deco_configure"));
    sys::wr_u64(lt, L_POFFER_OFFER, sys::sym_addr("goosy_cb_prim_offer_mime"));
    sys::wr_u64(lt, L_PSRC_SEND, sys::sym_addr("goosy_cb_prim_source_send"));
    sys::wr_u64(lt, L_PSRC_CANCEL, sys::sym_addr("goosy_cb_prim_source_cancelled"));
    sys::wr_u64(lt, L_PDEV_OFFER, sys::sym_addr("goosy_cb_prim_device_offer"));
    sys::wr_u64(lt, L_PDEV_SELECTION, sys::sym_addr("goosy_cb_prim_device_selection"));
    sys::wr_u64(lt, L_FRACT_SCALE, sys::sym_addr("goosy_cb_fract_scale"));
    return st;
}

// ---- request helpers ----
fn marshal_p(proxy: u64, opcode: u32, iface_p: u64, version: u32, flags: u32) -> u64 {
    return wl_proxy_marshal_array_flags_p(proxy, opcode, iface_p, version, flags, 0);
}
fn marshal_a(proxy: u64, opcode: u32, iface_p: u64, version: u32, flags: u32, args: const u64 &) -> u64 {
    return wl_proxy_marshal_array_flags(proxy, opcode, iface_p, version, flags, args);
}
fn req0(proxy: u64, opcode: u32, iface_p: u64, flags: u32) -> u64 {
    var ar: u64[1] = [0];
    return marshal_a(proxy, opcode, iface_p, wl_proxy_get_version(proxy), flags, ar[0]);
}
fn req1(proxy: u64, opcode: u32, iface_p: u64, flags: u32, a: u64) -> u64 {
    var ar: u64[1] = [a];
    return marshal_a(proxy, opcode, iface_p, wl_proxy_get_version(proxy), flags, ar[0]);
}
fn req2(proxy: u64, opcode: u32, iface_p: u64, flags: u32, a: u64, b: u64) -> u64 {
    var ar: u64[2] = [a, b];
    return marshal_a(proxy, opcode, iface_p, wl_proxy_get_version(proxy), flags, ar[0]);
}
fn req3(proxy: u64, opcode: u32, iface_p: u64, flags: u32, a: u64, b: u64, c: u64) -> u64 {
    var ar: u64[3] = [a, b, c];
    return marshal_a(proxy, opcode, iface_p, wl_proxy_get_version(proxy), flags, ar[0]);
}
fn req4(proxy: u64, opcode: u32, iface_p: u64, flags: u32, a: u64, b: u64, c: u64, d: u64) -> u64 {
    var ar: u64[4] = [a, b, c, d];
    return marshal_a(proxy, opcode, iface_p, wl_proxy_get_version(proxy), flags, ar[0]);
}
fn req6(proxy: u64, opcode: u32, iface_p: u64, flags: u32, a: u64, b: u64, c: u64, d: u64, e: u64, f: u64) -> u64 {
    var ar: u64[6] = [a, b, c, d, e, f];
    return marshal_a(proxy, opcode, iface_p, wl_proxy_get_version(proxy), flags, ar[0]);
}
fn destroy_req(proxy: u64, opcode: u32) {
    if proxy != 0 { let _ = marshal_p(proxy, opcode, 0, wl_proxy_get_version(proxy), WL_MARSHAL_FLAG_DESTROY); }
}
fn add_listener(proxy: u64, st: u64, off: i64, data: u64) {
    if proxy != 0 { let _ = wl_proxy_add_listener(proxy, st + (S_LISTENERS as u64) + (off as u64), data); }
}

// ---- event queue helpers (safe to call from C callbacks) ----
fn ev_push(st: u64, typ: i32, a: i32, b: i32, c: i32) {
    let tail = sys::rd_u32(st, S_EV_TAIL) as i32;
    let next = (tail + 1) % EVQ_CAP;
    let head = sys::rd_u32(st, S_EV_HEAD) as i32;
    if next == head { sys::wr_u32(st, S_EV_HEAD, ((head + 1) % EVQ_CAP) as u32); }
    let e = st + (S_EV_Q as u64) + ((tail as i64) * EVQ_STRIDE) as u64;
    sys::wr_i32(e, 0, typ);
    sys::wr_i32(e, 4, a);
    sys::wr_i32(e, 8, b);
    sys::wr_i32(e, 12, c);
    sys::wr_i32(e, 32, 0);
    sys::wr_u32(st, S_EV_TAIL, next as u32);
}
fn ev_push_mods(st: u64, dep: u32, lat: u32, locked: u32, group: u32) {
    let tail = sys::rd_u32(st, S_EV_TAIL) as i32;
    let next = (tail + 1) % EVQ_CAP;
    let head = sys::rd_u32(st, S_EV_HEAD) as i32;
    if next == head { sys::wr_u32(st, S_EV_HEAD, ((head + 1) % EVQ_CAP) as u32); }
    let e = st + (S_EV_Q as u64) + ((tail as i64) * EVQ_STRIDE) as u64;
    sys::wr_i32(e, 0, EV_RAW_MODS);
    sys::wr_i32(e, 4, dep as i32);
    sys::wr_i32(e, 8, lat as i32);
    sys::wr_i32(e, 12, locked as i32);
    sys::wr_i32(e, 32, group as i32);
    sys::wr_u32(st, S_EV_TAIL, next as u32);
}
fn ev_push_key(st: u64, sym: u32, mods: i32, utf8: const u8[:], ulen: i32) {
    let tail = sys::rd_u32(st, S_EV_TAIL) as i32;
    let next = (tail + 1) % EVQ_CAP;
    let head = sys::rd_u32(st, S_EV_HEAD) as i32;
    if next == head { sys::wr_u32(st, S_EV_HEAD, ((head + 1) % EVQ_CAP) as u32); }
    let e = st + (S_EV_Q as u64) + ((tail as i64) * EVQ_STRIDE) as u64;
    sys::wr_i32(e, 0, EV_KEY);
    sys::wr_i32(e, 4, sym as i32);
    sys::wr_i32(e, 8, mods);
    sys::wr_i32(e, 12, ulen);
    var i: i64 = 0;
    while i < ulen && i < 16 { sys::wr_u8(e, 16 + i, utf8[i]); i += 1; }
    sys::wr_i32(e, 32, ulen);
    sys::wr_u32(st, S_EV_TAIL, next as u32);
}
fn cb_copy_cstr(dst: u64, src: u64, max: i64) {
    var i: i64 = 0;
    while i < max {
        let c = sys::rd_u8(src, i);
        sys::wr_u8(dst, i, c);
        if c == 0 { return; }
        i += 1;
    }
    sys::wr_u8(dst, max - 1, 0);
}
fn cstr_eq_lit(p: u64, lit: const u8[:]) -> bool {
    var i: i64 = 0;
    while i < lit.len {
        if sys::rd_u8(p, i) != lit[i] { return false; }
        i += 1;
    }
    return sys::rd_u8(p, i) == 0;
}
fn mime_bit_c(p: u64) -> u32 {
    if p == 0 { return 0; }
    if cstr_eq_lit(p, "text/plain;charset=utf-8") { return MIME_UTF8_CHARSET; }
    if cstr_eq_lit(p, "UTF8_STRING") { return MIME_UTF8_STRING; }
    if cstr_eq_lit(p, "text/plain") { return MIME_TEXT_PLAIN; }
    if cstr_eq_lit(p, "text/uri-list") { return MIME_URI_LIST; }
    return 0;
}
fn offer_find(st: u64, offer: u64) -> i64 {
    var i: i64 = 0;
    while i < MAX_OFFERS {
        if sys::rd_u64(st, S_OFFERS + i * 16) == offer { return i; }
        i += 1;
    }
    return -1;
}
fn offer_track(st: u64, offer: u64) {
    if offer == 0 { return; }
    if offer_find(st, offer) >= 0 { return; }
    var i: i64 = 0;
    while i < MAX_OFFERS {
        if sys::rd_u64(st, S_OFFERS + i * 16) == 0 {
            sys::wr_u64(st, S_OFFERS + i * 16, offer);
            sys::wr_u32(st, S_OFFERS + i * 16 + 8, 0);
            return;
        }
        i += 1;
    }
    let ev = sys::rd_u32(st, S_OFFER_EVICT) as i64;
    sys::wr_u64(st, S_OFFERS + ev * 16, offer);
    sys::wr_u32(st, S_OFFERS + ev * 16 + 8, 0);
    sys::wr_u32(st, S_OFFER_EVICT, ((ev + 1) % MAX_OFFERS) as u32);
}
fn offer_add_mime(st: u64, offer: u64, mime: u64) {
    let bit = mime_bit_c(mime);
    if bit == 0 { return; }
    let i = offer_find(st, offer);
    if i >= 0 {
        let off = S_OFFERS + i * 16 + 8;
        sys::wr_u32(st, off, sys::rd_u32(st, off) | bit);
    }
}
fn offer_mask(st: u64, offer: u64) -> u32 {
    let i = offer_find(st, offer);
    return if i >= 0 { sys::rd_u32(st, S_OFFERS + i * 16 + 8) } else { 0 };
}
fn offer_clear(st: u64, offer: u64) {
    let i = offer_find(st, offer);
    if i >= 0 {
        sys::wr_u64(st, S_OFFERS + i * 16, 0);
        sys::wr_u32(st, S_OFFERS + i * 16 + 8, 0);
    }
}
fn cb_send_bytes(st: u64, fd: i32, src: u64, len: i64) {
    if fd < 0 { return; }
    let fl = fcntl(fd, F_GETFL, 0);
    if fl >= 0 { let _ = fcntl(fd, F_SETFL, fl | O_NONBLOCK); }
    var off: i64 = 0;
    while off < len {
        let n = write_c(fd, src + (off as u64), (len - off) as u64);
        if n > 0 { off += n; continue; }
        if n < 0 && errno() == 4 { continue; }
        if n < 0 && errno() == 11 {
            var slot: i64 = -1;
            var i: i64 = 0;
            while i < MAX_CLIP_OUT {
                if sys::rd_i32(st, S_CLIP_OUT + i * 48 + 40) == 0 { slot = i; break; }
                i += 1;
            }
            if slot >= 0 {
                let rem = len - off;
                let copy = malloc(rem as u64);
                if copy != 0 {
                    memcpy_c(copy, src + (off as u64), rem as u64);
                    let o = S_CLIP_OUT + slot * 48;
                    sys::wr_i32(st, o, fd);
                    sys::wr_u64(st, o + 8, copy);
                    sys::wr_u64(st, o + 16, 0);
                    sys::wr_u64(st, o + 24, rem as u64);
                    sys::wr_u64(st, o + 32, posix::time_monotonic_ns() as u64);
                    sys::wr_i32(st, o + 40, 1);
                    let _ = posix::poll_watch_fd(fd, EPOLLOUT);
                    return;
                }
            }
        }
        break;
    }
    close(fd);
}

// ---- Wayland callbacks (exported C symbols) ----
export fn goosy_cb_noop2(a: u64, b: u64) {}
export fn goosy_cb_noop3(a: u64, b: u64, c: u64) {}
export fn goosy_cb_noop4(a: u64, b: u64, c: u64, d: u64) {}
export fn goosy_cb_noop5(a: u64, b: u64, c: u64, d: u64, e: u64) {}
export fn goosy_cb_noop7(a: u64, b: u64, c: u64, d: u64, e: u64, f: u64, g: u64) {}

export fn goosy_cb_registry_global(data: u64, reg: u64, name: u32, iface_p: u64, version: u32) {
    let cnt = sys::rd_u32(data, S_GLOBAL_COUNT) as i64;
    if cnt >= 32 { return; }
    let base = data + (S_GLOBALS as u64) + (cnt * 80) as u64;
    sys::wr_u32(base, 0, name);
    sys::wr_u32(base, 4, version);
    cb_copy_cstr(base + 8, iface_p, 64);
    sys::wr_u32(data, S_GLOBAL_COUNT, (cnt + 1) as u32);
}
export fn goosy_cb_registry_remove(data: u64, reg: u64, name: u32) {}

export fn goosy_cb_wm_ping(data: u64, wm: u64, serial: u32) {
    sys::wr_u32(data, S_PENDING_PING, serial);
}
export fn goosy_cb_xdg_surface_configure(data: u64, surf: u64, serial: u32) {
    sys::wr_u32(data, S_PENDING_ACK, serial);
    ev_push(data, EV_CONFIGURE, sys::rd_i32(data, S_WIDTH), sys::rd_i32(data, S_HEIGHT), sys::rd_i32(data, S_SCALE));
}
export fn goosy_cb_xdg_toplevel_configure(data: u64, top: u64, w: i32, h: i32, states: u64) {
    if w > 0 && w <= MAX_DIM { sys::wr_i32(data, S_WIDTH, w); }
    if h > 0 && h <= MAX_DIM { sys::wr_i32(data, S_HEIGHT, h); }
    sys::wr_i32(data, S_IS_MAX, 0);
    sys::wr_i32(data, S_IS_FULL, 0);
    sys::wr_i32(data, S_IS_ACT, 0);
    if states != 0 {
        let p = sys::rd_u64(states, 16);
        let sz = sys::rd_u64(states, 0);
        var i: i64 = 0;
        while i + 4 <= sz as i64 {
            let v = sys::rd_u32(p, i);
            if v == XDG_TOPLEVEL_STATE_MAXIMIZED { sys::wr_i32(data, S_IS_MAX, 1); }
            if v == XDG_TOPLEVEL_STATE_FULLSCREEN { sys::wr_i32(data, S_IS_FULL, 1); }
            if v == XDG_TOPLEVEL_STATE_ACTIVATED { sys::wr_i32(data, S_IS_ACT, 1); }
            i += 4;
        }
    }
}
export fn goosy_cb_xdg_toplevel_close(data: u64, top: u64) {
    ev_push(data, EV_CLOSE, 0, 0, 0);
}
export fn goosy_cb_seat_capabilities(data: u64, seat: u64, caps: u32) {
    sys::wr_u32(data, S_PENDING_CAPS, caps);
}
export fn goosy_cb_kb_keymap(data: u64, kb: u64, format: u32, fd: i32, size: u32) {
    if format == WL_KEYBOARD_KEYMAP_FORMAT_XKB_V1 {
        if sys::rd_i32(data, S_PENDING_KEYMAP_FLAG) != 0 {
            let old = sys::rd_i32(data, S_PENDING_KEYMAP_FD);
            if old >= 0 { close(old); }
        }
        sys::wr_i32(data, S_PENDING_KEYMAP_FD, fd);
        sys::wr_u32(data, S_PENDING_KEYMAP_SIZE, size);
        sys::wr_i32(data, S_PENDING_KEYMAP_FLAG, 1);
    } else if fd >= 0 {
        close(fd);
    }
}
export fn goosy_cb_kb_enter(data: u64, kb: u64, serial: u32, surf: u64, keys: u64) {
    sys::wr_u32(data, S_LAST_SERIAL, serial);
    ev_push(data, EV_FOCUS, 1, 0, 0);
}
export fn goosy_cb_kb_leave(data: u64, kb: u64, serial: u32, surf: u64) {
    ev_push(data, EV_FOCUS, 0, 0, 0);
}
export fn goosy_cb_kb_key(data: u64, kb: u64, serial: u32, time: u32, key: u32, state: u32) {
    sys::wr_u32(data, S_LAST_SERIAL, serial);
    ev_push(data, EV_RAW_KEY, key as i32, if state == WL_KEYBOARD_KEY_STATE_PRESSED { 1 } else { 0 }, 0);
}
export fn goosy_cb_kb_modifiers(data: u64, kb: u64, serial: u32, dep: u32, lat: u32, locked: u32, group: u32) {
    ev_push_mods(data, dep, lat, locked, group);
}
export fn goosy_cb_kb_repeat_info(data: u64, kb: u64, rate: i32, delay: i32) {
    if rate > 0 { sys::wr_i32(data, S_REPEAT_RATE, rate); }
    if delay > 0 { sys::wr_i32(data, S_REPEAT_DELAY, delay); }
}
export fn goosy_cb_ptr_enter(data: u64, p: u64, serial: u32, surf: u64, sx: i32, sy: i32) {
    sys::wr_u32(data, S_LAST_SERIAL, serial);
    sys::wr_i32(data, S_CURSOR_SHAPE, -1);
    ev_push(data, EV_POINTER_MOTION, sx >> 8, sy >> 8, 0);
}
export fn goosy_cb_ptr_leave(data: u64, p: u64, serial: u32, surf: u64) {}
export fn goosy_cb_ptr_motion(data: u64, p: u64, time: u32, sx: i32, sy: i32) {
    ev_push(data, EV_POINTER_MOTION, sx >> 8, sy >> 8, 0);
}
export fn goosy_cb_ptr_button(data: u64, p: u64, serial: u32, time: u32, button: u32, state: u32) {
    sys::wr_u32(data, S_LAST_SERIAL, serial);
    ev_push(data, EV_POINTER_BUTTON, button as i32, if state == WL_POINTER_BUTTON_STATE_PRESSED { 1 } else { 0 }, 0);
}
export fn goosy_cb_ptr_axis(data: u64, p: u64, time: u32, axis: u32, value: i32) {
    if axis == WL_POINTER_AXIS_VERTICAL_SCROLL && value != 0 {
        let d = value >> 8;
        if d != 0 {
            sys::wr_i32(data, S_AXIS_ACCUM, 0);
            ev_push(data, EV_POINTER_AXIS, d, 0, 0);
        } else {
            var acc = sys::rd_i32(data, S_AXIS_ACCUM);
            if (acc > 0 && value < 0) || (acc < 0 && value > 0) { acc = 0; }
            acc += value;
            let step = acc >> 8;
            if step != 0 {
                acc -= step << 8;
                ev_push(data, EV_POINTER_AXIS, step, 0, 0);
            }
            sys::wr_i32(data, S_AXIS_ACCUM, acc);
        }
    }
}
export fn goosy_cb_touch_down(data: u64, t: u64, serial: u32, time: u32, surf: u64, id: i32, x: i32, y: i32) {
    sys::wr_u32(data, S_LAST_SERIAL, serial);
    ev_push(data, EV_TOUCH_DOWN, x >> 8, y >> 8, id);
}
export fn goosy_cb_touch_up(data: u64, t: u64, serial: u32, time: u32, id: i32) {
    sys::wr_u32(data, S_LAST_SERIAL, serial);
    ev_push(data, EV_TOUCH_UP, id, 0, 0);
}
export fn goosy_cb_touch_motion(data: u64, t: u64, time: u32, id: i32, x: i32, y: i32) {
    ev_push(data, EV_TOUCH_MOTION, x >> 8, y >> 8, id);
}
export fn goosy_cb_buffer_release(data: u64, buf: u64) {
    sys::wr_i32(data, 40, 0);
}
export fn goosy_cb_frame_done(data: u64, cb: u64, time: u32) {
    sys::wr_i32(data, S_FRAME_READY, 1);
    sys::wr_u64(data, S_PENDING_FRAME_CB, cb);
    ev_push(data, EV_FRAME_DONE, 0, 0, 0);
}
export fn goosy_cb_fract_scale(data: u64, fs: u64, scale120: u32) {
    if scale120 > 0 {
        sys::wr_u32(data, S_PREF_SCALE, scale120);
        var sc = ((scale120 + 59) / 120) as i32;
        if sc < 1 { sc = 1; }
        if sc != sys::rd_i32(data, S_SCALE) {
            sys::wr_i32(data, S_SCALE, sc);
            ev_push(data, EV_CONFIGURE, sys::rd_i32(data, S_WIDTH), sys::rd_i32(data, S_HEIGHT), sc);
        }
    }
}
export fn goosy_cb_deco_configure(data: u64, deco: u64, mode: u32) {
    sys::wr_u32(data, S_NEG_DECO, mode);
}
export fn goosy_cb_data_offer_mime(data: u64, offer: u64, mime: u64) {
    offer_add_mime(data, offer, mime);
}
export fn goosy_cb_data_device_offer(data: u64, dev: u64, offer: u64) {
    if offer != 0 {
        offer_track(data, offer);
        add_listener(offer, data, L_DOFFER_OFFER, data);
    }
}
export fn goosy_cb_data_device_selection(data: u64, dev: u64, offer: u64) {
    let old = sys::rd_u64(data, S_CLIP_OFFER);
    if old != 0 && old != offer { sys::wr_u64(data, S_PENDING_DESTROY, old); }
    sys::wr_u64(data, S_CLIP_OFFER, offer);
}
export fn goosy_cb_data_source_send(data: u64, src: u64, mime: u64, fd: i32) {
    let n = sys::rd_u64(data, S_CLIP_COPY_LEN) as i64;
    if mime != 0 && mime_bit_c(mime) != 0 && n > 0 {
        cb_send_bytes(data, fd, sys::rd_u64(data, S_CLIP_COPY), n);
    } else {
        close(fd);
    }
}
export fn goosy_cb_data_source_cancelled(data: u64, src: u64) {
    if sys::rd_u64(data, S_CLIP_SRC) == src { sys::wr_u64(data, S_CLIP_SRC, 0); }
    sys::wr_u64(data, S_PENDING_DESTROY2, src);
}
export fn goosy_cb_prim_offer_mime(data: u64, offer: u64, mime: u64) {
    offer_add_mime(data, offer, mime);
}
export fn goosy_cb_prim_device_offer(data: u64, dev: u64, offer: u64) {
    if offer != 0 {
        offer_track(data, offer);
        add_listener(offer, data, L_POFFER_OFFER, data);
    }
}
export fn goosy_cb_prim_device_selection(data: u64, dev: u64, offer: u64) {
    let old = sys::rd_u64(data, S_PRIM_OFFER);
    if old != 0 && old != offer { sys::wr_u64(data, S_PENDING_DESTROY3, old); }
    sys::wr_u64(data, S_PRIM_OFFER, offer);
}
export fn goosy_cb_prim_source_send(data: u64, src: u64, mime: u64, fd: i32) {
    let n = sys::rd_u64(data, S_PRIM_COPY_LEN) as i64;
    if mime != 0 && mime_bit_c(mime) != 0 && n > 0 {
        cb_send_bytes(data, fd, sys::rd_u64(data, S_PRIM_COPY), n);
    } else {
        close(fd);
    }
}
export fn goosy_cb_prim_source_cancelled(data: u64, src: u64) {
    if sys::rd_u64(data, S_PRIM_SRC) == src { sys::wr_u64(data, S_PRIM_SRC, 0); }
    sys::wr_u64(data, S_PENDING_DESTROY4, src);
}

// ---- service pending protocol work (main thread) ----
fn bind_globals(st: u64) {
    let cnt = sys::rd_u32(st, S_GLOBAL_COUNT) as i64;
    if cnt <= 0 { return; }
    let reg = sys::rd_u64(st, S_REGISTRY);
    var i: i64 = 0;
    while i < cnt {
        let base = st + (S_GLOBALS as u64) + (i * 80) as u64;
        let name = sys::rd_u32(base, 0);
        let ver = sys::rd_u32(base, 4) as i32;
        let nm = base + 8;
        if cstr_eq_lit(nm, "wl_compositor") {
            let ip = iface("wl_compositor");
            let v = if ver >= 4 { 4 } else { ver };
            sys::wr_u64(st, S_COMPOSITOR, bind_iface(reg, name, ip, v));
        } else if cstr_eq_lit(nm, "wl_shm") {
            sys::wr_u64(st, S_SHM, bind_iface(reg, name, iface("wl_shm"), 1));
        } else if cstr_eq_lit(nm, "xdg_wm_base") {
            let p = bind_iface(reg, name, iface("xdg_wm_base"), 1);
            sys::wr_u64(st, S_WM_BASE, p);
            add_listener(p, st, L_WM_PING, st);
        } else if cstr_eq_lit(nm, "wl_seat") {
            let v = if ver >= 5 { 5 } else { ver };
            let p = bind_iface(reg, name, iface("wl_seat"), v);
            sys::wr_u64(st, S_SEAT, p);
            add_listener(p, st, L_SEAT_CAPS, st);
        } else if cstr_eq_lit(nm, "wl_data_device_manager") {
            sys::wr_u64(st, S_DDM, bind_iface(reg, name, iface("wl_data_device_manager"), 1));
        } else if cstr_eq_lit(nm, "zxdg_decoration_manager_v1") {
            sys::wr_u64(st, S_DECO_MGR, bind_iface(reg, name, iface("zxdg_decoration_manager_v1"), 1));
        } else if cstr_eq_lit(nm, "zwp_primary_selection_device_manager_v1") {
            sys::wr_u64(st, S_PRIM_MGR, bind_iface(reg, name, iface("zwp_primary_selection_device_manager_v1"), 1));
        } else if cstr_eq_lit(nm, "wp_fractional_scale_manager_v1") {
            sys::wr_u64(st, S_FRACT_MGR, bind_iface(reg, name, iface("wp_fractional_scale_manager_v1"), 1));
        } else if cstr_eq_lit(nm, "wp_viewporter") {
            sys::wr_u64(st, S_VIEWPORTER, bind_iface(reg, name, iface("wp_viewporter"), 1));
        }
        i += 1;
    }
    sys::wr_u32(st, S_GLOBAL_COUNT, 0);
}
fn bind_iface(reg: u64, name: u32, ip: u64, version: i32) -> u64 {
    if reg == 0 || ip == 0 { return 0; }
    var ar: u64[4] = [name as u64, sys::rd_u64(ip, 0), version as u64, 0];
    return marshal_a(reg, 0, ip, version as u32, 0, ar[0]);
}
fn ensure_input(st: u64) {
    let caps = sys::rd_u32(st, S_PENDING_CAPS);
    if caps == 0 { return; }
    sys::wr_u32(st, S_PENDING_CAPS, 0);
    let seat = sys::rd_u64(st, S_SEAT);
    if seat == 0 { return; }
    if (caps & WL_SEAT_CAPABILITY_KEYBOARD) != 0 && sys::rd_u64(st, S_KEYBOARD) == 0 {
        let p = req0(seat, 1, iface("wl_keyboard"), 0);
        sys::wr_u64(st, S_KEYBOARD, p);
        add_listener(p, st, L_KB_KEYMAP, st);
    }
    if (caps & WL_SEAT_CAPABILITY_POINTER) != 0 && sys::rd_u64(st, S_POINTER) == 0 {
        let p = req0(seat, 0, iface("wl_pointer"), 0);
        sys::wr_u64(st, S_POINTER, p);
        add_listener(p, st, L_PTR_ENTER, st);
    }
    if (caps & WL_SEAT_CAPABILITY_TOUCH) != 0 && sys::rd_u64(st, S_TOUCH) == 0 {
        let p = req0(seat, 2, iface("wl_touch"), 0);
        sys::wr_u64(st, S_TOUCH, p);
        add_listener(p, st, L_TOUCH_DOWN, st);
    }
    let pm = sys::rd_u64(st, S_PRIM_MGR);
    if pm != 0 && sys::rd_u64(st, S_PRIM_DEV) == 0 {
        let p = req2(pm, 1, iface("zwp_primary_selection_device_v1"), 0, 0, seat);
        sys::wr_u64(st, S_PRIM_DEV, p);
        add_listener(p, st, L_PDEV_OFFER, st);
    }
}
// Parse the keymap only when keyboard or modifier input needs it. This keeps
// libxkbcommon, its keymap allocations, and the parser out of idle startup.
fn ensure_keymap(st: u64) {
    if sys::rd_i32(st, S_PENDING_KEYMAP_FLAG) != 0 {
        let fd = sys::rd_i32(st, S_PENDING_KEYMAP_FD);
        let size = sys::rd_u32(st, S_PENDING_KEYMAP_SIZE);
        sys::wr_i32(st, S_PENDING_KEYMAP_FLAG, 0);
        let _ = xkb::set_keymap_fd(fd, size);
    }
}
fn service() {
    let st = g_st;
    if st == 0 { return; }
    let ack = sys::rd_u32(st, S_PENDING_ACK);
    if ack != 0 {
        sys::wr_u32(st, S_PENDING_ACK, 0);
        let _ = req1(sys::rd_u64(st, S_XDG_SURF), 4, 0, 0, ack);
        let _ = wl_display_flush(sys::rd_u64(st, S_DISPLAY));
    }
    let ping = sys::rd_u32(st, S_PENDING_PING);
    if ping != 0 {
        sys::wr_u32(st, S_PENDING_PING, 0);
        let _ = req1(sys::rd_u64(st, S_WM_BASE), 3, 0, 0, ping);
        let _ = wl_display_flush(sys::rd_u64(st, S_DISPLAY));
    }
    let cb = sys::rd_u64(st, S_PENDING_FRAME_CB);
    if cb != 0 {
        sys::wr_u64(st, S_PENDING_FRAME_CB, 0);
        if sys::rd_u64(st, S_FRAME_CB) == cb { sys::wr_u64(st, S_FRAME_CB, 0); }
        wl_proxy_destroy(cb);
    }
    let d1 = sys::rd_u64(st, S_PENDING_DESTROY);
    if d1 != 0 { sys::wr_u64(st, S_PENDING_DESTROY, 0); destroy_req(d1, 2); }
    let d2 = sys::rd_u64(st, S_PENDING_DESTROY2);
    if d2 != 0 { sys::wr_u64(st, S_PENDING_DESTROY2, 0); destroy_req(d2, 1); }
    let d3 = sys::rd_u64(st, S_PENDING_DESTROY3);
    if d3 != 0 { sys::wr_u64(st, S_PENDING_DESTROY3, 0); destroy_req(d3, 1); }
    let d4 = sys::rd_u64(st, S_PENDING_DESTROY4);
    if d4 != 0 { sys::wr_u64(st, S_PENDING_DESTROY4, 0); destroy_req(d4, 1); }
    if sys::rd_u32(st, S_GLOBAL_COUNT) > 0 { bind_globals(st); }
    ensure_input(st);
}

// ---- public API ----
fn init(title: const u8[:], app_id: const u8[:], init_w: i32, init_h: i32) -> i32 {
    let st = ensure_state();
    if st == 0 { return -1; }
    if init_w > 0 && init_w <= MAX_DIM { sys::wr_i32(st, S_WIDTH, init_w); }
    if init_h > 0 && init_h <= MAX_DIM { sys::wr_i32(st, S_HEIGHT, init_h); }
    let d = wl_display_connect(0);
    if d == 0 { return -1; }
    sys::wr_u64(st, S_DISPLAY, d);
    let reg = req1(d, 1, iface("wl_registry"), 0, 0);
    sys::wr_u64(st, S_REGISTRY, reg);
    add_listener(reg, st, L_REG_GLOBAL, st);
    let _ = wl_display_roundtrip(d);
    service();
    let _ = wl_display_roundtrip(d);
    service();
    if sys::rd_u64(st, S_COMPOSITOR) == 0 || sys::rd_u64(st, S_SHM) == 0 || sys::rd_u64(st, S_WM_BASE) == 0 {
        close();
        return -1;
    }
    let ddm = sys::rd_u64(st, S_DDM);
    let seat = sys::rd_u64(st, S_SEAT);
    if ddm != 0 && seat != 0 {
        let dd = req2(ddm, 1, iface("wl_data_device"), 0, 0, seat);
        sys::wr_u64(st, S_DATA_DEV, dd);
        add_listener(dd, st, L_DDEV_OFFER, st);
    }
    let comp = sys::rd_u64(st, S_COMPOSITOR);
    let surf = req0(comp, 0, iface("wl_surface"), 0);
    sys::wr_u64(st, S_SURFACE, surf);
    let xsurf = req2(sys::rd_u64(st, S_WM_BASE), 2, iface("xdg_surface"), 0, 0, surf);
    sys::wr_u64(st, S_XDG_SURF, xsurf);
    add_listener(xsurf, st, L_XDG_SURF_CONF, st);
    let top = req1(xsurf, 1, iface("xdg_toplevel"), 0, 0);
    sys::wr_u64(st, S_TOPLEVEL, top);
    add_listener(top, st, L_TOP_CONF, st);
    set_title(title);
    let aid = if app_id.len > 0 && app_id.len < 128 { app_id } else { "goosy" };
    let ac = sys::cstr_alloc(aid);
    let _ = req1(top, 3, 0, 0, ac);
    free(ac);
    let _ = req2(top, 8, 0, 0, 240, 160);
    let dm = sys::rd_u64(st, S_DECO_MGR);
    if dm != 0 {
        let deco = req2(dm, 1, iface("zxdg_toplevel_decoration_v1"), 0, 0, top);
        sys::wr_u64(st, S_TOPLEVEL_DECO, deco);
        add_listener(deco, st, L_DECO_CONF, st);
        let mode: u64 = if sys::rd_i32(st, S_DECO_PREF) == 1 { ZXDG_MODE_SERVER_SIDE as u64 } else { ZXDG_MODE_CLIENT_SIDE as u64 };
        let _ = req1(deco, 1, 0, 0, mode);
    }
    let fm = sys::rd_u64(st, S_FRACT_MGR);
    if fm != 0 {
        let fs = req2(fm, 1, iface("wp_fractional_scale_v1"), 0, 0, surf);
        sys::wr_u64(st, S_FRACT_SCALE, fs);
        add_listener(fs, st, L_FRACT_SCALE, st);
    }
    let vp = sys::rd_u64(st, S_VIEWPORTER);
    if vp != 0 {
        let view = req2(vp, 1, iface("wp_viewport"), 0, 0, surf);
        sys::wr_u64(st, S_VIEWPORT, view);
    }
    update_opaque_region(sys::rd_i32(st, S_WIDTH), sys::rd_i32(st, S_HEIGHT));
    let _ = req0(surf, 6, 0, 0);
    let _ = wl_display_roundtrip(d);
    service();
    return 0;
}

fn fd() -> i32 {
    let st = g_st;
    if st == 0 { return -1; }
    let d = sys::rd_u64(st, S_DISPLAY);
    return if d != 0 { wl_display_get_fd(d) } else { -1 };
}
fn dispatch_pending() -> i32 {
    let st = g_st;
    if st == 0 { return -1; }
    let d = sys::rd_u64(st, S_DISPLAY);
    if d == 0 { return -1; }
    let r = wl_display_dispatch_pending(d);
    service();
    return r;
}
fn prepare_and_read() -> i32 {
    let st = g_st;
    if st == 0 { return -1; }
    let d = sys::rd_u64(st, S_DISPLAY);
    if d == 0 { return -1; }
    while wl_display_prepare_read(d) != 0 {
        if wl_display_dispatch_pending(d) < 0 { return -1; }
    }
    let f = wl_display_flush(d);
    if f < 0 && errno() != 11 {
        wl_display_cancel_read(d);
        return -1;
    }
    if wl_display_read_events(d) < 0 { return -1; }
    let r = wl_display_dispatch_pending(d);
    service();
    return r;
}
fn flush() -> i32 {
    let st = g_st;
    if st == 0 { return -1; }
    let d = sys::rd_u64(st, S_DISPLAY);
    if d == 0 { return -1; }
    let r = wl_display_flush(d);
    return if r < 0 && errno() != 11 { -1 } else { 0 };
}
fn poll_event() -> i32 {
    let st = g_st;
    if st == 0 { return EV_NONE; }
    service();
    var loops: i32 = 0;
    while loops < 4096 {
        loops += 1;
        let head = sys::rd_u32(st, S_EV_HEAD) as i32;
        let tail = sys::rd_u32(st, S_EV_TAIL) as i32;
        if head == tail { return EV_NONE; }
        let e = st + (S_EV_Q as u64) + ((head as i64) * EVQ_STRIDE) as u64;
        let typ = sys::rd_i32(e, 0);
        let a = sys::rd_i32(e, 4);
        let b = sys::rd_i32(e, 8);
        let c = sys::rd_i32(e, 12);
        let extra = sys::rd_i32(e, 32);
        sys::wr_u32(st, S_EV_HEAD, ((head + 1) % EVQ_CAP) as u32);
        if typ == EV_RAW_MODS {
            xkb::update_mods(a as u32, b as u32, c as u32, extra as u32);
            continue;
        }
        if typ == EV_RAW_KEY {
            let pressed = b == 1;
            if pressed {
                sys::wr_u32(st, S_REPEAT_KEY, a as u32);
                let rate = sys::rd_i32(st, S_REPEAT_RATE);
                var interval = if rate > 0 { 1000 / rate } else { 40 };
                if interval < 5 { interval = 5; }
                posix::poll_arm_repeat(sys::rd_i32(st, S_REPEAT_DELAY), interval);
            } else if sys::rd_u32(st, S_REPEAT_KEY) == a as u32 {
                posix::poll_disarm_repeat();
                sys::wr_u32(st, S_REPEAT_KEY, 0);
            }
            if !pressed { continue; }
            ensure_keymap(st);
            var sym: u32 = 0;
            var mods: i32 = 0;
            var ulen: i32 = 0;
            var ub: u8[16] = [0; 16];
            if xkb::translate_key(a as u32, true, sym, mods, ub[..], ulen) {
                let cur = st + (S_EV_CUR as u64);
                sys::wr_i32(cur, 0, EV_KEY);
                sys::wr_i32(cur, 4, sym as i32);
                sys::wr_i32(cur, 8, mods);
                sys::wr_i32(cur, 12, ulen);
                var k: i64 = 0;
                while k < ulen && k < 16 { sys::wr_u8(cur, 16 + k, ub[k]); k += 1; }
                sys::wr_i32(cur, 32, ulen);
                return EV_KEY;
            }
            continue;
        }
        let cur = st + (S_EV_CUR as u64);
        sys::wr_i32(cur, 0, typ);
        sys::wr_i32(cur, 4, a);
        sys::wr_i32(cur, 8, b);
        sys::wr_i32(cur, 12, c);
        sys::wr_i32(cur, 32, extra);
        if typ == EV_POINTER_MOTION || typ == EV_POINTER_BUTTON {
            sys::wr_i32(cur, 12, xkb::current_mods());
        } else if typ == EV_POINTER_AXIS {
            sys::wr_i32(cur, 8, xkb::current_mods());
        }
        return typ;
    }
    return EV_NONE;
}
fn ev_a() -> i32 { return sys::rd_i32(g_st, S_EV_CUR + 4); }
fn ev_b() -> i32 { return sys::rd_i32(g_st, S_EV_CUR + 8); }
fn ev_c() -> i32 { return sys::rd_i32(g_st, S_EV_CUR + 12); }
fn ev_utf8(out_buf: u8[:]) -> i64 {
    let st = g_st;
    if st == 0 || out_buf.len <= 0 { return 0; }
    let n = sys::rd_i32(st, S_EV_CUR + 32);
    if n <= 0 { return 0; }
    var k: i64 = 0;
    while k < n && k < out_buf.len {
        out_buf[k] = sys::rd_u8(st, S_EV_CUR + 16 + k);
        k += 1;
    }
    return k;
}
fn set_title(title: const u8[:]) {
    let st = g_st;
    if st == 0 { return; }
    let top = sys::rd_u64(st, S_TOPLEVEL);
    if top == 0 { return; }
    var n = if title.len > 255 { 255 } else { title.len };
    if title.len > n {
        while n > 0 && (title[n] & 0xC0) == 0x80 { n -= 1; }
    }
    var buf: u8[>..] = [];
    var i: i64 = 0;
    while i < n { buf.push(title[i]); i += 1; }
    let c = sys::cstr_alloc(buf[..]);
    let _ = req1(top, 2, 0, 0, c);
    free(c);
}
fn width() -> i32 { return sys::rd_i32(g_st, S_WIDTH); }
fn height() -> i32 { return sys::rd_i32(g_st, S_HEIGHT); }
fn scale() -> i32 { return sys::rd_i32(g_st, S_SCALE); }
fn frame_ready() -> bool { return sys::rd_i32(g_st, S_FRAME_READY) != 0; }
fn is_maximized() -> i32 { return sys::rd_i32(g_st, S_IS_MAX); }
fn is_fullscreen() -> i32 { return sys::rd_i32(g_st, S_IS_FULL); }
fn is_activated() -> i32 { return sys::rd_i32(g_st, S_IS_ACT); }
fn is_csd() -> i32 {
    let st = g_st;
    let pref = sys::rd_i32(st, S_DECO_PREF);
    if pref == 3 { return 0; }
    if sys::rd_i32(st, S_IS_FULL) != 0 { return 0; }
    if pref == 1 && sys::rd_u32(st, S_NEG_DECO) == ZXDG_MODE_SERVER_SIDE { return 0; }
    return 1;
}
fn set_decoration_mode(pref: i32) {
    let st = g_st;
    if st == 0 { return; }
    sys::wr_i32(st, S_DECO_PREF, pref);
    let deco = sys::rd_u64(st, S_TOPLEVEL_DECO);
    if deco != 0 {
        if pref == 1 { let _ = req1(deco, 1, 0, 0, ZXDG_MODE_SERVER_SIDE as u64); }
        else if pref == 0 || pref == 2 { let _ = req1(deco, 1, 0, 0, ZXDG_MODE_CLIENT_SIDE as u64); }
    }
}
fn toplevel_move() {
    let st = g_st;
    let top = sys::rd_u64(st, S_TOPLEVEL);
    let seat = sys::rd_u64(st, S_SEAT);
    let serial = sys::rd_u32(st, S_LAST_SERIAL);
    if top != 0 && seat != 0 && serial > 0 { let _ = req2(top, 5, 0, 0, seat, serial); }
}
fn toplevel_resize(edges: i32) {
    let st = g_st;
    let top = sys::rd_u64(st, S_TOPLEVEL);
    let seat = sys::rd_u64(st, S_SEAT);
    let serial = sys::rd_u32(st, S_LAST_SERIAL);
    if top != 0 && seat != 0 && serial > 0 && edges > 0 {
        let _ = req3(top, 6, 0, 0, seat, serial, edges as u64);
    }
}
fn toplevel_minimize() {
    let top = sys::rd_u64(g_st, S_TOPLEVEL);
    if top != 0 { let _ = req0(top, 13, 0, 0); }
}
fn toplevel_toggle_maximize() {
    let st = g_st;
    let top = sys::rd_u64(st, S_TOPLEVEL);
    if top == 0 { return; }
    if sys::rd_i32(st, S_IS_MAX) != 0 { let _ = req0(top, 10, 0, 0); }
    else { let _ = req0(top, 9, 0, 0); }
}
fn handle_timer_repeat() {
    let st = g_st;
    if st == 0 { return; }
    let key = sys::rd_u32(st, S_REPEAT_KEY);
    if key == 0 { return; }
    ensure_keymap(st);
    var sym: u32 = 0;
    var mods: i32 = 0;
    var ulen: i32 = 0;
    var ub: u8[16] = [0; 16];
    if xkb::translate_key(key, true, sym, mods, ub[..], ulen) {
        ev_push_key(st, sym, mods, ub[..], ulen);
    }
}

// ---- cursors: wl_cursor theme images with a premultiplied ARGB fallback ----
let WL_SHM_FORMAT_ARGB8888: u32 = 0;
var g_cur_lib_checked: bool = false;
var g_cur_fn_load: u64 = 0;
var g_cur_fn_destroy: u64 = 0;
var g_cur_fn_get: u64 = 0;
var g_cur_fn_buffer: u64 = 0;
var g_cur_theme: u64 = 0;
var g_cur_theme_scale: i32 = 0;
var g_cur_theme_size: i32 = 0;
var g_cur_retired_themes: u64[8] = [0; 8];
var g_cur_retired_theme_count: i64 = 0;
var g_cur_active_scale: i32 = 0;
var g_cur_px: u64 = 0;
var g_cur_total: u64 = 0;
var g_cur_size: i32 = 24;
var g_cur_slot: i64 = 2304;
var g_cur_bufs: u64[7] = [0; 7];
var g_cur_retired_px: u64[4] = [0; 4];
var g_cur_retired_total: u64[4] = [0; 4];
var g_cur_retired_bufs: u64[28] = [0; 28];
var g_cur_retired_count: i64 = 0;

fn cursor_env_int(name: const u8[:], fallback: i32) -> i32 {
    let cn = sys::cstr_alloc(name);
    let p = getenv(cn);
    free(cn);
    if p == 0 { return fallback; }
    var v: i32 = 0;
    var k: i64 = 0;
    while true {
        let ch = sys::rd_u8(p, k);
        if ch < '0' || ch > '9' { break; }
        v = v * 10 + ((ch - '0') as i32);
        if v > 4096 { return fallback; }
        k += 1;
    }
    if k == 0 { return fallback; }
    return v;
}
fn cursor_size_logical() -> i32 {
    var v = cursor_env_int("XCURSOR_SIZE", 24);
    if v < 8 || v > 128 { v = 24; }
    return v;
}

// Hotspot coordinates in wl_pointer.set_cursor are surface-local, so a
// scaled theme image hotspot (in buffer pixels) is divided by buffer_scale.
fn cursor_scaled_hotspot(hotspot_px: u32, scale: i32) -> i32 {
    let sc = if scale < 1 { 1 } else { scale };
    return (hotspot_px as i32) / sc;
}
fn cursor_buffer_scale_for(w: i32, h: i32, scale: i32) -> i32 {
    var bs = if scale < 1 { 1 } else { scale };
    while bs > 1 && (w <= 0 || h <= 0 || (w % bs) != 0 || (h % bs) != 0) { bs -= 1; }
    return bs;
}
fn cursor_builtin_hotspot(shape: i32, size_px: i32, scale: i32) -> i32, i32 {
    let sc = if scale < 1 { 1 } else { scale };
    let hx: i32 = if shape == 1 { 2 } else if shape == 2 { 8 } else if shape == 0 { 11 } else { 12 };
    let hy: i32 = if shape == 1 { 2 } else if shape == 2 { 5 } else if shape == 0 { 12 } else { 12 };
    return ((hx * size_px) / 24) / sc, ((hy * size_px) / 24) / sc;
}

fn ensure_cursor_lib() -> bool {
    if !g_cur_lib_checked {
        g_cur_lib_checked = true;
        let lib = sys::cstr_alloc("libwayland-cursor.so.0");
        let h = dlopen(lib, 2);
        free(lib);
        if h != 0 {
            let n1 = sys::cstr_alloc("wl_cursor_theme_load");
            g_cur_fn_load = dlsym(h, n1);
            free(n1);
            let n2 = sys::cstr_alloc("wl_cursor_theme_destroy");
            g_cur_fn_destroy = dlsym(h, n2);
            free(n2);
            let n3 = sys::cstr_alloc("wl_cursor_theme_get_cursor");
            g_cur_fn_get = dlsym(h, n3);
            free(n3);
            let n4 = sys::cstr_alloc("wl_cursor_image_get_buffer");
            g_cur_fn_buffer = dlsym(h, n4);
            free(n4);
        }
    }
    return g_cur_fn_load != 0 && g_cur_fn_destroy != 0 && g_cur_fn_get != 0 && g_cur_fn_buffer != 0;
}
fn retire_cursor_theme() {
    if g_cur_theme == 0 { return; }
    // Keep old theme buffers alive until close: the compositor may still read
    // the previous cursor image during a scale/theme transition.
    if g_cur_retired_theme_count < 8 {
        g_cur_retired_themes[g_cur_retired_theme_count] = g_cur_theme;
        g_cur_retired_theme_count += 1;
    } else if g_cur_fn_destroy != 0 {
        let _ = libffi::call1(g_cur_fn_destroy, true, g_cur_theme);
    }
    g_cur_theme = 0;
    g_cur_theme_scale = 0;
    g_cur_theme_size = 0;
}
fn ensure_cursor_theme(scale: i32) -> bool {
    if !ensure_cursor_lib() { return false; }
    let base = cursor_size_logical();
    var size = base * scale;
    if size < 8 { size = 8; }
    if size > 256 { size = 256; }
    if g_cur_theme != 0 && g_cur_theme_scale == scale && g_cur_theme_size == size { return true; }
    if g_cur_theme != 0 { retire_cursor_theme(); }
    let shm = sys::rd_u64(g_st, S_SHM);
    if shm == 0 { return false; }
    var namep: u64 = 0;
    let tn = sys::cstr_alloc("XCURSOR_THEME");
    let p = getenv(tn);
    free(tn);
    if p != 0 && sys::rd_u8(p, 0) != 0 { namep = p; }
    let th = libffi::call3(g_cur_fn_load, false, namep, size as u64, shm);
    if th == 0 { return false; }
    g_cur_theme = th;
    g_cur_theme_scale = scale;
    g_cur_theme_size = size;
    return true;
}
fn cursor_get_named(name: const u8[:]) -> u64 {
    if g_cur_theme == 0 || g_cur_fn_get == 0 { return 0; }
    let cn = sys::cstr_alloc(name);
    let cur = libffi::call2(g_cur_fn_get, false, g_cur_theme, cn);
    free(cn);
    return cur;
}
fn cursor_theme_lookup(shape: i32) -> u64 {
    var cur: u64 = 0;
    if shape == 0 {
        cur = cursor_get_named("text");
        if cur == 0 { cur = cursor_get_named("xterm"); }
        if cur == 0 { cur = cursor_get_named("ibeam"); }
    } else if shape == 1 {
        cur = cursor_get_named("left_ptr");
        if cur == 0 { cur = cursor_get_named("default"); }
        if cur == 0 { cur = cursor_get_named("arrow"); }
    } else if shape == 2 {
        cur = cursor_get_named("pointer");
        if cur == 0 { cur = cursor_get_named("hand2"); }
        if cur == 0 { cur = cursor_get_named("pointing_hand"); }
    } else if shape == 3 {
        cur = cursor_get_named("ns-resize");
        if cur == 0 { cur = cursor_get_named("size_ver"); }
        if cur == 0 { cur = cursor_get_named("sb_v_double_arrow"); }
    } else if shape == 4 {
        cur = cursor_get_named("ew-resize");
        if cur == 0 { cur = cursor_get_named("size_hor"); }
        if cur == 0 { cur = cursor_get_named("sb_h_double_arrow"); }
    } else if shape == 5 {
        cur = cursor_get_named("nwse-resize");
        if cur == 0 { cur = cursor_get_named("size_fdiag"); }
        if cur == 0 { cur = cursor_get_named("c14"); }
    } else {
        cur = cursor_get_named("nesw-resize");
        if cur == 0 { cur = cursor_get_named("size_bdiag"); }
        if cur == 0 { cur = cursor_get_named("c12"); }
    }
    return cur;
}
fn apply_theme_cursor(st: u64, ptr: u64, cs: u64, shape: i32, scale: i32) -> bool {
    if !ensure_cursor_theme(scale) { return false; }
    let cur = cursor_theme_lookup(shape);
    if cur == 0 { return false; }
    let count = sys::rd_u32(cur, 0);
    let images = sys::rd_u64(cur, 8);
    if count == 0 || images == 0 { return false; }
    let img = sys::rd_u64(images, 0);
    if img == 0 { return false; }
    let w = sys::rd_u32(img, 0) as i32;
    let h = sys::rd_u32(img, 4) as i32;
    if w <= 0 || h <= 0 { return false; }
    let buf = libffi::call1(g_cur_fn_buffer, false, img);
    if buf == 0 { return false; }
    let bs = cursor_buffer_scale_for(w, h, scale);
    let lw = w / bs;
    let lh = h / bs;
    if lw <= 0 || lh <= 0 { return false; }
    var hx = cursor_scaled_hotspot(sys::rd_u32(img, 8), bs);
    var hy = cursor_scaled_hotspot(sys::rd_u32(img, 12), bs);
    if hx < 0 { hx = 0; } else if hx >= lw { hx = lw - 1; }
    if hy < 0 { hy = 0; } else if hy >= lh { hy = lh - 1; }
    if wl_proxy_get_version(cs) >= 3 { let _ = req1(cs, 8, 0, 0, bs as u64); }
    let _ = req3(cs, 1, 0, 0, buf, 0, 0);
    let _ = req4(cs, 9, 0, 0, 0, 0, w as u64, h as u64);
    let _ = req0(cs, 6, 0, 0);
    let _ = req4(ptr, 0, 0, 0, sys::rd_u32(st, S_LAST_SERIAL), cs, hx as u64, hy as u64);
    return true;
}

inline fn cur_tri(ux: i32, uy: i32, ax: i32, ay: i32, bx: i32, by: i32, cx: i32, cy: i32) -> bool {
    let d1 = (ux - ax) * (by - ay) - (uy - ay) * (bx - ax);
    let d2 = (ux - bx) * (cy - by) - (uy - by) * (cx - bx);
    let d3 = (ux - cx) * (ay - cy) - (uy - cy) * (ax - cx);
    let neg = d1 < 0 || d2 < 0 || d3 < 0;
    let pos = d1 > 0 || d2 > 0 || d3 > 0;
    return !(neg && pos);
}
inline fn cur_abs(v: i32) -> i32 { return if v < 0 { 0 - v } else { v }; }

fn cursor_hit(shape: i32, u: i32, v: i32) -> bool {
    if u < 0 || u > 23 || v < 0 || v > 23 { return false; }
    if shape == 0 {
        return (u >= 11 && u <= 12 && v >= 4 && v <= 19) ||
               (u >= 7 && u <= 16 && (v == 4 || v == 5 || v == 18 || v == 19));
    } else if shape == 1 {
        return cur_tri(u, v, 2, 2, 2, 17, 12, 13) || (u >= 8 && u <= 11 && v >= 12 && v <= 22);
    } else if shape == 2 {
        let palm = u >= 7 && u <= 17 && v >= 11 && v <= 20;
        let thumb = u >= 4 && u <= 8 && v >= 11 && v <= 16;
        let fingers = v >= 5 && v <= 12 &&
            ((u >= 7 && u <= 9) || (u >= 10 && u <= 12) || (u >= 13 && u <= 15) || (u >= 16 && u <= 18));
        return palm || thumb || fingers;
    } else if shape == 3 {
        return (u >= 11 && u <= 12 && v >= 7 && v <= 17) ||
               cur_tri(u, v, 11, 2, 15, 9, 7, 9) || cur_tri(u, v, 11, 22, 7, 15, 15, 15);
    } else if shape == 4 {
        return (u >= 7 && u <= 17 && v >= 11 && v <= 12) ||
               cur_tri(u, v, 2, 12, 9, 7, 9, 17) || cur_tri(u, v, 22, 12, 15, 7, 15, 17);
    } else if shape == 5 {
        return cur_abs(u - v) <= 1 ||
               cur_tri(u, v, 2, 2, 10, 4, 4, 10) || cur_tri(u, v, 22, 22, 14, 20, 20, 14);
    }
    return cur_abs(u - (23 - v)) <= 1 ||
           cur_tri(u, v, 22, 2, 14, 4, 20, 10) || cur_tri(u, v, 2, 22, 10, 20, 4, 14);
}

fn ensure_cursor() -> bool {
    let st = g_st;
    let shm = sys::rd_u64(st, S_SHM);
    if shm == 0 { return false; }
    let sc = sys::rd_i32(st, S_SCALE);
    let scale = if sc < 1 { 1 } else { sc };
    var size = cursor_size_logical() * scale;
    if size < 16 { size = 16; }
    if size > 256 { size = 256; }
    if g_cur_px != 0 && g_cur_size == size && g_cur_bufs[0] != 0 { return true; }
    if g_cur_px != 0 {
        if g_cur_retired_count < 4 {
            let ri = g_cur_retired_count;
            g_cur_retired_px[ri] = g_cur_px;
            g_cur_retired_total[ri] = g_cur_total;
            var k: i64 = 0;
            while k < 7 {
                g_cur_retired_bufs[ri * 7 + k] = g_cur_bufs[k];
                g_cur_bufs[k] = 0;
                k += 1;
            }
            g_cur_retired_count += 1;
        } else {
            var k: i64 = 0;
            while k < 7 {
                if g_cur_bufs[k] != 0 { destroy_req(g_cur_bufs[k], 0); g_cur_bufs[k] = 0; }
                k += 1;
            }
            munmap(g_cur_px, g_cur_total);
        }
        g_cur_px = 0;
    }
    let stride = size * 4;
    let slot = (stride as i64) * (size as i64);
    let total = slot * 7;
    let fd = memfd_create(sys::cstr_alloc("goosy-cursor"), MFD_CLOEXEC);
    if fd < 0 { return false; }
    if ftruncate(fd, total) < 0 { close(fd); return false; }
    let px = mmap(0, total as u64, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if px == 0xFFFFFFFFFFFFFFFF { close(fd); return false; }
    let pool = req3(shm, 0, iface("wl_shm_pool"), 0, 0, fd as u64, total as u64);
    close(fd);
    if pool == 0 { munmap(px, total as u64); return false; }
    var i: i64 = 0;
    while i < 7 {
        let wb = req6(pool, 0, iface("wl_buffer"), 0, 0, (i * slot) as u64,
                      size as u64, size as u64, stride as u64, WL_SHM_FORMAT_ARGB8888 as u64);
        if wb == 0 { destroy_req(pool, 1); munmap(px, total as u64); return false; }
        g_cur_bufs[i] = wb;
        i += 1;
    }
    destroy_req(pool, 1);
    g_cur_px = px;
    g_cur_size = size;
    g_cur_slot = slot;
    g_cur_total = total as u64;
    // Render every fallback image once before any buffer is attached, so a
    // shape change never writes pixels the compositor may still be sampling.
    var s: i32 = 0;
    while s < 7 {
        draw_cursor(s, g_cur_px + (s as i64 * slot) as u64, size, slot);
        s += 1;
    }
    return true;
}

fn draw_cursor(shape: i32, px: u64, size: i32, slot: i64) {
    var y: i32 = 0;
    while y < size {
        let v = (y * 24) / size;
        var x: i32 = 0;
        while x < size {
            let u = (x * 24) / size;
            var col: u32 = 0;
            if cursor_hit(shape, u, v) {
                col = 0xFFFFFFFF;
            } else if cursor_hit(shape, u - 1, v) || cursor_hit(shape, u + 1, v) ||
                      cursor_hit(shape, u, v - 1) || cursor_hit(shape, u, v + 1) {
                col = 0xFF000000;
            }
            sys::wr_u32(px, (y as i64) * (size as i64) * 4 + (x as i64) * 4, col);
            x += 1;
        }
        y += 1;
    }
}

fn apply_builtin_cursor(st: u64, ptr: u64, cs: u64, idx: i32, scale: i32) -> bool {
    if !ensure_cursor() { return false; }
    let size = g_cur_size;
    let buf = g_cur_bufs[idx];
    if buf == 0 { return false; }
    if wl_proxy_get_version(cs) >= 3 { let _ = req1(cs, 8, 0, 0, scale as u64); }
    let _ = req3(cs, 1, 0, 0, buf, 0, 0);
    let _ = req4(cs, 9, 0, 0, 0, 0, size as u64, size as u64);
    let _ = req0(cs, 6, 0, 0);
    let hx, hy = cursor_builtin_hotspot(idx, size, scale);
    let _ = req4(ptr, 0, 0, 0, sys::rd_u32(st, S_LAST_SERIAL), cs, hx as u64, hy as u64);
    return true;
}

fn set_cursor_shape(shape: i32) {
    let st = g_st;
    if st == 0 { return; }
    let ptr = sys::rd_u64(st, S_POINTER);
    if ptr == 0 { return; }
    let sc0 = sys::rd_i32(st, S_SCALE);
    let scale = if sc0 < 1 { 1 } else { sc0 };
    var idx = shape;
    if idx < 0 || idx > 6 { idx = 1; }
    if g_cur_active_scale != scale {
        // DPI/output scale changed: rebuild cursor resources and force reapply
        // even if the logical shape is unchanged.
        g_cur_active_scale = scale;
        sys::wr_i32(st, S_CURSOR_SHAPE, -1);
    }
    if sys::rd_i32(st, S_CURSOR_SHAPE) == idx && sys::rd_u64(st, S_CURSOR_SURFACE) != 0 { return; }
    var cs = sys::rd_u64(st, S_CURSOR_SURFACE);
    if cs == 0 {
        let comp = sys::rd_u64(st, S_COMPOSITOR);
        if comp == 0 { return; }
        cs = req0(comp, 0, iface("wl_surface"), 0);
        sys::wr_u64(st, S_CURSOR_SURFACE, cs);
    }
    if cs == 0 { return; }
    var applied = false;
    if ensure_cursor_theme(scale) && apply_theme_cursor(st, ptr, cs, idx, scale) {
        applied = true;
    } else {
        applied = apply_builtin_cursor(st, ptr, cs, idx, scale);
    }
    if applied { sys::wr_i32(st, S_CURSOR_SHAPE, idx); }
}

// ---- shm buffers ----
fn destroy_shm_buffer(st: u64, off: i64) {
    let b = st + (off as u64);
    let wb = sys::rd_u64(b, 0);
    if wb != 0 { destroy_req(wb, 0); sys::wr_u64(b, 0, 0); }
    let px = sys::rd_u64(b, 8);
    let sz = sys::rd_u64(b, 32);
    if px != 0 && sz > 0 { munmap(px, sz); sys::wr_u64(b, 8, 0); }
    sys::wr_i32(b, 16, 0);
    sys::wr_i32(b, 20, 0);
    sys::wr_i32(b, 24, 0);
    sys::wr_u64(b, 32, 0);
    sys::wr_i32(b, 40, 0);
}
fn create_shm_buffer(st: u64, off: i64, w: i32, h: i32) -> i32 {
    // memfd pages are zero-filled on demand: XRGB8888 zero is opaque black,
    // the default background, so untouched pages need neither memset nor RSS.
    let shm = sys::rd_u64(st, S_SHM);
    if shm == 0 || w <= 0 || h <= 0 || w > MAX_DIM || h > MAX_DIM { return -1; }
    let stride = w * 4;
    let size = (stride as i64) * (h as i64);
    let fd = memfd_create(sys::cstr_alloc("goosy-shm"), MFD_CLOEXEC);
    if fd < 0 { return -1; }
    if ftruncate(fd, size) < 0 { close(fd); return -1; }
    let px = mmap(0, size as u64, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if px == 0xFFFFFFFFFFFFFFFF { close(fd); return -1; }
    let pool = req3(shm, 0, iface("wl_shm_pool"), 0, 0, fd as u64, size as u64);
    close(fd);
    if pool == 0 { munmap(px, size as u64); return -1; }
    let wb = req6(pool, 0, iface("wl_buffer"), 0, 0, 0, w as u64, h as u64, stride as u64, WL_SHM_FORMAT_XRGB8888 as u64);
    destroy_req(pool, 1);
    if wb == 0 { munmap(px, size as u64); return -1; }
    let b = st + (off as u64);
    sys::wr_u64(b, 0, wb);
    sys::wr_u64(b, 8, px);
    sys::wr_i32(b, 16, w);
    sys::wr_i32(b, 20, h);
    sys::wr_i32(b, 24, stride);
    sys::wr_u64(b, 32, size as u64);
    sys::wr_i32(b, 40, 0);
    add_listener(wb, st, L_BUF_RELEASE, b);
    return 0;
}
fn acquire_buffer() -> u64 {
    let st = g_st;
    if st == 0 { return 0; }
    let pw = sys::rd_i32(st, S_WIDTH) * sys::rd_i32(st, S_SCALE);
    let ph = sys::rd_i32(st, S_HEIGHT) * sys::rd_i32(st, S_SCALE);
    if pw <= 0 || ph <= 0 || pw > MAX_DIM || ph > MAX_DIM { return 0; }
    let b = st + (S_BUF0 as u64);
    if sys::rd_i32(b, 40) != 0 { return 0; }
    if sys::rd_i32(b, 16) != pw || sys::rd_i32(b, 20) != ph {
        destroy_shm_buffer(st, S_BUF0);
        if create_shm_buffer(st, S_BUF0, pw, ph) != 0 { return 0; }
    }
    return b;
}
fn commit_damage(buf: u64, x: i32, y: i32, w: i32, h: i32, request_frame: bool) {
    let st = g_st;
    if st == 0 || buf == 0 { return; }
    let surf = sys::rd_u64(st, S_SURFACE);
    let wb = sys::rd_u64(buf, 0);
    if surf == 0 || wb == 0 { return; }
    let vp = sys::rd_u64(st, S_VIEWPORT);
    if vp != 0 {
        let _ = req1(surf, 8, 0, 0, 1);
        let _ = req2(vp, 2, 0, 0, sys::rd_i32(st, S_WIDTH) as u64, sys::rd_i32(st, S_HEIGHT) as u64);
    } else {
        let _ = req1(surf, 8, 0, 0, sys::rd_i32(st, S_SCALE) as u64);
    }
    let _ = req3(surf, 1, 0, 0, wb, 0, 0);
    if w > 0 && h > 0 { let _ = req4(surf, 9, 0, 0, x as u64, y as u64, w as u64, h as u64); }
    else { let _ = req4(surf, 9, 0, 0, 0, 0, sys::rd_i32(buf, 16) as u64, sys::rd_i32(buf, 20) as u64); }
    if request_frame && sys::rd_u64(st, S_FRAME_CB) == 0 {
        let cb = req1(surf, 3, iface("wl_callback"), 0, 0);
        sys::wr_u64(st, S_FRAME_CB, cb);
        add_listener(cb, st, L_CB_DONE, st);
        sys::wr_i32(st, S_FRAME_READY, 0);
    }
    sys::wr_i32(buf, 40, 1);
    let _ = req0(surf, 6, 0, 0);
    let _ = wl_display_flush(sys::rd_u64(st, S_DISPLAY));
}
fn request_frame_callback() {
    let st = g_st;
    let surf = sys::rd_u64(st, S_SURFACE);
    if surf == 0 || sys::rd_u64(st, S_FRAME_CB) != 0 { return; }
    let cb = req1(surf, 3, iface("wl_callback"), 0, 0);
    sys::wr_u64(st, S_FRAME_CB, cb);
    add_listener(cb, st, L_CB_DONE, st);
    sys::wr_i32(st, S_FRAME_READY, 0);
    let _ = req0(surf, 6, 0, 0);
    let _ = wl_display_flush(sys::rd_u64(st, S_DISPLAY));
}
fn update_opaque_region(w: i32, h: i32) {
    let st = g_st;
    let comp = sys::rd_u64(st, S_COMPOSITOR);
    let surf = sys::rd_u64(st, S_SURFACE);
    if comp == 0 || surf == 0 || w <= 0 || h <= 0 { return; }
    let region = req0(comp, 1, iface("wl_region"), 0);
    if region == 0 { return; }
    let _ = req4(region, 1, 0, 0, 0, 0, w as u64, h as u64);
    let _ = req1(surf, 4, 0, 0, region);
    destroy_req(region, 0);
}
fn display_ptr() -> u64 { return sys::rd_u64(g_st, S_DISPLAY); }
fn surface_ptr() -> u64 { return sys::rd_u64(g_st, S_SURFACE); }

// ---- clipboard ----
fn ensure_buf(st: u64, off: i64) -> u64 {
    var p = sys::rd_u64(st, off);
    if p == 0 {
        p = calloc(1, CLIP_MAX as u64);
        sys::wr_u64(st, off, p);
    }
    return p;
}
fn clipboard_set(text: const u8[:]) -> i32 {
    let st = g_st;
    if st == 0 || text.len <= 0 { return -1; }
    let ddm = sys::rd_u64(st, S_DDM);
    let dd = sys::rd_u64(st, S_DATA_DEV);
    if ddm == 0 || dd == 0 { return -1; }
    let n = if text.len > CLIP_MAX { CLIP_MAX } else { text.len };
    let buf = ensure_buf(st, S_CLIP_COPY);
    if buf == 0 { return -1; }
    if n > 0 { sys::memcpy(buf, text[0], n as u64); }
    sys::wr_u64(st, S_CLIP_COPY_LEN, n as u64);
    let old = sys::rd_u64(st, S_CLIP_SRC);
    if old != 0 { destroy_req(old, 1); sys::wr_u64(st, S_CLIP_SRC, 0); }
    let src = req0(ddm, 0, iface("wl_data_source"), 0);
    if src == 0 { return -1; }
    sys::wr_u64(st, S_CLIP_SRC, src);
    add_listener(src, st, L_DSRC_TARGET, st);
    let m1 = sys::cstr_alloc("text/plain;charset=utf-8");
    let m2 = sys::cstr_alloc("text/plain");
    let m3 = sys::cstr_alloc("UTF8_STRING");
    let _ = req1(src, 0, 0, 0, m1);
    let _ = req1(src, 0, 0, 0, m2);
    let _ = req1(src, 0, 0, 0, m3);
    free(m1); free(m2); free(m3);
    let _ = req2(dd, 1, 0, 0, src, sys::rd_u32(st, S_LAST_SERIAL) as u64);
    let _ = wl_display_flush(sys::rd_u64(st, S_DISPLAY));
    return 0;
}
fn pick_mime(st: u64, offer: u64) -> u64 {
    let mask = offer_mask(st, offer);
    if (mask & MIME_UTF8_CHARSET) != 0 { return sys::cstr_alloc("text/plain;charset=utf-8"); }
    if (mask & MIME_UTF8_STRING) != 0 { return sys::cstr_alloc("UTF8_STRING"); }
    if (mask & MIME_TEXT_PLAIN) != 0 { return sys::cstr_alloc("text/plain"); }
    if (mask & MIME_URI_LIST) != 0 { return sys::cstr_alloc("text/uri-list"); }
    if mask != 0 { return 0; }
    return sys::cstr_alloc("text/plain;charset=utf-8");
}
fn start_in_xfer(st: u64, xoff: i64, fd: i32, ev_type: i32, buf_off: i64, len_off: i64) {
    let x = st + (xoff as u64);
    let oldfd = sys::rd_i32(x, 0);
    if oldfd >= 0 && sys::rd_i32(x, 64) != 0 {
        posix::poll_unwatch_fd(oldfd);
        close(oldfd);
    }
    let fl = fcntl(fd, F_GETFL, 0);
    if fl >= 0 && (fl & O_NONBLOCK) == 0 { let _ = fcntl(fd, F_SETFL, fl | O_NONBLOCK); }
    let buf = ensure_buf(st, buf_off);
    sys::wr_i32(x, 0, fd);
    sys::wr_u64(x, 8, buf);
    sys::wr_u64(x, 16, st + (len_off as u64));
    sys::wr_u64(x, 24, 0);
    sys::wr_u64(x, 32, CLIP_MAX as u64);
    sys::wr_i32(x, 40, ev_type);
    let now = posix::time_monotonic_ns();
    sys::wr_u64(x, 48, now as u64);
    sys::wr_u64(x, 56, now as u64);
    sys::wr_i32(x, 64, 1);
    let _ = posix::poll_watch_fd(fd, EPOLLIN | EPOLLRDHUP | EPOLLHUP);
    drain_in_xfer(st, xoff);
}
fn finish_in_xfer(st: u64, xoff: i64, emit: bool) {
    let x = st + (xoff as u64);
    if sys::rd_i32(x, 64) == 0 { return; }
    let fd = sys::rd_i32(x, 0);
    if fd >= 0 {
        posix::poll_unwatch_fd(fd);
        close(fd);
        sys::wr_i32(x, 0, -1);
    }
    sys::wr_i32(x, 64, 0);
    let wl = sys::rd_u64(x, 24) as i64;
    if emit && wl > 0 {
        let lp = sys::rd_u64(x, 16);
        sys::wr_u64(lp, 0, wl as u64);
        ev_push(st, sys::rd_i32(x, 40), wl as i32, 0, 0);
    }
    sys::wr_u64(x, 24, 0);
}
fn drain_in_xfer(st: u64, xoff: i64) {
    let x = st + (xoff as u64);
    if sys::rd_i32(x, 64) == 0 { return; }
    let fd = sys::rd_i32(x, 0);
    if fd < 0 { return; }
    let buf = sys::rd_u64(x, 8);
    let cap = sys::rd_u64(x, 32) as i64;
    while true {
        let wl = sys::rd_u64(x, 24) as i64;
        if wl >= cap { finish_in_xfer(st, xoff, true); return; }
        let n = read_c(fd, buf + (wl as u64), (cap - wl) as u64);
        if n > 0 {
            sys::wr_u64(x, 24, (wl + n) as u64);
            sys::wr_u64(x, 56, posix::time_monotonic_ns() as u64);
            continue;
        }
        if n == 0 { finish_in_xfer(st, xoff, true); return; }
        if errno() == 4 { continue; }
        if errno() == 11 { return; }
        finish_in_xfer(st, xoff, wl > 0);
        return;
    }
}
fn clipboard_request() -> i32 {
    let st = g_st;
    if st == 0 { return -1; }
    let offer = sys::rd_u64(st, S_CLIP_OFFER);
    if offer == 0 { return -1; }
    let mime = pick_mime(st, offer);
    if mime == 0 { return -1; }
    let fds = calloc(2, 4);
    if fds == 0 { return -1; }
    if pipe2(fds, O_CLOEXEC | O_NONBLOCK) != 0 { free(fds); return -1; }
    let rfd = sys::rd_i32(fds, 0);
    let wfd = sys::rd_i32(fds, 4);
    let _ = req2(offer, 1, 0, 0, mime, wfd as u64);
    free(mime);
    close(wfd);
    let _ = wl_display_flush(sys::rd_u64(st, S_DISPLAY));
    start_in_xfer(st, S_CLIP_IN, rfd, EV_CLIPBOARD_DATA, S_CLIP_PASTE, S_CLIP_PASTE_LEN);
    free(fds);
    return sys::rd_u64(st, S_CLIP_PASTE_LEN) as i32;
}
fn read_clip(st: u64, buf_off: i64, len_off: i64, out_buf: u8[:]) -> i64 {
    let total = sys::rd_u64(st, len_off) as i64;
    if out_buf.len <= 0 || total <= 0 { return 0; }
    let buf = sys::rd_u64(st, buf_off);
    if buf == 0 { return 0; }
    let n = if total < out_buf.len { total } else { out_buf.len };
    if n > 0 { sys::memmove_out(out_buf[0], buf, n as u64); }
    if n < total {
        memmove_c(buf, buf + (n as u64), (total - n) as u64);
        sys::wr_u64(st, len_off, (total - n) as u64);
    } else {
        sys::wr_u64(st, len_off, 0);
    }
    return n;
}
fn clipboard_read(out_buf: u8[:]) -> i64 { return read_clip(g_st, S_CLIP_PASTE, S_CLIP_PASTE_LEN, out_buf); }
fn primary_set(text: const u8[:]) -> i32 {
    let st = g_st;
    if st == 0 || text.len <= 0 { return -1; }
    let n = if text.len > CLIP_MAX { CLIP_MAX } else { text.len };
    let buf = ensure_buf(st, S_PRIM_COPY);
    if buf == 0 { return -1; }
    if n > 0 { sys::memcpy(buf, text[0], n as u64); }
    sys::wr_u64(st, S_PRIM_COPY_LEN, n as u64);
    let pm = sys::rd_u64(st, S_PRIM_MGR);
    let pd = sys::rd_u64(st, S_PRIM_DEV);
    if pm != 0 && pd != 0 {
        let old = sys::rd_u64(st, S_PRIM_SRC);
        if old != 0 { destroy_req(old, 1); sys::wr_u64(st, S_PRIM_SRC, 0); }
        let src = req0(pm, 0, iface("zwp_primary_selection_source_v1"), 0);
        if src != 0 {
            sys::wr_u64(st, S_PRIM_SRC, src);
            add_listener(src, st, L_PSRC_SEND, st);
            let m1 = sys::cstr_alloc("text/plain;charset=utf-8");
            let m2 = sys::cstr_alloc("text/plain");
            let m3 = sys::cstr_alloc("UTF8_STRING");
            let _ = req1(src, 0, 0, 0, m1);
            let _ = req1(src, 0, 0, 0, m2);
            let _ = req1(src, 0, 0, 0, m3);
            free(m1); free(m2); free(m3);
            let _ = req2(pd, 0, 0, 0, src, sys::rd_u32(st, S_LAST_SERIAL) as u64);
        }
    }
    let _ = wl_display_flush(sys::rd_u64(st, S_DISPLAY));
    return 0;
}
fn primary_request() -> i32 {
    let st = g_st;
    if st == 0 { return -1; }
    let offer = sys::rd_u64(st, S_PRIM_OFFER);
    if offer != 0 {
        let mime = pick_mime(st, offer);
        if mime == 0 { return -1; }
        let fds = calloc(2, 4);
        if fds == 0 { return -1; }
        if pipe2(fds, O_CLOEXEC | O_NONBLOCK) != 0 { free(fds); return -1; }
        let rfd = sys::rd_i32(fds, 0);
        let wfd = sys::rd_i32(fds, 4);
        let _ = req2(offer, 0, 0, 0, mime, wfd as u64);
        free(mime);
        close(wfd);
        let _ = wl_display_flush(sys::rd_u64(st, S_DISPLAY));
        start_in_xfer(st, S_PRIM_IN, rfd, EV_PRIMARY_DATA, S_PRIM_PASTE, S_PRIM_PASTE_LEN);
        free(fds);
        return sys::rd_u64(st, S_PRIM_PASTE_LEN) as i32;
    }
    let cl = sys::rd_u64(st, S_PRIM_COPY_LEN) as i64;
    if cl > 0 {
        let src = sys::rd_u64(st, S_PRIM_COPY);
        let dst = ensure_buf(st, S_PRIM_PASTE);
        if dst != 0 {
            memcpy_c(dst, src, cl as u64);
            sys::wr_u64(st, S_PRIM_PASTE_LEN, cl as u64);
            ev_push(st, EV_PRIMARY_DATA, cl as i32, 0, 0);
            return cl as i32;
        }
    }
    return 0;
}
fn primary_read(out_buf: u8[:]) -> i64 { return read_clip(g_st, S_PRIM_PASTE, S_PRIM_PASTE_LEN, out_buf); }
fn pump_out(st: u64, o: i64) {
    let x = st + (o as u64);
    if sys::rd_i32(x, 40) == 0 { return; }
    let fd = sys::rd_i32(x, 0);
    let buf = sys::rd_u64(x, 8);
    var off = sys::rd_u64(x, 16) as i64;
    let len = sys::rd_u64(x, 24) as i64;
    while off < len {
        let n = write_c(fd, buf + (off as u64), (len - off) as u64);
        if n > 0 {
            off += n;
            sys::wr_u64(x, 16, off as u64);
            sys::wr_u64(x, 32, posix::time_monotonic_ns() as u64);
            continue;
        }
        if n < 0 && errno() == 4 { continue; }
        if n < 0 && errno() == 11 { return; }
        finish_out(st, o);
        return;
    }
    finish_out(st, o);
}
fn finish_out(st: u64, o: i64) {
    let x = st + (o as u64);
    if sys::rd_i32(x, 40) == 0 { return; }
    let fd = sys::rd_i32(x, 0);
    if fd >= 0 {
        posix::poll_unwatch_fd(fd);
        close(fd);
    }
    let buf = sys::rd_u64(x, 8);
    if buf != 0 { free(buf); }
    sys::wr_i32(x, 0, -1);
    sys::wr_u64(x, 8, 0);
    sys::wr_u64(x, 16, 0);
    sys::wr_u64(x, 24, 0);
    sys::wr_i32(x, 40, 0);
}
fn service_in(st: u64, xoff: i64, now: i64) {
    let x = st + (xoff as u64);
    if sys::rd_i32(x, 64) == 0 { return; }
    drain_in_xfer(st, xoff);
    if sys::rd_i32(x, 64) == 0 { return; }
    let wl = sys::rd_u64(x, 24) as i64;
    let last = sys::rd_u64(x, 56) as i64;
    let start = sys::rd_u64(x, 48) as i64;
    if wl > 0 && now - last >= CLIP_STALL_IDLE_NS { finish_in_xfer(st, xoff, true); }
    else if wl == 0 && now - start >= CLIP_STALL_EMPTY_NS { finish_in_xfer(st, xoff, false); }
}
fn clipboard_service() {
    let st = g_st;
    if st == 0 { return; }
    let now = posix::time_monotonic_ns();
    service_in(st, S_CLIP_IN, now);
    service_in(st, S_PRIM_IN, now);
    var i: i64 = 0;
    while i < MAX_CLIP_OUT {
        let o = S_CLIP_OUT + i * 48;
        if sys::rd_i32(st, o + 40) != 0 {
            pump_out(st, o);
            if sys::rd_i32(st, o + 40) != 0 {
                let last = sys::rd_u64(st, o + 32) as i64;
                if now - last >= CLIP_OUT_TIMEOUT_NS { finish_out(st, o); }
            }
        }
        i += 1;
    }
}
fn in_remaining(x: u64, now: i64) -> i32 {
    if sys::rd_i32(x, 64) == 0 { return -1; }
    let wl = sys::rd_u64(x, 24) as i64;
    let rem = if wl > 0 { sys::rd_u64(x, 56) as i64 + CLIP_STALL_IDLE_NS - now }
              else { sys::rd_u64(x, 48) as i64 + CLIP_STALL_EMPTY_NS - now };
    if rem <= 0 { return 1; }
    let ms = ((rem + 999999) / 1000000) as i32;
    return if ms < 1 { 1 } else { ms };
}
fn clipboard_next_timeout_ms() -> i32 {
    let st = g_st;
    if st == 0 { return -1; }
    let now = posix::time_monotonic_ns();
    var best = in_remaining(st + (S_CLIP_IN as u64), now);
    let pm = in_remaining(st + (S_PRIM_IN as u64), now);
    if pm > 0 && (best < 0 || pm < best) { best = pm; }
    var i: i64 = 0;
    while i < MAX_CLIP_OUT {
        let o = S_CLIP_OUT + i * 48;
        if sys::rd_i32(st, o + 40) != 0 {
            let rem = sys::rd_u64(st, o + 32) as i64 + CLIP_OUT_TIMEOUT_NS - now;
            let om = if rem <= 0 { 1 } else { ((rem + 999999) / 1000000) as i32 };
            if best < 0 || om < best { best = om; }
        }
        i += 1;
    }
    return best;
}

fn close() {
    let st = g_st;
    if st == 0 { return; }
    if sys::rd_i32(st, S_PENDING_KEYMAP_FLAG) != 0 {
        let pfd = sys::rd_i32(st, S_PENDING_KEYMAP_FD);
        if pfd >= 0 { close(pfd); }
        sys::wr_i32(st, S_PENDING_KEYMAP_FLAG, 0);
    }
    finish_in_xfer(st, S_CLIP_IN, false);
    finish_in_xfer(st, S_PRIM_IN, false);
    var i: i64 = 0;
    while i < MAX_CLIP_OUT { finish_out(st, S_CLIP_OUT + i * 48); i += 1; }
    let cs = sys::rd_u64(st, S_CURSOR_SURFACE);
    if cs != 0 { destroy_req(cs, 0); sys::wr_u64(st, S_CURSOR_SURFACE, 0); }
    if g_cur_px != 0 {
        var ci: i64 = 0;
        while ci < 7 {
            if g_cur_bufs[ci] != 0 { destroy_req(g_cur_bufs[ci], 0); g_cur_bufs[ci] = 0; }
            ci += 1;
        }
        munmap(g_cur_px, g_cur_total);
        g_cur_px = 0;
    }
    var rri: i64 = 0;
    while rri < g_cur_retired_count {
        var rk: i64 = 0;
        while rk < 7 {
            let rb = g_cur_retired_bufs[rri * 7 + rk];
            if rb != 0 { destroy_req(rb, 0); g_cur_retired_bufs[rri * 7 + rk] = 0; }
            rk += 1;
        }
        if g_cur_retired_px[rri] != 0 {
            munmap(g_cur_retired_px[rri], g_cur_retired_total[rri]);
            g_cur_retired_px[rri] = 0;
        }
        rri += 1;
    }
    g_cur_retired_count = 0;
    if g_cur_fn_destroy != 0 {
        if g_cur_theme != 0 {
            let _ = libffi::call1(g_cur_fn_destroy, true, g_cur_theme);
            g_cur_theme = 0;
        }
        var tri: i64 = 0;
        while tri < g_cur_retired_theme_count {
            if g_cur_retired_themes[tri] != 0 {
                let _ = libffi::call1(g_cur_fn_destroy, true, g_cur_retired_themes[tri]);
                g_cur_retired_themes[tri] = 0;
            }
            tri += 1;
        }
    }
    g_cur_retired_theme_count = 0;
    g_cur_theme_scale = 0;
    g_cur_theme_size = 0;
    g_cur_active_scale = 0;
    destroy_shm_buffer(st, S_BUF0);
    let fs = sys::rd_u64(st, S_FRACT_SCALE);
    if fs != 0 { destroy_req(fs, 0); }
    let vp = sys::rd_u64(st, S_VIEWPORT);
    if vp != 0 { destroy_req(vp, 0); }
    let fm = sys::rd_u64(st, S_FRACT_MGR);
    if fm != 0 { destroy_req(fm, 0); }
    let vpm = sys::rd_u64(st, S_VIEWPORTER);
    if vpm != 0 { destroy_req(vpm, 0); }
    let ps = sys::rd_u64(st, S_PRIM_SRC);
    if ps != 0 { destroy_req(ps, 1); }
    let po = sys::rd_u64(st, S_PRIM_OFFER);
    if po != 0 { destroy_req(po, 1); }
    let pd = sys::rd_u64(st, S_PRIM_DEV);
    if pd != 0 { destroy_req(pd, 1); }
    let pm = sys::rd_u64(st, S_PRIM_MGR);
    if pm != 0 { destroy_req(pm, 2); }
    let td = sys::rd_u64(st, S_TOPLEVEL_DECO);
    if td != 0 { destroy_req(td, 0); }
    let dm = sys::rd_u64(st, S_DECO_MGR);
    if dm != 0 { destroy_req(dm, 0); }
    let fcb = sys::rd_u64(st, S_FRAME_CB);
    if fcb != 0 { wl_proxy_destroy(fcb); }
    let cs2 = sys::rd_u64(st, S_CLIP_SRC);
    if cs2 != 0 { destroy_req(cs2, 1); }
    let co = sys::rd_u64(st, S_CLIP_OFFER);
    if co != 0 { destroy_req(co, 2); }
    let dd = sys::rd_u64(st, S_DATA_DEV);
    if dd != 0 { wl_proxy_destroy(dd); }
    let ddm = sys::rd_u64(st, S_DDM);
    if ddm != 0 { wl_proxy_destroy(ddm); }
    let touch = sys::rd_u64(st, S_TOUCH);
    if touch != 0 { wl_proxy_destroy(touch); }
    let kb = sys::rd_u64(st, S_KEYBOARD);
    if kb != 0 { wl_proxy_destroy(kb); }
    let ptr = sys::rd_u64(st, S_POINTER);
    if ptr != 0 { wl_proxy_destroy(ptr); }
    let seat = sys::rd_u64(st, S_SEAT);
    if seat != 0 { wl_proxy_destroy(seat); }
    let top = sys::rd_u64(st, S_TOPLEVEL);
    if top != 0 { destroy_req(top, 0); }
    let xs = sys::rd_u64(st, S_XDG_SURF);
    if xs != 0 { destroy_req(xs, 0); }
    let surf = sys::rd_u64(st, S_SURFACE);
    if surf != 0 { destroy_req(surf, 0); }
    let wm = sys::rd_u64(st, S_WM_BASE);
    if wm != 0 { destroy_req(wm, 0); }
    let shm = sys::rd_u64(st, S_SHM);
    if shm != 0 { wl_proxy_destroy(shm); }
    let comp = sys::rd_u64(st, S_COMPOSITOR);
    if comp != 0 { wl_proxy_destroy(comp); }
    let reg = sys::rd_u64(st, S_REGISTRY);
    if reg != 0 { wl_proxy_destroy(reg); }
    let d = sys::rd_u64(st, S_DISPLAY);
    if d != 0 { wl_display_disconnect(d); }
    xkb::close();
    g_st = 0;
}
