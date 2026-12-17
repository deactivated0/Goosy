// Goosy — Pure Goose POSIX layer: PTY, epoll/signalfd/timerfd, CLI, state, URLs
// Replaces native/goosy_pty.c and native/goosy_poll.c with direct libc FFI.

namespace posix;

import src.sys;

extern "libc.so.6" {
    fn malloc(n: u64) -> u64;
    fn calloc(n: u64, sz: u64) -> u64;
    fn free(p: u64);
    fn fork() -> i32;
    fn setsid() -> i32;
    fn execv(path: u64, argv: u64) -> i32;
    fn execvp(file: u64, argv: u64) -> i32;
    fn _exit(code: i32);
    fn dup2(old: i32, new: i32) -> i32;
    fn close(fd: i32) -> i32;
    fn read(fd: i32, buf: u8 &, n: u64) -> i64;
    fn read_c(fd: i32, buf: u64, n: u64) -> i64 = "read";
    fn write(fd: i32, buf: const u8 &, n: u64) -> i64;
    fn chdir(path: u64) -> i32;
    fn waitpid(pid: i32, status: u64, options: i32) -> i32;
    fn kill(pid: i32, sig: i32) -> i32;
    fn signal(sig: i32, handler: u64) -> u64;
    fn sigemptyset(set: u64) -> i32;
    fn sigaddset(set: u64, sig: i32) -> i32;
    fn sigprocmask(how: i32, set: u64, oldp: u64) -> i32;
    fn ioctl(fd: i32, req: u64, arg: u64) -> i32;
    fn fcntl(fd: i32, cmd: i32, arg: i32) -> i32;
    fn posix_openpt(flags: i32) -> i32;
    fn grantpt(fd: i32) -> i32;
    fn unlockpt(fd: i32) -> i32;
    fn ptsname_r(fd: i32, buf: u8 &, len: u64) -> i32;
    fn fopen(path: u64, mode: u64) -> u64;
    fn fileno(f: u64) -> i32;
    fn fclose(f: u64) -> i32;
    fn fread(buf: u8 &, size: u64, n: u64, f: u64) -> u64;
    fn fgetc(f: u64) -> i32;
    fn fwrite(buf: const u8 &, size: u64, n: u64, f: u64) -> u64;
    fn getuid() -> u32;
    fn getpwuid(uid: u32) -> u64;
    fn access(path: u64, mode: i32) -> i32;
    fn getenv(name: u64) -> u64;
    fn setenv(name: u64, value: u64, overwrite: i32) -> i32;
    fn unsetenv(name: u64) -> i32;
    fn mkdir(path: u64, mode: u32) -> i32;
    fn clock_gettime(clockid: i32, ts: u64) -> i32;
    fn epoll_create1(flags: i32) -> i32;
    fn epoll_ctl(epfd: i32, op: i32, fd: i32, ev: u64) -> i32;
    fn epoll_wait(epfd: i32, evs: u64, max: i32, timeout: i32) -> i32;
    fn signalfd(fd: i32, mask: u64, flags: i32) -> i32;
    fn timerfd_create(clockid: i32, flags: i32) -> i32;
    fn timerfd_settime(fd: i32, flags: i32, its: u64, oldp: u64) -> i32;
    fn nanosleep(req: u64, rem: u64) -> i32;
    fn __errno_location() -> u64;
}

extern fn gs_os_arg_count() -> i64 = "gs_os_arg_count";
extern fn gs_os_arg(i: i64, out: u8[>..]&) = "gs_os_arg";

// ---- constants ----
let O_RDWR: i32 = 2;
let O_NOCTTY: i32 = 0x100;
let O_NONBLOCK: i32 = 0x800;
let O_CLOEXEC: i32 = 0x80000;
let F_GETFD: i32 = 1;
let F_SETFD: i32 = 2;
let F_GETFL: i32 = 3;
let F_SETFL: i32 = 4;
let FD_CLOEXEC: i32 = 1;
let TIOCSWINSZ: u64 = 0x5414;
let TIOCSCTTY: u64 = 0x540E;
let SIGCHLD: i32 = 17;
let SIGTERM: i32 = 15;
let SIGINT: i32 = 2;
let SIGPIPE: i32 = 13;
let SIGHUP: i32 = 1;
let SIGQUIT: i32 = 3;
let SIGALRM: i32 = 14;
let SIG_BLOCK: i32 = 0;
let SIG_SETMASK: i32 = 2;
let SFD_NONBLOCK: i32 = 0x800;
let SFD_CLOEXEC: i32 = 0x80000;
let EPOLL_CLOEXEC: i32 = 0x80000;
let EPOLL_CTL_ADD: i32 = 1;
let EPOLL_CTL_DEL: i32 = 2;
let EPOLL_CTL_MOD: i32 = 3;
let EPOLLIN: u32 = 1;
let EPOLLOUT: u32 = 4;
let EPOLLERR: u32 = 8;
let EPOLLHUP: u32 = 16;
let TFD_NONBLOCK: i32 = 0x800;
let TFD_CLOEXEC: i32 = 0x80000;
let CLOCK_MONOTONIC: i32 = 1;
let WNOHANG: i32 = 1;
let TAG_WAYLAND: u64 = 1;
let TAG_PTY: u64 = 2;
let TAG_SIGNAL: u64 = 3;
let TAG_TIMER: u64 = 4;
let TAG_AUX: u64 = 5;
let POLL_ERR: i32 = -1;
let POLL_TIMEOUT: i32 = 0;
let POLL_WAYLAND: i32 = 1;
let POLL_PTY: i32 = 2;
let POLL_SIGNAL: i32 = 4;
let POLL_PTY_HUP: i32 = 8;
let POLL_TIMER: i32 = 16;
let POLL_AUX: i32 = 32;

