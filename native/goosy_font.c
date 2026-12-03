/*
 * Goosy — FreeType2 + Fontconfig + HarfBuzz Font & Glyph Cache Bridge
 * Uses a bounded open-addressed glyph cache to keep RAM tiny and avoid
 * per-frame rasterization or heap churn.
 */

#define _POSIX_C_SOURCE 200809L

#include "goosy_native.h"

#include <fontconfig/fontconfig.h>
#include <ft2build.h>
#include FT_FREETYPE_H
#include <hb.h>
#include <hb-ft.h>

#include <stdlib.h>
#include <string.h>

#define GLYPH_CACHE_CAP 4096 /* Power of 2, bounded RAM */

typedef struct {
    uint64_t     key; /* (codepoint << 8) | style_flags */
    bool         used;
    goosy_glyph_t glyph;
} glyph_entry_t;

static FT_Library    g_ft         = NULL;
static FT_Face       g_face_reg   = NULL;
static FT_Face       g_face_bold  = NULL;
static FT_Face       g_face_ital  = NULL;
static FT_Face       g_face_emoji = NULL;
static FT_Face       g_face_ui    = NULL;
static hb_font_t    *g_hb_reg     = NULL;

static char          g_family[128] = "monospace";
static int32_t       g_size_pt     = 11;
static int32_t       g_dpi         = 96;
static int32_t       g_line_space  = 0;
static int32_t       g_cell_w      = 8;
static int32_t       g_cell_h      = 16;
static int32_t       g_baseline    = 12;
static int32_t       g_ui_cell_w   = 8;
static int32_t       g_ui_cell_h   = 18;
static int32_t       g_ui_baseline = 14;
static uint32_t      g_font_gen    = 1;

#define MAX_FALLBACK_FACES 16
static FT_Face g_fallback_faces[MAX_FALLBACK_FACES];
static int32_t g_fallback_pt[MAX_FALLBACK_FACES];
static int32_t g_fallback_dpi[MAX_FALLBACK_FACES];
static int32_t g_fallback_h[MAX_FALLBACK_FACES];
static int32_t g_fallback_count = 0;

static inline bool is_wide_char(uint32_t cp) {
    if (cp < 0x1100) return false;
    if ((cp >= 0x1100 && cp <= 0x115F) ||
        cp == 0x231A || cp == 0x231B ||
        (cp >= 0x23E9 && cp <= 0x23EC) ||
        cp == 0x23F0 || cp == 0x23F3 ||
        cp == 0x2329 || cp == 0x232A ||
        (cp >= 0x25FD && cp <= 0x25FE) ||
        (cp >= 0x2614 && cp <= 0x2615) ||
        (cp >= 0x2648 && cp <= 0x2653) ||
        cp == 0x267F || cp == 0x2693 || cp == 0x26A1 ||
        (cp >= 0x26AA && cp <= 0x26AB) ||
        (cp >= 0x26BD && cp <= 0x26BE) ||
        (cp >= 0x26C4 && cp <= 0x26C5) ||
        cp == 0x26CE || cp == 0x26D4 || cp == 0x26EA ||
        (cp >= 0x26F2 && cp <= 0x26F3) ||
        cp == 0x26F5 || cp == 0x26FA || cp == 0x26FD ||
        cp == 0x2702 || cp == 0x2705 ||
        (cp >= 0x2708 && cp <= 0x270D) ||
        cp == 0x270F || cp == 0x2712 || cp == 0x2714 || cp == 0x2716 ||
        cp == 0x271D || cp == 0x2721 || cp == 0x2728 ||
        (cp >= 0x2733 && cp <= 0x2734) ||
        cp == 0x2744 || cp == 0x2747 || cp == 0x274C || cp == 0x274E ||
        (cp >= 0x2753 && cp <= 0x2755) ||
        cp == 0x2757 || (cp >= 0x2763 && cp <= 0x2764) ||
        (cp >= 0x2795 && cp <= 0x2797) ||
        cp == 0x27A1 || cp == 0x27B0 || cp == 0x27BF ||
        (cp >= 0x2934 && cp <= 0x2935) ||
        (cp >= 0x2B05 && cp <= 0x2B07) ||
        (cp >= 0x2B1B && cp <= 0x2B1C) ||
        cp == 0x2B50 || cp == 0x2B55 ||
        (cp >= 0x2E80 && cp <= 0x303E) ||
        (cp >= 0x3040 && cp <= 0xA4CF) ||
        (cp >= 0xAC00 && cp <= 0xD7A3) ||
        (cp >= 0xF900 && cp <= 0xFAFF) ||
        (cp >= 0xFE10 && cp <= 0xFE19) ||
        (cp >= 0xFE30 && cp <= 0xFE6F) ||
        (cp >= 0xFF00 && cp <= 0xFF60) ||
        (cp >= 0xFFE0 && cp <= 0xFFE6) ||
        (cp >= 0x1F000 && cp <= 0x1FAFF) ||
        (cp >= 0x20000 && cp <= 0x3FFFD)) {
        return true;
    }
    return false;
}

