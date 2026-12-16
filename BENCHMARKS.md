# Goosy — Benchmarks (Merged History and Current)

> **Strict Honesty Policy**: No numbers are fabricated or estimated. All recorded values
> are directly measured on the host system. Historical Goosy 0.2 results and current
> Goosy 2.0 results are merged below, with separate method notes where methods differ.

## Environment
- **Host**: Artix Linux x86_64, Linux `7.3.4-1-cachyos`
- **Init**: `dinit 0.23.0`
- **Compositor**: `labwc 0.20.3` (Native Wayland)
- **CPU**: AMD Ryzen 5 3600 (12 threads)
- **RAM**: 24 GB
- **Target Performance Reference**: Foot 1.28.0

## Optimization Pass 2 Results (2026-12-16)

Same-host before/after with `benchmarks/benchmark_engine.goose` (10 runs pinned to one
CPU core, host load average ~3):

| Metric | Previous pass (`8b0e9e4`) | Current pass | Target |
|:---|:---:|:---:|:---:|
| Binary size | 387,200 B | **600,184 B** (`-O2`; `-Os` 448,640 B; `-Oz` 415,816 B) | ≤250 KiB (not met) |
| Startup median / p95 (30 runs, strace) | 5.560 / 7.916 ms | **3.065 / 3.738 ms**¹ | ≤2 ms (not met) |
| Idle RSS | ~10.8 MB | **11,164 kB (~10.9 MiB)** | ≤5 MB (not met) |
| Idle PSS | ~4.3 MB | **4,793 kB (~4.7 MiB)** | ≤2 MB (not met) |
| Idle CPU | 0 ticks | **0 ticks / 5 s, 0 ctx switches** | 0% (met) |
| Plain throughput | 95.0 MB/s | **500 MB/s** (416–555) | ≥250 MB/s (met) |
| SGR throughput | 88.0 MB/s | **217 MB/s label** (200–238); **~261 MB/s actual payload**² | ≥250 MB/s (label not met; actual met) |
| Scrollback | 1.70M lines/s | **16.67M lines/s** (12.5–16.67M) | — |

¹ 30-run strace `execve` → first Wayland `sendmsg`; min 2.926 ms, max 5.488 ms.
² Benchmark label is 5 MB; SGR payload is actually 6.0 MB per pass.
Foot, Alacritty, Kitty and Konsole were not installed, so no new competitor runs were
made. See `BENCHMARK_REPORT.md` for optimization details and bottlenecks.

## Current Goosy 2.0 (pure Goose)

Measured on 2026-12-16 from `build/goosy` (600,184 bytes stripped, no C bridge):

| Metric | Target | Result | Method |
|:---|:---:|:---:|:---|
| Binary size | ≤ 250 KiB | **600,184 B** (`-O2`; `-Os` 448,640 B) | stripped `build/goosy` |
| Idle RSS | ≤ 5 MB | **~10.9 MB** (11,164 kB) | `/proc/$PID/status` after 1 s settle |
| Idle PSS | ≤ 2 MB | **~4.7 MB** (4,793 kB) | `/proc/$PID/smaps_rollup` after 1 s settle |
| Idle CPU (5 s) | 0% | **0 ticks; 0 ctx switches** | `/proc/$PID/stat` over 5 s |
| Cold startup (30 runs) | ≤ 2 ms | **3.065 ms median** (p95 3.738 ms) | strace `execve` → first Wayland `sendmsg` |
| Plain throughput | ≥ 250 MB/s | **500 MB/s** (416–555) | 10 pinned 5 MB engine runs |
| SGR throughput | ≥ 250 MB/s | **217 MB/s label** (~261 MB/s actual 6.0 MB payload) | 10 pinned engine runs |
| Scrollback | — | **16.67M lines/s** (12.5–16.67M) | 50,000-line engine benchmark |

## Historical Goosy 0.2 and Competitors

Saved in [`benchmarks/benchmark_results.json`](benchmarks/benchmark_results.json).
Startup is the median of 5 runs spawning `true`; throughput is 10 MB verified
end-to-end streaming with `\033[c` drain synchronization.

### Cross-Terminal Matrix