fn errno() -> i32 {
    return sys::rd_i32(__errno_location(), 0);
}
fn write_all_to(fd: i32, s: const u8[:]) {
    if s.len <= 0 { return; }
    let _ = write(fd, s[0], s.len as u64);
}

// ---- tiny string helpers ----
fn slen(s: const u8[:]) -> i64 { return s.len; }
fn ceq(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    var i: i64 = 0;
    while i < a.len {
        if a[i] != b[i] { return false; }
        i += 1;
    }
    return true;
}
fn cstarts(a: const u8[:], p: const u8[:]) -> bool {
    if a.len < p.len { return false; }
    var i: i64 = 0;
    while i < p.len {
        if a[i] != p[i] { return false; }
        i += 1;
    }
    return true;
}
fn append_slice(out: u8[>..]&, s: const u8[:]) {
    var i: i64 = 0;
    while i < s.len {
        out.push(s[i]);
        i += 1;
    }
}
fn parse_uint(s: const u8[:], start: i64) -> i64, i64 {
    var i = start;
    var v: i64 = 0;
    var any = false;
    while i < s.len && s[i] >= '0' && s[i] <= '9' {
        v = v * 10 + ((s[i] - '0') as i64);
        any = true;
        i += 1;
    }
    return if any { v } else { -1 }, i;
}
fn parse_dims(s: const u8[:]) -> i32, i32 {
    let c, i1 = parse_uint(s, 0);
    if c < 0 || i1 >= s.len || s[i1] != 'x' { return 0, 0; }
    let r, i2 = parse_uint(s, i1 + 1);
    if r < 0 { return 0, 0; }
    return c as i32, r as i32;
}

// ---- command-line state ----
var g_parsed = false;
var g_cols: i32 = 0;
var g_rows: i32 = 0;
var g_has_size = false;
var g_hold = false;
var g_renderer: i32 = 0;
var g_title: u8[>..] = [];
var g_cwd: u8[>..] = [];
var g_exec_argc: i64 = 0;
var g_exec_argv_c: u64 = 0;
var g_exec_prog_c: u64 = 0;

fn add_exec_arg(a: const u8[:]) {
    if g_exec_argc >= 120 { return; }
    if g_exec_argv_c == 0 {
        g_exec_argv_c = calloc(128, 8);
        if g_exec_argv_c == 0 { return; }
    }
    let p = sys::cstr_alloc(a);
    if p == 0 { return; }
    if g_exec_argc == 0 { g_exec_prog_c = p; }
    sys::wr_u64(g_exec_argv_c, g_exec_argc * 8, p);
    g_exec_argc += 1;
    sys::wr_u64(g_exec_argv_c, g_exec_argc * 8, 0);
}
fn set_title(a: const u8[:]) {
    g_title.clear();
    append_slice(g_title, a);
}
fn set_cwd(a: const u8[:]) {
    g_cwd.clear();
    append_slice(g_cwd, a);
}
fn set_renderer_name(val: const u8[:]) {
    if ceq(val, "vulkan") || ceq(val, "vk") { g_renderer = 1; }
    else if ceq(val, "opengl") || ceq(val, "gl") || ceq(val, "gles") { g_renderer = 2; }
    else if ceq(val, "pixman") || ceq(val, "sw") || ceq(val, "software") { g_renderer = 3; }
    else { g_renderer = 0; }
}

fn parse_cmdline_if_needed() {
    if g_parsed { return; }
    g_parsed = true;
    let n = gs_os_arg_count();
    var i: i64 = 1;
    var exec_mode = false;
    while i < n {
        var arg: u8[>..] = [];
        gs_os_arg(i, arg);
        let a = arg[..];
        if exec_mode {
            add_exec_arg(a);
        } else if cstarts(a, "--window-size-chars=") {
            let c, r = parse_dims(a[20..]);
            if c >= 10 && r >= 3 { g_cols = c; g_rows = r; g_has_size = true; }
        } else if ceq(a, "--window-size-chars") || ceq(a, "-w") {
            if i + 1 < n {
                i += 1;
                var nb: u8[>..] = [];
                gs_os_arg(i, nb);
                let c, r = parse_dims(nb[..]);
                if c >= 10 && r >= 3 { g_cols = c; g_rows = r; g_has_size = true; }
            }
        } else if cstarts(a, "-w=") {
            let c, r = parse_dims(a[3..]);
            if c >= 10 && r >= 3 { g_cols = c; g_rows = r; g_has_size = true; }
        } else if cstarts(a, "--title=") {
            set_title(a[8..]);
        } else if ceq(a, "--title") || ceq(a, "-T") {
            if i + 1 < n {
                i += 1;
                var nb: u8[>..] = [];
                gs_os_arg(i, nb);
                set_title(nb[..]);
            }
        } else if cstarts(a, "-T=") {
            set_title(a[3..]);
        } else if cstarts(a, "--working-directory=") {
            set_cwd(a[20..]);
        } else if ceq(a, "--working-directory") || ceq(a, "-D") {
            if i + 1 < n {
                i += 1;
                var nb: u8[>..] = [];
                gs_os_arg(i, nb);
                set_cwd(nb[..]);
            }
        } else if cstarts(a, "-D=") {
            set_cwd(a[3..]);
        } else if ceq(a, "--renderer-info") {
            print("Goosy Rendering Subsystem Info");
            exit(0);
        } else if cstarts(a, "--renderer=") {
            set_renderer_name(a[11..]);
        } else if ceq(a, "--renderer") || ceq(a, "-r") {
            if i + 1 < n {
                i += 1;
                var nb: u8[>..] = [];
                gs_os_arg(i, nb);
                set_renderer_name(nb[..]);
            }
        } else if ceq(a, "--hold") {
            g_hold = true;
        } else if ceq(a, "-e") || ceq(a, "--") {
            exec_mode = true;
        } else if a.len > 0 && a[0] != '-' {
            exec_mode = true;
            add_exec_arg(a);
        }
        i += 1;
    }
}
fn cmdline_cols() -> i32 { parse_cmdline_if_needed(); return g_cols; }
fn cmdline_rows() -> i32 { parse_cmdline_if_needed(); return g_rows; }
fn cmdline_has_custom_size() -> i32 { parse_cmdline_if_needed(); return if g_has_size { 1 } else { 0 }; }
fn cmdline_renderer() -> i32 { parse_cmdline_if_needed(); return g_renderer; }
fn cmdline_hold() -> i32 { parse_cmdline_if_needed(); return if g_hold { 1 } else { 0 }; }

