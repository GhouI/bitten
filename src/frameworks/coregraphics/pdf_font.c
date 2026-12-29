/* The fonts of a PDF page: from a code in a string to a glyph's outline.
 * Embedded TrueType, OpenType, CFF and Type 1 programs are drawn from; a
 * font that is not embedded is drawn with an installed one, made to keep the
 * widths the file gives. Of the predefined CMaps, the identity ones are read,
 * and those whose codes are UTF-16; other CJK ones are not. */
#include <string.h>

#include "../coretext/ct.h"
#include "pdf.h"

struct range { uint32_t low, high, value; int bytes; };
struct cmap { struct range *codes, *spaces; size_t count, room, space_count, space_room; };

struct pdf_font {
    struct pdf_font *next;
    struct pdf_dictionary *dictionary;
    /* what draws it: one of these */
    struct ttf *face;
    struct cff *cff;
    struct type1 *type1;
    struct pdf_dictionary *procedures;    /* Type 3 */
    bool own_face, embedded, composite, wide_codes;
    uint8_t *program;                     /* what cff borrows */
    CGAffineTransform matrix;             /* Type 3 */
    /* simple fonts */
    const char *names[256];
    int glyphs[256];                      /* -1 for none */
    double widths[256];
    /* composite ones */
    struct cmap encoding, unicode;
    bool vertical, unicode_codes;
    uint8_t *cid_map;
    size_t cid_map_length;
    struct { uint32_t first, last; double width; } *cid_widths;
    size_t cid_width_count;
    double usual_width;
    /* a stand-in's glyphs are made as narrow as the file expects */
    bool stand_in;
};

/* ---- CMaps ---- */

static void add_range(struct range **list, size_t *count, size_t *room, struct range r) {
    if (*count == *room) {
        struct range *more = realloc(*list, (*room = *room ? *room * 2 : 64) * sizeof *more);
        if (!more) return;
        *list = more;
    }
    (*list)[(*count)++] = r;
}
static uint32_t number_of(const struct pdf_string *s, size_t most) {
    uint32_t v = 0;
    for (size_t i = 0; i < s->length && i < most; i++) v = v << 8 | s->bytes[i];
    return v;
}
static uint32_t utf16(const struct pdf_string *s) {
    uint32_t v = number_of(s, 2);
    if (s->length >= 4 && v >= 0xd800 && v < 0xdc00) return 0x10000 + ((v - 0xd800) << 10) + (((uint32_t)s->bytes[2] << 8 | s->bytes[3]) - 0xdc00);
    return v;
}
static void read_cmap(const struct pdf_stream *s, struct cmap *out, bool *vertical) {
    size_t length;
    enum pdf_format format;
    uint8_t *text = pdf_stream_bytes(s, &length, &format);
    if (!text) return;
    struct pdf_object under = pdf_get(s->dictionary, "UseCMap");
    if (under.type == PDF_STREAM && under.stream != s) read_cmap(under.stream, out, vertical);
    struct pdf_arena arena = {0};
    struct pdf_lexer l = {text, text + length, &arena, NULL, false, 0};
    struct pdf_object held[3], o;
    int n = 0;
    enum { NOTHING, SPACES, CID_RANGE, CID_CHAR, BF_RANGE, BF_CHAR } in = NOTHING;
    while (o = pdf_next(&l), o.type != PDF_END) {
        if (o.type == PDF_OPERATOR) {
            in = !strcmp(o.name, "begincodespacerange") ? SPACES : !strcmp(o.name, "begincidrange") ? CID_RANGE
                 : !strcmp(o.name, "begincidchar") ? CID_CHAR : !strcmp(o.name, "beginbfrange") ? BF_RANGE
                 : !strcmp(o.name, "beginbfchar") ? BF_CHAR : NOTHING;
            if (!strcmp(o.name, "def") && n == 2 && held[0].type == PDF_NAME && !strcmp(held[0].name, "WMode") && held[1].type == PDF_INTEGER)
                *vertical = held[1].integer == 1;
            n = 0;
            continue;
        }
        if (n < 3) held[n++] = o;
        else held[0] = held[1], held[1] = held[2], held[2] = o;
        if (in == NOTHING) { if (n == 3) held[0] = held[1], held[1] = held[2], n = 2; continue; }
        bool pair = in == SPACES || in == CID_CHAR || in == BF_CHAR;
        if (n < (pair ? 2 : 3)) continue;
        n = 0;
        if (held[0].type != PDF_STRING || (!pair && held[1].type != PDF_STRING)) continue;
        struct range r = {number_of(held[0].string, 4), 0, 0, (int)held[0].string->length};
        r.high = pair ? r.low : number_of(held[1].string, 4);
        struct pdf_object value = held[pair ? 1 : 2];
        if (in == SPACES && value.type == PDF_STRING) {
            r.high = number_of(value.string, 4);
            add_range(&out->spaces, &out->space_count, &out->space_room, r);
        } else if (value.type == PDF_INTEGER || value.type == PDF_STRING) {
            r.value = value.type == PDF_INTEGER ? (uint32_t)value.integer : utf16(value.string);
            add_range(&out->codes, &out->count, &out->room, r);
        } else if (value.type == PDF_ARRAY) {
            for (size_t i = 0; i < value.array->count; i++)
                if (value.array->items[i].type == PDF_STRING)
                    add_range(&out->codes, &out->count, &out->room,
                              (struct range){r.low + (uint32_t)i, r.low + (uint32_t)i, utf16(value.array->items[i].string), r.bytes});
        }
    }
    pdf_arena_free(&arena);
    free(text);
}
/* A later range replaces an earlier one. */
static bool look_up(const struct cmap *m, uint32_t code, int bytes, uint32_t *out) {
    for (size_t i = m->count; i-- > 0;)
        if (code >= m->codes[i].low && code <= m->codes[i].high && (!bytes || m->codes[i].bytes == bytes))
            return *out = m->codes[i].value + (code - m->codes[i].low), true;
    return false;
}