static uint8_t *downsample_area_box(const uint8_t *src, int32_t src_w, int32_t src_h, int32_t src_stride,
                                    int32_t dst_w, int32_t dst_h, size_t bpp, size_t dst_stride) {
    uint8_t *dst = (uint8_t *)calloc(1, dst_stride * (size_t)dst_h);
    if (!dst) return NULL;

    double sx_ratio = (double)src_w / (double)dst_w;
    double sy_ratio = (double)src_h / (double)dst_h;

    for (int32_t dy = 0; dy < dst_h; dy++) {
        double sy0 = (double)dy * sy_ratio;
        double sy1 = (double)(dy + 1) * sy_ratio;
        int32_t iy0 = (int32_t)sy0;
        int32_t iy1 = (int32_t)sy1;
        if (sy1 > (double)iy1) iy1++;
        if (iy0 < 0) iy0 = 0;
        if (iy1 > src_h) iy1 = src_h;

        uint8_t *dst_row = dst + (size_t)dy * dst_stride;

        for (int32_t dx = 0; dx < dst_w; dx++) {
            double sx0 = (double)dx * sx_ratio;
            double sx1 = (double)(dx + 1) * sx_ratio;
            int32_t ix0 = (int32_t)sx0;
            int32_t ix1 = (int32_t)sx1;
            if (sx1 > (double)ix1) ix1++;
            if (ix0 < 0) ix0 = 0;
            if (ix1 > src_w) ix1 = src_w;

            if (bpp == 4) {
                double acc[4] = {0.0, 0.0, 0.0, 0.0};
                double total_w = 0.0;
                for (int32_t sy = iy0; sy < iy1; sy++) {
                    double wy = ((double)(sy + 1) < sy1 ? (double)(sy + 1) : sy1) - ((double)sy > sy0 ? (double)sy : sy0);
                    if (wy <= 0.0) continue;
                    const uint8_t *srow = src + (size_t)sy * (size_t)src_stride;
                    for (int32_t sx = ix0; sx < ix1; sx++) {
                        double wx = ((double)(sx + 1) < sx1 ? (double)(sx + 1) : sx1) - ((double)sx > sx0 ? (double)sx : sx0);
                        if (wx <= 0.0) continue;
                        double w = wx * wy;
                        acc[0] += srow[sx * 4 + 0] * w;
                        acc[1] += srow[sx * 4 + 1] * w;
                        acc[2] += srow[sx * 4 + 2] * w;
                        acc[3] += srow[sx * 4 + 3] * w;
                        total_w += w;
                    }
                }
                if (total_w > 0.0) {
                    for (int k = 0; k < 4; k++) {
                        int32_t v = (int32_t)(acc[k] / total_w + 0.5);
                        dst_row[dx * 4 + k] = (uint8_t)(v > 255 ? 255 : (v < 0 ? 0 : v));
                    }
                }
            } else {
                double acc = 0.0;
                double total_w = 0.0;
                for (int32_t sy = iy0; sy < iy1; sy++) {
                    double wy = ((double)(sy + 1) < sy1 ? (double)(sy + 1) : sy1) - ((double)sy > sy0 ? (double)sy : sy0);
                    if (wy <= 0.0) continue;
                    const uint8_t *srow = src + (size_t)sy * (size_t)src_stride;
                    for (int32_t sx = ix0; sx < ix1; sx++) {
                        double wx = ((double)(sx + 1) < sx1 ? (double)(sx + 1) : sx1) - ((double)sx > sx0 ? (double)sx : sx0);
                        if (wx <= 0.0) continue;
                        double w = wx * wy;
                        acc += srow[sx] * w;
                        total_w += w;
                    }
                }
                if (total_w > 0.0) {
                    int32_t v = (int32_t)(acc / total_w + 0.5);
                    dst_row[dx] = (uint8_t)(v > 255 ? 255 : (v < 0 ? 0 : v));
                }
            }
        }
    }
    return dst;
}

