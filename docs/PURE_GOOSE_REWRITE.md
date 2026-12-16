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
| Binary size | ≤ 400 KB | **387,200 B** (378 KiB) |
| Idle RSS | ≤ 7 MB | **~10.8 MB** (not met) |
| Idle PSS | ≤ 3 MB | **~4.3 MB** (not met) |
| Cold startup (exec → first Wayland request) | ≤ 2 ms | **5.56 ms median**, p95 7.92 ms (30 strace runs; not met) |
| Idle CPU | 0% | **0 ticks / 5 s, 0 wakeups** |
| Plain throughput | ≥ 200 MB/s | **95 MB/s median** (90–102 heavy load; 119–142 light) |
| SGR throughput | ≥ 200 MB/s | **88 MB/s median** (86–94 heavy load; 90–125 light; 6.0 MB actual payload) |
| Scrollback | — | **1.70M lines/s** (1.32M–2.00M) |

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
  runtime; PGO was evaluated and not retained (no reliable gain at `-Os`). The wrapper
  now builds with `-Os` + loop/SLP vectorization, `-march=native -fno-plt`, size linker
  flags and a stripped executable (387,200 B).
- **Optimization pass**: parser/SGR fast paths, libc `memcpy` cell/scrollback bulk
  operations with a cached blank-row template, lazy HarfBuzz via libffi, and inlined hot
  screen helpers. See `CHANGELOG.md` and `BENCHMARK_REPORT.md` for measurements.
- **Remaining targets**: startup ≤2 ms, idle RSS ≤7 MB, idle PSS ≤3 MB and throughput
  ≥200 MB/s are not met; the dominant costs are dynamic library loading/FreeType startup,
  the shared window buffer/shared libraries, and per-line scrollback+row clearing copies.
