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
- **Compiler:** Goose v2026.4, GCC (`-Os` + loop/SLP vectorization, `-march=native -fno-plt`, stripped)
- **Date:** 2026-12-15

## Measurement Methods
- **Memory (all rows):** `/proc/$PID/status` or `smaps_rollup` after 2.0 s settling.
- **Idle CPU:** `/proc/$PID/stat` user + system ticks over 2000 ms.
- **Startup 0.2 / competitors:** median of 5 cold/warm runs spawning `true`.
- **Startup 2.0:** strace time from `execve` to the first Wayland `sendmsg` on labwc.
  This is a different method. Do not read it as a direct speedup over the 5-run median.
- **Throughput 0.2 / competitors:** 10.0 MB truecolor + plain payload, verified drain
  with `\033[c` Primary Device Attributes synchronization.
- **Throughput 2.0:** 5 MB in-repo engine benchmark (`benchmarks/benchmark_engine.goose`).
  This is an in-memory parser/renderer measure, not end-to-end PTY streaming.

---

## Optimization Pass — Goosy 2.0 Before vs After

Measured on the same host (AMD Ryzen 5 3600, Artix Linux, labwc). The host was under
heavy load (load average ~4–12), so absolute throughput fluctuates. All runs used the
same in-repo engine benchmark (`benchmarks/benchmark_engine.goose`); plain data is
exactly 5 MB, while the SGR line is 96 bytes and the benchmark's integer division
generates 6.0 MB of SGR payload per "5 MB" pass.

| Metric | Original 2.0 (d20199d) | Optimized 2.0 | Target | Status |
|:---|:---:|:---:|:---:|:---:|
| Binary size | 526,616 B | **387,200 B** | ≤400 KB | **Met** |
| Startup (30 runs, median / p95) | 5.406 / 6.350 ms | 5.560 / 7.916 ms¹ | ≤2 ms | Not met |
| Idle RSS | ~11.4–11.7 MB | **~10.5–11.0 MB** | ≤7 MB | Not met |
| Idle PSS | ~4.3–4.7 MB | **~4.0–4.5 MB** | ≤3 MB | Not met |
| Idle CPU / wakeups | 0 ticks / idle | **0 ticks / 5 s, 0 ctx switches** | 0% | **Met** |
| Plain throughput (median) | 75.5 MB/s (71–80) | **95.0 MB/s** (90–102)² | ≥200 MB/s | Not met |
| SGR throughput (median) | 56.0 MB/s (55–59) | **88.0 MB/s** (86–94)² | ≥200 MB/s | Not met |
| Scrollback (median) | 1.62M lines/s | **1.70M lines/s** (1.32–2.00M) | — | Improved |

¹ Startup is strace `execve` → first Wayland `sendmsg` with `timeout 0.35`;
strace adds syscall-stop overhead and the 30-run test ran at load average 11.92.
Isolated 10-run tests observed ~5.0 ms optimized vs ~5.2 ms baseline. The earlier 5.1 ms
figure was a single-method sample, not a same-run comparison.
² Ten interleaved runs against the baseline binary at load average ~4–12. Under lighter
load (~5–6), the same optimized build observed 119–142 MB/s plain, 90–125 MB/s SGR and
2.17–2.94M lines/s scrollback. SGR value uses the benchmark's fixed 5 MB label; actual
bytes processed are ~106 MB/s equivalent (6.0 MB / time).

### Optimizations applied
- Parser: cached cursor/style state, inner printable-run loop, range check first, and a
  `has_wide_cells` fast path that skips wide-boundary cleanup when no wide cells exist.
- SGR: direct CSI parameter fast path for `ESC [ digits/;: m` sequences.
- Screen: libc `memcpy` for scrollback/row copies, cached blank-row template (≤512 cells)
  for bulk fills, and `inline fn` for hot helpers to avoid large `Screen` argument copies.
- Fonts: lazy HarfBuzz via libc `dlopen`/`dlsym` + libffi (loaded only for
  combining/ligature shaping); fixed glyph-info pointer lifetime.
