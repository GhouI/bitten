/* PDF functions (sampled, exponential, stitched and calculator ones) and
 * colour spaces, brought to sRGB. ICC profiles are taken for the device space
 * of as many components, or for their alternate; CMYK is converted by the
 * plain formula the rest of CoreGraphics here uses. */
#include <string.h>

#include "pdf.h"

/* ---- functions ---- */

enum { MOST_INPUTS = 8 };
enum op {
    OP_NUMBER, OP_IF, OP_IFELSE, OP_ABS, OP_ADD, OP_AND, OP_ATAN, OP_BITSHIFT, OP_CEILING, OP_COPY, OP_COS, OP_CVI, OP_CVR,
    OP_DIV, OP_DUP, OP_EQ, OP_EXCH, OP_EXP, OP_FALSE, OP_FLOOR, OP_GE, OP_GT, OP_IDIV, OP_INDEX, OP_LE, OP_LN, OP_LOG, OP_LT,
    OP_MOD, OP_MUL, OP_NE, OP_NEG, OP_NOT, OP_OR, OP_POP, OP_ROLL, OP_ROUND, OP_SIN, OP_SQRT, OP_SUB, OP_TRUE, OP_TRUNCATE, OP_XOR,
};
static const char *const op_names[] = {
    "", "if", "ifelse", "abs", "add", "and", "atan", "bitshift", "ceiling", "copy", "cos", "cvi", "cvr", "div", "dup", "eq",
    "exch", "exp", "false", "floor", "ge", "gt", "idiv", "index", "le", "ln", "log", "lt", "mod", "mul", "ne", "neg", "not", "or",
    "pop", "roll", "round", "sin", "sqrt", "sub", "true", "truncate", "xor",
};
struct instruction { enum op op; double number; int first, second; };   /* the blocks of an if: where they start */

struct pdf_function {
    int kind, inputs, outputs, parts;     /* kind -1: several, one for each output */
    double domain[MOST_INPUTS * 2], range[PDF_COMPONENTS * 2];
    bool has_range;
    /* sampled */
    int size[MOST_INPUTS];
    double encode[MOST_INPUTS * 2], decode[PDF_COMPONENTS * 2];
    float *samples;
    /* exponential */
    double c0[PDF_COMPONENTS], c1[PDF_COMPONENTS], exponent;
    /* stitched, or several */
    struct pdf_function **part;
    double *bounds, *part_encode;
    /* calculator */
    struct instruction *code;
    int length, room;
};

void pdf_function_free(struct pdf_function *f) {
    if (!f) return;
    for (int i = 0; i < f->parts && f->part; i++) pdf_function_free(f->part[i]);
    free(f->part);
    free(f->bounds);
    free(f->part_encode);
    free(f->samples);
    free(f->code);
    free(f);
}
int pdf_function_outputs(const struct pdf_function *f) { return f->outputs; }

static bool open_sampled(struct pdf_function *f, const struct pdf_stream *s) {
    double size[MOST_INPUTS];
    if (!f->has_range || pdf_numbers(pdf_get_array(s->dictionary, "Size"), size, (size_t)f->inputs) != (size_t)f->inputs) return false;
    int bits = (int)pdf_get_number(s->dictionary, "BitsPerSample", 8);
    if (bits != 1 && bits != 2 && bits != 4 && bits != 8 && bits != 12 && bits != 16 && bits != 24 && bits != 32) return false;
    size_t total = (size_t)f->outputs, length;
    for (int i = 0; i < f->inputs; i++) {
        if (size[i] < 1 || size[i] > 65536 || total > (size_t)1 << 26) return false;
        f->size[i] = (int)size[i];
        total *= (size_t)f->size[i];
        f->encode[2 * i + 1] = f->size[i] - 1;
    }
    memcpy(f->decode, f->range, sizeof f->decode);
    pdf_numbers(pdf_get_array(s->dictionary, "Encode"), f->encode, (size_t)f->inputs * 2);
    pdf_numbers(pdf_get_array(s->dictionary, "Decode"), f->decode, (size_t)f->outputs * 2);
    enum pdf_format format;
    uint8_t *bytes = total <= (size_t)1 << 26 ? pdf_stream_bytes(s, &length, &format) : NULL;
    f->samples = bytes ? calloc(total, sizeof *f->samples) : NULL;
    double most = bits == 32 ? 4294967295.0 : (double)((1ull << bits) - 1);
    for (size_t i = 0, bit = 0; f->samples && i < total; i++) {
        uint64_t v = 0;
        for (int k = 0; k < bits; k += bits < 8 ? bits : 4, bit += bits < 8 ? (size_t)bits : 4) {
            int width = bits < 8 ? bits : 4;
            unsigned byte = bit / 8 < length ? bytes[bit / 8] : 0;
            v = v << width | (byte >> (8 - width - (int)(bit & 7)) & ((1u << width) - 1));
        }
        f->samples[i] = (float)((double)v / most);
    }
    free(bytes);
    return f->samples;
}