// ---- PTY ----
var g_master_fd: i32 = -1;
var g_child_pid: i32 = -1;
var g_exit_code: i32 = 0;
var g_child_exited = false;
var g_wq: u8[>..] = [];
var g_wq_off: i64 = 0;

fn wq_pending() -> i64 { return g_wq.len - g_wq_off; }
fn wq_compact() {
    if g_wq_off <= 0 { return; }
    if g_wq_off < g_wq.len {
        var tmp: u8[>..] = [];
        var i = g_wq_off;
        while i < g_wq.len {
            tmp.push(g_wq[i]);
            i += 1;
        }
        g_wq.clear();
        append_slice(g_wq, tmp[..]);
    } else {
        g_wq.clear();
    }
    g_wq_off = 0;
}
fn pty_has_pending_write() -> i32 { return if wq_pending() > 0 { 1 } else { 0 }; }
fn pty_fd() -> i32 { return g_master_fd; }
fn pty_child_pid() -> i32 { return g_child_pid; }

fn pty_read(buf: u8[:]) -> i64 {
    if g_master_fd < 0 || buf.len <= 0 { return -1; }
    var total: i64 = 0;
    var retries: i32 = 0;
    while total < buf.len {
        let n = read(g_master_fd, buf[total], (buf.len - total) as u64);
        if n > 0 {
            total += n;
            retries = 0;
            continue;
        }
        if n == 0 {
            return if total > 0 { total } else { 0 };
        }
        let e = errno();
        if e == 4 { continue; }
        if e == 11 {
            if total > 0 && total < buf.len && retries < 4 {
                retries += 1;
                continue;
            }
            break;
        }
        if e == 5 {
            return if total > 0 { total } else { 0 };
        }
        return if total > 0 { total } else { -1 };
    }
    if total > 0 { return total; }
    return -2;
}

fn pty_flush() -> i64 {
    if g_master_fd < 0 { return -1; }
    while wq_pending() > 0 {
        let pend = wq_pending();
        let n = write(g_master_fd, g_wq[g_wq_off], pend as u64);
        if n > 0 {
            g_wq_off += n;
        } else if n < 0 {
            let e = errno();
            if e == 11 || e == 4 { break; }
            return -1;
        } else {
            break;
        }
    }
    if wq_pending() <= 0 { g_wq.clear(); g_wq_off = 0; }
    else if g_wq_off > 65536 { wq_compact(); }
    return wq_pending();
}

fn pty_write(data: const u8[:]) -> i64 {
    if g_master_fd < 0 || data.len <= 0 { return 0; }
    if wq_pending() > 0 {
        let _ = pty_flush();
    }
    var written: i64 = 0;
    if wq_pending() == 0 {
        let n = write(g_master_fd, data[0], data.len as u64);
        if n > 0 {
            written = n;
        } else if n < 0 {
            let e = errno();
            if e != 11 && e != 4 { return -1; }
        }
    }
    if written < data.len {
        var i = written;
        while i < data.len {
            g_wq.push(data[i]);
            i += 1;
        }
        written = data.len;
    }
    return written;
}

fn pty_resize(cols: i32, rows: i32, width_px: i32, height_px: i32) -> i32 {
    if g_master_fd < 0 || cols <= 0 || cols > 4096 || rows <= 0 || rows > 4096 { return -1; }
    let ws = malloc(8);
    if ws == 0 { return -1; }
    sys::wr_u16(ws, 0, rows as u16);
    sys::wr_u16(ws, 2, cols as u16);
    sys::wr_u16(ws, 4, if width_px > 0 && width_px <= 65535 { width_px as u16 } else { 0 });
    sys::wr_u16(ws, 6, if height_px > 0 && height_px <= 65535 { height_px as u16 } else { 0 });
    let r = ioctl(g_master_fd, TIOCSWINSZ, ws);
    free(ws);
    return if r < 0 { -1 } else { 0 };
}

fn pty_check_child() -> i32 {
    if g_child_exited { return 1; }
    if g_child_pid <= 0 { return 1; }
    let st = malloc(8);
    if st == 0 { return -1; }
    sys::wr_i32(st, 0, 0);
    let r = waitpid(g_child_pid, st, WNOHANG);
    if r == 0 { free(st); return 0; }
    if r == g_child_pid {
        let status = sys::rd_i32(st, 0);
        free(st);
        g_child_exited = true;
        let sig = status & 0x7F;
        if sig == 0 {
            g_exit_code = (status >> 8) & 0xFF;
        } else if sig != 0x7F {
            g_exit_code = 128 + sig;
        } else {
            g_exit_code = 0;
        }
        g_child_pid = -1;
        return 1;
    }
    let e = errno();
    free(st);
    if e == 10 {
        g_child_exited = true;
        g_child_pid = -1;
        return 1;
    }
    return -1;
}
fn pty_exit_code() -> i32 { return g_exit_code; }