- Build: `-Os` with loop/SLP vectorization, size linker flags, stripped; the wrapper now
  places optimization flags after Goose's `-O2` so they take effect. LTO still fails on
  Goose runtime symbols. PGO was evaluated with a generated benchmark profile but did not
  show a reliable gain beyond noise, so it was not retained.

### Why targets remain unmet
- **Startup**: dynamic loader binding of libc, libffi, FreeType (which itself dlopens
  HarfBuzz/glib/graphite2), wayland-client, wayland-cursor and xkbcommon; font/config
  parsing; Wayland handshake; and 40 Goose data-stack mappings all occur before the first
  `sendmsg`. Reaching 2 ms needs a different runtime/library-loading strategy.
- **RSS/PSS**: idle footprint is dominated by the 1024×640 wl_shm buffer (2,560 kB RSS /
  1,280 kB PSS, shared with the compositor), shared libc/libm/FreeType/xkbcommon/glib
  pages (~4 MB RSS), ~1.4 MB anonymous Goose data/heap and the ~387 kB executable. Cutting
  to 7/3 MB would require a smaller default buffer or different font/input bindings.
- **Throughput**: with 120×40 rows and 29-byte packed `Cell`s, each linefeed scrolls by
  clearing a 3,480-byte row and copying a 3,480-byte row to scrollback, so the benchmark
  is memory-bandwidth-bound in scroll, not parser-only. Cell compaction or row-swapping
  scrollback is the next algorithmic step and was not attempted to avoid correctness risk.

### Competitor benchmarks
Foot, Alacritty, Kitty and Konsole are not installed on this host. No same-condition
competitor runs were performed; the historical cross-terminal matrix below is unchanged
and is not directly comparable to the new Goosy numbers.

---

## Cross-Terminal Comparative Matrix

| Terminal Emulator | Backend Type | Binary Size | Startup | Idle RSS | Idle PSS | Idle CPU (2 s) | Throughput |
|:---|:---|:---:|:---:|:---:|:---:|:---:|:---:|
| **Goosy 2.0 (pure Goose, optimized)** | Pure Goose / wl_shm software | **378 KiB** | **5.56 ms**¹ | **~10.8 MB** | **~4.3 MB** | **0 ticks** | **95 MB/s**² |
| Goosy 0.2 (Pixman) | C99 + Pixman (wl_shm) | 0.39 MB | 31.7 ms³ | 32.2 MB (18.6 quiet) | 21.4 MB | 0 ticks | 55.6 MB/s⁴ |
| Goosy 0.2 (OpenGL) | C99 + EGL/GLES | 0.39 MB | 113.8 ms³ | 81.1 MB | 67.1 MB | 0 ticks | 56.8 MB/s⁴ |
| Goosy 0.2 (Vulkan) | C99 + Vulkan | 0.39 MB | 63.7 ms³ | 42.1 MB | 27.5 MB | 0 ticks | 52.1 MB/s⁴ |
| Foot | C99 + wl_shm | 0.48 MB | 64.0 ms³ | 20.9 MB | 9.4 MB | 0 ticks | 98.2 MB/s⁴ |
| Alacritty | Rust + OpenGL | 8.30 MB | 164.0 ms³ | 93.3 MB | 78.1 MB | 1 tick | 55.1 MB/s⁴ |
| Kitty | Python + C + OpenGL | 0.10 MB* | 314.2 ms³ | 124.7 MB | 104.7 MB | 0 ticks | 80.1 MB/s⁴ |
| Konsole | C++ / Qt6 | 0.05 MB* | 289.3 ms³ | 100.1 MB | 69.7 MB | 0 ticks | 27.0 MB/s⁴ |

¹ strace `execve` → first Wayland `sendmsg` (Goosy 2.0): 30-run median at load average 11.92; p95 7.916 ms; isolated 10-run runs ~5.0 vs ~5.2 ms baseline.
² 5 MB engine benchmark (10-run interleaved median, range 90–102 MB/s at heavy load; 119–142 MB/s at lighter load). SGR payload is 6.0 MB per 5 MB label.
³ Historical median of 5 runs spawning `true`.
⁴ Historical 10 MB verified end-to-end streaming with `\033[c` drain.
\* Kitty and Konsole binary sizes are small launcher stubs; their runtime dependencies are much larger. Goosy 2.0 is a single 387,200-byte stripped executable with no C bridge.

