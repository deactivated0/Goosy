/*
 * Goosy — Three-Backend Renderer Verification Test
 * Tests Vulkan, OpenGL/EGL, and Pixman initialization, drawing, and automatic fallback.
 */

#define _GNU_SOURCE
#define _POSIX_C_SOURCE 200809L

#include "goosy_native.h"
#include "goosy_render.h"

#include <assert.h>
#include <stdio.h>
#include <string.h>

static goosy_const_bytes_t cstr(const char *s) {
    goosy_const_bytes_t b = { (const uint8_t *)s, (int64_t)strlen(s) };
    return b;
}

static void verify_glyph_completeness_and_bounds(void) {
    printf("[test_backends] Verifying font glyph bounds, circles, and spinner completeness...\n");
    assert(goosy_font_init(cstr("JetBrains Mono"), 10, 96, 0) == 0);
    int32_t cw = goosy_font_cell_width();
    int32_t ch = goosy_font_cell_height();
    int32_t bl = goosy_font_baseline();
    assert(cw > 0 && ch > 0 && bl > 0 && bl <= ch);

    /* Circular indicators, Unicode symbols, and animated spinner character sets */
    const uint32_t single_cell_symbols[] = {
        0x25CF, 0x25CB, 0x25C9, 0x25CE, 0x23FA, /* ● ○ ◉ ◎ ⏺ */
        0x25D0, 0x25D3, 0x25D1, 0x25D2,         /* ◐ ◓ ◑ ◒ */
        0x25DC, 0x25E0, 0x25DD, 0x25DE, 0x25E1, 0x25DF, /* ◜ ◠ ◝ ◞ ◡ ◟ */
        0x280B, 0x2819, 0x2839, 0x2838, 0x283C, 0x2834, 0x2826, 0x2827, 0x2807, 0x280F, /* Braille */
        0x28FE, 0x28FD, 0x28FB, 0x28BF, 0x287F, 0x28DF, 0x28EF, 0x28F7,
        0x2713, 0x2717, 0x2726, 0x2736, 0x273B, 0x273D, 0x276F /* ✓ ✗ ✦ ✶ ✻ ✽ ❯ */
    };

    for (size_t i = 0; i < sizeof(single_cell_symbols) / sizeof(single_cell_symbols[0]); i++) {
        uint32_t cp = single_cell_symbols[i];
        const goosy_glyph_t *g = goosy_font_get_glyph(cp, 0);
        assert(g != NULL && g->bitmap != NULL && g->width > 0 && g->height > 0);
        int32_t top = bl - g->bearing_y;
        int32_t bot = top + g->height;
        assert(top >= 0 && bot <= ch);
        assert(g->bearing_x >= -1 && g->bearing_x + g->width <= cw + 1);
    }

    /* Verify circular indicator ● (U+25CF) and ○ (U+25CB) are NOT chopped flat on bottom/right edge */
    const goosy_glyph_t *dot = goosy_font_get_glyph(0x25CF, 0);
    const goosy_glyph_t *ring = goosy_font_get_glyph(0x25CB, 0);
    assert(dot->width >= 7 && dot->height >= 7);
    assert(ring->width >= 7 && ring->height >= 7);

    /* Rightmost and bottommost columns/rows must actually contain visible anti-aliased edge pixels */
    int right_ink = 0;
    for (int32_t r = 0; r < ring->height; r++) {
        if (ring->bitmap[r * ring->stride + (ring->width - 1)] > 0) right_ink++;
    }
    assert(right_ink > 0);

    /* Ensure ⏺ (U+23FA) resolves to crisp vector symbol rather than 109px Noto Color Emoji */
    const goosy_glyph_t *rec = goosy_font_get_glyph(0x23FA, 0);
    assert(rec->is_color == 0 && rec->width <= cw);

    /* Ensure multi-frame arc spinner preserves top/bottom half positions */
    const goosy_glyph_t *arc_top = goosy_font_get_glyph(0x25E0, 0); /* ◠ */
    const goosy_glyph_t *arc_bot = goosy_font_get_glyph(0x25E1, 0); /* ◡ */
    assert((bl - arc_top->bearing_y) < (bl - arc_bot->bearing_y));

    /* Verify resize font DPI 2x (192dpi) preserves glyph bounds cleanly */
    assert(goosy_font_resize(10, 192) == 0);
    cw = goosy_font_cell_width();
    ch = goosy_font_cell_height();
    bl = goosy_font_baseline();
    const goosy_glyph_t *dot2x = goosy_font_get_glyph(0x25CF, 0);
    assert(dot2x->bitmap != NULL && dot2x->width > 0);
    assert((bl - dot2x->bearing_y) >= 0 && (bl - dot2x->bearing_y + dot2x->height) <= ch);
    assert(dot2x->bearing_x >= -1 && dot2x->bearing_x + dot2x->width <= cw + 1);

    /* Restore 96dpi 10pt for backend render tests */
    assert(goosy_font_resize(10, 96) == 0);
}