static void apply_face_size(FT_Face face, int32_t size_pt, int32_t dpi, int32_t target_h) {
    if (!face) return;
    if (FT_HAS_FIXED_SIZES(face) && face->num_fixed_sizes > 0) {
        int best_idx = 0;
        int best_diff = 999999;
        for (int s = 0; s < face->num_fixed_sizes; s++) {
            int diff = abs(face->available_sizes[s].height - target_h);
            if (diff < best_diff) {
                best_diff = diff;
                best_idx = s;
            }
        }
        FT_Select_Size(face, best_idx);
    } else {
        FT_Set_Char_Size(face, 0, (FT_F26Dot6)size_pt * 64, (FT_UInt)dpi, (FT_UInt)dpi);
    }
}

static void scale_and_clamp_glyph_ex(goosy_glyph_t *g, uint32_t cp, bool is_primary,
                                       int32_t cell_w, int32_t cell_h, int32_t baseline) {
    if (!g || !g->bitmap || g->width <= 0 || g->height <= 0) return;

    int32_t max_w = is_wide_char(cp) ? (cell_w * 2) : cell_w;
    int32_t max_h = cell_h;

    /* Allow 1px optical sidebearing overhang (width up to max_w + 2) for monospace
     * glyphs (such as circles ● ○ ◉ ◎, italic f/W, and Braille spinners)
     * so anti-aliased edges and hinted advances never shrink or blur text on zoom. */
    int32_t overhang = (cell_w >= 6) ? 1 : 0;
    int32_t adv_limit = is_primary ? (max_w + overhang) : max_w;
    bool minor_overhang_ok = (g->advance <= adv_limit && g->width <= max_w + overhang * 2) ||
                             (cp >= 0x2800 && cp <= 0x28FF && g->width <= max_w + overhang);

    bool need_scale = (g->height > max_h) || (!minor_overhang_ok && g->width > max_w);

    if (need_scale) {
        double sx = (double)g->width / (double)max_w;
        double sy = (double)g->height / (double)max_h;
        double scale = (sx > sy) ? sx : sy;
        if (scale < 1.0) scale = 1.0;
        int32_t nw = (int32_t)((double)g->width / scale + 0.5);
        int32_t nh = (int32_t)((double)g->height / scale + 0.5);
        if (nw < 1) nw = 1;
        if (nh < 1) nh = 1;
        if (nw > max_w) nw = max_w;
        if (nh > max_h) nh = max_h;

        size_t bpp = g->is_color ? 4U : 1U;
        size_t new_stride = ((size_t)nw * bpp + 3U) & ~3U;
        uint8_t *new_bm = downsample_area_box(g->bitmap, g->width, g->height, g->stride,
                                              nw, nh, bpp, new_stride);
        if (new_bm) {
            int32_t old_w = g->width;
            int32_t old_h = g->height;
            free(g->bitmap);
            g->bitmap = new_bm;
            g->width = nw;
            g->height = nh;
            g->stride = (int32_t)new_stride;
            if (!is_primary || g->is_color || old_w > max_w) {
                g->bearing_x = (max_w - nw) / 2;
            } else if (old_w > 0) {
                g->bearing_x = (int32_t)((double)g->bearing_x * ((double)nw / (double)old_w) + 0.5);
            }
            if (g->is_color) {
                g->bearing_y = baseline - (max_h - nh) / 2;
            } else {
                g->bearing_y = g->bearing_y - (old_h - nh) / 2;
            }
        }
    } else if (!is_primary && !g->is_color && g->advance > 0 && g->advance < max_w &&
               !(cp >= 0x2800 && cp <= 0x28FF)) {
        g->bearing_x += (max_w - g->advance) / 2;
    }

    /* Keep vertical bounds strictly inside [0, max_h] so rows never bleed or clip on zoom */
    if (g->bearing_y > baseline) {
        g->bearing_y = baseline;
    }
    if (g->height - g->bearing_y > max_h - baseline) {
        g->bearing_y = g->height - (max_h - baseline);
        if (g->bearing_y > baseline) g->bearing_y = baseline;
    }

    /* Allow minor optical horizontal overhang so circular symbols keep symmetry */
    int32_t horiz_margin = minor_overhang_ok ? overhang : 0;
    if (g->bearing_x < -horiz_margin) {
        g->bearing_x = -horiz_margin;
    }
    if (g->bearing_x + g->width > max_w + horiz_margin) {
        g->bearing_x = (max_w + horiz_margin) - g->width;
        if (g->bearing_x < -horiz_margin) g->bearing_x = -horiz_margin;
    }
}

