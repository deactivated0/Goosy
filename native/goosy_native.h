#ifndef GOOSY_NATIVE_H
#define GOOSY_NATIVE_H

#include <stdbool.h>
#include <stdint.h>
#include <stddef.h>

#ifdef GOOSY_WITH_GOOSE_H
#include "goose.h"
#else
/* Fallback declarations for standalone C unit tests compiled outside goose build */
typedef struct {
    void *stack;
    void *hdr;
} gs_rref;
#endif

/* Goose slice ABI (spec §7.10): { data, len } */
typedef struct {
    const uint8_t *data;
    int64_t len;
} goosy_const_bytes_t;

typedef struct {
    uint8_t *data;
    int64_t len;
} goosy_bytes_t;

typedef struct {
    uint32_t *data;
    int64_t   len;
} goosy_u32_slice_t;

typedef struct {
    int32_t *data;
    int64_t  len;
} goosy_i32_slice_t;

typedef struct {
    int64_t *data;
    int64_t  len;
} goosy_i64_slice_t;

typedef struct {
    const uint32_t *data;
    int64_t        len;
} goosy_const_u32_slice_t;

typedef struct {
    void   *data;
    int64_t len;
} goosy_cells_slice_t;

typedef struct __attribute__((packed)) {
    uint32_t cp;
    uint32_t combining;
    uint32_t fg;
    uint32_t bg;
    uint16_t attrs;
    uint8_t  width;
    uint8_t  flags;
    uint8_t  ul_style;
    uint32_t ul_color;
    uint32_t link_id;
} goosy_cell_t;

void goosy_cells_scroll_up(goosy_cells_slice_t cells, int32_t cols, int32_t top, int32_t bottom, int32_t count);
void goosy_cells_scroll_down(goosy_cells_slice_t cells, int32_t cols, int32_t top, int32_t bottom, int32_t count);
void goosy_screen_scroll_up(goosy_cells_slice_t cells, int32_t cols, int32_t top, int32_t bottom, int32_t count,
                            goosy_bytes_t prompt_rows, goosy_bytes_t wrapped_rows, goosy_bytes_t dirty_rows,
                            uint32_t fg, uint32_t bg);
void goosy_push_scrollback(goosy_cells_slice_t sb_cells, int32_t sb_cols, int32_t dst_line,
                           goosy_cells_slice_t cells, int32_t cols, int32_t row,
                           goosy_bytes_t sb_prompt, goosy_bytes_t sb_wrapped,
                           goosy_const_bytes_t prompt_rows, goosy_const_bytes_t wrapped_rows);
void goosy_cells_copy(goosy_cells_slice_t dst, int64_t dst_offset, goosy_cells_slice_t src, int64_t src_offset, int64_t count);
void goosy_cells_fill(goosy_cells_slice_t cells, int64_t start_idx, int64_t count, uint32_t fg, uint32_t bg);
void goosy_cells_normalize_grid(goosy_cells_slice_t cells, int32_t cols, int32_t rows, int32_t offset,
                                goosy_bytes_t prompt_rows, goosy_bytes_t wrapped_rows);
int32_t goosy_cells_write_ascii(goosy_cells_slice_t cells, int64_t row_base, int32_t cx,
                                goosy_const_bytes_t data, int64_t data_pos, int32_t max_count,
                                uint32_t fg, uint32_t bg, uint32_t attrs,
                                uint32_t ul_style, uint32_t ul_color, uint32_t link_id);
int32_t goosy_fast_sgr(goosy_const_bytes_t data, int64_t pos,
                       goosy_u32_slice_t out_state,
                       goosy_const_u32_slice_t ansi_pal);
int64_t goosy_stream_fast(goosy_cells_slice_t cells, int32_t cols, int32_t rows,
                          goosy_i32_slice_t state,
                          goosy_const_u32_slice_t ansi_pal,
                          goosy_cells_slice_t sb_cells, int32_t sb_cols, int32_t sb_cap,
                          goosy_bytes_t sb_prompt, goosy_bytes_t sb_wrapped,
                          goosy_bytes_t prompt_rows, goosy_bytes_t wrapped_rows,
                          goosy_i64_slice_t sb_ids, goosy_i64_slice_t live_ids,
                          goosy_i64_slice_t id_state,
                          goosy_const_bytes_t data, int64_t pos);

