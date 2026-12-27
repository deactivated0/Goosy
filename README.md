# <p align="center"><img src="assets/goosy.png" alt="Goosy Logo" width="130" height="130"></p>

<h1 align="center">Goosy 🪿</h1>

<p align="center">
  <strong>Ultra-fast, lightweight native Wayland terminal emulator written 100% in Goose with direct system-library FFI</strong>
</p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-blue.svg?style=flat-square" alt="MIT License"></a>
  <a href="https://github.com/aardappel/goose"><img src="https://img.shields.io/badge/Language-Goose-orange.svg?style=flat-square" alt="Goose Language"></a>
  <img src="https://img.shields.io/badge/C-0%25%20handwritten-success.svg?style=flat-square" alt="100% Pure Goose">
  <img src="https://img.shields.io/badge/Platform-Linux%20%7C%20Wayland-informational.svg?style=flat-square" alt="Wayland Platform">
  <img src="https://img.shields.io/badge/Binary%20Size-~404%20KB-success.svg?style=flat-square" alt="Binary Size ~404 KB">
  <img src="https://img.shields.io/badge/Cold%20Start-0.86%20ms-success.svg?style=flat-square" alt="Cold Start 0.86 ms probe">
  <img src="https://img.shields.io/badge/Idle%20CPU-0.0%25%20(0%20ticks)-success.svg?style=flat-square" alt="Zero Idle CPU">
  <img src="https://img.shields.io/badge/Idle%20RSS-3.0%20MB-success.svg?style=flat-square" alt="Idle RSS 3.0 MB">
  <img src="https://img.shields.io/badge/Throughput-945%20MB%2Fs-success.svg?style=flat-square" alt="Throughput 945 MB/s">
</p>

<p align="center">
  <a href="#visual-showcase">Visual Showcase</a> &bull;
  <a href="#why-goosy">Why Goosy?</a> &bull;
  <a href="#empirical-benchmarks">Empirical Benchmarks</a> &bull;
  <a href="#architectural-highlights">Architecture</a> &bull;
  <a href="#build--installation">Installation</a> &bull;
  <a href="#keyboard--mouse-shortcuts">Keybindings</a> &bull;
  <a href="#configuration">Configuration</a> &bull;
  <a href="#semantic-shell-integration-osc-133">Shell Integration</a> &bull;
  <a href="#license">License</a>
</p>

---

**Goosy** is an ultra-fast, lightweight, zero-overhead native Wayland terminal emulator designed for high-performance Linux workflows.