static FT_Face find_fallback_face(uint32_t codepoint, int32_t *out_fb_idx) {
    for (int32_t i = 0; i < g_fallback_count; i++) {
        if (g_fallback_faces[i] && FT_Get_Char_Index(g_fallback_faces[i], codepoint) != 0) {
            if (out_fb_idx) *out_fb_idx = i;
            return g_fallback_faces[i];
        }
    }
    if (g_fallback_count >= MAX_FALLBACK_FACES) {
        return NULL;
    }

    FcPattern *pat = FcPatternCreate();
    if (!pat) return NULL;
    FcCharSet *cs = FcCharSetCreate();
    if (!cs) { FcPatternDestroy(pat); return NULL; }
    FcCharSetAddChar(cs, codepoint);
    FcPatternAddCharSet(pat, FC_CHARSET, cs);
    FcCharSetDestroy(cs);
    FcPatternAddString(pat, FC_FAMILY, (const FcChar8 *)g_family);
    FcPatternAddString(pat, FC_FAMILY, (const FcChar8 *)"monospace");
    FcPatternAddBool(pat, FC_SCALABLE, FcTrue);
    FcConfigSubstitute(NULL, pat, FcMatchPattern);
    FcDefaultSubstitute(pat);

    FcResult res;
    FcPattern *match = FcFontMatch(NULL, pat, &res);
    FcPatternDestroy(pat);
    if (!match) return NULL;

    FcChar8 *file = NULL;
    FT_Face face = NULL;
    if (FcPatternGetString(match, FC_FILE, 0, &file) == FcResultMatch && file) {
        if (FT_New_Face(g_ft, (const char *)file, 0, &face) == 0) {
            apply_face_size(face, g_size_pt, g_dpi, g_cell_h);
            int32_t idx = g_fallback_count++;
            g_fallback_faces[idx] = face;
            g_fallback_pt[idx] = g_size_pt;
            g_fallback_dpi[idx] = g_dpi;
            g_fallback_h[idx] = g_cell_h;
            if (out_fb_idx) *out_fb_idx = idx;
        }
    }
    FcPatternDestroy(match);
    return face;
}

static glyph_entry_t g_cache[GLYPH_CACHE_CAP];
static const goosy_glyph_t *g_ascii_cache[128][4];

static void clear_glyph_cache(void) {
    memset((void *)g_ascii_cache, 0, sizeof(g_ascii_cache));
    for (int i = 0; i < GLYPH_CACHE_CAP; i++) {
        if (g_cache[i].used && g_cache[i].glyph.bitmap) {
            free(g_cache[i].glyph.bitmap);
        }
        memset(&g_cache[i], 0, sizeof(g_cache[i]));
    }
}

static FT_Face load_fc_face(const char *family, int weight, int slant, int size_pt, int dpi) {
    FcPattern *pat = FcNameParse((const FcChar8 *)family);
    if (!pat) return NULL;
    FcPatternAddInteger(pat, FC_WEIGHT, weight);
    FcPatternAddInteger(pat, FC_SLANT, slant);
    FcPatternAddBool(pat, FC_SCALABLE, FcTrue);
    FcConfigSubstitute(NULL, pat, FcMatchPattern);
    FcDefaultSubstitute(pat);

    FcResult res;
    FcPattern *match = FcFontMatch(NULL, pat, &res);
    FcPatternDestroy(pat);
    if (!match) return NULL;

    FcChar8 *file = NULL;
    FT_Face face = NULL;
    if (FcPatternGetString(match, FC_FILE, 0, &file) == FcResultMatch && file) {
        if (FT_New_Face(g_ft, (const char *)file, 0, &face) == 0) {
            apply_face_size(face, size_pt, dpi, g_cell_h);
        }
    }
    FcPatternDestroy(match);
    return face;
}