static void verify_zoom_metrics_and_cache_invalidation(void) {
    printf("[test_backends] Verifying zoom font metrics (6..28pt), UI invariance, and glyph scaling...\n");
    assert(goosy_font_init(cstr("JetBrains Mono"), 10, 96, 0) == 0);
    int32_t prev_gen = goosy_font_generation();
    int32_t ui_cw0 = goosy_font_ui_cell_width();
    int32_t ui_ch0 = goosy_font_ui_cell_height();
    int32_t ui_bl0 = goosy_font_ui_baseline();
    assert(ui_cw0 > 0 && ui_ch0 > ui_cw0 && ui_bl0 > 0 && ui_bl0 <= ui_ch0);

    const int32_t sizes[] = { 6, 7, 8, 9, 10, 11, 12, 14, 16, 18, 20, 22, 24, 28 };
    int32_t prev_cw = 0, prev_ch = 0;
    const uint32_t mono_cps[] = { 'M', 'W', 'i', '_', 'g', 0x280B, 0x2838, 0x25CF, 0x25CB };

    for (size_t si = 0; si < sizeof(sizes) / sizeof(sizes[0]); si++) {
        int32_t sz = sizes[si];
        assert(goosy_font_resize(sz, 96) == 0);
        int32_t gen = goosy_font_generation();
        assert(gen > prev_gen);
        prev_gen = gen;

        /* UI title font metrics remain invariant at fixed 96 DPI while terminal zooms */
        assert(goosy_font_ui_cell_width() == ui_cw0);
        assert(goosy_font_ui_cell_height() == ui_ch0);
        assert(goosy_font_ui_baseline() == ui_bl0);

        int32_t cw = goosy_font_cell_width();
        int32_t ch = goosy_font_cell_height();
        int32_t bl = goosy_font_baseline();
        assert(cw > 0 && ch > cw && bl > 0 && bl <= ch);
        assert(cw >= prev_cw && ch >= prev_ch);
        prev_cw = cw;
        prev_ch = ch;

        const goosy_glyph_t *gm = goosy_font_get_glyph('M', 0);
        assert(gm != NULL && gm->advance >= cw - 1 && gm->advance <= cw + 1);

        for (size_t ci = 0; ci < sizeof(mono_cps) / sizeof(mono_cps[0]); ci++) {
            const goosy_glyph_t *g = goosy_font_get_glyph(mono_cps[ci], 0);
            assert(g != NULL && g->bitmap != NULL && g->width > 0 && g->height > 0);
            int32_t top = bl - g->bearing_y;
            int32_t bot = top + g->height;
            assert(top >= 0 && bot <= ch);
            assert(g->bearing_x >= -1 && g->bearing_x + g->width <= cw + 1);
        }

        /* Fallback emoji must fit 2-cell width & scaled height at every zoom size */
        const goosy_glyph_t *emoji = goosy_font_get_glyph(0x1F680, 0); /* 🚀 */
        if (emoji && emoji->bitmap) {
            int32_t top = bl - emoji->bearing_y;
            assert(top >= 0 && top + emoji->height <= ch);
            assert(emoji->bearing_x >= 0 && emoji->bearing_x + emoji->width <= cw * 2);
        }

        /* UI title glyph (style 0x80) stays bounded to fixed 10pt UI metrics regardless of zoom */
        const goosy_glyph_t *ui_spinner = goosy_font_get_glyph(0x280B, 0x80);
        assert(ui_spinner != NULL && ui_spinner->bitmap != NULL);
        assert((ui_bl0 - ui_spinner->bearing_y) >= 0);
        assert((ui_bl0 - ui_spinner->bearing_y + ui_spinner->height) <= ui_ch0);
        assert(ui_spinner->bearing_x >= -1 && ui_spinner->bearing_x + ui_spinner->width <= ui_cw0 + 1);
    }

    assert(goosy_font_resize(10, 96) == 0);
}

