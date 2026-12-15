// Goosy — Low-level system FFI (Linux libc, memory helpers, dynamic symbols)
// Pure Goose: no C bridge, no headers. All foreign memory is accessed through
// libc memcpy/memmove with explicit byte offsets.

namespace sys;

extern "libc.so.6" {
    fn malloc(n: u64) -> u64;
    fn calloc(n: u64, sz: u64) -> u64;
    fn realloc(p: u64, n: u64) -> u64;
    fn free(p: u64);
    fn memcpy(dst: u64, src: const u8 &, n: u64) -> u64;
    fn memcpy_u32(dst: u64, src: const u32 &, n: u64) -> u64 = "memcpy";
    fn memcpy_i32(dst: u64, src: const i32 &, n: u64) -> u64 = "memcpy";
    fn memcpy_i64(dst: u64, src: const i64 &, n: u64) -> u64 = "memcpy";
    fn memcpy_u64(dst: u64, src: const u64 &, n: u64) -> u64 = "memcpy";
    fn memmove_out(dst: u8 &, src: u64, n: u64) -> u64 = "memmove";
    fn memmove_i32(dst: i32 &, src: u64, n: u64) -> u64 = "memmove";
    fn memmove_u64(dst: u64 &, src: u64, n: u64) -> u64 = "memmove";
    fn memset(dst: u64, c: i32, n: u64) -> u64;
    fn mmap(addr: u64, len: u64, prot: i32, flags: i32, fd: i32, off: i64) -> u64;
    fn munmap(addr: u64, len: u64) -> i32;
    fn close(fd: i32) -> i32;
    fn read(fd: i32, buf: u8 &, n: u64) -> i64;
    fn write(fd: i32, buf: const u8 &, n: u64) -> i64;
    fn ioctl(fd: i32, req: u64, arg: u64) -> i32;
    fn fcntl(fd: i32, cmd: i32, arg: i32) -> i32;
    fn fork() -> i32;
    fn execv(path: u64, argv: u64) -> i32;
    fn execvp(file: u64, argv: u64) -> i32;
    fn exit_now(code: i32) = "_exit";
    fn setsid() -> i32;
    fn chdir(path: u64) -> i32;
    fn chdir_goose(path: const u8 &) -> i32 = "chdir";
    fn dup2(old: i32, new: i32) -> i32;
    fn waitpid(pid: i32, status: u64, options: i32) -> i32;
    fn kill(pid: i32, sig: i32) -> i32;
    fn signal(sig: i32, handler: u64) -> u64;
    fn sigemptyset(set: u64) -> i32;
    fn sigaddset(set: u64, sig: i32) -> i32;
    fn sigprocmask(how: i32, set: u64, old: u64) -> i32;
    fn signalfd(fd: i32, mask: u64, flags: i32) -> i32;
    fn epoll_create1(flags: i32) -> i32;
    fn epoll_ctl(epfd: i32, op: i32, fd: i32, ev: u64) -> i32;
    fn epoll_wait(epfd: i32, evs: u64, max: i32, timeout: i32) -> i32;
    fn timerfd_create(clockid: i32, flags: i32) -> i32;
    fn timerfd_settime(fd: i32, flags: i32, its: u64, oldp: u64) -> i32;
    fn clock_gettime(clockid: i32, ts: u64) -> i32;
    fn posix_openpt(flags: i32) -> i32;
    fn grantpt(fd: i32) -> i32;
    fn unlockpt(fd: i32) -> i32;
    fn ptsname_r(fd: i32, buf: u8 &, len: u64) -> i32;
    fn getuid() -> u32;
    fn getpwuid(uid: u32) -> u64;
    fn access(path: u64, mode: i32) -> i32;
    fn access_goose(path: const u8 &, mode: i32) -> i32 = "access";
    fn getenv(name: u64) -> u64;
    fn setenv(name: u64, value: u64, overwrite: i32) -> i32;
    fn unsetenv(name: u64) -> i32;
    fn fopen(path: u64, mode: u64) -> u64;
    fn fread(buf: u8 &, size: u64, n: u64, f: u64) -> u64;
    fn fwrite(buf: const u8 &, size: u64, n: u64, f: u64) -> u64;
    fn fclose(f: u64) -> i32;
    fn fileno(f: u64) -> i32;
    fn mkdir(path: u64, mode: u32) -> i32;
    fn nanosleep(req: u64, rem: u64) -> i32;
    fn readlink(path: u64, buf: u8 &, n: u64) -> i64;
    fn readlink_goose(path: const u8 &, buf: u8 &, n: u64) -> i64 = "readlink";
    fn dlsym(handle: u64, sym: u64) -> u64;
    fn dlopen(file: u64, flags: i32) -> u64;
    fn strerror(errnum: i32) -> u64;
    fn __errno_location() -> u64;
}