static void compute_face_metrics(FT_Face face, int32_t line_space,
                                 int32_t *out_w, int32_t *out_h, int32_t *out_bl) {
    if (!face) return;
    FT_Load_Char(face, 'M', FT_LOAD_DEFAULT);
    int32_t lin_adv = (face->glyph->linearHoriAdvance > 0)
        ? (int32_t)((face->glyph->linearHoriAdvance + 32768L) >> 16)
        : 0;
    int32_t hint_adv = (int32_t)((face->glyph->advance.x + 32) >> 6);
    int32_t adv = (lin_adv > 0) ? lin_adv : hint_adv;
    int32_t asc = (int32_t)((face->size->metrics.ascender + 32) >> 6);
    int32_t desc = (int32_t)((-face->size->metrics.descender + 32) >> 6);
    int32_t h = (int32_t)((face->size->metrics.height + 32) >> 6);
    if (h < asc + desc) h = asc + desc;
    int32_t cw = adv > 0 ? adv : 8;
    int32_t ch = h + line_space;
    int32_t extra = ch - (asc + desc);
    int32_t top_pad = extra > 0 ? (extra / 2) : 0;
    *out_w  = cw;
    *out_h  = ch;
    *out_bl = asc + top_pad;
}

static void update_metrics(void) {
    compute_face_metrics(g_face_reg, g_line_space, &g_cell_w, &g_cell_h, &g_baseline);
    if (g_face_ui) {
        compute_face_metrics(g_face_ui, 0, &g_ui_cell_w, &g_ui_cell_h, &g_ui_baseline);
    }
}

int32_t goosy_font_init(goosy_const_bytes_t family, int32_t size_pt, int32_t dpi, int32_t line_spacing_px) {
    if (!FcInit()) return -1;
    if (FT_Init_FreeType(&g_ft) != 0) return -1;

    if (family.data && family.len > 0 && family.len < (int64_t)sizeof(g_family)) {
        memcpy(g_family, family.data, (size_t)family.len);
        g_family[family.len] = '\0';
    }
    g_size_pt    = (size_pt >= 6 && size_pt <= 72) ? size_pt : 11;
    g_dpi        = (dpi >= 72 && dpi <= 384) ? dpi : 96;
    g_line_space = (line_spacing_px >= 0 && line_spacing_px <= 32) ? line_spacing_px : 0;

    g_face_reg   = load_fc_face(g_family, FC_WEIGHT_REGULAR, FC_SLANT_ROMAN, g_size_pt, g_dpi);
    if (!g_face_reg) {
        g_face_reg = load_fc_face("monospace", FC_WEIGHT_REGULAR, FC_SLANT_ROMAN, g_size_pt, g_dpi);
    }
    if (!g_face_reg) return -1;

    g_face_ui    = load_fc_face(g_family, FC_WEIGHT_REGULAR, FC_SLANT_ROMAN, 10, g_dpi);
    if (!g_face_ui) {
        g_face_ui = load_fc_face("monospace", FC_WEIGHT_REGULAR, FC_SLANT_ROMAN, 10, g_dpi);
    }
    update_metrics();

    g_face_bold  = load_fc_face(g_family, FC_WEIGHT_BOLD, FC_SLANT_ROMAN, g_size_pt, g_dpi);
    g_face_ital  = load_fc_face(g_family, FC_WEIGHT_REGULAR, FC_SLANT_ITALIC, g_size_pt, g_dpi);
    g_face_emoji = load_fc_face("emoji", FC_WEIGHT_REGULAR, FC_SLANT_ROMAN, g_size_pt, g_dpi);
    g_hb_reg     = hb_ft_font_create_referenced(g_face_reg);
    g_font_gen++;

    return 0;
}

