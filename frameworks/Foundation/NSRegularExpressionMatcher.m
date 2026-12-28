/* Running a regular expression's program over UTF-16 text, and which
 * characters its classes match. */
#import "NSRegularExpressionInternal.h"

/* ---- character classification ---------------------------------------------------- */

static int u_is_letter(uint32_t c) {
    if (c < 0x80) return (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z');
    if (c < 0xc0) return c == 0xaa || c == 0xb5 || c == 0xba;
    if (c == 0xd7 || c == 0xf7) return 0;
    if (c >= 0x2000 && c <= 0x2bff) return 0;
    if (c >= 0x3000 && c <= 0x303f) return 0;
    if (c >= 0xd800 && c <= 0xf8ff) return 0;
    if (c >= 0xfe00 && c < 0x10000) return c >= 0xff21 && c <= 0xffdc;
    if (c >= 0x1f000 && c <= 0x1faff) return 0; /* emoji and symbols */
    return 1;
}
static int u_is_digit(uint32_t c) {
    return (c >= '0' && c <= '9') || (c >= 0x660 && c <= 0x669) || (c >= 0x6f0 && c <= 0x6f9) ||
           (c >= 0x966 && c <= 0x96f) || (c >= 0xff10 && c <= 0xff19);
}
static int u_is_space(uint32_t c) {
    return c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\f' || c == 0x0b || c == 0x85 || c == 0xa0 ||
           c == 0x1680 || (c >= 0x2000 && c <= 0x200a) || c == 0x2028 || c == 0x2029 || c == 0x202f || c == 0x205f ||
           c == 0x3000;
}
static int u_is_hspace(uint32_t c) {
    return c == ' ' || c == '\t' || c == 0xa0 || c == 0x1680 || (c >= 0x2000 && c <= 0x200a) || c == 0x202f ||
           c == 0x205f || c == 0x3000;
}
static int u_is_upper(uint32_t c) {
    return (c >= 'A' && c <= 'Z') || (c >= 0xc0 && c <= 0xde && c != 0xd7) || (c >= 0x391 && c <= 0x3a9) ||
           (c >= 0x400 && c <= 0x42f) || (c >= 0x100 && c <= 0x17f && !(c & 1));
}
static int u_is_lower(uint32_t c) {
    return (c >= 'a' && c <= 'z') || (c >= 0xdf && c <= 0xff && c != 0xf7) || (c >= 0x3b1 && c <= 0x3c9) ||
           (c >= 0x430 && c <= 0x45f) || (c >= 0x100 && c <= 0x17f && (c & 1));
}
static int u_is_punct(uint32_t c) {
    return (c >= 0x21 && c <= 0x2f && c != '$' && c != '+') || (c >= 0x3a && c <= 0x40 && c != '<' && c != '=' && c != '>') ||
           (c >= 0x5b && c <= 0x60 && c != '^' && c != '`') || c == '{' || c == '}' || c == 0xa1 || c == 0xa7 ||
           c == 0xab || c == 0xb6 || c == 0xb7 || c == 0xbb || c == 0xbf || (c >= 0x2010 && c <= 0x2027) ||
           (c >= 0x2030 && c <= 0x205e) || (c >= 0x3001 && c <= 0x3003);
}
static int u_is_symbol(uint32_t c) {
    return c == '$' || c == '+' || c == '<' || c == '=' || c == '>' || c == '^' || c == '`' || c == '|' || c == '~' ||
           (c >= 0xa2 && c <= 0xa9 && c != 0xa7) || c == 0xac || (c >= 0xae && c <= 0xb1) || c == 0xb4 || c == 0xd7 ||
           c == 0xf7 || (c >= 0x2100 && c <= 0x2bff) || (c >= 0x1f000 && c <= 0x1faff);
}
static int u_is_mark(uint32_t c) { return (c >= 0x300 && c <= 0x36f) || (c >= 0x1ab0 && c <= 0x1aff) || (c >= 0x20d0 && c <= 0x20ff) || (c >= 0xfe20 && c <= 0xfe2f); }
static int u_is_word(uint32_t c) { return u_is_letter(c) || u_is_digit(c) || u_is_mark(c) || c == '_' || c == 0x200c || c == 0x200d; }
static int u_is_lineterm(uint32_t c, int unix_only) {
    return c == '\n' || (!unix_only && (c == '\r' || c == 0x0b || c == '\f' || c == 0x85 || c == 0x2028 || c == 0x2029));
}
uint32_t BNRegexFold(uint32_t c) {
    if (c < 0x80) return (c >= 'A' && c <= 'Z') ? c + 32 : c;
    if (c >= 0xc0 && c <= 0xde && c != 0xd7) return c + 32;
    if (c >= 0x391 && c <= 0x3a9 && c != 0x3a2) return c + 32;
    if (c == 0x3c2) return 0x3c3; /* final sigma */
    if (c >= 0x410 && c <= 0x42f) return c + 32;
    if (c >= 0x400 && c <= 0x40f) return c + 80;
    if (c >= 0x100 && c <= 0x17f && c != 0x130 && c != 0x131 && c != 0x138 && c != 0x149 && c != 0x17f) {
        /* Latin Extended-A pairs: even upper, odd lower (shifted after 0x138) */
        if ((c >= 0x139 && c <= 0x148) || (c >= 0x179 && c <= 0x17e)) return (c & 1) ? c + 1 : c;
        return (c & 1) ? c : c + 1;
    }
    if (c >= 0xff21 && c <= 0xff3a) return c + 32;
    return c;
}

static int item_matches(const BNRegexProgram *pg, const ClassItem *it, uint32_t c, int icase);
static int class_matches(const BNRegexProgram *pg, int ci, uint32_t c) {
    const CharClass *cl = &pg->classes[ci];
    int in = 0;
    for (int i = 0; i < cl->n && !in; i++) in = item_matches(pg, &cl->items[i], c, cl->icase);
    return in != cl->neg;
}
static int item_matches(const BNRegexProgram *pg, const ClassItem *it, uint32_t c, int icase) {
    int r;
    switch (it->kind) {
    case CI_RANGE:
        r = c >= it->lo && c <= it->hi;
        if (!r && icase) {
            uint32_t f = BNRegexFold(c);
            r = f >= it->lo && f <= it->hi;
            if (!r) /* an upper-case range against a lower-case letter */
                for (uint32_t u = it->lo; u <= it->hi && u - it->lo < 512; u++)
                    if (BNRegexFold(u) == f) { r = 1; break; }
        }
        break;
    case CI_DIGIT: r = u_is_digit(c); break;
    case CI_WORD: r = u_is_word(c); break;
    case CI_SPACE: r = u_is_space(c); break;
    case CI_HSPACE: r = u_is_hspace(c); break;
    case CI_LETTER: r = u_is_letter(c); break;
    case CI_UPPER: r = icase ? u_is_upper(c) || u_is_lower(c) : u_is_upper(c); break;
    case CI_LOWER: r = icase ? u_is_upper(c) || u_is_lower(c) : u_is_lower(c); break;
    case CI_PUNCT: r = u_is_punct(c); break;
    case CI_SYMBOL: r = u_is_symbol(c); break;
    case CI_MARK: r = u_is_mark(c); break;
    case CI_ANY: r = 1; break;
    case CI_ASCII: r = c < 0x80; break;
    case CI_ALNUM: r = u_is_letter(c) || u_is_digit(c); break;
    case CI_CNTRL: r = c < 0x20 || (c >= 0x7f && c <= 0x9f); break;
    case CI_XDIGIT: r = (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F'); break;
    case CI_GRAPH: r = c > 0x20 && c != 0x7f && !u_is_space(c) && !(c >= 0x80 && c <= 0x9f); break;
    case CI_PRINT: r = (c >= 0x20 && c != 0x7f && !(c >= 0x80 && c <= 0x9f)) && (c == ' ' || !u_is_space(c) || u_is_hspace(c)); break;
    case CI_SET: r = class_matches(pg, (int)it->lo, c); break;
    default: r = 0;
    }
    return r != it->neg;
}

/* ---- matching ------------------------------------------------------------------------------- */

enum { BT_BRANCH, BT_CAP, BT_CNT };
typedef struct { int kind, a, b; } BT;

typedef struct {
    const BNRegexProgram *pg;
    const unichar *s;
    int n;                 /* the text */
    int search_start;      /* \G */
    int *caps;             /* 2 * (ngroups + 1) */
    int *counters;
    long steps;
    int unix_lines;
} VM;

#define STEP_LIMIT 20000000L

static uint32_t cp_at(const VM *vm, int i, int *len) {
    uint32_t c = vm->s[i];
    *len = 1;
    if (c >= 0xd800 && c < 0xdc00 && i + 1 < vm->n && vm->s[i + 1] >= 0xdc00 && vm->s[i + 1] < 0xe000) {
        c = 0x10000 + ((c - 0xd800) << 10) + (vm->s[i + 1] - 0xdc00);
        *len = 2;
    }
    return c;
}
static uint32_t cp_before(const VM *vm, int i) {
    if (i <= 0) return 0xffffffff;
    uint32_t c = vm->s[i - 1];
    if (c >= 0xdc00 && c < 0xe000 && i >= 2 && vm->s[i - 2] >= 0xd800 && vm->s[i - 2] < 0xdc00)
        c = 0x10000 + ((vm->s[i - 2] - 0xd800) << 10) + (c - 0xdc00);
    return c;
}
static int is_lt(const VM *vm, int i) { return i < vm->n && u_is_lineterm(vm->s[i], vm->unix_lines); }

static int assert_ok(const VM *vm, int kind, int sp) {
    int n = vm->n;
    switch (kind) {
    case A_BOL: case A_STRBEG: return sp == 0;
    case A_STREND: return sp == n;
    case A_EOL: case A_STRENDNL:
        if (sp == n) return 1;
        if (sp == n - 1 && is_lt(vm, sp)) return 1;
        if (sp == n - 2 && !vm->unix_lines && vm->s[sp] == '\r' && vm->s[sp + 1] == '\n') return 1;
        return 0;
    case A_MBOL:
        if (sp == 0) return 1;
        if (sp == n) return 0; /* ICU: ^ does not match after a final line break */
        if (!u_is_lineterm(vm->s[sp - 1], vm->unix_lines)) return 0;
        return !(vm->s[sp - 1] == '\r' && vm->s[sp] == '\n');
    case A_MEOL:
        if (sp == n) return 1;
        if (!is_lt(vm, sp)) return 0;
        return !(sp > 0 && vm->s[sp - 1] == '\r' && vm->s[sp] == '\n');
    case A_WORDB: case A_NWORDB: {
        int l;
        uint32_t b = cp_before(vm, sp);
        int wb = b != 0xffffffff && u_is_word(b);
        int wa = sp < n && u_is_word(cp_at(vm, sp, &l));
        return (wb != wa) == (kind == A_WORDB);
    }
    case A_SEARCHSTART: return sp == vm->search_start;
    }
    return 0;
}

typedef struct {
    BT *st;
    int n, cap;
} Stack;
static void push(Stack *s, int kind, int a, int b) {
    if (s->n == s->cap) {
        s->cap = s->cap ? s->cap * 2 : 256;
        s->st = realloc(s->st, (size_t)s->cap * sizeof *s->st);
    }
    s->st[s->n++] = (BT){kind, a, b};
}

/* Runs from pc at sp until MATCH (or SUBEND when sub; must_end >= 0 means
 * SUBEND only succeeds there). Returns the end position or -1. On success
 * the captures hold the match; the undo log for them is left on *undo if
 * given (so an enclosing run can back out), else discarded. */
static int run(VM *vm, int pc, int sp, int sub, int must_end, Stack *undo) {
    const Inst *code = vm->pg->code;
    Stack bt = {0};
    for (;;) {
        if (++vm->steps > STEP_LIMIT) goto failed;
        const Inst *in = &code[pc];
        int len;
        switch (in->op) {
        case OP_CHAR: {
            if (sp >= vm->n) goto fail;
            uint32_t c = cp_at(vm, sp, &len);
            if (in->flag) c = BNRegexFold(c);
            if (c != (uint32_t)in->a) goto fail;
            sp += len;
            pc++;
            continue;
        }
        case OP_ANY: {
            if (sp >= vm->n) goto fail;
            uint32_t c = cp_at(vm, sp, &len);
            if (!(in->flag & 1) && u_is_lineterm(c, (in->flag & 2) != 0)) goto fail;
            sp += len;
            pc++;
            continue;
        }
        case OP_CLASS: {
            if (sp >= vm->n) goto fail;
            uint32_t c = cp_at(vm, sp, &len);
            if (!class_matches(vm->pg, in->a, c)) goto fail;
            sp += len;
            pc++;
            continue;
        }
        case OP_ASSERT:
            if (!assert_ok(vm, in->a, sp)) goto fail;
            pc++;
            continue;
        case OP_SPLIT:
            push(&bt, BT_BRANCH, in->b, sp);
            pc = in->a;
            continue;
        case OP_JMP:
            pc = in->a;
            continue;
        case OP_SAVE:
            push(&bt, BT_CAP, in->a, vm->caps[in->a]);
            vm->caps[in->a] = sp;
            pc++;
            continue;
        case OP_MARK:
            push(&bt, BT_CNT, in->a, vm->counters[in->a]);
            vm->counters[in->a] = sp;
            pc++;
            continue;
        case OP_PROGRESS:
            if (vm->counters[in->a] == sp) goto fail; /* an empty iteration: stop looping */
            pc++;
            continue;
        case OP_BACKREF: {
            int g = in->a, b = vm->caps[2 * g], e = vm->caps[2 * g + 1];
            if (g > vm->pg->ngroups || b < 0 || e < 0) goto fail; /* an unset group fails, as in ICU */
            int l = e - b;
            if (sp + l > vm->n) goto fail;
            for (int k = 0; k < l; k++) {
                uint32_t x = vm->s[b + k], y = vm->s[sp + k];
                if (x != y && !(in->flag && BNRegexFold(x) == BNRegexFold(y))) goto fail;
            }
            sp += l;
            pc++;
            continue;
        }
        case OP_LOOK: {
            int kind = in->flag, ok = 0;
            Stack inner_undo = {0};
            if (kind == L_AHEAD || kind == L_NAHEAD) {
                ok = run(vm, pc + 1, sp, 1, -1, &inner_undo) >= 0;
            } else {
                int lo = in->b >= 0 ? sp - in->b : 0;
                if (lo < 0) lo = 0;
                for (int start = sp; start >= lo && !ok; start--)
                    ok = run(vm, pc + 1, start, 1, sp, &inner_undo) >= 0;
            }
            if (vm->steps > STEP_LIMIT) { free(inner_undo.st); goto failed; }
            int positive = kind == L_AHEAD || kind == L_BEHIND;
            if (ok && !positive) {
                /* undo what the look-around set, then fail */
                while (inner_undo.n) {
                    BT e = inner_undo.st[--inner_undo.n];
                    if (e.kind == BT_CAP) vm->caps[e.a] = e.b;
                    else if (e.kind == BT_CNT) vm->counters[e.a] = e.b;
                }
                free(inner_undo.st);
                goto fail;
            }
            if (!ok && positive) { free(inner_undo.st); goto fail; }
            /* keep the captures it set, undoable from here */
            for (int k = 0; k < inner_undo.n; k++)
                if (inner_undo.st[k].kind != BT_BRANCH) push(&bt, inner_undo.st[k].kind, inner_undo.st[k].a, inner_undo.st[k].b);
            free(inner_undo.st);
            pc = in->a;
            continue;
        }
        case OP_ATOMIC: {
            Stack inner_undo = {0};
            int e = run(vm, pc + 1, sp, 1, -1, &inner_undo);
            if (vm->steps > STEP_LIMIT) { free(inner_undo.st); goto failed; }
            if (e < 0) { free(inner_undo.st); goto fail; }
            for (int k = 0; k < inner_undo.n; k++)
                if (inner_undo.st[k].kind != BT_BRANCH) push(&bt, inner_undo.st[k].kind, inner_undo.st[k].a, inner_undo.st[k].b);
            free(inner_undo.st);
            sp = e;
            pc = in->a;
            continue;
        }
        case OP_SUBEND:
            if (!sub) goto fail;
            if (must_end >= 0 && sp != must_end) goto fail;
            goto matched;
        case OP_MATCH:
            if (sub) goto fail;
            goto matched;
        }
    fail:
        for (;;) {
            if (!bt.n) goto failed;
            BT e = bt.st[--bt.n];
            if (e.kind == BT_CAP) vm->caps[e.a] = e.b;
            else if (e.kind == BT_CNT) vm->counters[e.a] = e.b;
            else {
                pc = e.a;
                sp = e.b;
                break;
            }
        }
    }
matched:
    if (undo)
        for (int k = 0; k < bt.n; k++)
            if (bt.st[k].kind != BT_BRANCH) push(undo, bt.st[k].kind, bt.st[k].a, bt.st[k].b);
    free(bt.st);
    return sp;
failed:
    free(bt.st);
    return -1;
}

/* The first match at or after start (within [0, n)); fills ranges[0..ngroups]. */
int BNRegexSearch(const BNRegexProgram *pg, const unichar *s, int n, int start, int anchored_only, NSRange *ranges,
                  int *timed_out) {
    int ncap = 2 * (pg->ngroups + 1);
    int *caps = malloc((size_t)ncap * sizeof(int));
    int *counters = calloc((size_t)(pg->ncounters + 1), sizeof(int));
    VM vm = {pg, s, n, start, caps, counters, 0, pg->unix_lines};
    /* a literal first character lets the scan skip ahead */
    int lit = -1;
    if (!anchored_only && pg->ncode > 1 && pg->code[1].op == OP_CHAR && !pg->code[1].flag && pg->code[1].a < 0x10000)
        lit = pg->code[1].a;
    int found = 0;
    for (int at = start; at <= n; at++) {
        if (lit >= 0) {
            while (at < n && s[at] != lit) at++;
            if (at >= n) break;
        }
        for (int k = 0; k < ncap; k++) caps[k] = -1;
        vm.steps = 0; /* the budget is per starting position */
        int e = run(&vm, 0, at, 0, -1, NULL);
        if (vm.steps > STEP_LIMIT) {
            if (timed_out) *timed_out = 1;
            break;
        }
        if (e >= 0) {
            found = 1;
            break;
        }
        if (pg->anchored || anchored_only) break;
        /* do not start inside a surrogate pair */
        if (at < n && s[at] >= 0xd800 && s[at] < 0xdc00 && at + 1 < n && s[at + 1] >= 0xdc00 && s[at + 1] < 0xe000) at++;
    }
    if (found)
        for (int g = 0; g <= pg->ngroups; g++)
            ranges[g] = caps[2 * g] >= 0 && caps[2 * g + 1] >= 0
                            ? NSMakeRange((NSUInteger)caps[2 * g], (NSUInteger)(caps[2 * g + 1] - caps[2 * g]))
                            : NSMakeRange(NSNotFound, 0);
    free(caps);
    free(counters);
    return found;
}
