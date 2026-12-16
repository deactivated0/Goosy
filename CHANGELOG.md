# Changelog

## 2.0.0 — Optimization pass (pure Goose)

Measured against the original pure Goose 2.0 commit on the same host (AMD Ryzen 5 3600,
Artix Linux, labwc). Host load varied from ~4 to ~12 during measurements; see
`BENCHMARK_REPORT.md` for the complete before/after table and caveats.

### Optimizations
- **Parser fast path** (`src/parser.goose`): hoisted columns/autowrap/style template and
  cursor into locals, added an inner printable-run loop, reordered range checks and
  skipped wide-cell boundary cleanup when `Screen.has_wide_cells` is false.
- **SGR fast path**: parses simple `ESC [ digits/; : m` sequences directly instead of
  pushing every escape byte through the generic DSP state machine, then calls the
  existing SGR engine.
- **Bulk cell operations** (`src/screen.goose`): scrollback row copies, cell range
  copies and repeated blank-row fills use libc `memcpy` with a cached blank-row template
  (chunked to at most 512 cells). Pointer acquisition uses `memchr` through a typed
  `Cell &` extern. Hot helper functions use Goose `inline fn` to avoid passing the large
  `Screen` struct field-by-field on every scroll.
- **Lazy HarfBuzz** (`src/hb.goose`, `src/font.goose`): removed the eager HarfBuzz extern
  binding; HarfBuzz is loaded with libc `dlopen`/`dlsym` and called through libffi only
  when combining/ligature shaping is first needed. Fixed the glyph-info pointer handling.
- **Binary size** (`scripts/cc-wrapper.sh`): switched to `-Os` with loop/SLP
  vectorization, no stack protector, no unwind tables, function/data sections with
  `--gc-sections`, `--build-id=none`, `--export-dynamic` for Wayland callbacks and `-s`.
  `scripts/build.sh`/`scripts/test.sh` use the relative wrapper path so the runtime object
  cache is rebuilt with the same flags.

### Results (before → after)
- Binary: 526,616 B → **387,200 B** (378 KiB; meets ≤400 KB target).
- Idle RSS: ~11.4–11.7 MB → **~10.5–11.0 MB**; idle PSS ~4.3–4.7 MB → **~4.0–4.5 MB**;
  0 CPU ticks over 5 s, no extra wakeups while idle.
- Plain engine throughput: ~75.5 MB/s median → **95 MB/s median** in a 10-run interleaved
  test at load average ~12 (90–102 MB/s; 119–142 MB/s observed at lighter load).
- SGR engine throughput: ~56 MB/s median → **88 MB/s median** (86–94 MB/s at heavy load;
  90–125 MB/s observed at lighter load; SGR payload is 6.0 MB per 5 MB benchmark label).
- Scrollback: ~1.62M lines/s → **~1.70M lines/s** median (1.32–2.00M).
- Startup (30 runs, strace execve→first Wayland sendmsg): baseline median 5.406 ms
  (p95 6.350 ms), optimized median 5.560 ms (p95 7.916 ms) at load average 11.9;
  isolated runs were ~5.0 ms vs ~5.2 ms. Startup is dominated by dynamic loading,
  FreeType/font setup, Wayland connect and Goose stack mappings; the ≤2 ms target was
  not met.
- Targets not met: startup ≤2 ms, idle RSS ≤7 MB, idle PSS ≤3 MB, throughput ≥200 MB/s.
  These require changes to shared-library loading/window buffer sizing or a compact Cell
  layout, and must not break features or correctness.
- Foot, Alacritty, Kitty and Konsole were not installed; no new same-host competitor
  benchmarks could be run.

## 2.0.0 — Pure Goose rewrite

This is a major rewrite. Every handwritten C/C++ implementation file, header and native
bridge (`native/`) was removed. Goosy is now a 100% pure Goose application with direct
FFI to system libraries.

### Changed
- Rewrote PTY, `epoll`/`signalfd`, CLI and state management in `src/posix.goose`.
- Rewrote the Wayland client (xdg-shell, shm, seats, keyboard, pointer, touch, clipboard,
  primary selection, fractional scale, viewporter, cursor, decorations) in
  `src/wayland.goose`; protocol tables are generated at dev time into `src/wlproto.goose`.
- Rewrote libxkbcommon bindings in `src/xkb.goose`.
- Rewrote the font engine (FreeType2 + HarfBuzz, glyph cache, fallbacks, ligatures) in
  `src/font.goose`. Fontconfig is loaded lazily through `libffi` (`src/fc.goose`).
- Rewrote Sixel and Kitty graphics decoding in `src/image.goose`; PNG is decoded via
  lazy `libpng` (`src/png.goose`).
- Rewrote the software renderer in `src/render.goose` using Pixman FFI.
- Replaced parser and screen C fast paths with pure Goose implementations.
- Deleted `native/` (C sources, headers and generated protocol C) and all C tests.

### Performance
- Idle RSS: ~10.8 MB optimized (~11.4 MB original 2.0; from 32.2 MB 0.2 Pixman baseline).
- Cold startup: 5.56 ms median exec → first Wayland request (30 runs, load ~12; ~5.0 ms isolated).
- Idle CPU: 0 ticks over 2 s.
- Engine benchmarks: 95 MB/s plain, 88 MB/s SGR, 1.70M scrollback lines/s (optimized; original 2.0 was 73 MB/s, 54 MB/s, 1.6M).

### Added
- Pure Goose security/fuzz/stress test suite (`tests/test_security_goose.goose`).
- GOOSY_CAPTURE_PATH framebuffer capture for screenshot generation.
- Build wrapper `scripts/cc-wrapper.sh` (now `-Os` + vectorization + size linker flags).

### Known limitations
- Hardware Vulkan and OpenGL ES backends are not ported; all renderer modes use the
  pure Goose Pixman backend.
- LTO is not enabled (link fails on Goose runtime symbols `gs_abort`/`gs_idxfail`);
  PGO is not implemented.
- `TERM_PROGRAM_VERSION` bumped to `2.0.0`.

## 0.2.0 and earlier
See the README and repository history.