fn reset_child_signals() {
    signal(SIGCHLD, 0);
    signal(SIGHUP, 0);
    signal(SIGINT, 0);
    signal(SIGQUIT, 0);
    signal(SIGTERM, 0);
    signal(SIGPIPE, 0);
    signal(SIGALRM, 0);
}
fn clear_signal_mask() {
    if g_empty_sigset != 0 {
        sys::memset(g_empty_sigset, 0, 128);
        sigemptyset(g_empty_sigset);
        sigprocmask(SIG_SETMASK, g_empty_sigset, 0);
    }
}
// ---- spawn ----
fn pty_spawn(shell_override: const u8[:], term_env: const u8[:], cols: i32, rows: i32,
             width_px: i32, height_px: i32) -> i32 {
    ensure_poll_mem();
    if cols <= 0 || cols > 4096 || rows <= 0 || rows > 4096 { return -1; }
    var wpx = width_px;
    var hpx = height_px;
    if wpx < 0 { wpx = 0; }
    if hpx < 0 { hpx = 0; }

    let master_fd = posix_openpt(O_RDWR | O_NOCTTY);
    if master_fd < 0 { return -1; }
    if grantpt(master_fd) != 0 || unlockpt(master_fd) != 0 {
        close(master_fd);
        return -1;
    }
    var sl_buf: u8[256] = [0; 256];
    if ptsname_r(master_fd, sl_buf[0], 256) != 0 {
        close(master_fd);
        return -1;
    }
    var sl_len: i64 = 0;
    while sl_len < 256 && sl_buf[sl_len] != 0 { sl_len += 1; }
    let slave_c = sys::cstr_alloc(sl_buf[..sl_len]);

    // initial winsize on master before fork
    let ws = calloc(8, 1);
    if ws != 0 {
        sys::wr_u16(ws, 0, rows as u16);
        sys::wr_u16(ws, 2, cols as u16);
        sys::wr_u16(ws, 4, if wpx > 65535 { 65535 } else { wpx as u16 });
        sys::wr_u16(ws, 6, if hpx > 65535 { 65535 } else { hpx as u16 });
        let _ = ioctl(master_fd, TIOCSWINSZ, ws);
        free(ws);
    }

    // Resolve shell path in parent
    var shell_c: u64 = 0;
    if shell_override.len > 0 && shell_override.len < 512 {
        let cand = sys::cstr_alloc(shell_override);
        if cand != 0 && sys::rd_u8(cand, 0) == '/' && access(cand, 1) == 0 {
            shell_c = cand;
        } else if cand != 0 {
            free(cand);
        }
    }
    if shell_c == 0 {
        let sh_name = sys::cstr_alloc("SHELL");
        let env_val = getenv(sh_name);
        free(sh_name);
        if env_val != 0 && sys::rd_u8(env_val, 0) == '/' && access(env_val, 1) == 0 {
            shell_c = sys::cstr_alloc_env(env_val);
        }
    }
    if shell_c == 0 {
        let pw = getpwuid(getuid());
        if pw != 0 {
            let pwshell = sys::rd_u64(pw, 40);
            if pwshell != 0 && sys::rd_u8(pwshell, 0) == '/' && access(pwshell, 1) == 0 {
                shell_c = sys::cstr_alloc_env(pwshell);
            }
        }
    }
    if shell_c == 0 {
        shell_c = sys::cstr_alloc("/bin/sh");
    }

    // TERM
    var term_c: u64 = 0;
    if term_env.len > 0 && term_env.len < 128 {
        term_c = sys::cstr_alloc(term_env);
    }
    if term_c == 0 {
        term_c = sys::cstr_alloc("xterm-256color");
    }

    // Shell argv: argv[0] is basename
    var base_off: i64 = 0;
    var k: i64 = 0;
    while k < 512 {
        let ch = sys::rd_u8(shell_c, k);
        if ch == 0 { break; }
        if ch == '/' { base_off = k + 1; }
        k += 1;
    }
    let argv_sh = calloc(2, 8);
    if argv_sh != 0 {
        sys::wr_u64(argv_sh, 0, shell_c + (base_off as u64));
        sys::wr_u64(argv_sh, 8, 0);
    }

    // Pre-open slave in parent to avoid variadic open in child
    let rw_mode = sys::cstr_alloc("r+");
    let slave_file = fopen(slave_c, rw_mode);
    let slave_fd = if slave_file != 0 { fileno(slave_file) } else { -1 };

    // Env strings (preallocated before fork)
    let env_columns = sys::cstr_alloc("COLUMNS");
    let env_lines = sys::cstr_alloc("LINES");
    let env_termcap = sys::cstr_alloc("TERMCAP");
    let env_term = sys::cstr_alloc("TERM");
    let env_colorterm = sys::cstr_alloc("COLORTERM");
    let env_truecolor = sys::cstr_alloc("truecolor");
    let env_prog = sys::cstr_alloc("TERM_PROGRAM");
    let env_goosy = sys::cstr_alloc("goosy");
    let env_ver = sys::cstr_alloc("TERM_PROGRAM_VERSION");
    let env_020 = sys::cstr_alloc("2.0.1");

    // Resolve cwd path in parent
    parse_cmdline_if_needed();
    var cwd_c: u64 = 0;
    if g_cwd.len > 0 {
        if g_cwd[0] == '~' {
            let home_name = sys::cstr_alloc("HOME");
            let home_ptr = getenv(home_name);
            free(home_name);
            if home_ptr != 0 {
                var p: u8[>..] = [];
                sys::read_cstr(home_ptr, p);
                if g_cwd.len == 1 {
                    cwd_c = sys::cstr_alloc(p[..]);
                } else if g_cwd[1] == '/' {
                    append_slice(p, g_cwd[1..]);
                    cwd_c = sys::cstr_alloc(p[..]);
                }
            }
        } else {
            cwd_c = sys::cstr_alloc(g_cwd[..]);
        }
    }
    let _ = base_off;

    let pid = fork();
    if pid < 0 {
        close(master_fd);
        if slave_file != 0 { fclose(slave_file); }
        return -1;
    }
    if pid == 0 {
        reset_child_signals();
        clear_signal_mask();
        close(master_fd);
        if setsid() < 0 { _exit(126); }
        if slave_fd < 0 { _exit(126); }
        if ioctl(slave_fd, TIOCSCTTY, 0) < 0 { _exit(126); }
        if dup2(slave_fd, 0) < 0 || dup2(slave_fd, 1) < 0 || dup2(slave_fd, 2) < 0 { _exit(126); }
        if slave_fd > 2 { close(slave_fd); }
        unsetenv(env_columns);
        unsetenv(env_lines);
        unsetenv(env_termcap);
        setenv(env_term, term_c, 1);
        setenv(env_colorterm, env_truecolor, 1);
        setenv(env_prog, env_goosy, 1);
        setenv(env_ver, env_020, 1);
        if cwd_c != 0 {
            let _ = chdir(cwd_c);
        }
        if g_exec_argc > 0 && g_exec_argv_c != 0 {
            execvp(g_exec_prog_c, g_exec_argv_c);
            _exit(127);
        }
        execv(shell_c, argv_sh);
        _exit(127);
    }

    // parent
    if slave_file != 0 { fclose(slave_file); }
    let fl = fcntl(master_fd, F_GETFD, 0);
    if fl < 0 || fcntl(master_fd, F_SETFD, fl | FD_CLOEXEC) < 0 {
        close(master_fd);
        kill(pid, SIGTERM);
        let _ = waitpid(pid, 0, 0);
        return -1;
    }
    let fl2 = fcntl(master_fd, F_GETFL, 0);
    if fl2 < 0 || fcntl(master_fd, F_SETFL, fl2 | O_NONBLOCK) < 0 {
        close(master_fd);
        kill(pid, SIGTERM);
        let _ = waitpid(pid, 0, 0);
        return -1;
    }
    g_master_fd = master_fd;
    g_child_pid = pid;
    g_exit_code = 0;
    g_child_exited = false;
    return 0;
}