/* ---- opening ---- */

static struct ttf *installed(const char *name, int flags, double weight) {
    char base[128];
    if (strlen(name) > 7 && name[6] == '+') name += 7;
    snprintf(base, sizeof base, "%s", name);
    for (char *p = base; *p; p++) if (*p == ',') *p = '-';
    bool bold = strcasestr(base, "bold") || strcasestr(base, "black") || strcasestr(base, "heavy") || (flags & 1 << 18) || weight >= 600;
    bool italic = strcasestr(base, "italic") || strcasestr(base, "oblique") || (flags & 1 << 6);
    struct ttf *f = ct_face_for_name(base);
    if (!f) return NULL;
    /* Its own family, if that is here; else what looks and measures alike. */
    char family[96];
    size_t n = 0;
    for (const char *p = f->family; *p && n + 1 < sizeof family; p++) if (*p != ' ') family[n++] = *p;
    family[n] = 0;
    if (n && !strncasecmp(base, family, n)) return f;
    bool mono = !strncasecmp(base, "Courier", 7) || (flags & 1);
    bool sans = strcasestr(base, "Helvetica") || strcasestr(base, "Arial") || strcasestr(base, "Sans");
    bool serif = !strncasecmp(base, "Times", 5) || (!sans && (flags & 2));
    char like[64];
    snprintf(like, sizeof like, "Liberation %s%s%s", mono ? "Mono" : serif ? "Serif" : "Sans", bold ? " Bold" : "", italic ? " Italic" : "");
    return ct_face_for_name(like);
}

static void open_program(struct pdf_font *f, const struct pdf_dictionary *descriptor, const char *name) {
    static const char *const keys[] = {"FontFile3", "FontFile2", "FontFile"};
    for (int i = 0; i < 3 && !f->embedded; i++) {
        struct pdf_object o = pdf_get(descriptor, keys[i]);
        size_t n;
        enum pdf_format format;
        uint8_t *bytes = o.type == PDF_STREAM ? pdf_stream_bytes(o.stream, &n, &format) : NULL;
        if (!bytes) continue;
        /* What it is shows in the bytes; what the file calls it may be wrong. */
        if (n > 4 && (!memcmp(bytes, "OTTO", 4) || !memcmp(bytes, "true", 4) || !memcmp(bytes, "ttcf", 4) || !memcmp(bytes, "\0\1\0\0", 4)))
            f->face = ttf_open_embedded(bytes, n), f->own_face = f->face != NULL;
        else if (n > 4 && bytes[0] == 1 && (f->cff = cff_open(bytes, n)) != NULL) f->program = bytes, bytes = NULL;
        else f->type1 = type1_open(bytes, n);
        free(bytes);
        f->embedded = f->face || f->cff || f->type1;
    }
    if (f->embedded) return;
    f->face = installed(name ? name : "", (int)pdf_get_number(descriptor, "Flags", 0), pdf_get_number(descriptor, "FontWeight", 0));
    f->stand_in = true;
}

