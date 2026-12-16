// Goosy — minimal libffi bridge so Goose can call dlsym() function pointers.
namespace libffi;

import src.sys;

extern "libffi.so.8" {
    fn ffi_prep_cif(cif: u64, abi: u32, nargs: u32, rtype: u64, atypes: u64) -> i32;
    fn ffi_call(cif: u64, fnptr: u64, ret: u64, args: u64);
}

extern "libc.so.6" {
    fn dlopen(file: u64, flags: i32) -> u64;
    fn dlsym(h: u64, sym: u64) -> u64;
    fn calloc(n: u64, sz: u64) -> u64;
    fn free(p: u64);
}

var g_h: u64 = 0;
var g_void: u64 = 0;
var g_u64: u64 = 0;

fn ensure() -> bool {
    if g_void != 0 { return true; }
    let c = sys::cstr_alloc("libffi.so.8");
    g_h = dlopen(c, 2);
    free(c);
    if g_h == 0 { return false; }
    let n1 = sys::cstr_alloc("ffi_type_void");
    g_void = dlsym(g_h, n1);
    free(n1);
    let n2 = sys::cstr_alloc("ffi_type_uint64");
    g_u64 = dlsym(g_h, n2);
    free(n2);
    return g_void != 0 && g_u64 != 0;
}

fn call_n(fnptr: u64, ret_void: bool, n: i32,
          t0: u64, t1: u64, t2: u64, t3: u64, t4: u64,
          a0: u64, a1: u64, a2: u64, a3: u64, a4: u64) -> u64 {
    if !ensure() { return 0; }
    let cif = calloc(1, 32);
    let types = calloc(1, 40);
    let vals = calloc(1, 40);
    let ptrs = calloc(1, 40);
    let ret = calloc(1, 16);
    if cif == 0 || types == 0 || vals == 0 || ptrs == 0 || ret == 0 { return 0; }
    sys::wr_u64(types, 0, t0);
    sys::wr_u64(types, 8, t1);
    sys::wr_u64(types, 16, t2);
    sys::wr_u64(types, 24, t3);
    sys::wr_u64(types, 32, t4);
    sys::wr_u64(vals, 0, a0);
    sys::wr_u64(vals, 8, a1);
    sys::wr_u64(vals, 16, a2);
    sys::wr_u64(vals, 24, a3);
    sys::wr_u64(vals, 32, a4);
    sys::wr_u64(ptrs, 0, vals);
    sys::wr_u64(ptrs, 8, vals + 8);
    sys::wr_u64(ptrs, 16, vals + 16);
    sys::wr_u64(ptrs, 24, vals + 24);
    sys::wr_u64(ptrs, 32, vals + 32);
    let rtype = if ret_void { g_void } else { g_u64 };
    let _ = ffi_prep_cif(cif, 2, n as u32, rtype, types);
    ffi_call(cif, fnptr, ret, ptrs);
    let r = sys::rd_u64(ret, 0);
    free(cif); free(types); free(vals); free(ptrs); free(ret);
    return r;
}


fn call_n7(fnptr: u64, ret_void: bool, n: i32,
           t0: u64, t1: u64, t2: u64, t3: u64, t4: u64, t5: u64, t6: u64,
           a0: u64, a1: u64, a2: u64, a3: u64, a4: u64, a5: u64, a6: u64) -> u64 {
    if !ensure() { return 0; }
    let cif = calloc(1, 32);
    let types = calloc(1, 56);
    let vals = calloc(1, 56);
    let ptrs = calloc(1, 56);
    let ret = calloc(1, 16);
    if cif == 0 || types == 0 || vals == 0 || ptrs == 0 || ret == 0 { return 0; }
    sys::wr_u64(types, 0, t0);
    sys::wr_u64(types, 8, t1);
    sys::wr_u64(types, 16, t2);
    sys::wr_u64(types, 24, t3);
    sys::wr_u64(types, 32, t4);
    sys::wr_u64(types, 40, t5);
    sys::wr_u64(types, 48, t6);
    sys::wr_u64(vals, 0, a0);
    sys::wr_u64(vals, 8, a1);
    sys::wr_u64(vals, 16, a2);
    sys::wr_u64(vals, 24, a3);
    sys::wr_u64(vals, 32, a4);
    sys::wr_u64(vals, 40, a5);
    sys::wr_u64(vals, 48, a6);
    var k: i64 = 0;
    while k < 7 { sys::wr_u64(ptrs, k * 8, vals + ((k * 8) as u64)); k += 1; }
    let rtype = if ret_void { g_void } else { g_u64 };
    let _ = ffi_prep_cif(cif, 2, n as u32, rtype, types);
    ffi_call(cif, fnptr, ret, ptrs);
    let r = sys::rd_u64(ret, 0);
    free(cif); free(types); free(vals); free(ptrs); free(ret);
    return r;
}

fn call0(fnptr: u64, ret_void: bool) -> u64 {
    if !ensure() { return 0; }
    return call_n(fnptr, ret_void, 0, 0,0,0,0,0, 0,0,0,0,0);
}
fn call1(fnptr: u64, ret_void: bool, a0: u64) -> u64 {
    if !ensure() { return 0; }
    return call_n(fnptr, ret_void, 1, g_u64,0,0,0,0, a0,0,0,0,0);
}
fn call2(fnptr: u64, ret_void: bool, a0: u64, a1: u64) -> u64 {
    if !ensure() { return 0; }
    return call_n(fnptr, ret_void, 2, g_u64,g_u64,0,0,0, a0,a1,0,0,0);
}
fn call3(fnptr: u64, ret_void: bool, a0: u64, a1: u64, a2: u64) -> u64 {
    if !ensure() { return 0; }
    return call_n(fnptr, ret_void, 3, g_u64,g_u64,g_u64,0,0, a0,a1,a2,0,0);
}
fn call4(fnptr: u64, ret_void: bool, a0: u64, a1: u64, a2: u64, a3: u64) -> u64 {
    if !ensure() { return 0; }
    return call_n(fnptr, ret_void, 4, g_u64,g_u64,g_u64,g_u64,0, a0,a1,a2,a3,0);
}
fn call5(fnptr: u64, ret_void: bool, a0: u64, a1: u64, a2: u64, a3: u64, a4: u64) -> u64 {
    if !ensure() { return 0; }
    return call_n(fnptr, ret_void, 5, g_u64,g_u64,g_u64,g_u64,g_u64, a0,a1,a2,a3,a4);
}

fn call6(fnptr: u64, ret_void: bool, a0: u64, a1: u64, a2: u64, a3: u64, a4: u64, a5: u64) -> u64 {
    if !ensure() { return 0; }
    return call_n7(fnptr, ret_void, 6, g_u64,g_u64,g_u64,g_u64,g_u64,g_u64,0, a0,a1,a2,a3,a4,a5,0);
}
fn call7(fnptr: u64, ret_void: bool, a0: u64, a1: u64, a2: u64, a3: u64, a4: u64, a5: u64, a6: u64) -> u64 {
    if !ensure() { return 0; }
    return call_n7(fnptr, ret_void, 7, g_u64,g_u64,g_u64,g_u64,g_u64,g_u64,g_u64, a0,a1,a2,a3,a4,a5,a6);
}