fn pty_close() {
    g_wq.clear();
    g_wq_off = 0;
    if g_master_fd >= 0 {
        close(g_master_fd);
        g_master_fd = -1;
    }
    if g_child_pid > 0 && !g_child_exited {
        kill(-g_child_pid, SIGHUP);
        kill(g_child_pid, SIGHUP);
        var i = 0;
        while i < 10 {
            let r = waitpid(g_child_pid, 0, WNOHANG);
            if r == g_child_pid || r < 0 && errno() == 10 {
                g_child_exited = true;
                g_child_pid = -1;
                return;
            }
            let req = calloc(2, 8);
            if req != 0 {
                sys::wr_u64(req, 0, 0);
                sys::wr_u64(req, 8, 5000000);
                let _ = nanosleep(req, 0);
                free(req);
            }
            i += 1;
        }
        kill(g_child_pid, SIGTERM);
        let _ = waitpid(g_child_pid, 0, WNOHANG);
        g_child_exited = true;
        g_child_pid = -1;
    }
}

// ---- spawn_self / URLs ----
fn spawn_self(cwd: const u8[:]) -> i32 {
    ensure_poll_mem();
    var pb: u8[1024] = [0; 1024];
    let rl = sys::readlink_goose("/proc/self/exe\0"[0], pb[0], 1023);
    if rl <= 0 { return -1; }
    let exe_c = sys::cstr_alloc(pb[..(rl as i64)]);
    // Note cstr_alloc copies already null-terminated; trim to actual path
    let argv_c = calloc(2, 8);
    if exe_c == 0 || argv_c == 0 { return -1; }
    sys::wr_u64(argv_c, 0, exe_c);
    sys::wr_u64(argv_c, 8, 0);
    var cwd_c: u64 = 0;
    if cwd.len > 0 && cwd.len < 1024 && cwd[0] == '/' {
        cwd_c = sys::cstr_alloc(cwd);
    }
    let p1 = fork();
    if p1 < 0 { return -1; }
    if p1 == 0 {
        if setsid() < 0 { _exit(126); }
        let p2 = fork();
        if p2 < 0 { _exit(126); }
        if p2 > 0 { _exit(0); }
        reset_child_signals();
        clear_signal_mask();
        if cwd_c != 0 { let _ = chdir(cwd_c); }
        execv(exe_c, argv_c);
        _exit(127);
    }
    let _ = waitpid(p1, 0, 0);
    return 0;
}

