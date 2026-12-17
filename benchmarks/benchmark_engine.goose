import src.colors;
import src.parser;
import src.screen;
import src.ffi;

fn make_sample_text(len: i32) -> u8[>..] {
    var out: u8[>..] = [];
    let line = "The quick brown fox jumps over the lazy dog 0123456789! Regular line output.\r\n";
    let reps = len / 80;
    for _ in 0..reps {
        out.append(line);
    }
    return out;
}

fn make_sample_sgr(len: i32) -> u8[>..] {
    var out: u8[>..] = [];
    let sgr_line = "\x1b[38;2;120;200;255;48;2;20;30;40;1mBoldColor\x1b[0m \x1b[4:3m\x1b[58;2;255;100;50mCurly\x1b[59m\x1b[24m text.\r\n";
    let reps = len / 80;
    for _ in 0..reps {
        out.append(sgr_line);
    }
    return out;
}

fn make_sample_tui(len: i32) -> u8[>..] {
    var out: u8[>..] = [];
    let line = "\x1b[48;5;236m\x1b[38;5;252m File  Edit  View  Search  Terminal  Help \x1b[0m\r\n\x1b[38;5;75m active.go \x1b[0m 12:34  status: \x1b[32mready\x1b[0m  cpu 12%  mem 34%  \x1b[7m[0]\x1b[0m\r\n";
    let reps = len / (line.len as i32);
    for _ in 0..reps {
        out.append(line);
    }
    return out;
}

fn make_sample_unicode(len: i32) -> u8[>..] {
    var out: u8[>..] = [];
    let line = "\x1b[36m│\x1b[0m \x1b[32m✓\x1b[0m café résumé naïve 中文 日本語 한국어 \x1b[33m★\x1b[0m 😀 🚀 📋 ✅ │ ─ ┌ ┐ └ ┘ █ ▓ ▒ ░\r\n";
    let reps = len / (line.len as i32);
    for _ in 0..reps {
        out.append(line);
    }
    return out;
}

fn ml(label: const u8[:], data: const u8[:], reps: i32) {
    var pal = colors::default_palette();
    var scr = screen::Screen { .. };
    screen::init(scr, 120, 40, pal.fg, pal.bg, 4000, 0);
    var par = parser::Parser { .. };
    parser::feed_slice(par, scr, pal, data);
    let t0 = ffi::time_monotonic_ns();
    for _ in 0..reps {
        parser::feed_slice(par, scr, pal, data);
    }
    let t1 = ffi::time_monotonic_ns();
    let total = (data.len as i64) * (reps as i64);
    let ns = if t1 > t0 { t1 - t0 } else { 1 };
    let mbps = (total * 1000000000) / ns / 1000000;
    // Validate terminal state after full processing.
    let c = screen::visible_cell(scr, 0, 0);
    let valid = scr.st.cols == 120 && scr.st.rows == 40 && c.cp != 0;
    print(label, ": ", ns / 1000000, " ms (", mbps, " MB/s, ", if valid { 1 } else { 0 }, ")");
}

fn main() {
    let plain_data = make_sample_text(500000);
    let sgr_data = make_sample_sgr(500000);
    let tui_data = make_sample_tui(500000);
    let uni_data = make_sample_unicode(500000);

    print("BENCHMARK_RESULTS:");
    ml("Plain throughput (5 MB)", plain_data[..], 10);
    ml("ANSI-heavy SGR throughput (5 MB)", sgr_data[..], 10);
    ml("Realistic TUI throughput (5 MB)", tui_data[..], 10);
    ml("Unicode throughput (5 MB)", uni_data[..], 10);

    var pal = colors::default_palette();
    var scr = screen::Screen { .. };
    screen::init(scr, 120, 40, pal.fg, pal.bg, 4000, 0);
    let t4 = ffi::time_monotonic_ns();
    for _ in 0..50000 {
        screen::scroll_up(scr, 0, scr.st.rows - 1, 1);
    }
    let t5 = ffi::time_monotonic_ns();
    let s_ns = if t5 > t4 { t5 - t4 } else { 1 };
    let s_lps = (50000 * 1000000000) / s_ns;
    let c2 = screen::visible_cell(scr, 0, 0);
    let s_valid = scr.st.cols == 120 && scr.st.rows == 40 && c2.cp == 0x20;
    print("Scroll 50k lines: ", s_ns / 1000, " us (", s_lps, " lines/s, ", if s_valid { 1 } else { 0 }, ")");
}