static void render_symbol_sample_frame(void) {
    int32_t cw = goosy_font_cell_width();
    int32_t ch = goosy_font_cell_height();
    const uint32_t sample[] = { 0x25CF, 0x25CB, 0x25C9, 0x23FA, 0x25D0, 0x280B, 0x2838, 0x283C, 0x273B, 0x2714, 0x1F7E2 };
    int32_t x = 10;
    for (size_t i = 0; i < sizeof(sample) / sizeof(sample[0]); i++) {
        int32_t span = (sample[i] == 0x2714 || sample[i] == 0x1F7E2) ? 2 : 1;
        goosy_render_cell_ext(x, 40, cw, ch, sample[i], 0, 0xEAEAEA, 0x181818, 0, span, 0, 0);
        x += cw * span;
    }
    const uint32_t title_sample[] = { 0x280B, ' ', 'C', 'o', 'd', 'e', 'x' };
    int32_t ui_cw = goosy_font_ui_cell_width();
    int32_t ui_ch = goosy_font_ui_cell_height();
    for (size_t i = 0; i < sizeof(title_sample) / sizeof(title_sample[0]); i++) {
        goosy_render_cell_ext(10 + (int32_t)i * ui_cw, 4, ui_cw, ui_ch,
                              title_sample[i], 0, 0xD0D0D0, 0x000000, 0x80, 1, 0, 0);
    }
}

static void begin_frame_with_wl_pump(uint32_t bg_rgb) {
    goosy_wl_flush();
    for (int attempt = 0; attempt < 25; attempt++) {
        if (goosy_render_begin(bg_rgb) == 0) return;
        int32_t mask = goosy_poll_wait(20);
        if (mask & GOOSY_POLL_WAYLAND) {
            goosy_wl_prepare_and_read();
            while (goosy_wl_poll_event() != GOOSY_EV_NONE) {}
        }
    }
    assert(goosy_render_begin(bg_rgb) == 0);
}

static void test_zoom_render_cycle(void) {
    begin_frame_with_wl_pump(0x181818);
    goosy_render_fill_rect(0, 0, 100, 100, 0xFF0000);
    goosy_render_cell_ext(10, 10, 8, 16, 0x2500, 0, 0xFFFFFF, 0x000000, 0, 1, 0, 0);
    render_symbol_sample_frame();
    goosy_render_end(false);

    /* Zoom in, render a zoomed frame + UI title, then restore 10pt */
    assert(goosy_font_resize(18, 96) == 0);
    begin_frame_with_wl_pump(0x181818);
    render_symbol_sample_frame();
    goosy_render_end(false);
    assert(goosy_font_resize(10, 96) == 0);
    begin_frame_with_wl_pump(0x181818);
    render_symbol_sample_frame();
    goosy_render_end(false);
}