fn ascii_ieq_prefix(s: const u8[:], lit: const u8[:]) -> bool {
    if s.len < lit.len { return false; }
    var i: i64 = 0;
    while i < lit.len {
        var a = s[i];
        if a >= 'A' && a <= 'Z' { a = (a + 32) as u8; }
        if a != lit[i] { return false; }
        i += 1;
    }
    return true;
}
fn validate_url(url: const u8[:]) -> i32 {
    if url.len < 8 || url.len >= 4096 { return 0; }
    let ok = ascii_ieq_prefix(url, "https://") || ascii_ieq_prefix(url, "http://") ||
             ascii_ieq_prefix(url, "ftp://") || ascii_ieq_prefix(url, "file://") ||
             ascii_ieq_prefix(url, "mailto:");
    if !ok { return 0; }
    var i: i64 = 0;
    while i < url.len {
        let c = url[i];
        if c <= 0x20 || c == 0x7F { return 0; }
        i += 1;
    }
    return 1;
}
fn open_url(url: const u8[:]) -> i32 {
    ensure_poll_mem();
    if validate_url(url) == 0 { return -1; }
    let url_c = sys::cstr_alloc(url);
    let xdg_c = sys::cstr_alloc("xdg-open");
    let gio_c = sys::cstr_alloc("gio");
    let open_c = sys::cstr_alloc("open");
    let av1 = calloc(3, 8);
    let av2 = calloc(4, 8);
    if url_c == 0 || xdg_c == 0 || gio_c == 0 || open_c == 0 || av1 == 0 || av2 == 0 { return -1; }
    sys::wr_u64(av1, 0, xdg_c);
    sys::wr_u64(av1, 8, url_c);
    sys::wr_u64(av1, 16, 0);
    sys::wr_u64(av2, 0, gio_c);
    sys::wr_u64(av2, 8, open_c);
    sys::wr_u64(av2, 16, url_c);
    sys::wr_u64(av2, 24, 0);
    let devnull_path = sys::cstr_alloc("/dev/null");
    let mode_rw = sys::cstr_alloc("r+");
    let dn_file = fopen(devnull_path, mode_rw);
    let dn_fd = if dn_file != 0 { fileno(dn_file) } else { -1 };

    let p1 = fork();
    if p1 < 0 { return -1; }
    if p1 == 0 {
        if setsid() < 0 { _exit(126); }
        let p2 = fork();
        if p2 < 0 { _exit(126); }
        if p2 > 0 { _exit(0); }
        reset_child_signals();
        clear_signal_mask();
        if dn_fd >= 0 {
            let _ = dup2(dn_fd, 0);
            let _ = dup2(dn_fd, 1);
            let _ = dup2(dn_fd, 2);
            if dn_fd > 2 { close(dn_fd); }
        }
        execvp(xdg_c, av1);
        execvp(gio_c, av2);
        _exit(127);
    }
    if dn_file != 0 { fclose(dn_file); }
    let _ = waitpid(p1, 0, 0);
    return 0;
}

// ---- env/file/state ----
var g_errname_buf: u8[256] = [0; 256];

fn env_get(name: const u8[:], out_buf: u8[:]) -> i64 {
    if name.len <= 0 || name.len >= 256 || out_buf.len <= 0 { return -1; }
    let nc = sys::cstr_alloc(name);
    if nc == 0 { return -1; }
    let val = getenv(nc);
    free(nc);
    if val == 0 { return -1; }
    var vlen: i64 = 0;
    while vlen < out_buf.len && sys::rd_u8(val, vlen) != 0 { vlen += 1; }
    if vlen > 0 { sys::memmove_out(out_buf[0], val, vlen as u64); }
    return vlen;
}

fn file_read(path: const u8[:], out_buf: u8[:]) -> i64 {
    if path.len <= 0 || path.len >= 1024 || out_buf.len <= 0 { return -1; }
    let pc = sys::cstr_alloc(path);
    if pc == 0 { return -1; }
    let mode = sys::cstr_alloc("rb");
    let f = fopen(pc, mode);
    free(pc);
    free(mode);
    if f == 0 { return -1; }
    let n = fread(out_buf[0], 1, out_buf.len as u64, f);
    fclose(f);
    return n as i64;
}
fn file_read_append(path: const u8[:], out: u8[>..]&) -> i64 {
    if path.len <= 0 || path.len >= 1024 { return -1; }
    let pc = sys::cstr_alloc(path);
    if pc == 0 { return -1; }
    let mode = sys::cstr_alloc("rb");
    let f = fopen(pc, mode);
    free(pc);
    free(mode);
    if f == 0 { return -1; }
    var total: i64 = 0;
    while total < 32768 {
        let ch = fgetc(f);
        if ch < 0 { break; }
        out.push(ch as u8);
        total += 1;
    }
    fclose(f);
    return total;
}

var g_saved_cols: i32 = 0;
var g_saved_rows: i32 = 0;
var g_state_loaded = false;

