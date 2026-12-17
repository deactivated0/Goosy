# Goosy Empirical Benchmark Report (Merged History)

This report merges the historical Goosy 0.2 measurements with the current Goosy 2.0
measurements. Raw data is in [`benchmarks/benchmark_results.json`](benchmarks/benchmark_results.json).
No numbers are estimated or fabricated.

## Hardware & Environment
- **Operating System:** Linux 7.3.4-1-cachyos (x86_64)
- **CPU:** AMD Ryzen 5 3600 6-Core Processor (12 threads)
- **RAM:** 24 GB
- **Display Server:** Native Wayland (`wayland-0`), labwc 0.20.3
- **GPU:** AMD Radeon RX 590 FATBOY 8GB (RADV Vulkan / OpenGL ES)
- **Compiler:** Goose v2026.4; final pass uses Clang `-Oz` through `scripts/cc-wrapper.sh` (`goose build -O0`, `--as-needed`, `--gc-sections`, dynamic-list exports, stripped, only libc linked). Pass 2 used GCC `-O2`.
- **Date:** 2026-12-16

## Measurement Methods
- **Memory (all rows):** `/proc/$PID/status` or `smaps_rollup` after settling.
- **Idle CPU:** `/proc/$PID/stat` user + system ticks and context switches over 5000 ms.
- **Startup 0.2 / competitors:** median of 5 cold/warm runs spawning `true`.
- **Startup 2.0:** strace time from `execve` to the first Wayland `sendmsg` on labwc.
  This is a different method. Do not read it as a direct speedup over the 5-run median.
- **Throughput 0.2 / competitors:** 10.0 MB truecolor + plain payload, verified drain
  with `\033[c` Primary Device Attributes synchronization.
- **Throughput 2.0:** 5 MB in-repo engine benchmark (`benchmarks/benchmark_engine.goose`),
  10 runs pinned to one CPU core. This is an in-memory parser/renderer measure, not
  end-to-end PTY streaming. The SGR benchmark label is 5 MB, but its payload is 6.0 MB
  per pass.

---

## Optimization Pass 4 — Pure-Goose Unicode / SGR / Deferred-Clear Pass (2026-12-17)

Measured on the same host during a noisy period (load average ~2-5; other CPU-heavy
processes present), so throughput values vary between runs.

| Metric | Pass 3 | Pass 4 | Target | Status |
|:---|:---:|:---:|:---:|:---:|
| Binary size | 272,504 B | **403,576 B (394 KiB)** | ≤200 KiB | Not met |
| Cold startup (Popen → first Wayland request probe, median) | 5.56 ms (old probe) | **0.855 ms** (min 0.765) | ≤1 ms | Met by this probe; strace exec→sendmsg was 2.93 ms in pass 3 and was not re-measured |
| Idle RSS | 5,996 kB | **3,112 kB (~3.0 MiB)** | ≤4 MB | **Met** |
| Idle PSS | 2,362 kB | **1,000 kB (~0.98 MiB)** | ≤1.5 MB | **Met** |
| Idle CPU / wakeups | 0 ticks / 5 s | not re-measured this pass; event loop unchanged, lazy XKB retained | 0% | Previously verified 0 ticks, 0 ctx switches |
| Plain ASCII throughput (5 MB) | 625 MB/s | **945 MB/s** in final suite run (observed range ~0.73-1.05 GB/s under host load) | ≥1 GB/s | Not consistently met |
| ANSI-heavy SGR throughput (5 MB) | 208 MB/s label | **389 MB/s** | ≥1 GB/s | Not met |
| Realistic TUI workload (5 MB) | — | **430 MB/s** | — | New workload |
| Unicode/emoji workload (5 MB) | — | **71 MB/s** | — | New workload |
| Scroll 50k lines | 25M lines/s | **~5.0M lines/s** (~10 ms) | — | Deferred-clear design; slower under current noisy load |

### Optimizations applied in pass 4
- **Parser fast loop:** SGR parameter parsing moved inside the ground-state printable
  loop, with a specialized fast path for `38/48/58;2;R;G;B`, `38/48/58;5;n`, empty and
  single parameters, and a fallback that restores previous style on failure.
- **UTF-8 fast path:** 2/3/4-byte UTF-8 decoding (with overlong, surrogate and range
  validation) is inlined into the ground-state fast loop; invalid or incomplete
  sequences fall back to the generic byte/decoder path. Common wide/narrow Unicode
  ranges added to `utf8::cell_width`.