/* `{ ... }`, flat: an if knows where its blocks begin, and each block ends
 * with an OP_NUMBER of first -1. */
static int emit(struct pdf_function *f, struct instruction i) {
    if (f->length == f->room) {
        struct instruction *more = realloc(f->code, (size_t)(f->room = f->room ? f->room * 2 : 64) * sizeof *more);
        if (!more) return -1;
        f->code = more;
    }
    f->code[f->length] = i;
    return f->length++;
}
static bool compile(struct pdf_function *f, struct pdf_lexer *l, int depth) {
    int blocks[2] = {-1, -1}, skips[2] = {-1, -1};
    for (;;) {
        struct pdf_object o = pdf_next(l);
        double v;
        if (o.type == PDF_END || depth > 32) return false;
        if (pdf_number(o, &v)) { emit(f, (struct instruction){OP_NUMBER, v, 0, 0}); continue; }
        if (o.type == PDF_BOOLEAN) { emit(f, (struct instruction){o.boolean ? OP_TRUE : OP_FALSE, 0, 0, 0}); continue; }
        if (o.type != PDF_OPERATOR) return false;
        if (!strcmp(o.name, "}")) return emit(f, (struct instruction){OP_NUMBER, 0, -1, 0}) >= 0;
        if (!strcmp(o.name, "{")) {
            blocks[0] = blocks[1], skips[0] = skips[1];
            skips[1] = emit(f, (struct instruction){OP_NUMBER, 0, -2, 0});      /* passed over, to `second` */
            blocks[1] = f->length;
            if (skips[1] < 0 || !compile(f, l, depth + 1)) return false;
            f->code[skips[1]].second = f->length;
            continue;
        }
        int k = OP_IF;
        while (k <= OP_XOR && strcmp(op_names[k], o.name)) k++;
        if (k > OP_XOR || (k == OP_IF && blocks[1] < 0) || (k == OP_IFELSE && blocks[0] < 0)) return false;
        emit(f, (struct instruction){(enum op)k, 0, k == OP_IF ? blocks[1] : blocks[0], blocks[1]});
    }
}