// ---- byte/field access in foreign memory ----
fn rd_i16(p: u64, off: i64) -> i16 {
    var b: u8[2] = [0; 2];
    memmove_out(b[0], p + (off as u64), 2);
    return (b[0] as i16) | ((b[1] as i16) << 8);
}
fn rd_i64(p: u64, off: i64) -> i64 {
    var b: u64[1] = [0];
    memmove_u64(b[0], p + (off as u64), 8);
    return b[0] as i64;
}
fn rd_u8(p: u64, off: i64) -> u8 {
    var b: u8[1] = [0];
    memmove_out(b[0], p + (off as u64), 1);
    return b[0];
}
fn wr_u8(p: u64, off: i64, v: u8) {
    var b: u8[1] = [v];
    memcpy(p + (off as u64), b[0], 1);
}
fn rd_u16(p: u64, off: i64) -> u16 {
    var b: u8[2] = [0; 2];
    memmove_out(b[0], p + (off as u64), 2);
    return (b[0] as u16) | ((b[1] as u16) << 8);
}
fn wr_u16(p: u64, off: i64, v: u16) {
    var b: u8[2] = [v as u8, (v >> 8) as u8];
    memcpy(p + (off as u64), b[0], 2);
}
fn rd_i32(p: u64, off: i64) -> i32 {
    var v: i32 = 0;
    memmove_i32(v, p + (off as u64), 4);
    return v;
}
fn wr_i32(p: u64, off: i64, v: i32) {
    var b: u8[4] = [
        (v & 0xFF) as u8,
        ((v >> 8) & 0xFF) as u8,
        ((v >> 16) & 0xFF) as u8,
        ((v >> 24) & 0xFF) as u8,
    ];
    memcpy(p + (off as u64), b[0], 4);
}
fn rd_u32(p: u64, off: i64) -> u32 {
    return rd_i32(p, off) as u32;
}
fn wr_u32(p: u64, off: i64, v: u32) {
    wr_i32(p, off, v as i32);
}
fn rd_u64(p: u64, off: i64) -> u64 {
    var v: u64 = 0;
    memmove_u64(v, p + (off as u64), 8);
    return v;
}
fn wr_u64(p: u64, off: i64, v: u64) {
    var b: u8[8] = [
        (v & 0xFF) as u8,
        ((v >> 8) & 0xFF) as u8,
        ((v >> 16) & 0xFF) as u8,
        ((v >> 24) & 0xFF) as u8,
        ((v >> 32) & 0xFF) as u8,
        ((v >> 40) & 0xFF) as u8,
        ((v >> 48) & 0xFF) as u8,
        ((v >> 56) & 0xFF) as u8,
    ];
    memcpy(p + (off as u64), b[0], 8);
}
// ---- C string / buffer helpers ----
fn cstr_alloc(s: const u8[:]) -> u64 {
    let n = s.len as u64;
    let p = malloc(n + 1);
    if p == 0 { return 0; }
    var i: i64 = 0;
    while i < s.len {
        wr_u8(p, i, s[i]);
        i += 1;
    }
    wr_u8(p, i as i64, 0);
    return p;
}
fn cstr_alloc_env(p: u64) -> u64 {
    if p == 0 { return 0; }
    var n: i64 = 0;
    while rd_u8(p, n) != 0 { n += 1; }
    let out = malloc((n as u64) + 1);
    if out == 0 { return 0; }
    var i: i64 = 0;
    while i <= n {
        wr_u8(out, i, rd_u8(p, i));
        i += 1;
    }
    return out;
}
fn free_cstr(p: u64) {
    if p != 0 { free(p); }
}
fn read_cstr(p: u64, out: u8[>..]&) {
    if p == 0 { return; }
    var i: i64 = 0;
    while true {
        let c = rd_u8(p, i);
        if c == 0 { break; }
        out.push(c);
        i += 1;
    }
}
fn read_cstr_n(p: u64, max_n: i64, out: u8[>..]&) {
    if p == 0 { return; }
    var i: i64 = 0;
    while i < max_n {
        let c = rd_u8(p, i);
        if c == 0 { break; }
        out.push(c);
        i += 1;
    }
}
fn copy_c_to_builder(p: u64, n: i64, out: u8[>..]&) {
    if p == 0 || n <= 0 { return; }
    var tmp: u8[256] = [0; 256];
    var off: i64 = 0;
    while off < n {
        var chunk = n - off;
        if chunk > 256 { chunk = 256; }
        memmove_out(tmp[0], p + (off as u64), chunk as u64);
        var j: i64 = 0;
        while j < chunk {
            out.push(tmp[j]);
            j += 1;
        }
        off += chunk;
    }
}
fn write_cstr_from_slice(dst: u64, off: i64, s: const u8[:]) {
    if s.len > 0 {
        memcpy(dst + (off as u64), s[0], s.len as u64);
    }
    wr_u8(dst, off + s.len, 0);
}

