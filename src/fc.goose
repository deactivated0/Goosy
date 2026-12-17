// Goosy — lazy Fontconfig FFI through libffi (loaded only when a non-mono fallback is needed).
namespace fc;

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
var g_fini: u64 = 0;
var g_name_parse: u64 = 0;
var g_subst: u64 = 0;
var g_default: u64 = 0;
var g_match: u64 = 0;
var g_destroy: u64 = 0;
var g_format: u64 = 0;
var g_strfree: u64 = 0;

fn sym(name: const u8[:]) -> u64 {
    let c = sys::cstr_alloc(name);
    let p = dlsym(g_h, c);
    free(c);
    return p;
}
fn ensure() -> bool {
    if g_h != 0 { return g_init != 0; }
    let c = sys::cstr_alloc("libfontconfig.so.1");
    g_h = dlopen(c, 2);
    free(c);
    if g_h == 0 { return false; }
    g_init = sym("FcInit");
    g_fini = sym("FcFini");
    g_name_parse = sym("FcNameParse");
    g_subst = sym("FcConfigSubstitute");
    g_default = sym("FcDefaultSubstitute");
    g_match = sym("FcFontMatch");
    g_destroy = sym("FcPatternDestroy");
    g_format = sym("FcPatternFormat");
    g_strfree = sym("FcStrFree");
    return g_init != 0;
}
fn init() -> i32 {
    if !ensure() { return 0; }
    return libffi::call0(g_init, false) as i32;
}
fn fini() {
    if g_fini != 0 { let _ = libffi::call0(g_fini, true); }
}
fn name_parse(name: u64) -> u64 {
    if !ensure() { return 0; }
    return libffi::call1(g_name_parse, false, name);
}
fn config_substitute(cfg: u64, pat: u64, kind: i32) -> i32 {
    if !ensure() { return 0; }
    return libffi::call3(g_subst, false, cfg, pat, kind as u64) as i32;
}
fn default_substitute(pat: u64) {
    if ensure() { let _ = libffi::call1(g_default, true, pat); }
}
fn font_match(cfg: u64, pat: u64, result: i32&) -> u64 {
    if !ensure() { return 0; }
    let rp = calloc(1, 4);
    let v = libffi::call3(g_match, false, cfg, pat, rp);
    result = sys::rd_i32(rp, 0);
    free(rp);
    return v;
}
fn pattern_destroy(pat: u64) {
    if ensure() { let _ = libffi::call1(g_destroy, true, pat); }
}
fn pattern_format(pat: u64, fmt: u64) -> u64 {
    if !ensure() { return 0; }
    return libffi::call2(g_format, false, pat, fmt);
}
fn str_free(s: u64) {
    if ensure() { let _ = libffi::call1(g_strfree, true, s); }
}

// Ask fontconfig for the best scalable font that covers one codepoint.
// Returns an FcChar8* path owned by Fontconfig (free with str_free), or 0.
// This mirrors the charset-based fallback Foot performs for PUA/Nerd icons.
fn match_charset_file(cp: u32) -> u64 {
    if !ensure() { return 0; }
    let prefix: const u8[:] = ":scalable=true:charset=";
    var buf: u8[>..] = [];
    var i: i64 = 0;
    while i < prefix.len { buf.push(prefix[i]); i += 1; }
    var started = false;
    var shift: i32 = 28;
    while shift >= 0 {
        let d = ((cp >> (shift as u32)) & 0xF) as u32;
        if d != 0 || started || shift == 0 {
            buf.push(if d < 10 { (48 + d) as u8 } else { (87 + d) as u8 });
            started = true;
        }
        shift -= 4;
    }
    let c = sys::cstr_alloc(buf[..]);
    if c == 0 { return 0; }
    let pat = name_parse(c);
    free(c);
    if pat == 0 { return 0; }
    let _ = config_substitute(0, pat, 0);
    default_substitute(pat);
    var res: i32 = 0;
    let matched = font_match(0, pat, res);
    pattern_destroy(pat);
    if matched == 0 { return 0; }
    let fmt = sys::cstr_alloc("%{file}");
    let file = pattern_format(matched, fmt);
    free(fmt);
    pattern_destroy(matched);
    return file;
}