struct pdf_function *pdf_function_open(struct pdf_object o) {
    static _Thread_local int depth;
    struct pdf_function *f = calloc(1, sizeof *f);
    if (!f || depth > 16) { free(f); return NULL; }
    depth++;
    const struct pdf_dictionary *d = o.type == PDF_DICTIONARY ? o.dictionary : o.type == PDF_STREAM ? o.stream->dictionary : NULL;
    bool good = false;
    if (o.type == PDF_ARRAY && o.array->count && o.array->count <= PDF_COMPONENTS) {
        f->kind = -1;
        f->outputs = f->parts = (int)o.array->count;
        f->part = calloc((size_t)f->parts, sizeof *f->part);
        good = f->part;
        for (int i = 0; good && i < f->parts; i++) good = (f->part[i] = pdf_function_open(pdf_at(o.array, (size_t)i)));
        if (good) f->inputs = f->part[0]->inputs;
    } else if (d) {
        f->kind = (int)pdf_get_number(d, "FunctionType", -2);
        f->inputs = (int)pdf_numbers(pdf_get_array(d, "Domain"), f->domain, MOST_INPUTS * 2) / 2;
        f->outputs = (int)pdf_numbers(pdf_get_array(d, "Range"), f->range, PDF_COMPONENTS * 2) / 2;
        f->has_range = f->outputs;
        if (f->inputs && f->kind == 0 && o.type == PDF_STREAM) good = open_sampled(f, o.stream);
        else if (f->inputs == 1 && f->kind == 2) {
            f->c1[0] = 1;
            f->exponent = pdf_get_number(d, "N", 1);
            size_t a = pdf_numbers(pdf_get_array(d, "C0"), f->c0, PDF_COMPONENTS), b = pdf_numbers(pdf_get_array(d, "C1"), f->c1, PDF_COMPONENTS);
            f->outputs = (int)(b ? b : a ? a : 1);
            good = true;
        } else if (f->inputs == 1 && f->kind == 3) {
            struct pdf_array *list = pdf_get_array(d, "Functions");
            f->parts = list && list->count <= 4096 ? (int)list->count : 0;
            f->part = calloc((size_t)f->parts + 1, sizeof *f->part);
            f->bounds = calloc((size_t)f->parts + 1, sizeof *f->bounds);
            f->part_encode = calloc((size_t)f->parts * 2 + 1, sizeof *f->part_encode);
            good = f->parts && f->part && f->bounds && f->part_encode &&
                   pdf_numbers(pdf_get_array(d, "Bounds"), f->bounds, (size_t)f->parts - 1) == (size_t)f->parts - 1 &&
                   pdf_numbers(pdf_get_array(d, "Encode"), f->part_encode, (size_t)f->parts * 2) == (size_t)f->parts * 2;
            for (int i = 0; good && i < f->parts; i++)
                good = (f->part[i] = pdf_function_open(pdf_at(list, (size_t)i))) && f->part[i]->inputs == 1 &&
                       f->part[i]->outputs == f->part[0]->outputs;
            if (good) f->outputs = f->part[0]->outputs;
        } else if (f->inputs && f->kind == 4 && o.type == PDF_STREAM && f->has_range) {
            size_t length;
            enum pdf_format format;
            uint8_t *text = pdf_stream_bytes(o.stream, &length, &format);
            struct pdf_arena arena = {0};
            struct pdf_lexer l = {text, text + length, &arena, NULL, false, 0};
            struct pdf_object open = text ? pdf_next(&l) : (struct pdf_object){PDF_END, {0}};
            good = open.type == PDF_OPERATOR && !strcmp(open.name, "{") && compile(f, &l, 0);
            pdf_arena_free(&arena);
            free(text);
        }
    }
    depth--;
    if (good) return f;
    pdf_function_free(f);
    return NULL;
}

static double limit(double v, double lo, double hi) { return v < lo ? lo : v > hi ? hi : v; }
static double between(double v, double a0, double a1, double b0, double b1) { return a1 == a0 ? b0 : b0 + (v - a0) * (b1 - b0) / (a1 - a0); }

static void eval_sampled(const struct pdf_function *f, const double *in, double *out) {
    int low[MOST_INPUTS];
    double part[MOST_INPUTS];
    for (int i = 0; i < f->inputs; i++) {
        double e = between(in[i], f->domain[2 * i], f->domain[2 * i + 1], f->encode[2 * i], f->encode[2 * i + 1]);
        e = limit(e, 0, f->size[i] - 1);
        low[i] = (int)e == f->size[i] - 1 && f->size[i] > 1 ? f->size[i] - 2 : (int)e;
        part[i] = e - low[i];
    }
    for (int k = 0; k < f->outputs; k++) out[k] = 0;
    for (int corner = 0; corner < 1 << f->inputs; corner++) {
        double weight = 1;
        size_t at = 0, stride = 1;
        for (int i = 0; i < f->inputs; i++) {
            int up = corner >> i & 1;
            weight *= up ? part[i] : 1 - part[i];
            at += stride * (size_t)(low[i] + (up && low[i] + 1 < f->size[i]));
            stride *= (size_t)f->size[i];
        }
        if (weight) for (int k = 0; k < f->outputs; k++) out[k] += weight * (double)f->samples[at * (size_t)f->outputs + (size_t)k];
    }
    for (int k = 0; k < f->outputs; k++) out[k] = f->decode[2 * k] + out[k] * (f->decode[2 * k + 1] - f->decode[2 * k]);
}