/* -------------------------------------------------------------------------
 * Event types returned from native Wayland/input/PTY bridge to Goose
 * ------------------------------------------------------------------------- */
enum {
    GOOSY_EV_NONE            = 0,
    GOOSY_EV_CLOSE           = 1,
    GOOSY_EV_CONFIGURE       = 2,  /* a=width_px, b=height_px, c=scale */
    GOOSY_EV_FRAME_DONE      = 3,
    GOOSY_EV_KEY             = 4,  /* a=keysym, b=mods, c=utf8_len */
    GOOSY_EV_POINTER_MOTION  = 5,  /* a=x_px, b=y_px, c=mods */
    GOOSY_EV_POINTER_BUTTON  = 6,  /* a=button, b=pressed(1/0), c=mods */
    GOOSY_EV_POINTER_AXIS    = 7,  /* a=delta_y (positive=down, negative=up), b=mods */
    GOOSY_EV_FOCUS           = 8,  /* a=focused(1/0) */
    GOOSY_EV_CLIPBOARD_DATA  = 9,  /* clipboard paste payload ready */
    GOOSY_EV_PRIMARY_DATA    = 10, /* primary selection paste payload ready */
    GOOSY_EV_TOUCH_DOWN      = 11, /* a=x_px, b=y_px, c=touch_id */
    GOOSY_EV_TOUCH_UP        = 12, /* a=touch_id */
    GOOSY_EV_TOUCH_MOTION    = 13  /* a=x_px, b=y_px, c=touch_id */
};

/* Modifier bitmask shared with Goose input module */
enum {
    GOOSY_MOD_SHIFT = 1 << 0,
    GOOSY_MOD_CTRL  = 1 << 1,
    GOOSY_MOD_ALT   = 1 << 2,
    GOOSY_MOD_SUPER = 1 << 3
};

/* Poll bitmask returned by goosy_poll_wait */
enum {
    GOOSY_POLL_ERR     = -1,
    GOOSY_POLL_TIMEOUT = 0,
    GOOSY_POLL_WAYLAND = 1 << 0,
    GOOSY_POLL_PTY     = 1 << 1,
    GOOSY_POLL_SIGNAL  = 1 << 2,
    GOOSY_POLL_PTY_HUP = 1 << 3,
    GOOSY_POLL_TIMER   = 1 << 4,
    GOOSY_POLL_AUX     = 1 << 5
};

/* -------------------------------------------------------------------------
 * POSIX PTY, Spawn & URL Launch API (native/goosy_pty.c)
 * ------------------------------------------------------------------------- */
int32_t goosy_pty_spawn(goosy_const_bytes_t shell_override,
                       goosy_const_bytes_t term_env,
                       int32_t cols, int32_t rows,
                       int32_t width_px, int32_t height_px);
int32_t goosy_pty_fd(void);
int32_t goosy_pty_child_pid(void);
int64_t goosy_pty_read(goosy_bytes_t buf);
int64_t goosy_pty_write(goosy_const_bytes_t data);
int32_t goosy_pty_has_pending_write(void);
int64_t goosy_pty_flush(void);
int32_t goosy_pty_resize(int32_t cols, int32_t rows, int32_t width_px, int32_t height_px);
int32_t goosy_pty_check_child(void); /* 0=alive, 1=exited, -1=error */
int32_t goosy_pty_exit_code(void);
void    goosy_pty_close(void);

/* Safe process spawning (never invokes a shell) */
int32_t goosy_spawn_self(goosy_const_bytes_t cwd);
int32_t goosy_validate_url(goosy_const_bytes_t url);
int32_t goosy_open_url(goosy_const_bytes_t url);

/* -------------------------------------------------------------------------
 * Linux epoll + signalfd Event Loop API (native/goosy_poll.c)
 * ------------------------------------------------------------------------- */
int32_t goosy_poll_init(int32_t wl_fd, int32_t pty_fd);
int32_t goosy_poll_wait(int32_t timeout_ms);
int32_t goosy_poll_terminated(void);
void    goosy_poll_arm_repeat(int32_t delay_ms, int32_t interval_ms);
void    goosy_poll_disarm_repeat(void);
typedef void (*goosy_poll_aux_cb_t)(int32_t fd, uint32_t events);
int32_t goosy_poll_watch_fd(int32_t fd, uint32_t events);
void    goosy_poll_unwatch_fd(int32_t fd);
void    goosy_poll_set_aux_handler(goosy_poll_aux_cb_t cb);
void    goosy_poll_close(void);
int64_t goosy_time_monotonic_ns(void);