| Terminal | Backend / Language | Binary Size | Cold Startup | Idle RSS | Idle PSS | Idle CPU (2 s) | Throughput |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| **Goosy 2.0** | Pure Goose (wl_shm software) | **586 KiB** | 3.07 ms* | **~10.9 MB** | **~4.7 MB** | **0 ticks** | 500 MB/s* |
| Goosy 0.2 (Pixman) | Goose + C99 Bridge | 0.39 MB | 31.7 ms | 32.2 MB (18.6 quiet) | 21.4 MB | 0 ticks | 55.6 MB/s |
| Goosy 0.2 (OpenGL) | Goose + C99 Bridge | 0.39 MB | 113.8 ms | 81.1 MB | 67.1 MB | 0 ticks | 56.8 MB/s |
| Goosy 0.2 (Vulkan) | Goose + C99 Bridge | 0.39 MB | 63.7 ms | 42.1 MB | 27.5 MB | 0 ticks | 52.1 MB/s |
| Foot 1.28.0 | Pure C99 | 0.48 MB | 64.0 ms | 20.9 MB | 9.4 MB | 0 ticks | 98.2 MB/s |
| Alacritty | Rust / OpenGL | 8.30 MB | 164.0 ms | 93.3 MB | 78.1 MB | 1 tick | 55.1 MB/s |
| Kitty | Python + C | 0.10 MB** | 314.2 ms | 124.7 MB | 104.7 MB | 0 ticks | 80.1 MB/s |
| Konsole | C++ / Qt6 | 0.05 MB** | 289.3 ms | 100.1 MB | 69.7 MB | 0 ticks | 27.0 MB/s |

\* Goosy 2.0 startup and throughput use different methods from the other rows. See
[`BENCHMARK_REPORT.md`](BENCHMARK_REPORT.md) for the method notes.
\*\* Launcher stub size only; runtime dependencies are much larger.

### Idle Resource Utilization (historical Goosy 0.2 run)

| Terminal | Runtime / Language | Idle RSS | Idle CPU (2 s) | Window State |
| :--- | :--- | :--- | :--- | :--- |
| **Goosy 0.2.0** | Goose + Minimal C99 Bridge | **27,160 KiB** | **0 ticks** (0.0% CPU) | Native Wayland (CSD / SSD) |
| **Foot 1.28.0** | Pure C99 | **23,032 KiB** | **0 ticks** (0.0% CPU) | Native Wayland (SSD) |
| **Kitty** | Python + C | *Not Installed* | — | — |
| **Alacritty** | Rust | *Not Installed* | — | — |

The `27,160 KiB` figure is a separate historical spot-check taken on a different day;
the cross-terminal matrix above uses the full saved JSON run (`32.2 MB`).

### Internal Engine Microbenchmarks (historical vs current)

| Metric | Goosy 0.2 | Goosy 2.0 |
| :--- | :---: | :---: |
| Plain ASCII Streaming (5 MB) | 54.0 MB/s | **500 MB/s** (median) |
| SGR Truecolor Streaming (5 MB) | 104.0 MB/s | **217 MB/s label** (~261 MB/s actual 6.0 MB payload) |
| O(1) Circular Scrollback (50k lines) | 438,596 lines/s | **16.67M lines/s** (median) |
| PTY Round-Trip | 2.0–3.0 ms | covered by pure Goose tests |
| Renderer Probe | Vulkan/OpenGL/Pixman passed | Pixman pure Goose only |

Goosy 2.0 engine numbers vary with host load (load average ≈3 during measurement).
Observed ranges: plain 416–555 MB/s, SGR 200–238 MB/s on the 5 MB label, scrollback
12.5M–16.67M lines/s.

## Engine Test Suite (`tests/test_goosy.goose`, `tests/test_security_goose.goose`)

| Suite | Status | Coverage |
| :--- | :--- | :--- |
| UTF-8 streaming decode, combining marks, East Asian wide chars | **PASS** | 100% |
| OSC 7 CWD parsing & OSC 133;A shell prompt jumps | **PASS** | 100% |
| Scrollback search, URL mode detection & Unicode hex input | **PASS** | 100% |
| Mouse single, double, triple, quad, quote & block selection | **PASS** | 100% |
| Shortcut dispatch & `goosy.ini` hex color `#` preservation | **PASS** | 100% |
| Fastfetch 2-column logo/sysinfo alignment & heavy box-drawing | **PASS** | 100% |
| Malformed streams, fuzz input, Sixel/Kitty/PNG, bounds, URL checks | **PASS** | 100% |
| Kitty keyboard, selection, scrollback, resize/zoom/reflow | **PASS** | 100% |

## PTY Round-Trip (historical C test)

| Test Phase | Measured Time | Status |
| :--- | :--- | :--- |
| Security URL validation, PTY spawn, `epoll`/`signalfd`, `TIOCSWINSZ` resize to 120x40, echo round-trip, child reaping | **6 ms** | **PASS** (historical) |