- **Deferred blank-row clearing:** rows mark stale cells as deferred default (`row_blank`
  1) or mixed-style (`row_blank` 2); scroll, erase and fast-path writes skip full-row
  memset when the row is deferred default, and the renderer materializes live rows each
  frame. Mixed rows support `w0`-only writes for default-style cells and full-cell
  overwrite plus tail clear for styled cells.
- **Styled fast path:** independent `w0_base`, split wide/non-wide loops, `tail_default`
  writes, and core pointer/local refresh after Unicode writes.
- **Benchmark engine:** rewritten with nanosecond timing and plain, ANSI-heavy SGR,
  realistic TUI, Unicode and scrolling workloads with state validation.
- **Tests:** `./scripts/test.sh` passes engine, security/fuzz and benchmark suites.

### Why targets remain unmet / architectural limits
- **Binary ≤200 KiB / ≤300 KiB:** not met. Parser inlining (SGR + UTF-8 fast loops),
  `inline` SGR helpers and specialized Goose code grew the stripped binary to 403,576 B
  (text ~425 KiB including runtime/rodata in the final link). Shrinking below 200 KiB
  needs source-level deduplication or a non-inline split with accepted throughput cost.
- **≥1 GB/s throughput:** plain ASCII approaches/exceeds 1 GB/s only under lighter host
  load; latest suite run was 945 MB/s. ANSI/SGR/TUI are ~0.36-0.45 GB/s and Unicode is
  ~0.07 GB/s because per-escape SGR dispatch and per-codepoint screen/width calls still
  dominate. These are in-memory engine numbers, not end-to-end PTY/rendering throughput.
- **Unicode:** inlining UTF-8 decode raised Unicode throughput from ~33 to ~71 MB/s
  (temporarily ~94 MB/s with inlined `put_codepoint`, reverted to save ~33 KiB binary
  size). Wide-cell handling and `put_codepoint` call overhead remain the limit.
- **GPU backends / LTO / PGO:** Vulkan and OpenGL ES backends are still not implemented
  in pure Goose; all renderer selections use the Pixman/wl_shm software path. LTO still
  fails on Goose runtime `gs_abort`/`gs_idxfail` symbols; PGO was not re-evaluated.
- **Visual verification:** the rendering/PTY/regression tests pass, and the earlier
  Fastfetch/emoji/mouse fixes remain in the tree, but this pass did not perform a new
  graphical screenshot review of the latest binary.

---

## Optimization Pass 3 — Final Extreme Pass (2026-12-16)

Measured on the same host (AMD Ryzen 5 3600, Artix Linux, labwc).
The previous pass (commit `15ac4f3`) measured 600,184 B, 3.07 ms startup,
~10.9 MB RSS, ~4.7 MB PSS, 500 MB/s plain, 217 MB/s SGR label and 16.67M lines/s
scrollback.

| Metric | Pass 2 (`15ac4f3`) | Final pass 3 | Target | Status |
|:---|:---:|:---:|:---:|:---:|
| Binary size | 600,184 B | **272,504 B (266 KiB)** | ≤300 KiB | **Met** |
| Startup (strace median / best) | 3.065 ms | **2.93 ms / 2.82 ms** | ≤1.5 ms | Not met |
| Idle RSS | 11,164 kB (~10.9 MiB) | **5,996 kB (~5.9 MiB)** | ≤5 MB | Not met |
| Idle PSS | 4,793 kB (~4.7 MiB) | **2,362 kB (~2.3 MiB)** | ≤2 MB | Not met |
| Idle CPU / wakeups | 0 ticks / 5 s | **0 ticks / 5 s, 0 ctx switches, 1 thread** | 0% | **Met** |
| Plain throughput | 500 MB/s | **625 MB/s** (pinned clean 645–661; noisy ~477) | ≥500 MB/s | **Met** |
| SGR throughput | 217 MB/s label | **208 MB/s label** (~250 MB/s actual payload) | ≥250 MB/s actual | Just below |
| Scrollback | 16.67M lines/s | **25M lines/s** | — | Improved |

### Optimizations applied
- **Embedded ASCII glyphs:** JetBrains Mono Regular/Bold/Italic ASCII glyph
  tables (10pt, 96 dpi) are embedded in `src/font.goose` for the default font path.
  Non-ASCII text, other sizes or families, emoji and ligatures still load
  FreeType/HarfBuzz lazily. At idle only libc is mapped; FreeType, HarfBuzz,
  fontconfig, glib, libpng and libm are not mapped.