/* -------------------------------------------------------------------------
 * Native Wayland + xdg-shell + wl_shm + Clipboard + Touch (native/goosy_wayland.c)
 * ------------------------------------------------------------------------- */
int32_t goosy_wl_init(goosy_const_bytes_t title, goosy_const_bytes_t app_id,
                     int32_t init_width, int32_t init_height);
int32_t goosy_wl_fd(void);
int32_t goosy_wl_dispatch_pending(void);
int32_t goosy_wl_prepare_and_read(void);
int32_t goosy_wl_flush(void);
int32_t goosy_wl_poll_event(void);
int32_t goosy_wl_ev_a(void);
int32_t goosy_wl_ev_b(void);
int32_t goosy_wl_ev_c(void);
int64_t goosy_wl_ev_utf8(goosy_bytes_t out_buf);
void    goosy_wl_set_title(goosy_const_bytes_t title);
int32_t goosy_wl_width(void);
int32_t goosy_wl_height(void);
int32_t goosy_wl_scale(void);
bool    goosy_wl_frame_ready(void);
void    goosy_wl_request_frame_callback(void);
struct wl_display *goosy_wl_get_display(void);
struct wl_surface *goosy_wl_get_surface(void);
int32_t goosy_wl_is_maximized(void);
int32_t goosy_wl_is_fullscreen(void);
int32_t goosy_wl_is_activated(void);
int32_t goosy_wl_is_csd(void);
void    goosy_wl_set_decoration_mode(int32_t pref);
void    goosy_wl_toplevel_move(void);
void    goosy_wl_toplevel_resize(int32_t edges);
void    goosy_wl_toplevel_minimize(void);
void    goosy_wl_toplevel_toggle_maximize(void);
void    goosy_wl_handle_timer_repeat(void);
void    goosy_wl_set_cursor_shape(int32_t shape);
int32_t goosy_wl_clipboard_set(goosy_const_bytes_t text);
int32_t goosy_wl_clipboard_request(void);
int64_t goosy_wl_clipboard_read(goosy_bytes_t out_buf);
int32_t goosy_wl_primary_set(goosy_const_bytes_t text);
int32_t goosy_wl_primary_request(void);
int64_t goosy_wl_primary_read(goosy_bytes_t out_buf);
void    goosy_wl_clipboard_service(void);
int32_t goosy_wl_clipboard_next_timeout_ms(void);
void    goosy_wl_close(void);
void    goosy_wl_update_opaque_region(int32_t width, int32_t height);

/* Internal bridge hooks between Wayland, XKB, and Renderer */
struct goosy_shm_buffer {
    void    *wl_buffer;
    uint32_t *pixels;
    int32_t  width;
    int32_t  height;
    int32_t  stride;
    size_t   size;
    bool     busy;
};

struct goosy_shm_buffer *goosy_wl_acquire_buffer(void);
void goosy_wl_commit_damage(struct goosy_shm_buffer *buf,
                           int32_t x, int32_t y, int32_t w, int32_t h,
                           bool request_frame_cb);

/* -------------------------------------------------------------------------
 * libxkbcommon Keyboard API (native/goosy_xkb.c)
 * ------------------------------------------------------------------------- */
int32_t goosy_xkb_init(void);
int32_t goosy_xkb_set_keymap_fd(int32_t fd, uint32_t size);
void    goosy_xkb_update_mods(uint32_t depressed, uint32_t latched,
                             uint32_t locked, uint32_t group);
int32_t goosy_xkb_current_mods(void);
int32_t goosy_xkb_translate_key(uint32_t keycode, bool pressed,
                               uint32_t *out_keysym, int32_t *out_mods,
                               uint8_t *utf8_buf, int32_t utf8_cap,
                               int32_t *out_utf8_len);
void    goosy_xkb_close(void);

/* -------------------------------------------------------------------------
 * FreeType + Fontconfig + HarfBuzz Font Engine API (native/goosy_font.c)
 * ------------------------------------------------------------------------- */