// ---- Goosy slices to raw libc buffers ----
fn slice_to_cstr(s: const u8[:]) -> u64 {
    let p = malloc((s.len as u64) + 1);
    if p == 0 { return 0; }
    if s.len > 0 {
        memcpy(p, s[0], s.len as u64);
    }
    wr_u8(p, s.len, 0);
    return p;
}

// ---- dynamic symbol lookup for exported Goose callbacks ----
fn elf_rd_u16(b: const u8[:], off: i64) -> u16 {
    return (b[off] as u16) | ((b[off + 1] as u16) << 8);
}
fn elf_rd_u32(b: const u8[:], off: i64) -> u32 {
    return (b[off] as u32) | ((b[off + 1] as u32) << 8) |
           ((b[off + 2] as u32) << 16) | ((b[off + 3] as u32) << 24);
}
fn elf_rd_u64(b: const u8[:], off: i64) -> u64 {
    return (elf_rd_u32(b, off) as u64) | ((elf_rd_u32(b, off + 4) as u64) << 32);
}
fn elf_find(bs: const u8[:], needle: const u8[:]) -> i64 {
    if needle.len == 0 || bs.len < needle.len { return -1; }
    var i: i64 = 0;
    while i <= bs.len - needle.len {
        var ok = true;
        var j: i64 = 0;
        while j < needle.len {
            if bs[i + j] != needle[j] { ok = false; break; }
            j += 1;
        }
        if ok { return i; }
        i += 1;
    }
    return -1;
}
fn elf_hexval(c: u8) -> u64 {
    if c >= '0' && c <= '9' { return (c - '0') as u64; }
    if c >= 'a' && c <= 'f' { return (c - 'a' + 10) as u64; }
    if c >= 'A' && c <= 'F' { return (c - 'A' + 10) as u64; }
    return 0;
}
fn elf_parse_hex(s: const u8[:], n: i64) -> u64 {
    var v: u64 = 0;
    var i: i64 = 0;
    while i < n {
        let c = s[i];
        if c == ' ' || c == '\n' { break; }
        v = (v << 4) | elf_hexval(c);
        i += 1;
    }
    return v;
}
extern fn gs_read_file(path: const u8[:], out: u8[>..]&) -> bool = "gs_os_read_file";