- **16-byte screen cells:** `PCell` is packed from 20 to 16 bytes. Rare combining,
  underline-color and link data go into interned side tables.
- **Window and memory:** one shm buffer, built-in cursor, resizable config read,
  `malloc_trim` after resize/free.
- **Parser:** BCE and direct-store fast paths kept.
- **Build:** `scripts/build.sh` now uses `goose build -O0 --cc scripts/cc-wrapper.sh`.
  The wrapper compiles with Clang `-Oz`, `--as-needed` before inputs, `--gc-sections`,
  no build-id and stripping. The binary links only `libc.so.6`.
- **Correctness:** `./scripts/test.sh` passes engine, compatibility, security/fuzz
  and benchmark tests after the changes.

### Remaining gaps
- **Startup ≤1.5 ms:** measured floor is ~2.9 ms. The Goose runtime maps its
  data stacks before `main`, then libffi/Wayland loading, config and font metrics
  run before the first `sendmsg`. `--stack-reserve 64K` did not reduce it.
- **RSS ≤5 MB / PSS ≤2 MB:** idle footprint is dominated by the shm buffer
  (~2,560 kB RSS / ~1,280 kB PSS), libc, Goose heap and libxkbcommon.
- **Throughput scope:** the number is the in-repo in-memory engine benchmark, not
  end-to-end PTY/rendering throughput.
- **SGR:** 208 MB/s on the 5 MB label is ~250 MB/s actual payload, just below the
  250 MB/s target.

---

## Optimization Pass 2 — Architecture-Level Changes (2026-12-16)

Measured on the same host (AMD Ryzen 5 3600, Artix Linux, labwc, load average ~3).
The previous pass (`8b0e9e4`) measured 387,200 B, 5.56 ms startup, ~10.8 MB RSS,
~4.3 MB PSS, 95 MB/s plain, 88 MB/s SGR and 1.70M lines/s scrollback.

| Metric | Previous pass (`8b0e9e4`) | Current pass | Target | Status |
|:---|:---:|:---:|:---:|:---:|
| Binary size | 387,200 B | **600,184 B** (`-O2`; `-Os` variant 448,640 B; `-Oz` 415,816 B) | ≤250 KiB | Not met |
| Startup (30 runs, median / p95) | 5.560 / 7.916 ms | **3.065 / 3.738 ms** (min 2.926, max 5.488) | ≤2 ms | Not met |
| Idle RSS | ~10.8 MB | **11,164 kB (~10.9 MiB)** | ≤5 MB | Not met |
| Idle PSS | ~4.3 MB | **4,793 kB (~4.7 MiB)** | ≤2 MB | Not met |
| Idle CPU / wakeups | 0 ticks / idle | **0 ticks / 5 s, 0 ctx switches** | 0% | **Met** |
| Plain throughput (median) | 95.0 MB/s | **500 MB/s** (416–555) | ≥250 MB/s | **Met** |
| SGR throughput (median) | 88.0 MB/s | **217 MB/s label** (200–238); **~261 MB/s actual payload** | ≥250 MB/s | Label not met; actual payload met |
| Scrollback (median) | 1.70M lines/s | **16.67M lines/s** (12.5–16.67M) | — | Improved |

The binary grew because the new compact-cell, unified-ring and inline SGR paths add
code, and `-O2` is used for throughput. A `-Os` build is 448,640 B and a clang `-Oz`
build with ICF is 415,816 B; all remain above the 250 KiB target. The `-O2` build was
kept because it gives the best throughput.

### Optimizations applied
- **Lazy native libraries:** FreeType, XKB, HarfBuzz and Wayland-cursor are loaded with
  `dlopen`/`dlsym` + libffi only when first needed. Startup parses TTF `head`/`hhea`/`hmtx`
  metrics in pure Goose and defers face creation. This removed FreeType/HarfBuzz/XKB/cursor
  loading from the path before the first Wayland request.
- **Unified screen ring:** live rows and scrollback share one `cells` ring. Scrollback
  push is metadata-only; no per-line cell copy. The alternate screen uses an embedded
  region at row offset `ring_rows`, with metadata arrays indexed by physical ring row.
  Resize/reflow metadata now uses `phys_row` for live rows.