static uint32_t dingbat(int c) {
    static const struct { uint8_t code; uint16_t is; } odd[] = {
        {0x25, 0x260e}, {0x2a, 0x261b}, {0x2b, 0x261e}, {0x48, 0x2605}, {0x6c, 0x25cf}, {0x6e, 0x25a0}, {0x73, 0x25b2}, {0x74, 0x25bc},
        {0x75, 0x25c6}, {0x77, 0x25d7}, {0xa8, 0x2663}, {0xa9, 0x2666}, {0xaa, 0x2665}, {0xab, 0x2660}, {0xd5, 0x2192}, {0xd6, 0x2194}, {0xd7, 0x2195},
    };
    for (size_t i = 0; i < sizeof odd / sizeof *odd; i++) if (odd[i].code == c) return odd[i].is;
    if (c >= 0xac && c <= 0xb5) return 0x2460 + (uint32_t)c - 0xac;
    if (c >= 0x21 && c <= 0x7e) return 0x2701 + (uint32_t)c - 0x21;
    return c >= 0xa1 && c <= 0xfe && c != 0xf0 ? 0x2761 + (uint32_t)c - 0xa1 : 0;
}

/* A TrueType font's glyph for a code: by name if the file gives names, else
 * by the font's own tables, of which there are several habits. */
static int truetype_glyph(const struct pdf_font *f, int code, bool named) {
    const struct ttf *t = f->face;
    const char *name = f->names[code];
    uint32_t unicode = ttf_cmap_for(t, 3, 1), symbol = ttf_cmap_for(t, 3, 0), mac = ttf_cmap_for(t, 1, 0);
    if (!unicode) unicode = t->cmap_sub != symbol ? t->cmap_sub : 0;
    int g = 0;
    if (name && named) {
        uint32_t c = ct_name_unicode(name);
        if (unicode && c) g = ttf_glyph_in(t, unicode, c);
        for (int k = 32; !g && mac && k < 256; k++) {
            const char *there = ct_encoding_name(CT_MAC_ENCODING, k);
            if (there && !strcmp(there, name)) g = ttf_glyph_in(t, mac, (uint32_t)k);
        }
        if (!g) g = ct_glyph_with_name(t, name);
        if (g) return g;
    }
    if (symbol)
        for (int k = 0; !g && k < 4; k++) g = ttf_glyph_in(t, symbol, (uint32_t[]){0xf000, 0, 0xf100, 0xf200}[k] + (uint32_t)code);
    if (!g && mac) g = ttf_glyph_in(t, mac, (uint32_t)code);
    if (!g && unicode && !named) g = ttf_glyph_in(t, unicode, (uint32_t)code);
    for (int k = 0; !g && k < 7; k++) g = ttf_glyph_in(t, ttf_cmap_for(t, 0, k), (uint32_t)code);
    if (!g && unicode) g = ttf_glyph_in(t, unicode, (uint32_t)code);
    if (!g && !t->cmap) g = code < t->num_glyphs ? code : 0;
    return g ? g : -1;
}

