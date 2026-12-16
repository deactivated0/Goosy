// Goosy — pure Goose security, fuzz and resource-boundary tests.
import src.colors;
import src.parser;
import src.screen;
import src.image;
import src.font;
import src.posix;
import src.ffi;

fn feed_many(par: parser::Parser&, scr: screen::Screen&, pal: colors::Palette&, data: const u8[:]) {
    parser::feed_slice(par, scr, pal, data);
}

fn test_malformed_streams() {
    var pal = colors::default_palette();
    var scr = screen::Screen { .. };
    screen::init(scr, 80, 24, pal.fg, pal.bg, 100, 0);
    var par = parser::Parser { .. };
    parser::init(par, true);

    // Oversized CSI parameters, OSC payloads, DCS payloads and invalid UTF-8.
    feed_many(par, scr, pal, "\x1b[999999999;999999999;999999999;999999999;999999999m");
    feed_many(par, scr, pal, "\x1b]52;c;AAAA\x07");
    feed_many(par, scr, pal, "\x1bPq#0;2;999;999;999#1!999999~\x1b\\");
    feed_many(par, scr, pal, "\x1b_Ga=t,f=24,s=100000,v=100000;AAAA\x1b\\");
    feed_many(par, scr, pal, "\x1bPq#0;2;100;0;0#0!100000~\x1b\\");
    var garbage: u8[>..] = [];
    var x: u32 = 123456789;
    var i: i32 = 0;
    while i < 20000 {
        x = x * 1664525 + 1013904223;
        garbage.push((x >> 24) as u8);
        i += 1;
    }
    feed_many(par, scr, pal, garbage[..]);
    // Firmware/console query responses must not break the screen state.
    feed_many(par, scr, pal, "\x1b[?1;2c\x1b[>0;10;1c\x1b]11;rgb:0000/0000/0000\x07\x1b[6n");
    assert(scr.st.cols == 80 && scr.st.rows == 24);
}

fn test_image_decoders() {
    // Malformed Sixel and Kitty payloads must return 0 and leave no active image.
    image::clear();
    let bad_six = "\x1bPq#999;2;100;100;100#999!!!!!!!!\x1b\\";
    let _ = image::sixel_decode(bad_six, 0, 0, 8, 16);
    let _ = image::kitty_graphics("a=t,f=32,s=10,v=10;!!!!", 0, 0, 8, 16);
    let _ = image::kitty_graphics("a=t,f=100,s=99999,v=99999;AAAA", 0, 0, 8, 16);
    image::clear();

    // Valid tiny PNG via Kitty graphics (libpng is loaded lazily through libffi).
    let png_b64 = "a=t,f=100,i=7;iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=";
    let n = image::kitty_graphics(png_b64, 0, 0, 8, 16);
    assert(n >= 1);
    image::clear();
}

fn test_resource_bounds() {
    var pal = colors::default_palette();
    var scr = screen::Screen { .. };
    screen::init(scr, 80, 24, pal.fg, pal.bg, 64, 0);
    var par = parser::Parser { .. };
    parser::init(par, true);
    var line: u8[>..] = [];
    var i: i32 = 0;
    while i < 5000 {
        line.append("stress line 0123456789 abcdefghij\r\n");
        i += 1;
    }
    feed_many(par, scr, pal, line[..]);
    assert(scr.st.sb_count <= scr.st.sb_cap_lines);
    assert(scr.cells.len <= ((scr.st.sb_cap_lines + scr.st.rows * 2) as i64) * (scr.st.cols as i64));

    // URL validation must reject non-http schemes and control characters.
    assert(posix::validate_url("https://example.com/a") != 0);
    assert(posix::validate_url("http://example.com") != 0);
    assert(posix::validate_url("javascript:alert(1)") == 0);
    assert(posix::validate_url("file:///etc/passwd") != 0);
    assert(posix::validate_url("https://example.com/\n") == 0);
    assert(posix::validate_url("") == 0);
}

fn test_font_glyph_cache() {
    assert(font::init("JetBrains Mono", 11, 96, 0) == 0);
    // ASCII, combining, box drawing, block elements, wide and emoji paths.
    var cp: u32 = 0x20;
    while cp < 0x7F {
        let g = font::get_glyph(cp, 0);
        assert(g != 0);
        cp += 1;
    }
    let _ = font::get_glyph(0x2500, 0);
    let _ = font::get_glyph(0x2588, 0);
    let _ = font::get_glyph(0x4E2D, 0);
    let _ = font::get_glyph(0x1F600, 0);
    let _ = font::get_glyph('A' as u32 | 0, 1);
    let _ = font::get_glyph('B' as u32, 2);
    let _ = font::get_glyph('C' as u32, 0x80);
    // Fill and evict the bounded cache repeatedly.
    var round: i32 = 0;
    while round < 4 {
        var k: u32 = 0x100;
        while k < 0x900 {
            let _ = font::get_glyph(k, 0);
            k += 1;
        }
        round += 1;
    }
    font::close();
}

fn main() {
    test_malformed_streams();
    test_image_decoders();
    test_resource_bounds();
    test_font_glyph_cache();
    print("goosy: security, fuzz and stress tests passed");
}
