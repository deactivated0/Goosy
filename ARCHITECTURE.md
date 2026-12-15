# Goosy — Architecture

Goosy 2.0 is **100% pure Goose** with direct FFI to system libraries. There are no
handwritten C/C++ implementation files, headers or native bridges.

```
+-----------------------------------------------------------------------+
|                       Goosy (100% pure Goose)                         |
|  goosy.goose: epoll event loop, PTY batching, resize & input routing  |
|  src/parser.goose  -> VT100/VT220/ECMA-48 state machine + ASCII path  |
|  src/screen.goose  -> root struct Screen (cells, alt, scrollback)     |
|  src/utf8.goose    -> streaming UTF-8 decoder + wide/combining width  |
|  src/colors.goose  -> 16/256/24-bit palette + hex parser               |
|  src/input.goose   -> keysym -> VT sequences, shortcuts, mouse, paste |
|  src/config.goose  -> zero-heap TOML/INI parser                        |
|  src/renderer.goose-> per-row damage-tracked render coordinator        |
+-----------------------------------------------------------------------+
                |  direct extern FFI (libc, Wayland, Pixman, ...)
+-----------------------------------------------------------------------+
|  src/posix.goose   -> PTY, epoll, signalfd, polling, CLI, URL checks   |
|  src/wlproto.goose -> generated protocol opcodes/listener tables       |
|  src/wayland.goose -> wl_display, wl_shm, seats, input, clipboard     |
|  src/xkb.goose     -> libxkbcommon keymap & UTF-8 translation          |
|  src/font.goose    -> FreeType2 + HarfBuzz shaping + bounded cache     |
|  src/fc.goose      -> lazy Fontconfig (dlopen/dlsym + libffi)          |
|  src/render.goose  -> Pixman software compositing + damage union       |
|  src/image.goose   -> Sixel + Kitty graphics (lazy libpng for PNG)     |
|  src/libffi.goose  -> libffi bridge for dlopen'd libraries             |
+-----------------------------------------------------------------------+
```

## Direct FFI model
- `src/ffi.goose` is a pure Goose facade over the modules above; no C shim is compiled.
- External symbols are declared with Goose `extern "libname"` and resolved dynamically.
- Fontconfig, libpng and libffi are loaded with `dlopen`/`dlsym`; libffi is used only
  because Goose cannot call indirect function pointers.
- `scripts/cc-wrapper.sh` adds `-O3 -march=native -fno-plt` and `-Wl,--export-dynamic`
  so Wayland listener callbacks can enter exported Goose functions.
- Wayland protocol tables are generated at dev time (`scripts/gen_wl_proto.py`) into
  `src/wlproto.goose`; building does not require `wayland-scanner`.

## Goose Memory Model Alignment
- Goose has no heap allocator, GC or destructors; dynamic arrays live on statically
  assigned data stacks.
- `screen::Screen` is a `root struct` owning independent resizable arrays (`cells`,
  `alt_cells`, `sb_cells`, `dirty_rows`, `tab_stops`, `reply_buf`) in `main()`.
- Each `Cell` is a compact packed value; viewport and scrollback remain bounded.
- Fixed-size stack buffers (`pty_buf`, `clip_buf`) prevent per-event allocation churn.
- Raw C memory blocks (Wayland state, glyph bitmaps, libffi arguments) are allocated
  through libc `malloc`/`calloc` and explicitly freed.

## Event-Driven Zero-Idle-CPU Loop
1. Flush pending Wayland requests (`wl_display_dispatch_pending` + `wl_display_flush`).
2. Block indefinitely in `epoll_wait(..., -1)` on the Wayland fd, PTY master and
   `signalfd` (`SIGCHLD`, `SIGTERM`, `SIGINT`).
3. On PTY readiness, batch up to 4 non-blocking 16 KiB reads before rendering.
4. Repaint dirty rows, accumulate one damage rectangle in `src/render.goose`, and submit
   via `wl_surface_damage_buffer` + `wl_surface_frame`.

## Rendering
- Pure Goose software backend uses direct Pixman FFI (`wl_shm` buffers), damage union,
  procedural box/block glyphs, truecolor, underlines, cursor and image blitting.
- Vulkan and OpenGL ES backends are not ported in 2.0; all renderer selections use the
  software backend. See `docs/PURE_GOOSE_REWRITE.md`.

## Security Controls
- **Bounded parser buffers**: `MAX_PARAMS = 16`, `MAX_OSC = 512`, parameter clamping.
- **UTF-8 validation**: rejects overlong encodings, surrogates and `> U+10FFFF`.
- **OSC 52**: disabled by default (`allow_osc52 = false`).
- **Clipboard paste**: strips `NUL` and raw `ESC` to prevent bracketed-paste breakout.
- **Dimension guards**: `MAX_COLS = 512`, `MAX_ROWS = 256`, overflow-checked sizes.
- **URL validation**: only http/https/ftp/file/mailto schemes without control chars.
- **Image decoding**: bounded Sixel/Kitty payloads and validated PNG dimensions.
