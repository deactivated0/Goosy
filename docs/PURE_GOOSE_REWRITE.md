# Goosy 2.0 — Pure Goose Rewrite

Goosy 2.0 removes the entire C99 native bridge. The repository now contains only
Goose sources, generated Goose protocol tables, shell/Python maintenance scripts,
and documentation. The build compiles no C files.

## Before / After

| Layer | Goosy 0.2 | Goosy 2.0 |
|:---|:---|:---|
| PTY, epoll, signalfd, CLI | `native/goosy_pty.c`, `goosy_poll.c` | `src/posix.goose` (libc extern) |
| Wayland client | `native/goosy_wayland.c` + generated C | `src/wayland.goose` + `src/wlproto.goose` |
| Input | `native/goosy_xkb.c` | `src/xkb.goose` (libxkbcommon extern) |
| Fonts | `native/goosy_font.c` | `src/font.goose`, lazy `src/fc.goose` |
| Renderer | Pixman + OpenGL ES + Vulkan C | `src/render.goose` (Pixman FFI) |
| Images | `native/goosy_image.c` | `src/image.goose`, lazy `src/png.goose` |
| Parser/screen fast paths | C helpers | pure Goose (`src/parser.goose`, `src/screen.goose`) |

## Direct FFI model

- All system libraries are declared with Goose `extern "libname"` bindings and called
  directly; no wrapper C shim is generated or maintained.
- Fontconfig, libpng and libffi use `dlopen`/`dlsym` and a small libffi call bridge in
  `src/libffi.goose` (needed because Goose cannot call indirect function pointers).
- Wayland listener callbacks run from C and need Goosy entry points; the build wrapper
  passes `-Wl,--export-dynamic` so those exported Goose functions are visible.
- Wayland protocol opcodes and listener layouts are generated at development time by
  `scripts/gen_wl_proto.py`. `wayland-scanner` is not needed to build.

## Performance results

Measured on the same machine as the 0.2 baseline (AMD Ryzen 5 3600, Artix Linux,
labwc, 1024×640 window):

| Metric | Target | Result |
|:---|---:|---:|
| Idle RSS | ≤ 15 MB | **11.4 MB** |
| Cold startup (exec → first Wayland request) | ≤ 25 ms | **5.1 ms** |
| Idle CPU | 0% | **0 ticks / 2 s** |
| Plain throughput | ≥ 65 MB/s | **73 MB/s** |
| SGR throughput | — | **54 MB/s** |
| Scrollback | ≥ 550,000 lines/s | **1,600,000 lines/s** |

## Tests

`scripts/test.sh` runs:

1. `tests/test_goosy.goose` — engine, Unicode width, kitty keyboard, selection,
   scrollback, resize/zoom, reflow, config/shortcut compatibility.
2. `tests/test_security_goose.goose` — malformed escape streams, random fuzz input,
   malformed Sixel/Kitty/PNG decoding, scrollback bounds, URL validation, glyph-cache
   stress and fallback faces.
3. `benchmarks/benchmark_engine.goose` — plain, SGR and scrollback throughput.

Additional manual smoke test: run Goosy under labwc, verify PTY shell, fastfetch,
truecolor/Unicode rendering, and capture screenshots via `scripts/generate_screenshots.py`.

## Known gaps

- **GPU backends**: Vulkan and OpenGL ES were not reimplemented in Goose. Their C
  implementations were deleted with `native/`; `--renderer=vulkan` and
  `--renderer=opengl` fall back to the pure Goose Pixman renderer. This is the main
  remaining gap against the original port list.
- **LTO/PGO**: an LTO link fails with undefined `gs_abort`/`gs_idxfail` from the Goose
  runtime; PGO is not wired into the build. `-O3 -march=native -fno-plt` is enabled.
- **SGR throughput** (54 MB/s) is lower than the old C fast path because the hot loop is
  now pure Goose; plain throughput and scrollback exceed targets.