int32_t goosy_font_resize(int32_t size_pt, int32_t dpi) {
    if (!g_face_reg) return -1;
    if (size_pt < 6 || size_pt > 72 || dpi < 72 || dpi > 384) return -1;
    bool dpi_changed = (g_dpi != dpi);
    g_size_pt = size_pt;
    g_dpi     = dpi;
    apply_face_size(g_face_reg, g_size_pt, g_dpi, g_cell_h);
    if (dpi_changed && g_face_ui) {
        apply_face_size(g_face_ui, 10, g_dpi, g_ui_cell_h);
    }
    update_metrics();
    apply_face_size(g_face_bold, g_size_pt, g_dpi, g_cell_h);
    apply_face_size(g_face_ital, g_size_pt, g_dpi, g_cell_h);
    apply_face_size(g_face_emoji, g_size_pt, g_dpi, g_cell_h);
    for (int32_t i = 0; i < g_fallback_count; i++) {
        if (g_fallback_faces[i]) {
            apply_face_size(g_fallback_faces[i], g_size_pt, g_dpi, g_cell_h);
            g_fallback_pt[i] = g_size_pt;
            g_fallback_dpi[i] = g_dpi;
            g_fallback_h[i] = g_cell_h;
        }
    }
    if (g_hb_reg) hb_ft_font_changed(g_hb_reg);
    clear_glyph_cache();
    g_font_gen++;
    return 0;
}

int32_t goosy_font_cell_width(void)     { return g_cell_w; }
int32_t goosy_font_cell_height(void)    { return g_cell_h; }
int32_t goosy_font_baseline(void)       { return g_baseline; }
int32_t goosy_font_ui_cell_width(void)  { return g_face_ui ? g_ui_cell_w : g_cell_w; }
int32_t goosy_font_ui_cell_height(void) { return g_face_ui ? g_ui_cell_h : g_cell_h; }
int32_t goosy_font_ui_baseline(void)    { return g_face_ui ? g_ui_baseline : g_baseline; }
uint32_t goosy_font_generation(void)    { return g_font_gen; }