static void open_simple(struct pdf_font *f) {
    const struct pdf_dictionary *d = f->dictionary, *descriptor = pdf_get_dictionary(d, "FontDescriptor");
    const char *base = pdf_get_name(d, "BaseFont"), *plain = base && strlen(base) > 7 && base[6] == '+' ? base + 7 : base ? base : "";
    struct pdf_object encoding = pdf_get(d, "Encoding");
    const char *start = encoding.type == PDF_NAME ? encoding.name
                        : encoding.type == PDF_DICTIONARY ? pdf_get_name(encoding.dictionary, "BaseEncoding") : NULL;
    int flags = (int)pdf_get_number(descriptor, "Flags", 0);
    if (!f->procedures) open_program(f, descriptor, base);
    bool dingbats = f->stand_in && !strncmp(plain, "ZapfDingbats", 12), symbols = f->stand_in && !strncmp(plain, "Symbol", 6);
    if (dingbats) f->face = ct_face_for_name("D050000L");         /* the same characters under the same names, if it is there */
    bool own_names = dingbats && f->face && f->face->cff && !strcmp(f->face->postscript, "D050000L");
    if ((symbols || dingbats) && f->face && !own_names) f->face = ct_face_covering(f->face, dingbats ? 0x2714 : 0x2211);
    /* An encoding of no known name says nothing. */
    bool known = encoding.type == PDF_DICTIONARY || (start && (!strcmp(start, "WinAnsiEncoding") || !strcmp(start, "MacRomanEncoding")));
    bool named = known && !((flags & 4) && f->embedded && !start && f->face);
    for (int i = 0; i < 256; i++) {
        const char *name = NULL;
        if (start && !strcmp(start, "WinAnsiEncoding")) name = ct_encoding_name(CT_WINDOWS_ENCODING, i);
        else if (start && !strcmp(start, "MacRomanEncoding")) name = ct_encoding_name(CT_MAC_ENCODING, i);
        else if (symbols) name = ct_encoding_name(CT_SYMBOL_ENCODING, i);
        else if (f->type1) name = type1_name_for_code(f->type1, i);
        else if (!f->cff && !dingbats) name = ct_standard_name(i);
        f->names[i] = name;
    }
    struct pdf_array *differences = encoding.type == PDF_DICTIONARY ? pdf_get_array(encoding.dictionary, "Differences") : NULL;
    double at = 0;
    for (size_t i = 0; differences && i < differences->count; i++) {
        struct pdf_object o = pdf_at(differences, i);
        if (pdf_number(o, &at) || o.type != PDF_NAME) continue;
        if (at >= 0 && at < 256) f->names[(int)at] = o.name;
        at++;
    }
    for (int i = 0; i < 256; i++) {
        const char *name = f->names[i];
        int g = -1;
        if (f->type1) g = name ? type1_glyph_for_name(f->type1, name) : -1;
        else if (f->cff) {
            g = name ? cff_glyph_for_name(f->cff, name) : cff_glyph_for_code(f->cff, i);
            if (!g && cff_is_cid(f->cff)) g = i < cff_glyph_count(f->cff) ? i : 0;
            if (!g) g = -1;
        } else if (f->face && f->embedded) g = truetype_glyph(f, i, named);
        else if (own_names) {
            g = name ? cff_glyph_for_name(f->face->cff, name) : cff_glyph_for_code(f->face->cff, i);
            if (!g) g = -1;
        } else if (f->face) {
            uint32_t c = dingbats ? dingbat(i) : name ? ct_name_unicode(name) : 0;
            g = c ? ttf_glyph(f->face, c) : 0;
            if (!g) g = -1;
        }
        f->glyphs[i] = g;
    }

    double missing = pdf_get_number(descriptor, "MissingWidth", 0);
    int first = (int)pdf_get_number(d, "FirstChar", 0);
    struct pdf_array *widths = pdf_get_array(d, "Widths");
    for (int i = 0; i < 256; i++) {
        double w = missing;
        if (widths && i >= first && (size_t)(i - first) < widths->count) pdf_number(pdf_at(widths, (size_t)(i - first)), &w);
        else if (!widths && f->face && f->glyphs[i] >= 0) w = ttf_advance(f->face, (uint16_t)f->glyphs[i]) * 1000.0 / f->face->units_per_em;
        else if (!widths && f->type1 && f->glyphs[i] >= 0) w = type1_advance(f->type1, f->glyphs[i]) * type1_matrix(f->type1).a * 1000;
        f->widths[i] = f->procedures ? w * f->matrix.a * 1000 : w;
    }
}