enum { STACK = 128 };
struct stack { double v[STACK]; int n; };
static double pop(struct stack *s) { return s->n ? s->v[--s->n] : 0; }
static void push(struct stack *s, double v) { if (s->n < STACK) s->v[s->n++] = v; }
static void calculate(const struct pdf_function *f, struct stack *s, int at, int depth) {
    for (; at >= 0 && at < f->length && depth < 33; at++) {
        const struct instruction *i = &f->code[at];
        double a, b;
        int n, by;
        switch (i->op) {
        case OP_NUMBER:
            if (i->first == -1) return;
            if (i->first == -2) at = i->second - 1;
            else push(s, i->number);
            break;
        case OP_IF: if (pop(s)) calculate(f, s, i->first, depth + 1); break;
        case OP_IFELSE: calculate(f, s, pop(s) ? i->first : i->second, depth + 1); break;
        case OP_ABS: push(s, fabs(pop(s))); break;
        case OP_ADD: b = pop(s), a = pop(s), push(s, a + b); break;
        case OP_SUB: b = pop(s), a = pop(s), push(s, a - b); break;
        case OP_MUL: b = pop(s), a = pop(s), push(s, a * b); break;
        case OP_DIV: b = pop(s), a = pop(s), push(s, b ? a / b : 0); break;
        case OP_IDIV: b = trunc(pop(s)), a = trunc(pop(s)), push(s, b ? trunc(a / b) : 0); break;
        case OP_MOD: b = trunc(pop(s)), a = trunc(pop(s)), push(s, b ? fmod(a, b) : 0); break;
        case OP_NEG: push(s, -pop(s)); break;
        case OP_CEILING: push(s, ceil(pop(s))); break;
        case OP_FLOOR: push(s, floor(pop(s))); break;
        case OP_ROUND: push(s, floor(pop(s) + 0.5)); break;
        case OP_TRUNCATE: case OP_CVI: push(s, trunc(pop(s))); break;
        case OP_CVR: break;
        case OP_SQRT: push(s, sqrt(fmax(pop(s), 0))); break;
        case OP_SIN: push(s, sin(pop(s) * M_PI / 180)); break;
        case OP_COS: push(s, cos(pop(s) * M_PI / 180)); break;
        case OP_ATAN: b = pop(s), a = atan2(pop(s), b) * 180 / M_PI, push(s, a < 0 ? a + 360 : a); break;
        case OP_EXP: b = pop(s), a = pow(pop(s), b), push(s, isfinite(a) ? a : 0); break;
        case OP_LN: a = pop(s), push(s, a > 0 ? log(a) : 0); break;
        case OP_LOG: a = pop(s), push(s, a > 0 ? log10(a) : 0); break;
        case OP_AND: b = pop(s), a = pop(s), push(s, (double)((long)a & (long)b)); break;
        case OP_OR: b = pop(s), a = pop(s), push(s, (double)((long)a | (long)b)); break;
        case OP_XOR: b = pop(s), a = pop(s), push(s, (double)((long)a ^ (long)b)); break;
        case OP_NOT: a = pop(s), push(s, a == 0 || a == 1 ? !a : (double)~(long)a); break;
        case OP_BITSHIFT:
            by = (int)limit(pop(s), -31, 31), n = (int)limit(pop(s), INT32_MIN, INT32_MAX);
            push(s, by >= 0 ? (double)(int)((unsigned)n << by) : (double)(int)((unsigned)n >> -by));
            break;
        case OP_EQ: b = pop(s), a = pop(s), push(s, a == b); break;
        case OP_NE: b = pop(s), a = pop(s), push(s, a != b); break;
        case OP_GE: b = pop(s), a = pop(s), push(s, a >= b); break;
        case OP_GT: b = pop(s), a = pop(s), push(s, a > b); break;
        case OP_LE: b = pop(s), a = pop(s), push(s, a <= b); break;
        case OP_LT: b = pop(s), a = pop(s), push(s, a < b); break;
        case OP_TRUE: push(s, 1); break;
        case OP_FALSE: push(s, 0); break;
        case OP_POP: pop(s); break;
        case OP_DUP: a = pop(s), push(s, a), push(s, a); break;
        case OP_EXCH: b = pop(s), a = pop(s), push(s, b), push(s, a); break;
        case OP_COPY:
            n = (int)limit(pop(s), 0, STACK);
            if (n <= s->n && s->n + n <= STACK) memcpy(s->v + s->n, s->v + s->n - n, (size_t)n * sizeof *s->v), s->n += n;
            break;
        case OP_INDEX: n = (int)limit(pop(s), 0, STACK), push(s, n < s->n ? s->v[s->n - 1 - n] : 0); break;
        case OP_ROLL: {
            by = (int)limit(pop(s), -100000, 100000), n = (int)limit(pop(s), 0, STACK);
            if (n < 1 || n > s->n) break;
            double was[STACK], *base = s->v + s->n - n;
            memcpy(was, base, (size_t)n * sizeof *was);
            for (int k = 0; k < n; k++) base[((k + by) % n + n) % n] = was[k];
            break;
        }
        }
    }
}