fn build_state_path(out: u8[>..]&) {
    var tmp: u8[512] = [0; 512];
    let xn = env_get("XDG_STATE_HOME", tmp[..]);
    if xn > 0 && tmp[0] == '/' {
        append_slice(out, tmp[..xn]);
        append_slice(out, "/goosy/window_geometry");
    } else {
        let hn = env_get("HOME", tmp[..]);
        if hn > 0 && tmp[0] == '/' {
            append_slice(out, tmp[..hn]);
            append_slice(out, "/.local/state/goosy/window_geometry");
        } else {
            append_slice(out, "/tmp/.local/state/goosy/window_geometry");
        }
    }
}
fn load_state_if_needed() {
    if g_state_loaded { return; }
    g_state_loaded = true;
    var path: u8[>..] = [];
    build_state_path(path);
    var buf: u8[64] = [0; 64];
    let n = file_read(path[..], buf[..]);
    if n <= 0 { return; }
    let s = buf[..n];
    let c, i10 = parse_uint(s, 0);
    if c < 0 || i10 >= s.len { return; }
    var i1 = i10;
    while i1 < s.len && (s[i1] == ' ' || s[i1] == '\t' || s[i1] == '\n') { i1 += 1; }
    let r, i2 = parse_uint(s, i1);
    if r < 0 { return; }
    if c >= 20 && c <= 500 && r >= 5 && r <= 200 {
        g_saved_cols = c as i32;
        g_saved_rows = r as i32;
    }
}
fn state_load_cols() -> i32 { load_state_if_needed(); return g_saved_cols; }
fn state_load_rows() -> i32 { load_state_if_needed(); return g_saved_rows; }
fn int_to_buf(out: u8[>..]&, v: i64) {
    var tmp: u8[24] = [0; 24];
    var n: i64 = 0;
    var x = v;
    if x == 0 { out.push('0'); return; }
    while x > 0 && n < 24 {
        tmp[n] = ('0' as u8) + ((x % 10) as u8);
        x /= 10;
        n += 1;
    }
    var i = n - 1;
    while i >= 0 {
        out.push(tmp[i]);
        i -= 1;
    }
}
fn state_save_geometry(cols: i32, rows: i32) {
    if cols < 20 || rows < 5 || cols > 500 || rows > 200 { return; }
    var path: u8[>..] = [];
    build_state_path(path);
    // mkdir dir and its parent
    var last: i64 = -1;
    var i: i64 = 0;
    while i < path.len { if path[i] == '/' { last = i; } i += 1; }
    if last > 0 {
        let dir_c = sys::cstr_alloc(path[..last]);
        if dir_c != 0 { let _ = mkdir(dir_c, 493); free(dir_c); }
        var prev: i64 = -1;
        var j: i64 = 0;
        while j < last { if path[j] == '/' { prev = j; } j += 1; }
        if prev > 0 {
            let pdir = sys::cstr_alloc(path[..prev]);
            if pdir != 0 { let _ = mkdir(pdir, 493); free(pdir); }
        }
    }
    let pc = sys::cstr_alloc(path[..]);
    let mode = sys::cstr_alloc("wb");
    let f = fopen(pc, mode);
    free(pc);
    free(mode);
    if f == 0 { return; }
    var line: u8[>..] = [];
    int_to_buf(line, cols as i64);
    line.push(' ');
    int_to_buf(line, rows as i64);
    line.push('\n');
    let _ = fwrite(line[0], 1, line.len as u64, f);
    fclose(f);
}

// ---- epoll loop ----
var g_epfd: i32 = -1;
var g_sigfd: i32 = -1;
var g_ptyfd: i32 = -1;
var g_timerfd: i32 = -1;
var g_pty_events: u32 = EPOLLIN;
var g_terminated: i32 = 0;

fn epoll_ev_ptr() -> u64 { return g_ev_buf; }
var g_ev_buf: u64 = 0;
var g_ep_events: u64 = 0;
var g_sig_buf: u64 = 0;
var g_ts_buf: u64 = 0;
var g_its_buf: u64 = 0;
var g_sigset_buf: u64 = 0;
var g_empty_sigset: u64 = 0;

fn ensure_poll_mem() {
    if g_ev_buf == 0 {
        g_ev_buf = calloc(16, 1);
        g_ep_events = calloc(16 * 12 + 16, 1);
        g_sig_buf = calloc(128, 1);
        g_ts_buf = calloc(2, 8);
        g_its_buf = calloc(4, 8);
        g_sigset_buf = calloc(16, 8);
        g_empty_sigset = calloc(16, 8);
    }
}
fn fill_event(ev: u64, events: u32, data: u64) {
    sys::wr_u32(ev, 0, events);
    sys::wr_u64(ev, 4, data);
}
fn epoll_add(fd: i32, events: u32, data: u64) -> i32 {
    fill_event(g_ev_buf, events, data);
    return epoll_ctl(g_epfd, EPOLL_CTL_ADD, fd, g_ev_buf);
}
fn epoll_mod(fd: i32, events: u32, data: u64) -> i32 {
    fill_event(g_ev_buf, events, data);
    return epoll_ctl(g_epfd, EPOLL_CTL_MOD, fd, g_ev_buf);
}