static void read_cid_widths(struct pdf_font *f, const struct pdf_array *w) {
    size_t room = 0;
    for (size_t i = 0; w && i + 1 < w->count;) {
        double first, second, width;
        struct pdf_object next = pdf_at(w, i + 1);
        if (!pdf_number(pdf_at(w, i), &first)) break;
        size_t many = next.type == PDF_ARRAY ? next.array->count : 1;
        if (f->cid_width_count + many > room) {
            void *more = realloc(f->cid_widths, (room = (room + many) * 2) * sizeof *f->cid_widths);
            if (!more) return;
            f->cid_widths = more;
        }
        if (next.type == PDF_ARRAY) {
            for (size_t k = 0; k < many; k++) {
                width = f->usual_width;
                pdf_number(pdf_at(next.array, k), &width);
                f->cid_widths[f->cid_width_count].first = f->cid_widths[f->cid_width_count].last = (uint32_t)first + (uint32_t)k;
                f->cid_widths[f->cid_width_count++].width = width;
            }
            i += 2;
        } else {
            if (!pdf_number(next, &second) || !pdf_number(pdf_at(w, i + 2), &width)) break;
            f->cid_widths[f->cid_width_count].first = (uint32_t)first;
            f->cid_widths[f->cid_width_count].last = (uint32_t)second;
            f->cid_widths[f->cid_width_count++].width = width;
            i += 3;
        }
    }
}
static void open_composite(struct pdf_font *f) {
    struct pdf_object child = pdf_at(pdf_get_array(f->dictionary, "DescendantFonts"), 0), encoding = pdf_get(f->dictionary, "Encoding");
    const struct pdf_dictionary *d = child.type == PDF_DICTIONARY ? child.dictionary : NULL;
    f->composite = true;
    if (encoding.type == PDF_STREAM) {
        f->vertical = pdf_get_number(encoding.stream->dictionary, "WMode", 0) == 1;
        read_cmap(encoding.stream, &f->encoding, &f->vertical);
    } else if (encoding.type == PDF_NAME) {
        size_t n = strlen(encoding.name);
        f->vertical = n > 1 && !strcmp(encoding.name + n - 2, "-V");
        f->unicode_codes = strstr(encoding.name, "UCS2") || strstr(encoding.name, "UTF16");
    }
    struct pdf_object unicode = pdf_get(f->dictionary, "ToUnicode");
    bool ignored;
    if (unicode.type == PDF_STREAM) read_cmap(unicode.stream, &f->unicode, &ignored);
    const char *base = pdf_get_name(d, "BaseFont");
    open_program(f, pdf_get_dictionary(d, "FontDescriptor"), base ? base : pdf_get_name(f->dictionary, "BaseFont"));
    struct pdf_object map = pdf_get(d, "CIDToGIDMap");
    enum pdf_format format;
    if (map.type == PDF_STREAM) f->cid_map = pdf_stream_bytes(map.stream, &f->cid_map_length, &format);
    f->usual_width = pdf_get_number(d, "DW", 1000);
    read_cid_widths(f, pdf_get_array(d, "W"));
}

struct pdf_font *pdf_font_open(struct pdf_dictionary *d) {
    if (!d || !d->doc) return NULL;
    pthread_mutex_lock(&d->doc->lock);
    struct pdf_font *f = d->doc->fonts;
    while (f && f->dictionary != d) f = f->next;
    if (!f && (f = calloc(1, sizeof *f))) {
        const char *kind = pdf_get_name(d, "Subtype");
        f->dictionary = d;
        if (kind && !strcmp(kind, "Type3")) {
            f->procedures = pdf_get_dictionary(d, "CharProcs");
            f->matrix = pdf_get_matrix(d, "FontMatrix");
        }
        if (kind && !strcmp(kind, "Type0")) open_composite(f);
        else open_simple(f);
        f->next = d->doc->fonts;
        d->doc->fonts = f;
    }
    pthread_mutex_unlock(&d->doc->lock);
    return f;
}
void pdf_fonts_free(struct pdf_document *doc) {
    while (doc->fonts) {
        struct pdf_font *f = doc->fonts;
        doc->fonts = f->next;
        if (f->own_face) ttf_close(f->face);
        cff_close(f->cff);
        type1_close(f->type1);
        free(f->program);
        free(f->encoding.codes);
        free(f->encoding.spaces);
        free(f->unicode.codes);
        free(f->unicode.spaces);
        free(f->cid_map);
        free(f->cid_widths);
        free(f);
    }
}
bool pdf_font_vertical(const struct pdf_font *f) { return f->vertical; }

/* ---- using one ---- */