void pdf_function_eval(const struct pdf_function *f, const double *given, double *out) {
    if (f->kind == -1) {
        for (int i = 0; i < f->parts; i++) {
            double one[PDF_COMPONENTS];
            pdf_function_eval(f->part[i], given, one);
            out[i] = one[0];
        }
        return;
    }
    double in[MOST_INPUTS];
    for (int i = 0; i < f->inputs; i++) in[i] = limit(given[i], f->domain[2 * i], f->domain[2 * i + 1]);
    if (f->kind == 0) eval_sampled(f, in, out);
    else if (f->kind == 2) {
        double t = f->exponent == 1 ? in[0] : pow(in[0], f->exponent);
        for (int k = 0; k < f->outputs; k++) out[k] = f->c0[k] + t * (f->c1[k] - f->c0[k]);
    } else if (f->kind == 3) {
        int k = 0;
        while (k < f->parts - 1 && in[0] >= f->bounds[k]) k++;
        double from = k ? f->bounds[k - 1] : f->domain[0], to = k < f->parts - 1 ? f->bounds[k] : f->domain[1];
        double x = between(in[0], from, to, f->part_encode[2 * k], f->part_encode[2 * k + 1]);
        pdf_function_eval(f->part[k], &x, out);
    } else {
        struct stack s = {.n = 0};
        for (int i = 0; i < f->inputs; i++) push(&s, in[i]);
        calculate(f, &s, 0, 0);
        for (int k = f->outputs - 1; k >= 0; k--) out[k] = pop(&s);
    }
    if (f->has_range) for (int k = 0; k < f->outputs; k++) out[k] = limit(out[k], f->range[2 * k], f->range[2 * k + 1]);
}

/* ---- colour spaces ---- */

enum kind { GRAY, RGB, CMYK, LAB, CALIBRATED, INDEXED, TINT, PATTERN };
struct pdf_space {
    enum kind kind;
    int components;
    struct cg_colorspace *lab;
    struct pdf_space *base;               /* INDEXED, TINT, PATTERN */
    struct pdf_function *tint;
    uint8_t *table;
    int highest;
    double range[4];
    double gamma[3], to_xyz[9], white[3]; /* CALIBRATED: to_xyz by columns */
};

struct pdf_space *pdf_space_device(int components) {
    struct pdf_space *s = calloc(1, sizeof *s);
    if (!s) return NULL;
    s->kind = components == 1 ? GRAY : components == 4 ? CMYK : RGB;
    s->components = components;
    return s;
}
void pdf_space_free(struct pdf_space *s) {
    if (!s) return;
    pdf_space_free(s->base);
    pdf_function_free(s->tint);
    cg_release(s->lab);
    free(s->table);
    free(s);
}
int pdf_space_components(const struct pdf_space *s) { return s->components; }
bool pdf_space_is_pattern(const struct pdf_space *s) { return s->kind == PATTERN; }
bool pdf_space_is_indexed(const struct pdf_space *s) { return s->kind == INDEXED; }
struct pdf_space *pdf_space_under(const struct pdf_space *s) { return s->base; }