Engineered entirely in the [Goose programming language](https://aardappel.github.io/goose/) by Wouter van Oortmerssen ([aardappel/goose](https://github.com/aardappel/goose)), **Goosy 2.0 contains zero handwritten C/C++ files and zero custom headers**. Every layer — Linux PTY, `epoll`/`signalfd`, Wayland protocols (`xdg-shell`, `xdg-decoration`, `wlr-layer-shell`, `primary-selection`, `fractional-scale`, `viewporter`), libxkbcommon input, FreeType2/HarfBuzz font rasterization, Pixman composition, PNG/Sixel/Kitty image decoding, and the VT parser/state machine — is implemented in Goose and calls system libraries directly through `extern` FFI. Fontconfig, libpng and libffi are loaded lazily through `dlopen`/`dlsym`.

> **Migrating from 0.x?** See the [Pure Goose 2.0 rewrite notes](docs/PURE_GOOSE_REWRITE.md) and [CHANGELOG.md](CHANGELOG.md). All configuration files, shortcuts, shell integration and terminal behavior are preserved.

---

## Visual Showcase

<p align="center">
  <img src="assets/screenshots/goosy_main.png" alt="Goosy Fastfetch & System Showcase" width="49%">
  <img src="assets/screenshots/goosy_colors.png" alt="Goosy 24-bit Truecolor & Procedural Glyph Rendering" width="49%">
</p>

<p align="center">
  <img src="assets/screenshots/goosy_code.png" alt="Goosy Neovim Code Editing & HarfBuzz Ligatures" width="49%">
  <img src="assets/screenshots/goosy_fastfetch.png" alt="Goosy Procedural Box & Block Elements" width="49%">
</p>

---

## Why Goosy?

- ⚡ **Fast Startup (~0.86 ms probe) & Compact Footprint**: Standalone 404 KB binary (`403,576` bytes). Consumes ~3.0 MB steady idle RSS (~0.98 MB PSS) and maps only libc at idle. Zero Electron, zero Chromium, zero GTK/Qt heavy runtime dependencies.
- 🚀 **High Stream Throughput (945 MB/s plain)**: Pure Goose parser and O(1) circular scrollback (5 MB engine benchmark; ANSI-heavy SGR 389 MB/s, realistic TUI 430 MB/s, Unicode 71 MB/s; observed plain range ~0.73–1.05 GB/s with host load).
- 🎨 **Pure Goose Software Rendering**: The Pixman FFI renderer over `wl_shm` is the only active backend. The 0.2 C Vulkan and OpenGL ES backends were removed with `native/` and are not yet reimplemented in Goose; `--renderer=vulkan` and `--renderer=opengl` fall back to software.
- 🪿 **100% Pure Goose Architecture**: Memory-safe Goose terminal state machine, ANSI/VT parser and direct system-library FFI with zero handwritten C bridge.
- 🎯 **Mathematical Pixel-Perfect Rendering**: Zero-displacement text selection highlight—cell baselines and character alignments remain 100% invariant between typing and selecting. Procedural box-drawing (`U+2500..U+257F`) and block elements (`U+2580..U+259F`) are drawn with integer coordinates directly in all backends to avoid font-scaling seams or misalignment in TUIs.
- 🖼️ **Modern Terminal Graphics**:
  - **Kitty Graphics Protocol**: RGB, RGBA, and PNG support with multi-packet chunked reassembly (`m=1`/`m=0`), targeted deletion by ID (`a=d, i=<id>`), and bounded memory allocations.
  - **Sixel Graphics**: Fast software rasterization with strict 4096&times;4096 dimension protection.
- 🪟 **First-Class Native Wayland Protocols**:
  - `xdg-shell` client window management.
  - `zxdg_decoration_manager_v1` negotiation: sleek integrated CSD title bar on compositors without server decorations, and automatic SSD adaptation on `sway`, `labwc`, or `hyprland`.
  - `zwp_primary_selection_device_manager_v1`: Seamless copy-on-select and middle-click paste without external daemons.
  - `wp_fractional_scale_v1` & `wp_viewporter`: Crisp HiDPI rendering with decoupled 1:1 buffer scaling.
- 🐚 **Semantic Shell Integration (OSC 133)**: Prompt boundary markers, prompt navigation jumps (`Ctrl+Shift+Z`/`X`), and one-key command output selection (`Ctrl+Shift+A`).
- 🔗 **Smart Hyperlinks & URL Picker (OSC 8)**: Clickable URLs with hover feedback and a keyboard-driven Vimium-style URL jump mode (`Ctrl+Shift+O`) that safely opens links with `xdg-open` (no subshell invocation).
- 🔍 **Interactive Scrollback Search**: Lightning-fast regex and substring search through 4,000+ history lines with live match highlighting and word expansion (`Ctrl+Shift+R`).
- 📱 **Touchscreen & Gesture Support**: Single-tap click, smooth inertial drag scrolling, and long-press drag selection.
- 🔒 **Security Hardened by Default**: Dynamically expanding non-blocking PTY write queue (up to 16 MiB), bounded parser parameter limits, strict UTF-8 overlong/surrogate rejection, and safe clipboard sanitization (strips `NUL` and raw `ESC`).

---

## Empirical Benchmarks

Merged results from the current Goosy 2.0 run and the saved historical 0.2 matrix in [`benchmarks/benchmark_results.json`](benchmarks/benchmark_results.json). Full details are in [`BENCHMARK_REPORT.md`](BENCHMARK_REPORT.md). All rows use the same host: Artix Linux x86_64, AMD Ryzen 5 3600 (12 threads), Linux 7.3.4, labwc.

| Terminal Emulator | Backend | Binary Size | Cold Startup | Steady Idle RSS | Idle PSS | Idle CPU (2 s) | Throughput |
|:---|:---|:---:|:---:|:---:|:---:|:---:|:---:|
| **Goosy 2.0 (pure Goose, optimized)** | Pure Goose / shm | **404 KB** | **0.86 ms**¹ | **~3.0 MB** | **~0.98 MB** | **0 ticks (0%)*** | **945 MB/s**³ |
| Goosy 0.2 (Pixman) | C99 + Pixman | 0.39 MB | 31.7 ms | 32.2 MB (18.6 quiet) | 21.4 MB | 0 ticks | 55.6 MB/s² |
| Goosy 0.2 (OpenGL) | C99 + EGL/GLES | 0.39 MB | 113.8 ms | 81.1 MB | 67.1 MB | 0 ticks | 56.8 MB/s² |
| Goosy 0.2 (Vulkan) | C99 + Vulkan | 0.39 MB | 63.7 ms | 42.1 MB | 27.5 MB | 0 ticks | 52.1 MB/s² |
| Foot | C99 + wl_shm | 0.48 MB | 64.0 ms | 20.9 MB | 9.4 MB | 0 ticks | 98.2 MB/s² |
| Alacritty | Rust + OpenGL | 8.30 MB | 164.0 ms | 93.3 MB | 78.1 MB | 1 tick | 55.1 MB/s² |
| Kitty | Python + C + OpenGL | 0.10 MB* | 314.2 ms | 124.7 MB | 104.7 MB | 0 ticks | 80.1 MB/s² |
| Konsole | C++ / Qt6 | 0.05 MB* | 289.3 ms | 100.1 MB | 69.7 MB | 0 ticks | 27.0 MB/s² |

¹ Goosy 2.0 startup is Popen-to-first-Wayland-request probe median 0.86 ms (min 0.77 ms); an earlier strace exec-to-sendmsg pass measured 2.93 ms. Rows marked ² use the historical median of 5 cold runs spawning `true`, so the startup numbers use different methods.
³ Goosy 2.0 throughput is the 5 MB in-repo engine benchmark: plain 945 MB/s, ANSI-heavy SGR 389 MB/s, realistic TUI 430 MB/s, Unicode 71 MB/s (latest noisy-host run; observed plain range ~0.73–1.05 GB/s). This is in-memory engine throughput, not end-to-end rendering. Rows marked ² use 10 MB verified end-to-end streaming with `\033[c` drain synchronization. * Idle CPU / wakeups were verified in pass 3 as 0 ticks and 0 context switches; pass 4 did not re-measure them (event loop unchanged).
* Kitty and Konsole binary sizes are launcher stubs; their runtime libraries are much larger.

Optimization pass 4 results: binary 403,576 B (404 KB; ≤204.8 KB target not met), idle RSS ~3.0 MB and idle PSS ~0.98 MB (targets met), Popen-to-first-request startup median 0.86 ms, plain 945 MB/s (target ≥1 GB/s not consistently met), SGR 389 MB/s, TUI 430 MB/s, Unicode 71 MB/s, scroll ~5M lines/s under noisy host load. Only libc is mapped at idle; default ASCII text uses embedded JetBrains Mono glyph tables and does not load FreeType, HarfBuzz or fontconfig. Full before/after tables, methods and bottlenecks are in [`BENCHMARK_REPORT.md`](BENCHMARK_REPORT.md).

### Microbenchmarks

- 📜 **O(1) Circular Scrollback**: **~5M lines/s** (50,000 line scrollback operations, noisy host run).
- ⚡ **Plain ASCII Streaming**: **945 MB/s** latest suite run (observed ~0.73–1.05 GB/s with host load; 5 MB sequential parsing).
- 🎨 **ANSI-heavy SGR / Realistic TUI / Unicode**: **389 / 430 / 71 MB/s** (5 MB engine workloads).
- 🖼️ **Software Rendering**: direct Pixman FFI from Goose with damage-rectangle union.

---

## Architectural Highlights

```
+-----------------------------------------------------------------------------------------+
|                              Goosy (100% pure Goose)                                    |
|  goosy.goose       -> Event loop, PTY batching, resize, input routing                   |
|  src/parser.goose  -> VT100/VT220/ECMA-48 state machine + ASCII fast path               |
|  src/screen.goose  -> Cells, alt screen, O(1) circular scrollback, wide/combining      |
|  src/utf8.goose    -> Streaming UTF-8 decoder + WCWidth                                 |
|  src/colors.goose  -> 16/256/24-bit palette + hex parser                                |
|  src/input.goose   -> Keysym translation, shortcuts, mouse, paste filter                |
|  src/config.goose  -> Zero-heap INI configuration parser                                |
|  src/renderer.goose-> Per-row damage tracking and frame coordinator                     |
+-----------------------------------------------------------------------------------------+
                     | direct extern FFI (Goose -> system shared libraries)
+-----------------------------------------------------------------------------------------+
|  src/posix.goose   -> libc: PTY, epoll, signalfd, polling, CLI, URL validation          |
|  src/wlproto.goose -> Generated xdg-shell / decoration / primary / fractional tables    |
|  src/wayland.goose -> wl_display, wl_shm, seats, keyboard, pointer, touch, clipboard   |
|  src/xkb.goose     -> libxkbcommon keymap + compose UTF-8 translation                  |
|  src/font.goose    -> FreeType2 + HarfBuzz shaping, glyph cache, fallback faces        |
|  src/fc.goose      -> lazy Fontconfig via libffi (dlopen/dlsym)                         |
|  src/render.goose  -> Pure Goose software compositor via Pixman FFI                    |
|  src/image.goose   -> Sixel decoder + Kitty graphics (raw and PNG via lazy libpng)     |
|  src/libffi.goose  -> libffi bindings for dlopen'd libraries                            |
+-----------------------------------------------------------------------------------------+
```

### 1. Pure Goose Systems Architecture
- **No C implementation files, no C headers, no native bridge.** `native/` was removed entirely; the build system no longer compiles or links any C source.
- **Direct FFI**: Goose `extern` declarations bind libc, Wayland client/cursor, Pixman, FreeType, HarfBuzz and libxkbcommon. Fontconfig, libpng and libffi are resolved at runtime only when needed, keeping startup cold path free of their initialization cost.
- **Wayland protocol tables**: generated at development time by `scripts/gen_wl_proto.py` into `src/wlproto.goose`; the build never invokes `wayland-scanner`.

### 2. Zero-Displacement Pixel-Perfect Rendering
- **Zero Layout-Drift Text Selection**: character, word, quote, line and block selection operate with coordinate invariance.
- **Procedural Box-Drawing & Block Elements**: `U+2500..U+257F` and `U+2580..U+259F` are drawn procedurally via Pixman with integer coordinates.
- **Truecolor Precision**: semicolon and ITU-T T.416 colon forms are supported.

### 3. Native Wayland Protocol Support
- **Client/Server Decorations**: `zxdg_decoration_manager_v1` negotiates CSD/SSD automatically.
- **Primary Selection & Clipboard**: native `zwp_primary_selection_device_manager_v1` and `wl_data_device` support.
- **Fractional Scaling & Viewporter**: `wp_fractional_scale_v1` and `wp_viewport` for crisp HiDPI output.

### 4. Zero-Idle-CPU Event Pipeline
- Blocks on `epoll_wait(-1)` with `signalfd` for SIGCHLD when idle; zero scheduler wakeups and zero CPU ticks.
- 65.536 KB initial PTY write ring with dynamic growth and `EPOLLOUT` backpressure.

### 5. Known 2.0 Scope
- The rendering backend is **Pixman software via direct FFI**. The previous C Vulkan/OpenGL ES backends were removed together with `native/`; `--renderer=vulkan` and `--renderer=opengl` currently select the pure Goose software backend. Hardware GPU rendering is not yet reimplemented in Goose. See [docs/PURE_GOOSE_REWRITE.md](docs/PURE_GOOSE_REWRITE.md).

---

## Prerequisites

### Arch Linux / Artix Linux
```sh
# 1. Install required system development libraries
sudo pacman -S --needed base-devel pkgconf wayland wayland-protocols \
    wayland-cursor pixman freetype2 fontconfig harfbuzz libxkbcommon libpng

# 2. Install the Goose programming language compiler
# Ensure `goose` binary is in your PATH (from https://github.com/aardappel/goose)
```

### Fedora / RHEL
```sh
sudo dnf install gcc pkgconf-pkg-config wayland-devel wayland-protocols-devel \
    libwayland-cursor-devel pixman-devel freetype-devel fontconfig-devel \
    harfbuzz-devel libxkbcommon-devel libpng-devel
```

### Debian / Ubuntu
```sh
sudo apt install build-essential pkg-config libwayland-dev wayland-protocols \
    libwayland-cursor++0 libpixman-1-dev libfreetype6-dev libfontconfig1-dev \
    libharfbuzz-dev libxkbcommon-dev libpng-dev
```

---

## Build & Installation

```sh
# 1. Clone the repository
git clone https://github.com/deactivated0/Goosy.git
cd Goosy

# 2. Build Goosy (generates Wayland protocols, verifies Goose sources, and compiles binary)
./scripts/build.sh

# 3. Test Goosy immediately in your Wayland session
./build/goosy

# 4. Install for current user (~/.local/bin/goosy, desktop launcher, icons, man pages)
./scripts/install.sh

# 5. Clean uninstallation anytime
./scripts/uninstall.sh
```

---

## Compositor Integration

Add a quick keybinding to your Wayland window manager or compositor configuration:

#### Hyprland (`~/.config/hypr/hyprland.conf`)
```ini
bind = $mainMod, Return, exec, goosy
```

#### Sway / i3 (`~/.config/sway/config`)
```ini
bindsym $mod+Return exec goosy
```

#### River (`~/.config/river/init`)
```sh
riverctl map normal Super Return spawn goosy
```

#### Labwc (`~/.config/labwc/rc.xml`)
```xml
<keybind key="W-Return">
  <action name="Execute" command="goosy"/>
</keybind>
```

---

## Keyboard & Mouse Shortcuts

Configuration options and keybindings can be fully customized in `~/.config/goosy/goosy.ini` (see `man goosy.ini`).

### Navigation & Commands
| Keybinding | Action |
|:---|:---|
| `Shift + PageUp` / `Shift + PageDown` | Scroll viewport up / down through history |
| `Ctrl + Shift + C`, `XF86Copy` | Copy current selection to system clipboard |
| `Ctrl + Shift + V`, `XF86Paste` | Paste text from system clipboard |
| `Shift + Insert` | Paste text from primary selection |
| `Ctrl + Shift + R` | Open interactive scrollback search mode |
| `Ctrl + +`, `Ctrl + =` | Increase font size (zoom in) |
| `Ctrl + -` | Decrease font size (zoom out) |
| `Ctrl + 0` | Reset font size to default |
| `Ctrl + Shift + N` | Spawn new terminal window in current working directory (via OSC 7) |
| `Ctrl + Shift + O` | Enter URL jump picker mode |
| `Ctrl + Shift + U` | Enter Unicode hexadecimal code point entry mode |
| `Ctrl + Shift + Z` / `Ctrl + Shift + X` | Jump to previous / next prompt mark (OSC 133 semantic shell integration) |
| `Ctrl + Shift + A` | Select and copy entire output of last command to clipboard (OSC 133) |

### Interactive Scrollback Search Mode
| Keybinding | Action |
|:---|:---|
| `Ctrl + R` / `Ctrl + S` | Step search backward / forward |
| `Ctrl + W` | Extend selection / search to end of current word |
| `Ctrl + Shift + W` | Extend selection to next whitespace boundary |
| `Ctrl + V`, `Ctrl + Shift + V`, `Ctrl + Y` | Paste clipboard contents into search query |
| `Shift + Insert` | Paste primary selection into search query |
| `Escape`, `Ctrl + G` | Cancel search and return to terminal viewport |
| `Return` | Commit search match and copy to primary selection |

### URL Jump Mode (`Ctrl + Shift + O`)
| Keybinding | Action |
|:---|:---|
| `[Key label]` | Open identified link via system default browser (`xdg-open`) |
| `t` | Toggle URL text display inside labels |
| `Escape`, `Ctrl + C`, `Ctrl + G` | Exit URL jump picker mode |

### Mouse & Window Interactions
| Interaction | Action |
|:---|:---|
| `Title bar drag` | Move window across workspace (CSD mode) |
| `Title bar double-click` | Toggle maximize / restore window state |
| `Title bar buttons` | Minimize, Maximize / Restore, Close |
| `Left click + drag` | Select text (copies to primary selection on release; hold `Shift` to override client mouse tracking; hold `Ctrl` for rectangular block selection) |
| `Left double-click` | Select word (hold `Ctrl` for whitespace-only word boundary) |
| `Left triple-click` | Select inside enclosing quotes (`"`, `'`, `` ` ``) or full line |
| `Left quad-click` | Select full line |
| `Right click / drag` | Extend active selection (`Ctrl` forces character selection) |
| `Middle click` | Paste primary selection |
| `Mouse wheel` | Scroll viewport history (hold `Ctrl` to zoom font) |

### Touchscreen Support
| Gesture | Action |
|:---|:---|
| `Single Tap` | Emulates mouse left click |
| `Drag` | Smooth kinetic scrolling through viewport history |
| `Long-Press + Drag` | Emulates mouse text selection drag |

---

## Configuration

Goosy reads configuration from `~/.config/goosy/goosy.ini`. If the file does not exist, standard defaults are applied.

```ini
[main]
font = monospace:size=11
padding = 2
line-spacing = 0
scrollback-lines = 4000
cursor-style = block
title = Goosy
remember-window-size = true
initial-window-size-chars = 80x24
decorations = auto          # auto | client | server | none
title-bar = true
title-bar-height = 28

[colors]
background = 0F141C
foreground = EAEAEA
selection-background = 2A3F5F
selection-foreground = FFFFFF
cursor = 5294E2

# 16-color ANSI Palette (Normal & Bright)
regular0 = 000000
regular1 = E06C75
regular2 = 98C379
regular3 = E5C07B
regular4 = 61AFEF
regular5 = C678DD
regular6 = 56B6C2
regular7 = ABB2BF
bright0  = 5C6370
bright1  = E06C75
bright2  = 98C379
bright3  = E5C07B
bright4  = 61AFEF
bright5  = C678DD
bright6  = 56B6C2
bright7  = FFFFFF

[touch]
long-press-delay = 400      # Milliseconds before long-press drag selection triggers
```

For full option details and syntax rules, consult `man 5 goosy.ini`.

---

## Semantic Shell Integration (OSC 133)

Goosy natively supports **OSC 133** semantic prompt markers. Adding markers enables `Ctrl+Shift+Z`/`X` to jump directly between command prompts and `Ctrl+Shift+A` to copy an entire command's output cleanly:

### Bash (`~/.bashrc`)
```bash
PS1='\[\e]133;A\e\\\]'$PS1'\[\e]133;B\e\\\]'
```

### Zsh (`~/.zshrc`)
```zsh
precmd() { print -Pn "\e]133;A\a" }
preexec() { print -Pn "\e]133;C\a" }
```

### Fish (`~/.config/fish/config.fish`)
```fish
function mark_prompt --on-event fish_prompt
    printf "\e]133;A\e\\"
end
```

---

## Testing & Quality Assurance

Goosy includes a pure Goose test suite covering engine correctness, security boundaries, stress, and benchmark regression:

```sh
# Full suite: engine + security/fuzz/stress + benchmarks (builds with scripts/cc-wrapper.sh)
./scripts/test.sh

# Individual test binaries
goose build --cc scripts/cc-wrapper.sh -o /tmp/goosy_test_engine tests/test_goosy.goose && /tmp/goosy_test_engine
goose build --cc scripts/cc-wrapper.sh -o /tmp/goosy_test_security tests/test_security_goose.goose && /tmp/goosy_test_security
goose build --cc scripts/cc-wrapper.sh -o /tmp/goosy_bench benchmarks/benchmark_engine.goose && /tmp/goosy_bench

# Regenerate documentation screenshots under a running Wayland compositor
python3 scripts/generate_screenshots.py
```

The suite covers VT/ECMA-48 parsing, Unicode width and combining marks, Kitty keyboard,
selection/scrollback/reflow/zoom, config and shortcut compatibility, malformed escape and
image streams, random fuzz input, resource bounds, URL validation, and glyph-cache stress.

---

## License & Acknowledgments

Goosy is free and open-source software distributed under the [MIT License](LICENSE).

- **Goose Programming Language**: Copyright &copy; Wouter van Oortmerssen ([aardappel/goose](https://github.com/aardappel/goose)).
- **Wayland Protocols**: Copyright &copy; respective protocol authors.
- **Rendering Libraries**: Powered by [Pixman](http://pixman.org/), [FreeType 2](https://freetype.org/), and [HarfBuzz](https://harfbuzz.github.io/).
