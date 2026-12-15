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
- **Compiler:** Goose v2026.4, GCC (`-O3 -march=native -fno-plt`)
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

## Cross-Terminal Comparative Matrix

| Terminal Emulator | Backend Type | Binary Size | Startup | Idle RSS | Idle PSS | Idle CPU (2 s) | Throughput |
|:---|:---|:---:|:---:|:---:|:---:|:---:|:---:|
| **Goosy 2.0 (pure Goose)** | Pixman FFI (software) | 514 KB | **5.1 ms**¹ | **11.4 MB** | **4.76 MB** | **0 ticks** | **73 MB/s**² |
| Goosy 0.2 (Pixman) | C99 + Pixman (wl_shm) | 0.39 MB | 31.7 ms³ | 32.2 MB (18.6 quiet) | 21.4 MB | 0 ticks | 55.6 MB/s⁴ |
| Goosy 0.2 (OpenGL) | C99 + EGL/GLES | 0.39 MB | 113.8 ms³ | 81.1 MB | 67.1 MB | 0 ticks | 56.8 MB/s⁴ |
| Goosy 0.2 (Vulkan) | C99 + Vulkan | 0.39 MB | 63.7 ms³ | 42.1 MB | 27.5 MB | 0 ticks | 52.1 MB/s⁴ |
| Foot | C99 + wl_shm | 0.48 MB | 64.0 ms³ | 20.9 MB | 9.4 MB | 0 ticks | 98.2 MB/s⁴ |
| Alacritty | Rust + OpenGL | 8.30 MB | 164.0 ms³ | 93.3 MB | 78.1 MB | 1 tick | 55.1 MB/s⁴ |
| Kitty | Python + C + OpenGL | 0.10 MB* | 314.2 ms³ | 124.7 MB | 104.7 MB | 0 ticks | 80.1 MB/s⁴ |
| Konsole | C++ / Qt6 | 0.05 MB* | 289.3 ms³ | 100.1 MB | 69.7 MB | 0 ticks | 27.0 MB/s⁴ |

¹ strace `execve` → first Wayland `sendmsg` (Goosy 2.0). Observed under host load average ≈6.
² 5 MB engine benchmark; observed range 73–89 MB/s under host load.
³ Historical median of 5 runs spawning `true`.
⁴ Historical 10 MB verified end-to-end streaming with `\033[c` drain.
\* Kitty and Konsole binary sizes are small launcher stubs; their runtime dependencies are much larger. Goosy 2.0 is a single 526,616-byte executable with no C bridge.

---

## Goosy 0.2 to 2.0 Version Comparison

| Metric | Goosy 0.2 (Pixman, C bridge) | Goosy 2.0 (pure Goose, Pixman FFI) | Change |
|:---|:---:|:---:|:---|
| Implementation | Goose + C99 bridge | 100% pure Goose + direct FFI | `native/` removed |
| Binary size | ~390 KB | 514 KB (526,616 B) | +124 KB |
| Startup | 31.7 ms³ | **5.1 ms**¹ | different method |
| Idle RSS | 32.2 MB (18.6 quiet) | **11.4 MB** | −20.8 MB |
| Idle PSS | 21.4 MB | **4.76 MB** | −16.6 MB |
| Idle CPU (2 s) | 0 ticks | **0 ticks** | unchanged |
| Plain throughput | 54.0 MB/s | **73 MB/s** (range 73–89) | +19 MB/s |
| SGR throughput | 104.0 MB/s | 54 MB/s (range 53–66) | −50 MB/s |
| Scrollback | 438,596 lines/s | **1,600,000 lines/s** (1.28M–2.17M) | ~3.6× |

The SGR regression is expected: the C fast path was removed and the current hot loop
is pure Goose. Plain throughput and scrollback still exceed the 2.0 targets. Startup
methods differ, so the startup change is not a same-method speedup claim.

---

## Internal Engine Microbenchmarks (`benchmarks/benchmark_engine.goose`)

| Component | Operation | Goosy 0.2 | Goosy 2.0 |
|:---|:---|:---:|:---:|
| **O(1) Circular Scrollback** | 50,000 line scroll operations | 438,596 lines/s | **1,600,000 lines/s** (range 1.28M–2.17M) |
| **Plain ASCII Streaming** | 5 MB sequential plain text | 54.0 MB/s | **73 MB/s** (range 73–89) |
| **SGR Truecolor Streaming** | 5 MB 24-bit truecolor text | 104.0 MB/s | **54 MB/s** (range 53–66) |
| **PTY Round-Trip** | PTY spawn + epoll command dispatch | 2.0–3.0 ms | covered by pure Goose tests |
| **Renderer Probe** | Wayland backend probe | Vulkan/OpenGL/Pixman passed | Pixman pure Goose only |

Goosy 2.0 results were measured while the host had a load average of about 6 (other
applications active). Values vary with host load; the ranges above show observed runs.

---

## Key Findings

1. **Pure Goose removes the C bridge and lowers memory:** idle RSS dropped from 32.2 MB
   (0.2 Pixman) to 11.4 MB, and PSS from 21.4 MB to 4.76 MB.
2. **Cold startup meets the 25 ms target:** 5.1 ms from `execve` to first Wayland request
   with direct JetBrains Mono loading and lazy Fontconfig/libpng loading.
3. **Throughput targets:** plain streaming is 73 MB/s (target ≥65 MB/s) and scrollback is
   about 1.6M lines/s (target ≥550k lines/s). SGR streaming is 54 MB/s because the hot
   loop is now pure Goose.
4. **Zero idle CPU:** Goosy 2.0 consumes 0 scheduler ticks over 2 s while blocked in
   `epoll_wait(-1)`.
5. **Known gap:** Vulkan and OpenGL ES backends are not ported in 2.0. All renderer
   selections use the pure Goose Pixman backend.