---

## Goosy 0.2 to 2.0 Version Comparison

| Metric | Goosy 0.2 (Pixman, C bridge) | Goosy 2.0 (pure Goose, optimized) | Change |
|:---|:---:|:---:|:---|
| Implementation | Goose + C99 bridge | 100% pure Goose + direct FFI | `native/` removed |
| Binary size | ~390 KB | **378 KiB** (387,200 B) | −12 KiB (stripped) |
| Startup | 31.7 ms³ | **5.56 ms**¹ (p95 7.92) | different method |
| Idle RSS | 32.2 MB (18.6 quiet) | **~10.8 MB** | −21.4 MB |
| Idle PSS | 21.4 MB | **~4.3 MB** | −17.1 MB |
| Idle CPU (2 s) | 0 ticks | **0 ticks** | unchanged |
| Plain throughput | 54.0 MB/s | **95 MB/s** (range 90–102 heavy load; 119–142 light load) | +41 MB/s |
| SGR throughput | 104.0 MB/s | **88 MB/s** (range 86–94 heavy load; 90–125 light load) | −16 MB/s |
| Scrollback | 438,596 lines/s | **1.70M lines/s** (1.32M–2.00M) | ~3.9× |

SGR throughput is still below the old 0.2 C fast path, but the optimized pure Goose SGR
fast path raised it from 54 MB/s to 88 MB/s. Plain throughput and scrollback improved
over the original 2.0 measurement. Startup methods differ, so the startup change is not
a same-method speedup claim. The ≤200 MB/s throughput target is not met.

---

## Internal Engine Microbenchmarks (`benchmarks/benchmark_engine.goose`)

| Component | Operation | Goosy 0.2 | Goosy 2.0 |
|:---|:---|:---:|:---:|
| **O(1) Circular Scrollback** | 50,000 line scroll operations | 438,596 lines/s | **1.70M lines/s** (range 1.32M–2.00M) |
| **Plain ASCII Streaming** | 5 MB sequential plain text | 54.0 MB/s | **95 MB/s** (range 90–102 heavy load; 119–142 light load) |
| **SGR Truecolor Streaming** | 5 MB 24-bit truecolor text | 104.0 MB/s | **88 MB/s** (range 86–94 heavy load; 90–125 light load) |
| **PTY Round-Trip** | PTY spawn + epoll command dispatch | 2.0–3.0 ms | covered by pure Goose tests |
| **Renderer Probe** | Wayland backend probe | Vulkan/OpenGL/Pixman passed | Pixman pure Goose only |

Goosy 2.0 results were measured on the same host with load average varying from about
4 to 12 (other applications active). Values vary with host load; the ranges above show
observed runs. The SGR benchmark label is 5 MB but its payload is 6.0 MB per pass.

---

## Key Findings

1. **Pure Goose removes the C bridge and lowers memory:** idle RSS dropped from 32.2 MB
   (0.2 Pixman) to ~10.8 MB, and PSS from 21.4 MB to ~4.3 MB. The ≤7 MB RSS and ≤3 MB PSS
   targets are not met.
2. **Startup:** 5.56 ms median (p95 7.92 ms, 30 strace runs at load average ~12; isolated
   ~5.0 ms) from `execve` to first Wayland request. This meets the old 25 ms target but
   not the ≤2 ms optimization target.
3. **Throughput:** plain streaming is 95 MB/s median (target ≥200 MB/s not met; 119–142
   MB/s at lighter load), SGR is 88 MB/s median (6.0 MB actual payload per 5 MB label),
   and scrollback is ~1.70M lines/s. The main limit is per-line row clearing and scrollback
   copying of 29-byte packed cells.
4. **Zero idle CPU:** Goosy 2.0 consumes 0 scheduler ticks over 5 s and 0 context-switch
   increments while idle.
5. **Known gap:** Vulkan and OpenGL ES backends are not ported in 2.0. All renderer
   selections use the pure Goose software backend. Binary size is 387,200 B (≤400 KB
   target met).