static uint32_t cid_of(const struct pdf_font *f, uint32_t code, int bytes) {
    uint32_t cid;
    if (!f->encoding.count) return code;
    return look_up(&f->encoding, code, bytes, &cid) ? cid : 0;
}
struct pdf_glyph pdf_font_next(const struct pdf_font *f, const uint8_t *p, size_t n) {
    struct pdf_glyph g = {p[0], 1, 0};
    if (!f->composite) return g.width = f->widths[g.code], g;
    g.bytes = n > 1 ? 2 : 1;
    if (f->encoding.space_count) {
        uint32_t code = 0;
        bool found = false;
        for (int k = 1; k <= 4 && (size_t)k <= n && !found; k++) {
            code = code << 8 | p[k - 1];
            for (size_t i = 0; i < f->encoding.space_count && !found; i++) {
                const struct range *r = &f->encoding.spaces[i];
                found = r->bytes == k;
                for (int b = 0; b < k && found; b++)            /* each byte within its own limits */
                    found = (code >> 8 * b & 255) >= (r->low >> 8 * b & 255) && (code >> 8 * b & 255) <= (r->high >> 8 * b & 255);
            }
            if (found) g.bytes = k;
        }
    }
    g.code = 0;
    for (int k = 0; k < g.bytes; k++) g.code = g.code << 8 | p[k];
    uint32_t cid = cid_of(f, g.code, g.bytes);
    g.width = f->usual_width;
    for (size_t i = 0; i < f->cid_width_count; i++)
        if (cid >= f->cid_widths[i].first && cid <= f->cid_widths[i].last) { g.width = f->cid_widths[i].width; break; }
    return g;
}

void pdf_font_outline(const struct pdf_font *f, uint32_t code, const CGAffineTransform *t, struct cg_path *path) {
    int glyph = -1;
    const struct ttf *face = f->face;
    double expected = 0;
    if (!f->composite) glyph = code < 256 ? f->glyphs[code] : -1, expected = code < 256 ? f->widths[code] : 0;
    else {
        uint32_t cid = cid_of(f, code, 0);
        if (f->embedded) {
            const struct cff *cff = f->cff ? f->cff : face ? face->cff : NULL;
            glyph = f->cid_map ? (cid * 2 + 1 < f->cid_map_length ? f->cid_map[cid * 2] << 8 | f->cid_map[cid * 2 + 1] : 0)
                    : cff && cff_is_cid(cff) ? cff_glyph_for_cid(cff, cid) : (int)cid;
        } else if (face) {
            uint32_t c = f->unicode_codes ? code : 0;
            if (!c) look_up(&f->unicode, code, 0, &c);
            /* Then the file's numbers are those of the font it was made with:
             * in Microsoft's fonts, ASCII from the space on is glyph 3 on. */
            if (!c && f->cid_map && cid * 2 + 1 < f->cid_map_length) cid = (uint32_t)(f->cid_map[cid * 2] << 8 | f->cid_map[cid * 2 + 1]);
            if (!c && !f->encoding.count && cid >= 3 && cid <= 97) c = cid + 29;
            if (c) face = ct_face_covering(face, c), glyph = ttf_glyph(face, c);
        }
    }
    if (glyph < 0) return;
    CGAffineTransform m;
    if (f->type1) return m = cg_concat(type1_matrix(f->type1), *t), type1_outline(f->type1, glyph, &m, path);
    if (f->cff) return m = cg_concat(cff_matrix(f->cff), *t), cff_outline(f->cff, (uint16_t)glyph, &m, path);
    if (!face) return;
    double scale = 1.0 / face->units_per_em, across = scale;
    if (f->stand_in && expected > 0) {
        double own = ttf_advance(face, (uint16_t)glyph) * 1000 * scale;
        if (own > expected * 1.01) across *= expected / own;
    }
    m = cg_concat((CGAffineTransform){across, 0, 0, scale, 0, 0}, *t);
    ttf_outline(face, (uint16_t)glyph, &m, path);
}
const struct pdf_stream *pdf_font_procedure(const struct pdf_font *f, uint32_t code, CGAffineTransform *matrix, struct pdf_dictionary **resources) {
    if (!f->procedures || code > 255 || !f->names[code]) return NULL;
    struct pdf_object o = pdf_get(f->procedures, f->names[code]);
    *matrix = f->matrix;
    *resources = pdf_get_dictionary(f->dictionary, "Resources");
    return o.type == PDF_STREAM ? o.stream : NULL;
}