fn poll_init(wl_fd: i32, pty_fd: i32) -> i32 {
    ensure_poll_mem();
    signal(SIGPIPE, 0);
    g_epfd = epoll_create1(EPOLL_CLOEXEC);
    if g_epfd < 0 { return -1; }
    sys::memset(g_sigset_buf, 0, 128);
    sigemptyset(g_sigset_buf);
    sigaddset(g_sigset_buf, SIGCHLD);
    sigaddset(g_sigset_buf, SIGTERM);
    sigaddset(g_sigset_buf, SIGINT);
    if sigprocmask(SIG_BLOCK, g_sigset_buf, 0) < 0 {
        close(g_epfd); g_epfd = -1; return -1;
    }
    g_sigfd = signalfd(-1, g_sigset_buf, SFD_NONBLOCK | SFD_CLOEXEC);
    if g_sigfd < 0 { close(g_epfd); g_epfd = -1; return -1; }
    if epoll_add(g_sigfd, EPOLLIN, TAG_SIGNAL) < 0 { poll_close(); return -1; }
    if wl_fd >= 0 {
        if epoll_add(wl_fd, EPOLLIN, TAG_WAYLAND) < 0 { poll_close(); return -1; }
    }
    if pty_fd >= 0 {
        g_ptyfd = pty_fd;
        g_pty_events = EPOLLIN;
        if epoll_add(pty_fd, EPOLLIN, TAG_PTY) < 0 { poll_close(); return -1; }
    }
    g_timerfd = timerfd_create(CLOCK_MONOTONIC, TFD_NONBLOCK | TFD_CLOEXEC);
    if g_timerfd >= 0 {
        if epoll_add(g_timerfd, EPOLLIN, TAG_TIMER) < 0 {
            close(g_timerfd); g_timerfd = -1;
        }
    }
    return 0;
}
fn poll_terminated() -> i32 { return g_terminated; }
fn poll_watch_fd(fd: i32, events: u32) -> i32 {
    if g_epfd < 0 || fd < 0 { return -1; }
    fill_event(g_ev_buf, events, ((fd as u64) << 32) | TAG_AUX);
    let r = epoll_ctl(g_epfd, EPOLL_CTL_ADD, fd, g_ev_buf);
    if r < 0 {
        if errno() == 17 { return if epoll_ctl(g_epfd, EPOLL_CTL_MOD, fd, g_ev_buf) == 0 { 0 } else { -1 }; }
        return -1;
    }
    return 0;
}
fn poll_unwatch_fd(fd: i32) {
    if g_epfd >= 0 && fd >= 0 {
        let _ = epoll_ctl(g_epfd, EPOLL_CTL_DEL, fd, 0);
    }
}
fn poll_arm_repeat(delay_ms: i32, interval_ms: i32) {
    if g_timerfd < 0 { return; }
    sys::memset(g_its_buf, 0, 32);
    if delay_ms > 0 && interval_ms > 0 {
        // struct itimerspec: it_interval first, then it_value (the initial delay).
        sys::wr_u64(g_its_buf, 0, (interval_ms / 1000) as u64);
        sys::wr_u64(g_its_buf, 8, ((interval_ms % 1000) as u64) * 1000000);
        sys::wr_u64(g_its_buf, 16, (delay_ms / 1000) as u64);
        sys::wr_u64(g_its_buf, 24, ((delay_ms % 1000) as u64) * 1000000);
    }
    let _ = timerfd_settime(g_timerfd, 0, g_its_buf, 0);
}
fn poll_disarm_repeat() {
    if g_timerfd < 0 { return; }
    sys::memset(g_its_buf, 0, 32);
    let _ = timerfd_settime(g_timerfd, 0, g_its_buf, 0);
}
fn poll_wait(timeout_ms: i32) -> i32 {
    if g_epfd < 0 { return POLL_ERR; }
    if g_ptyfd >= 0 {
        var wanted: u32 = EPOLLIN;
        if pty_has_pending_write() != 0 { wanted |= EPOLLOUT; }
        if wanted != g_pty_events {
            let _ = epoll_mod(g_ptyfd, wanted, TAG_PTY);
            g_pty_events = wanted;
        }
    }
    var n: i32 = 0;
    while true {
        n = epoll_wait(g_epfd, g_ep_events, 16, timeout_ms);
        if n < 0 && errno() == 4 { continue; }
        break;
    }
    if n < 0 { return POLL_ERR; }
    if n == 0 { return POLL_TIMEOUT; }
    var mask: i32 = 0;
    var i: i32 = 0;
    while i < n {
        let e = g_ep_events + ((i as u64) * 12);
        let evs = sys::rd_u32(e, 0);
        let data = sys::rd_u64(e, 4);
        let tag = data & 0xFFFFFFFF;
        if tag == TAG_WAYLAND {
            mask |= POLL_WAYLAND;
        } else if tag == TAG_PTY {
            if evs & EPOLLOUT != 0 { let _ = pty_flush(); }
            if evs & EPOLLIN != 0 { mask |= POLL_PTY; }
            if evs & (EPOLLHUP | EPOLLERR) != 0 { mask |= POLL_PTY_HUP; }
        } else if tag == TAG_SIGNAL {
            while read_c(g_sigfd, g_sig_buf, 128) == 128 {
                let signo = sys::rd_u32(g_sig_buf, 0);
                if signo == 15 || signo == 2 { g_terminated = 1; }
                mask |= POLL_SIGNAL;
            }
        } else if tag == TAG_TIMER {
            var exp: u8[8] = [0; 8];
            while read(g_timerfd, exp[0], 8) == 8 {
            }
            mask |= POLL_TIMER;
        } else if tag == TAG_AUX {
            mask |= POLL_AUX;
        }
        i += 1;
    }
    return mask;
}
fn poll_close() {
    if g_timerfd >= 0 { close(g_timerfd); g_timerfd = -1; }
    if g_sigfd >= 0 { close(g_sigfd); g_sigfd = -1; }
    if g_epfd >= 0 { close(g_epfd); g_epfd = -1; }
}
fn poll_detach_pty() {
    if g_epfd >= 0 && g_ptyfd >= 0 {
        let _ = epoll_ctl(g_epfd, EPOLL_CTL_DEL, g_ptyfd, 0);
        g_ptyfd = -1;
    }
}
fn time_monotonic_ns() -> i64 {
    ensure_poll_mem();
    if clock_gettime(CLOCK_MONOTONIC, g_ts_buf) != 0 { return 0; }
    let sec = sys::rd_u64(g_ts_buf, 0) as i64;
    let nsec = sys::rd_u64(g_ts_buf, 8) as i64;
    return sec * 1000000000 + nsec;
}