typedef struct {
    int32_t  width;
    int32_t  height;
    int32_t  stride;
    int32_t  bearing_x;
    int32_t  bearing_y;
    int32_t  advance;
    uint8_t  is_color; /* 1 = BGRA emoji bitmap, 0 = 8-bit grayscale alpha */
    uint8_t *bitmap;   /* owned by glyph cache */
} goosy_glyph_t;

int32_t goosy_font_init(goosy_const_bytes_t family, int32_t size_pt, int32_t dpi, int32_t line_spacing_px);
int32_t goosy_font_resize(int32_t size_pt, int32_t dpi);
int32_t goosy_font_cell_width(void);
int32_t goosy_font_cell_height(void);
int32_t goosy_font_baseline(void);
int32_t goosy_font_ui_cell_width(void);
int32_t goosy_font_ui_cell_height(void);
int32_t goosy_font_ui_baseline(void);
uint32_t goosy_font_generation(void);
const goosy_glyph_t *goosy_font_get_glyph(uint32_t codepoint, uint8_t style_flags);
const goosy_glyph_t *goosy_font_shape_ligature(const uint32_t *cps, int32_t len, uint8_t style_flags);
int32_t             goosy_font_is_rtl(uint32_t cp);
void                goosy_font_close(void);

/* -------------------------------------------------------------------------
 * Pixman Software Renderer & Graphics API (native/goosy_render.c, goosy_image.c)
 * ------------------------------------------------------------------------- */
int32_t goosy_render_begin(uint32_t bg_rgb);
void    goosy_render_fill_rect(int32_t x, int32_t y, int32_t w, int32_t h, uint32_t rgb);
void    goosy_render_cell(int32_t px, int32_t py, int32_t cell_w, int32_t cell_h,
                         uint32_t codepoint, uint32_t fg_rgb, uint32_t bg_rgb,
                         uint32_t attr_flags, int32_t span_cols);
void    goosy_render_cell_ext(int32_t px, int32_t py, int32_t cell_w, int32_t cell_h,
                             uint32_t codepoint, uint32_t combining, uint32_t fg_rgb, uint32_t bg_rgb,
                             uint32_t attr_flags, int32_t span_cols,
                             uint8_t ul_style, uint32_t ul_color);
void    goosy_render_cursor(int32_t px, int32_t py, int32_t cell_w, int32_t cell_h,
                           uint32_t color_rgb, int32_t style);
void    goosy_render_damage(int32_t x, int32_t y, int32_t w, int32_t h);
int32_t goosy_render_title_icon(int32_t x, int32_t y, int32_t size_px);
void    goosy_render_images(int32_t pad_px, int32_t title_h, int32_t view_top_abs_row,
                           int32_t rows, int32_t cols, int32_t cell_w, int32_t cell_h);
void    goosy_render_end(bool request_frame_cb);
void    goosy_render_close(void);

/* Sixel & Kitty Graphics */
int32_t goosy_sixel_decode(goosy_const_bytes_t data, int32_t col, int32_t abs_row, int32_t cell_w, int32_t cell_h);
int32_t goosy_kitty_graphics(goosy_const_bytes_t data, int32_t col, int32_t abs_row, int32_t cell_w, int32_t cell_h);
void    goosy_image_scroll(int32_t evicted_lines);
void    goosy_image_clear(void);

/* -------------------------------------------------------------------------
 * Config / Environment Helper API (native/goosy_pty.c)
 * ------------------------------------------------------------------------- */
int64_t     goosy_env_get(goosy_const_bytes_t name, goosy_bytes_t out_buf);
int64_t     goosy_file_read(goosy_const_bytes_t path, goosy_bytes_t out_buf);
int32_t     goosy_state_load_cols(void);
int32_t     goosy_state_load_rows(void);
void        goosy_state_save_geometry(int32_t cols, int32_t rows);

/* Command-line inspection helpers (native/goosy_pty.c & goosy_poll.c) */
int32_t     goosy_cmdline_cols(void);
int32_t     goosy_cmdline_rows(void);
int32_t     goosy_cmdline_has_custom_size(void);
int32_t     goosy_cmdline_hold(void);
int32_t     goosy_cmdline_renderer(void);
void        goosy_renderer_print_info(void);
const char *goosy_cmdline_title(void);
const char *goosy_cmdline_cwd(void);
void        goosy_poll_detach_pty(void);

#endif /* GOOSY_NATIVE_H */