- **Compact internal cells:** `PCell` (20 bytes, 5×u32 bit-packed) replaces the 29-byte
  public `Cell` inside `Screen.cells`; public `Cell` stays unchanged for API/tests.
  `plain_rows` marks rows whose non-codepoint fields are default blank style, so the
  parser fast path writes only the codepoint bits for plain text.
- **Parser/SGR:** inline hot helpers avoid Goose's large `Screen` argument copies; the
  fast SGR path applies common SGR codes inline without a 100-field helper call; ASCII
  runs use a `PCell` template and skip wide-cell cleanup when no wide cells exist.
- **Screen/renderer:** bulk row fills/copies use libc `memcpy`; image scroll is skipped
  when no images exist; full scroll uses a short full-redraw window; unused legacy
  `Screen` fields were removed.
- **Build:** `-O2` with loop/SLP vectorization, `--gc-sections`, stripped, no unwind
  tables, and a dynamic list exporting only the 40 `goosy_cb_*` Wayland callbacks.
- **Correctness:** `./scripts/test.sh` passes all Goose unit, security, fuzz and stress
  tests after the changes.

### Why targets remain unmet
- **Startup:** the Goose runtime maps ~41 stack regions at process start, then the
  dynamic loader, libc/libm/libffi, Wayland connect/handshake, config/font parsing and
  first shm buffer setup run before the first `sendmsg`. The measured floor under strace
  is ~3 ms; reaching 2 ms needs a different runtime/library-loading strategy.
- **RSS/PSS:** idle footprint is dominated by the wl_shm buffer (shared with the
  compositor), shared libc/libm and lazily loaded libraries, Goose heap/data, and the
  executable. PSS ≤2 MB is not reachable while keeping a full-size shared framebuffer
  and the current library set.
- **Binary size:** generated Goose code plus inlined hot helpers and the full feature set
  produce ~400–600 KB depending on optimization level. Reaching ≤250 KiB would require
  major de-inlining/refactoring and would reduce throughput.
- **SGR throughput:** the SGR scanner and inline SGR state updates still cost more than
  plain text. The benchmark's 5 MB label reports 217 MB/s; the actual 6.0 MB payload is
  ~261 MB/s. Plain throughput and scrollback exceed the ≥250 MB/s target.
- **Competitors:** Foot, Alacritty, Kitty and Konsole are not installed on this host.
  No same-condition competitor runs were performed; the historical matrix below is
  unchanged and not directly comparable to the new Goosy numbers.

---

## Cross-Terminal Comparative Matrix

| Terminal Emulator | Backend Type | Binary Size | Startup | Idle RSS | Idle PSS | Idle CPU (2 s) | Throughput |
|:---|:---|:---:|:---:|:---:|:---:|:---:|:---:|
| **Goosy 2.0 (pure Goose, optimized)** | Pure Goose / wl_shm software | **266 KiB** | **2.93 ms**¹ | **~5.9 MB** | **~2.3 MB** | **0 ticks** | **625 MB/s**² |
| Goosy 0.2 (Pixman) | C99 + Pixman (wl_shm) | 0.39 MB | 31.7 ms³ | 32.2 MB (18.6 quiet) | 21.4 MB | 0 ticks | 55.6 MB/s⁴ |
| Goosy 0.2 (OpenGL) | C99 + EGL/GLES | 0.39 MB | 113.8 ms³ | 81.1 MB | 67.1 MB | 0 ticks | 56.8 MB/s⁴ |
| Goosy 0.2 (Vulkan) | C99 + Vulkan | 0.39 MB | 63.7 ms³ | 42.1 MB | 27.5 MB | 0 ticks | 52.1 MB/s⁴ |
| Foot | C99 + wl_shm | 0.48 MB | 64.0 ms³ | 20.9 MB | 9.4 MB | 0 ticks | 98.2 MB/s⁴ |
| Alacritty | Rust + OpenGL | 8.30 MB | 164.0 ms³ | 93.3 MB | 78.1 MB | 1 tick | 55.1 MB/s⁴ |
| Kitty | Python + C + OpenGL | 0.10 MB* | 314.2 ms³ | 124.7 MB | 104.7 MB | 0 ticks | 80.1 MB/s⁴ |
| Konsole | C++ / Qt6 | 0.05 MB* | 289.3 ms³ | 100.1 MB | 69.7 MB | 0 ticks | 27.0 MB/s⁴ |

