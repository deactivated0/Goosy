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
| Binary size | ≤ 200 KiB | **403,576 B** (394 KiB; not met) |
| Idle RSS | ≤ 4 MB | **3,112 kB (~3.0 MiB)** |
| Idle PSS | ≤ 1.5 MB | **1,000 kB (~0.98 MiB)** |
| Cold startup (Popen → first Wayland request) | ≤ 1 ms | **0.855 ms median**, min 0.765 ms; strace exec→sendmsg was 2.93 ms in an earlier pass |
| Idle CPU | 0% | **0 ticks / 5 s, 0 wakeups** |
| Plain throughput (5 MB) | ≥ 1 GB/s | **945 MB/s** latest run (observed ~0.73–1.05 GB/s with host load) |
| ANSI-heavy SGR throughput (5 MB) | ≥ 1 GB/s | **389 MB/s** (not met) |
| Realistic TUI / Unicode workloads | — | **430 MB/s / 71 MB/s** |
| Scroll 50k lines | — | **~5.0M lines/s** (~10 ms; noisy host) |

## Tests

`scripts/test.sh` runs:

1. `tests/test_goosy.goose` — engine, Unicode width, kitty keyboard, selection,
   scrollback, resize/zoom, reflow, config/shortcut compatibility.
2. `tests/test_security_goose.goose` — malformed escape streams, random fuzz input,
   malformed Sixel/Kitty/PNG decoding, scrollback bounds, URL validation, glyph-cache
   stress and fallback faces.
3. `benchmarks/benchmark_engine.goose` — plain, ANSI-heavy SGR, realistic TUI, Unicode and scrolling throughput with validation.

Additional manual smoke test: run Goosy under labwc, verify PTY shell, fastfetch,
truecolor/Unicode rendering, and capture screenshots via `scripts/generate_screenshots.py`.

## Known gaps

- **GPU backends**: Vulkan and OpenGL ES were not reimplemented in Goose. Their C
  implementations were deleted with `native/`; `--renderer=vulkan` and
  `--renderer=opengl` fall back to the pure Goose Pixman renderer. This is the main
  remaining gap against the original port list.
- **LTO/PGO**: an LTO link fails with undefined `gs_abort`/`gs_idxfail` from the Goose
  runtime; PGO was evaluated and not retained (no reliable gain at `-Os`). The wrapper
  builds with Clang `-Oz`, `-march=native -fno-plt`, size linker flags and a stripped
  executable (403,576 B in the pass 4 build).
- **Optimization pass**: parser/SGR fast paths, libc `memcpy` cell/scrollback bulk
  operations with a cached blank-row template, lazy HarfBuzz via libffi, and inlined hot
  screen helpers. See `CHANGELOG.md` and `BENCHMARK_REPORT.md` for measurements.
- **Remaining targets**: binary ≤200 KiB and ≥1 GB/s throughput on ANSI/TUI/Unicode
  workloads are not met. Idle RSS/PSS targets are met (~3.0 MiB / ~0.98 MiB), and the
  Popen-to-first-request probe is ~0.86 ms; the strace exec-to-sendmsg figure was not
  re-measured this pass. Unicode throughput is limited by per-codepoint width/screen
  calls; SGR/TUI by escape parsing. Binary size grew with inlined parser fast paths.