const goosy_glyph_t *goosy_font_get_glyph(uint32_t codepoint, uint8_t style_flags) {
    uint8_t style = style_flags & 0x83U;
    bool is_ui = (style & 0x80U) != 0;
    uint8_t text_style = style & 0x03U;
    if (!is_ui && codepoint < 128 && g_ascii_cache[codepoint][text_style]) {
        return g_ascii_cache[codepoint][text_style];
    }

    uint64_t key = ((uint64_t)codepoint << 8) | (uint64_t)style;
    uint32_t idx = (uint32_t)((key * 2654435761ULL) & (GLYPH_CACHE_CAP - 1));

    for (uint32_t probe = 0; probe < 16; probe++) {
        uint32_t slot = (idx + probe) & (GLYPH_CACHE_CAP - 1);
        if (g_cache[slot].used && g_cache[slot].key == key) {
            if (!is_ui && codepoint < 128) {
                g_ascii_cache[codepoint][text_style] = &g_cache[slot].glyph;
            }
            return &g_cache[slot].glyph;
        }
        if (!g_cache[slot].used) {
            idx = slot;
            break;
        }
    }

    /* Evict target slot if occupied */
    if (g_cache[idx].used) {
        uint32_t old_cp = (uint32_t)(g_cache[idx].key >> 8);
        uint8_t old_st = (uint8_t)(g_cache[idx].key & 0x83);
        if ((old_st & 0x80U) == 0 && old_cp < 128) {
            g_ascii_cache[old_cp][old_st & 0x03U] = NULL;
        }
        if (g_cache[idx].glyph.bitmap) {
            free(g_cache[idx].glyph.bitmap);
            g_cache[idx].glyph.bitmap = NULL;
        }
    }

    int32_t target_pt = is_ui ? 10 : g_size_pt;
    int32_t target_cw = (is_ui && g_face_ui) ? g_ui_cell_w : g_cell_w;
    int32_t target_ch = (is_ui && g_face_ui) ? g_ui_cell_h : g_cell_h;
    int32_t target_bl = (is_ui && g_face_ui) ? g_ui_baseline : g_baseline;

    FT_Face primary_face = is_ui ? (g_face_ui ? g_face_ui : g_face_reg) : g_face_reg;
    if (!is_ui) {
        if ((text_style & 1) && g_face_bold)      primary_face = g_face_bold;
        else if ((text_style & 2) && g_face_ital) primary_face = g_face_ital;
    }

    FT_Face face = primary_face;
    FT_UInt gid = 0;
    FT_Int32 load_flags = FT_LOAD_RENDER | FT_LOAD_TARGET_NORMAL;
    int32_t fb_idx = -1;

    bool prefer_emoji = (codepoint >= 0x1F000 && codepoint <= 0x1FAFF);
    if (prefer_emoji && g_face_emoji) {
        FT_UInt egid = FT_Get_Char_Index(g_face_emoji, codepoint);
        if (egid != 0) {
            face = g_face_emoji;
            gid  = egid;
            load_flags = FT_LOAD_RENDER | FT_LOAD_COLOR;
        }
    }

    if (gid == 0) {
        gid = FT_Get_Char_Index(face, codepoint);
    }
    if (gid == 0) {
        FT_Face fb = find_fallback_face(codepoint, &fb_idx);
        if (fb) {
            FT_UInt fbgid = FT_Get_Char_Index(fb, codepoint);
            if (fbgid != 0) {
                face = fb;
                gid  = fbgid;
                load_flags = FT_LOAD_RENDER | (FT_HAS_COLOR(fb) ? FT_LOAD_COLOR : FT_LOAD_TARGET_NORMAL);
            }
        }
    }
    if (gid == 0 && g_face_emoji) {
        FT_UInt egid = FT_Get_Char_Index(g_face_emoji, codepoint);
        if (egid != 0) {
            face = g_face_emoji;
            gid  = egid;
            load_flags = FT_LOAD_RENDER | FT_LOAD_COLOR;
        }
    }

    if (face == g_face_emoji) {
        apply_face_size(g_face_emoji, target_pt, g_dpi, target_ch);
    } else if (fb_idx >= 0 && fb_idx < g_fallback_count &&
               (g_fallback_pt[fb_idx] != target_pt || g_fallback_dpi[fb_idx] != g_dpi || g_fallback_h[fb_idx] != target_ch)) {
        apply_face_size(face, target_pt, g_dpi, target_ch);
        g_fallback_pt[fb_idx] = target_pt;
        g_fallback_dpi[fb_idx] = g_dpi;
        g_fallback_h[fb_idx] = target_ch;
    }

    if (FT_HAS_COLOR(face)) {
        load_flags = FT_LOAD_RENDER | FT_LOAD_COLOR;
    }

    goosy_glyph_t *g = &g_cache[idx].glyph;
    memset(g, 0, sizeof(*g));
    g_cache[idx].key  = key;
    g_cache[idx].used = true;

    if (FT_Load_Glyph(face, gid, load_flags) != 0) {
        return g;
    }

    FT_GlyphSlot slot = face->glyph;
    g->width     = (int32_t)slot->bitmap.width;
    g->height    = (int32_t)slot->bitmap.rows;
    g->bearing_x = (int32_t)slot->bitmap_left;
    g->bearing_y = (int32_t)slot->bitmap_top;
    g->advance   = (int32_t)((slot->advance.x + 32) >> 6);
    g->is_color  = (slot->bitmap.pixel_mode == FT_PIXEL_MODE_BGRA) ? 1 : 0;

    if (g->width > 0 && g->height > 0 && slot->bitmap.buffer) {
        size_t bpp = g->is_color ? 4U : 1U;
        size_t rowstride = ((size_t)g->width * bpp + 3U) & ~3U;
        g->stride = (int32_t)rowstride;
        size_t bytes = rowstride * (size_t)g->height;
        g->bitmap = (uint8_t *)calloc(1, bytes);
        if (g->bitmap) {
            int32_t pitch = slot->bitmap.pitch;
            for (int32_t row = 0; row < g->height; row++) {
                const uint8_t *src = slot->bitmap.buffer + (size_t)row * (size_t)(pitch >= 0 ? pitch : -pitch);
                memcpy(g->bitmap + (size_t)row * rowstride, src, (size_t)g->width * bpp);
            }
        }
        bool is_primary = (face == primary_face || face == g_face_reg || face == g_face_bold || face == g_face_ital);
        scale_and_clamp_glyph_ex(g, codepoint, is_primary, target_cw, target_ch, target_bl);
    }
    if (!is_ui && codepoint < 128) {
        g_ascii_cache[codepoint][text_style] = g;
    }
    return g;
}