static struct pdf_space *open_space(struct pdf_object o, const struct pdf_dictionary *resources, int depth);
static struct pdf_space *open_named(const char *name, const struct pdf_dictionary *resources, int depth) {
#define IS(full, brief) (!strcmp(name, full) || !strcmp(name, brief))
    if (IS("DeviceGray", "G") || IS("CalGray", "CalGray")) return pdf_space_device(1);
    if (IS("DeviceRGB", "RGB") || IS("CalRGB", "CalRGB")) return pdf_space_device(3);
    if (IS("DeviceCMYK", "CMYK") || IS("CalCMYK", "CalCMYK")) return pdf_space_device(4);
#undef IS
    if (!strcmp(name, "Pattern")) {
        struct pdf_space *s = pdf_space_device(3);
        if (s) s->kind = PATTERN, s->components = 0;
        return s;
    }
    struct pdf_object o = pdf_get(pdf_get_dictionary(resources, "ColorSpace"), name);
    return o.type == PDF_NULL || (o.type == PDF_NAME && !strcmp(o.name, name)) ? NULL : open_space(o, resources, depth + 1);
}
static struct pdf_space *calibrated(struct pdf_object o, int components) {
    struct pdf_space *s = pdf_space_device(components);
    if (!s || o.type != PDF_DICTIONARY || pdf_numbers(pdf_get_array(o.dictionary, "WhitePoint"), s->white, 3) != 3 || s->white[0] <= 0 || s->white[1] <= 0 ||
        s->white[2] <= 0) return s;
    static const double identity[9] = {1, 0, 0, 0, 1, 0, 0, 0, 1};
    s->kind = CALIBRATED;
    memcpy(s->to_xyz, identity, sizeof identity);
    s->gamma[0] = s->gamma[1] = s->gamma[2] = components == 1 ? pdf_get_number(o.dictionary, "Gamma", 1) : 1;
    if (components == 3) {
        pdf_numbers(pdf_get_array(o.dictionary, "Gamma"), s->gamma, 3);
        pdf_numbers(pdf_get_array(o.dictionary, "Matrix"), s->to_xyz, 9);
    }
    return s;
}
static struct pdf_space *open_space(struct pdf_object o, const struct pdf_dictionary *resources, int depth) {
    if (depth > 8) return NULL;
    if (o.type == PDF_NAME) return open_named(o.name, resources, depth);
    if (o.type != PDF_ARRAY) return NULL;
    struct pdf_object first = pdf_at(o.array, 0), second = pdf_at(o.array, 1);
    if (first.type != PDF_NAME) return NULL;
    const char *name = first.name;
    if (o.array->count == 1) return open_named(name, resources, depth);
    if (!strcmp(name, "CalGray") || !strcmp(name, "CalRGB")) return calibrated(second, name[3] == 'G' ? 1 : 3);
    if (!strcmp(name, "ICCBased")) {
        if (second.type != PDF_STREAM) return NULL;
        int n = (int)pdf_get_number(second.stream->dictionary, "N", 0);
        if (n == 1 || n == 3 || n == 4) {
            struct pdf_space *other = open_space(pdf_get(second.stream->dictionary, "Alternate"), resources, depth + 1);
            if (other && other->kind == LAB && n == 3) return other;
            pdf_space_free(other);
            return pdf_space_device(n);
        }
        return open_space(pdf_get(second.stream->dictionary, "Alternate"), resources, depth + 1);
    }
    struct pdf_space *s = pdf_space_device(3);
    if (!s) return NULL;
    if (!strcmp(name, "Lab") && second.type == PDF_DICTIONARY) {
        double white[3] = {0.9505, 1, 1.089};
        s->kind = LAB;
        s->range[0] = s->range[2] = -100, s->range[1] = s->range[3] = 100;
        pdf_numbers(pdf_get_array(second.dictionary, "WhitePoint"), white, 3);
        pdf_numbers(pdf_get_array(second.dictionary, "Range"), s->range, 4);
        struct cg_colorspace *(*create)(const CGFloat *, const CGFloat *, const CGFloat *) = dx_registry_lookup("_CGColorSpaceCreateLab");
        s->lab = create(white, NULL, s->range);
        if (s->lab) return s;
    } else if (!strcmp(name, "Pattern")) {
        s->kind = PATTERN;
        s->base = open_space(second, resources, depth + 1);
        s->components = s->base ? s->base->components : 0;
        return s;
    } else if (!strcmp(name, "Indexed") || !strcmp(name, "I")) {
        struct pdf_object table = pdf_at(o.array, 3);
        double highest = 0;
        pdf_number(pdf_at(o.array, 2), &highest);
        s->kind = INDEXED;
        s->components = 1;
        s->highest = (int)limit(highest, 0, 255);
        s->base = open_space(second, resources, depth + 1);
        if (s->base && s->base->kind != INDEXED && s->base->kind != PATTERN) {
            size_t need = (size_t)(s->highest + 1) * (size_t)s->base->components, have = 0;
            enum pdf_format format;
            uint8_t *bytes = table.type == PDF_STREAM ? pdf_stream_bytes(table.stream, &have, &format) : NULL;
            const uint8_t *from = table.type == PDF_STRING ? table.string->bytes : bytes;
            if (table.type == PDF_STRING) have = table.string->length;
            s->table = calloc(need, 1);
            if (s->table && from) memcpy(s->table, from, have < need ? have : need);
            free(bytes);
            if (s->table && from) return s;
        }
    } else if (!strcmp(name, "Separation") || !strcmp(name, "DeviceN")) {
        s->kind = TINT;
        s->components = second.type == PDF_ARRAY ? (int)second.array->count : 1;
        s->base = open_space(pdf_at(o.array, 2), resources, depth + 1);
        s->tint = pdf_function_open(pdf_at(o.array, 3));
        if (s->components >= 1 && s->components <= PDF_COMPONENTS && s->base && s->base->kind != PATTERN && s->tint &&
            s->tint->inputs <= s->components && s->tint->outputs >= s->base->components) return s;
    }
    pdf_space_free(s);
    return NULL;
}
struct pdf_space *pdf_space_open(struct pdf_object o, const struct pdf_dictionary *resources) { return open_space(o, resources, 0); }