¹ Goosy 2.0 startup is strace `execve` → first Wayland `sendmsg` (median 2.93 ms, best 2.82 ms).
² Goosy 2.0 plain throughput is the 5 MB in-repo engine benchmark (625 MB/s in the final
test suite run; pinned clean runs 645–661 MB/s, noisy runs ~477 MB/s); SGR is 208 MB/s
on the 5 MB label (~250 MB/s actual 6.0 MB payload). This is in-memory engine throughput,
not end-to-end rendering.
³ Historical median of 5 cold runs spawning `true`; different method.
⁴ Historical 10 MB verified end-to-end streaming with `\033[c` drain synchronization.
\* Kitty and Konsole binary sizes are launcher stubs; their runtime libraries are much larger.

---

## Goosy 0.2 to 2.0 Version Comparison

| Metric | Goosy 0.2 (Pixman, C bridge) | Goosy 2.0 (pure Goose, optimized) | Change |
|:---|:---:|:---:|:---|
| Implementation | Goose + C99 bridge | 100% pure Goose + direct FFI | `native/` removed |
| Binary size | ~390 KB | **272,504 B (266 KiB)** | smaller |
| Startup | 31.7 ms³ | **2.93 ms**¹ (best 2.82) | different method |
| Idle RSS | 32.2 MB (18.6 quiet) | **~5.9 MB** | −26.3 MB |
| Idle PSS | 21.4 MB | **~2.3 MB** | −19.1 MB |
| Idle CPU (5 s) | 0 ticks | **0 ticks, 0 ctx switches** | unchanged |
| Plain throughput | 54.0 MB/s | **625 MB/s** (645–661 pinned clean) | ~11.6× |
| SGR throughput | 104.0 MB/s | **208 MB/s label** (~250 MB/s actual payload) | ~2.0× label |
| Scrollback | 438,596 lines/s | **25M lines/s** | ~57× |

Startup methods differ, so the startup change is not a same-method speedup claim.
The ≤1.5 ms startup, ≤5 MB RSS and ≤2 MB PSS targets are not met. The binary size
(≤300 KiB) and plain throughput (≥500 MB/s) targets are met; the SGR label is 208 MB/s
and actual payload is ~250 MB/s.

---

## Internal Engine Microbenchmarks (`benchmarks/benchmark_engine.goose`)

| Component | Operation | Goosy 0.2 | Goosy 2.0 |
|:---|:---|:---:|:---:|
| **O(1) Circular Scrollback** | 50,000 line scroll operations | 438,596 lines/s | **25M lines/s** |
| **Plain ASCII Streaming** | 5 MB sequential plain text | 54.0 MB/s | **625 MB/s** (645–661 pinned clean) |
| **SGR Truecolor Streaming** | 5 MB label (6.0 MB payload) | 104.0 MB/s | **208 MB/s label** (~250 MB/s actual) |
| **PTY Round-Trip** | PTY spawn + epoll command dispatch | 2.0–3.0 ms | covered by pure Goose tests |
| **Renderer Probe** | Wayland backend probe | Vulkan/OpenGL/Pixman passed | Pixman pure Goose only |

Goosy 2.0 results are from the final pass 3 run on the same host. Values vary with host
load (pinned clean runs 645–661 MB/s, noisy runs ~477 MB/s). This is the in-memory
engine benchmark, not end-to-end PTY/rendering throughput. The SGR benchmark label is
5 MB but its payload is 6.0 MB per pass.

---

## Key Findings

1. **Pure Goose removes the C bridge and lowers memory:** idle RSS dropped from 32.2 MB
   (0.2 Pixman) to ~5.9 MB, and PSS from 21.4 MB to ~2.3 MB. Only libc is mapped at idle;
   default ASCII text uses embedded JetBrains Mono glyph tables. The ≤5 MB RSS and ≤2 MB
   PSS targets are not met.
2. **Startup:** 2.93 ms median (best 2.82 ms) from `execve` to first Wayland request.
   The ≤1.5 ms target is not met.
3. **Throughput:** plain streaming is 625 MB/s (target ≥500 MB/s met), SGR is 208 MB/s
   on the 5 MB label (~250 MB/s actual payload), and scrollback is 25M lines/s. This is
   the in-memory engine benchmark, not end-to-end rendering.
4. **Zero idle CPU:** Goosy 2.0 consumes one thread, 0 scheduler ticks and 0
   context-switch increments over 5 s while idle.
5. **Known gaps:** Vulkan and OpenGL ES backends are not ported in 2.0. All renderer
   selections use the pure Goose software backend. Binary size is 272,504 B (266 KiB,
   ≤300 KiB target met).