const goosy_glyph_t *goosy_font_shape_ligature(const uint32_t *cps, int32_t len, uint8_t style_flags) {
    if (!g_hb_reg || !cps || len < 2 || len > 4) return NULL;
    FT_Face face = g_face_reg;
    if ((style_flags & 1) && g_face_bold) face = g_face_bold;
    else if ((style_flags & 2) && g_face_ital) face = g_face_ital;

    hb_buffer_t *buf = hb_buffer_create();
    if (!buf) return NULL;
    hb_buffer_add_codepoints(buf, cps, len, 0, len);
    if (goosy_font_is_rtl(cps[0])) {
        hb_buffer_set_direction(buf, HB_DIRECTION_RTL);
        hb_buffer_set_script(buf, HB_SCRIPT_ARABIC);
    } else {
        hb_buffer_guess_segment_properties(buf);
    }
    hb_shape(g_hb_reg, buf, NULL, 0);

    unsigned int count = 0;
    hb_glyph_info_t *infos = hb_buffer_get_glyph_infos(buf, &count);
    if (count < (unsigned int)len && count > 0 && infos) {
        uint32_t gid = infos[0].codepoint;
        hb_buffer_destroy(buf);
        if (FT_Load_Glyph(face, gid, FT_LOAD_RENDER | FT_LOAD_TARGET_NORMAL) == 0) {
            static goosy_glyph_t s_lig;
            static uint8_t *s_lig_bmp = NULL;
            if (s_lig_bmp) { free(s_lig_bmp); s_lig_bmp = NULL; }
            FT_GlyphSlot slot = face->glyph;
            s_lig.width     = (int32_t)slot->bitmap.width;
            s_lig.height    = (int32_t)slot->bitmap.rows;
            s_lig.bearing_x = (int32_t)slot->bitmap_left;
            s_lig.bearing_y = (int32_t)slot->bitmap_top;
            s_lig.advance   = (int32_t)(slot->advance.x >> 6);
            s_lig.is_color  = 0;
            if (s_lig.width > 0 && s_lig.height > 0 && slot->bitmap.buffer) {
                size_t rowstride = ((size_t)s_lig.width + 3U) & ~3U;
                s_lig.stride = (int32_t)rowstride;
                s_lig_bmp = (uint8_t *)calloc(1, rowstride * (size_t)s_lig.height);
                s_lig.bitmap = s_lig_bmp;
                if (s_lig_bmp) {
                    int32_t pitch = slot->bitmap.pitch;
                    for (int32_t r = 0; r < s_lig.height; r++) {
                        const uint8_t *src = slot->bitmap.buffer + (size_t)r * (size_t)(pitch >= 0 ? pitch : -pitch);
                        memcpy(s_lig_bmp + (size_t)r * rowstride, src, (size_t)s_lig.width);
                    }
                }
                scale_and_clamp_glyph_ex(&s_lig, cps[0], true, g_cell_w, g_cell_h, g_baseline);
                s_lig_bmp = s_lig.bitmap;
            }
            return &s_lig;
        }
        return NULL;
    }
    hb_buffer_destroy(buf);
    return NULL;
}

int32_t goosy_font_is_rtl(uint32_t cp) {
    return ((cp >= 0x0590 && cp <= 0x08FF) ||
            (cp >= 0xFB1D && cp <= 0xFDFF) ||
            (cp >= 0xFE70 && cp <= 0xFEFF)) ? 1 : 0;
}

void goosy_font_close(void) {
    clear_glyph_cache();
    for (int32_t i = 0; i < g_fallback_count; i++) {
        if (g_fallback_faces[i]) {
            FT_Done_Face(g_fallback_faces[i]);
            g_fallback_faces[i] = NULL;
        }
        g_fallback_pt[i] = 0;
        g_fallback_dpi[i] = 0;
        g_fallback_h[i] = 0;
    }
    g_fallback_count = 0;
    if (g_hb_reg)     { hb_font_destroy(g_hb_reg); g_hb_reg = NULL; }
    if (g_face_ui)    { FT_Done_Face(g_face_ui); g_face_ui = NULL; }
    if (g_face_emoji) { FT_Done_Face(g_face_emoji); g_face_emoji = NULL; }
    if (g_face_ital)  { FT_Done_Face(g_face_ital); g_face_ital = NULL; }
    if (g_face_bold)  { FT_Done_Face(g_face_bold); g_face_bold = NULL; }
    if (g_face_reg)   { FT_Done_Face(g_face_reg); g_face_reg = NULL; }
    if (g_ft)         { FT_Done_FreeType(g_ft); g_ft = NULL; }
    FcFini();
}
