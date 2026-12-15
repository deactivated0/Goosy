# Changelog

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
- Idle RSS: 11.4 MB (from 32.2 MB 0.2 Pixman baseline).
- Cold startup: 5.1 ms exec → first Wayland request.
- Idle CPU: 0 ticks over 2 s.
- Engine benchmarks: 73 MB/s plain, 54 MB/s SGR, 1,600,000 scrollback lines/s.

### Added
- Pure Goose security/fuzz/stress test suite (`tests/test_security_goose.goose`).
- GOOSY_CAPTURE_PATH framebuffer capture for screenshot generation.
- Build wrapper `scripts/cc-wrapper.sh` with `-O3 -march=native -fno-plt`
  and `-Wl,--export-dynamic`.

### Known limitations
- Hardware Vulkan and OpenGL ES backends are not ported; all renderer modes use the
  pure Goose Pixman backend.
- LTO is not enabled (link fails on Goose runtime symbols `gs_abort`/`gs_idxfail`);
  PGO is not implemented.
- `TERM_PROGRAM_VERSION` bumped to `2.0.0`.

## 0.2.0 and earlier
See the README and repository history.