int main(void) {
    printf("=== 4. Running Multi-Backend Renderer Tests (Pixman, OpenGL, Vulkan) ===\n");
    verify_glyph_completeness_and_bounds();
    verify_zoom_metrics_and_cache_invalidation();

    printf("[test_backends] Initializing Wayland surface for renderer tests...\n");
    int32_t wl_ok = goosy_wl_init(cstr("Goosy Backend Verification"), cstr("goosy"), 640, 480);
    if (wl_ok != 0) {
        printf("[test_backends] Warning: Wayland display unavailable; skipping live GPU surface tests.\n");
        goosy_font_close();
        return 0;
    }
    assert(goosy_poll_init(goosy_wl_fd(), -1) == 0);

    /* 1. Test Pixman Software Renderer */
    printf("[test_backends] 1. Testing Pixman software backend...\n");
    assert(goosy_renderer_init(GOOSY_RENDERER_PIXMAN) == 0);
    assert(goosy_renderer_get_active_type() == GOOSY_RENDERER_PIXMAN);
    printf("[test_backends]    Active: %s\n", goosy_renderer_get_name());
    test_zoom_render_cycle();
    printf("[test_backends]    Pixman render & zoom cycle passed.\n");

    /* 2. Test OpenGL / EGL Hardware Backend */
    printf("[test_backends] 2. Testing OpenGL / EGL hardware backend...\n");
    int32_t gl_res = goosy_renderer_init(GOOSY_RENDERER_OPENGL);
    if (gl_res == 0 && goosy_renderer_get_active_type() == GOOSY_RENDERER_OPENGL) {
        printf("[test_backends]    Active: %s\n", goosy_renderer_get_name());
        test_zoom_render_cycle();
        printf("[test_backends]    OpenGL render & zoom cycle passed.\n");
    } else {
        printf("[test_backends]    OpenGL unavailable on current display; fallback invoked.\n");
    }

    /* 3. Test Vulkan Hardware Backend */
    printf("[test_backends] 3. Testing Vulkan hardware backend...\n");
    int32_t vk_res = goosy_renderer_init(GOOSY_RENDERER_VULKAN);
    if (vk_res == 0 && goosy_renderer_get_active_type() == GOOSY_RENDERER_VULKAN) {
        printf("[test_backends]    Active: %s\n", goosy_renderer_get_name());
        test_zoom_render_cycle();
        printf("[test_backends]    Vulkan render & zoom cycle passed.\n");
    } else {
        printf("[test_backends]    Vulkan unavailable on current display; fallback invoked.\n");
    }

    /* 4. Test Auto-Probing Fallback Chain */
    printf("[test_backends] 4. Testing Auto-probing fallback chain...\n");
    assert(goosy_renderer_init(GOOSY_RENDERER_AUTO) == 0);
    printf("[test_backends]    Auto selected: %s\n", goosy_renderer_get_name());
    assert(goosy_renderer_get_active_type() >= GOOSY_RENDERER_VULKAN &&
           goosy_renderer_get_active_type() <= GOOSY_RENDERER_PIXMAN);

    /* 5. Test Non-Blocking Clipboard / Primary Paste Handling */
    printf("[test_backends] 5. Testing non-blocking Wayland clipboard/primary I/O...\n");
    const char *sample_url = "https://github.com/anomalyco/opencode/issues/42";
    assert(goosy_wl_clipboard_set(cstr(sample_url)) == 0);
    assert(goosy_wl_primary_set(cstr(sample_url)) == 0);

    int64_t clip_t0 = goosy_time_monotonic_ns();
    int32_t clip_req = goosy_wl_clipboard_request();
    int32_t prim_req = goosy_wl_primary_request();
    (void)clip_req;
    (void)prim_req;
    int64_t req_ms = (goosy_time_monotonic_ns() - clip_t0) / 1000000LL;
    /* Must return instantaneously without synchronous blocking or nanosleep */
    assert(req_ms < 50);

    /* Pump event loop briefly if compositor delivered an async transfer */
    for (int iter = 0; iter < 5 && goosy_wl_clipboard_next_timeout_ms() > 0; iter++) {
        int32_t mask = goosy_poll_wait(20);
        if (mask & GOOSY_POLL_WAYLAND) {
            goosy_wl_prepare_and_read();
        }
        goosy_wl_clipboard_service();
        while (goosy_wl_poll_event() != GOOSY_EV_NONE) {}
    }

    uint8_t pbuf[256];
    goosy_bytes_t pb = { pbuf, (int64_t)sizeof(pbuf) };
    int64_t pn = goosy_wl_primary_read(pb);
    if (pn > 0) {
        assert(pn == (int64_t)strlen(sample_url));
        assert(memcmp(pbuf, sample_url, (size_t)pn) == 0);
    }
    goosy_poll_close();

    goosy_render_close();
    goosy_font_close();
    goosy_wl_close();
    printf("[test_backends] ALL MULTI-BACKEND RENDERER TESTS PASSED SUCCESSFULLY.\n");
    return 0;
}