var g_exe_loaded = false;
var g_exe_loaded_ok = false;
var g_exe_data: u8[>..] = [];
var g_exe_base: u64 = 0;

fn elf_load_exe() {
    if g_exe_loaded { return; }
    g_exe_loaded = true;
    var pb: u8[1024] = [0; 1024];
    let rl = readlink_goose("/proc/self/exe\0"[0], pb[0], 1023);
    if rl <= 0 { return; }
    var plen: i64 = 0;
    while plen < 1023 && pb[plen] != 0 { plen += 1; }
    let exe_path = pb[..plen];
    var maps: u8[>..] = [];
    if !gs_read_file("/proc/self/maps", maps) { return; }
    var start: i64 = 0;
    var i: i64 = 0;
    while i < maps.len {
        if maps[i] == '\n' {
            let line = maps[start..i];
            if elf_find(line, exe_path) >= 0 {
                let sp = elf_find(line, " ");
                if sp > 0 {
                    g_exe_base = elf_parse_hex(line, sp);
                    break;
                }
            }
            start = i + 1;
        }
        i += 1;
    }
    if g_exe_base == 0 { return; }
    if !gs_read_file("/proc/self/exe", g_exe_data) { return; }
    g_exe_loaded_ok = true;
}

fn elf_sym_addr(name: const u8[:]) -> u64 {
    elf_load_exe();
    if !g_exe_loaded_ok { return 0; }
    let exe = g_exe_data[..];
    if exe.len < 64 { return 0; }
    let shoff = elf_rd_u64(exe, 40);
    let shent = elf_rd_u16(exe, 58) as i64;
    let shnum = elf_rd_u16(exe, 60) as i64;
    if shoff == 0 || shnum == 0 || shent <= 0 { return 0; }
    var si: i64 = 0;
    while si < shnum {
        let sh = (shoff as i64) + si * shent;
        if sh + 64 > exe.len { break; }
        if elf_rd_u32(exe, sh + 4) == 2 {
            let off = elf_rd_u64(exe, sh + 24) as i64;
            let size = elf_rd_u64(exe, sh + 32) as i64;
            let link = elf_rd_u32(exe, sh + 40) as i64;
            var entsz = elf_rd_u64(exe, sh + 56) as i64;
            if entsz <= 0 { entsz = 24; }
            let lsh = (shoff as i64) + link * shent;
            if lsh + 40 > exe.len { si += 1; continue; }
            let str_off = elf_rd_u64(exe, lsh + 24) as i64;
            var n: i64 = 0;
            while n + entsz <= size {
                let sym = off + n;
                if sym + 24 <= exe.len {
                    let st_name = elf_rd_u32(exe, sym) as i64;
                    if st_name > 0 {
                        let p = str_off + st_name;
                        if p >= 0 && p < exe.len {
                            var ok = true;
                            var j: i64 = 0;
                            while j < name.len {
                                if p + j >= exe.len || exe[p + j] != name[j] { ok = false; break; }
                                j += 1;
                            }
                            if ok && p + name.len < exe.len && exe[p + name.len] == 0 {
                                return g_exe_base + elf_rd_u64(exe, sym + 8);
                            }
                        }
                    }
                }
                n += entsz;
            }
        }
        si += 1;
    }
    return 0;
}

fn sym_addr(name: const u8[:]) -> u64 {
    let cname = cstr_alloc(name);
    if cname == 0 { return 0; }
    let p = dlsym(0, cname);
    free(cname);
    if p != 0 { return p; }
    return elf_sym_addr(name);
}