void pdf_space_initial(const struct pdf_space *s, double *out) {
    for (int i = 0; i < s->components; i++) out[i] = s->kind == TINT ? 1 : 0;
    if (s->kind == CMYK) out[3] = 1;
}
void pdf_space_range(const struct pdf_space *s, int component, int bits, double out[2]) {
    out[0] = 0, out[1] = 1;
    if (s->kind == INDEXED) out[1] = (1 << bits) - 1;
    else if (s->kind == LAB && component == 0) out[1] = 100;
    else if (s->kind == LAB) out[0] = s->range[2 * (component - 1)], out[1] = s->range[2 * (component - 1) + 1];
}
void pdf_space_rgb(const struct pdf_space *s, const double *in, double rgb[3]) {
    double c[PDF_COMPONENTS];
    switch (s->kind) {
    case GRAY: rgb[0] = rgb[1] = rgb[2] = limit(in[0], 0, 1); break;
    case RGB: for (int i = 0; i < 3; i++) rgb[i] = limit(in[i], 0, 1); break;
    case CMYK: for (int i = 0; i < 3; i++) rgb[i] = (1 - limit(in[i], 0, 1)) * (1 - limit(in[3], 0, 1)); break;
    case LAB: {
        CGFloat lab[4] = {in[0], in[1], in[2], 1}, out[4];
        cg_space_to_rgba(s->lab, lab, out);
        memcpy(rgb, out, 3 * sizeof *rgb);
        break;
    }
    case CALIBRATED: {
        /* Whatever its white is shows as the screen's, scaling XYZ. */
        double a[3], xyz[3];
        for (int i = 0; i < 3; i++) a[i] = pow(limit(in[s->components == 3 ? i : 0], 0, 1), s->gamma[i]);
        for (int i = 0; i < 3; i++)
            xyz[i] = s->components == 1 ? a[0] : (s->to_xyz[i] * a[0] + s->to_xyz[3 + i] * a[1] + s->to_xyz[6 + i] * a[2]) / s->white[i];
        static const double d65[3] = {0.95047, 1, 1.08883},
            back[9] = {3.2404542, -1.5371385, -0.4985314, -0.9692660, 1.8760108, 0.0415560, 0.0556434, -0.2040259, 1.0572252};
        for (int i = 0; i < 3; i++) {
            double v = 0;
            for (int k = 0; k < 3; k++) v += back[3 * i + k] * xyz[k] * d65[k];
            v = limit(v, 0, 1);
            rgb[i] = limit(v <= 0.0031308 ? 12.92 * v : 1.055 * pow(v, 1 / 2.4) - 0.055, 0, 1);
        }
        break;
    }
    case INDEXED: {
        int i = (int)limit(in[0], 0, s->highest), n = s->base->components;
        for (int k = 0; k < n; k++) {
            double range[2];
            pdf_space_range(s->base, k, 8, range);
            c[k] = range[0] + s->table[i * n + k] / 255.0 * (range[1] - range[0]);
        }
        pdf_space_rgb(s->base, c, rgb);
        break;
    }
    case TINT: pdf_function_eval(s->tint, in, c), pdf_space_rgb(s->base, c, rgb); break;
    case PATTERN: rgb[0] = rgb[1] = rgb[2] = 0; break;
    }
}
