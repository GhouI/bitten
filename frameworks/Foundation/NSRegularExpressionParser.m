/* Compiling a regular expression: the pattern to a syntax tree, the tree to
 * the program NSRegularExpressionMatcher.m runs. */
#import "NSRegularExpressionInternal.h"

/* syntax tree */
enum { N_EMPTY, N_CHAR, N_ANY, N_CLASS, N_ASSERT, N_GROUP, N_CAT, N_ALT, N_REPEAT, N_BACKREF, N_LOOK, N_ATOMIC };
typedef struct Node Node;
struct Node {
    int type;
    uint32_t c;           /* N_CHAR; N_CLASS index; N_ASSERT kind; N_BACKREF group; N_LOOK kind */
    int flag;             /* icase / dotall / unix lines */
    int group;            /* N_GROUP: capture index, or -1 */
    int min, max, greedy, possessive;
    Node **kids;
    int nkids, capkids;
};


typedef struct {
    const unichar *p;
    int n, i;
    int flags;            /* current i, m, s, x, w flags */
    BNRegexProgram *prog;
    NSString *error;
    Node **all;           /* every node, freed at the end */
    int nall, capall;
} Parser;

#define F_I 1
#define F_M 2
#define F_S 4
#define F_X 8
#define F_UNIX 16

static Node *node_new(Parser *ps, int type) {
    Node *n = calloc(1, sizeof *n);
    n->type = type;
    n->group = -1;
    if (ps->nall == ps->capall) {
        ps->capall = ps->capall ? ps->capall * 2 : 64;
        ps->all = realloc(ps->all, (size_t)ps->capall * sizeof *ps->all);
    }
    ps->all[ps->nall++] = n;
    return n;
}
static void node_add(Node *n, Node *k) {
    if (n->nkids == n->capkids) {
        n->capkids = n->capkids ? n->capkids * 2 : 4;
        n->kids = realloc(n->kids, (size_t)n->capkids * sizeof *n->kids);
    }
    n->kids[n->nkids++] = k;
}
static void parse_free(Parser *ps) {
    for (int i = 0; i < ps->nall; i++) {
        free(ps->all[i]->kids);
        free(ps->all[i]);
    }
    free(ps->all);
}

static int class_new(BNRegexProgram *pg) {
    if (pg->nclasses == pg->capclasses) {
        pg->capclasses = pg->capclasses ? pg->capclasses * 2 : 8;
        pg->classes = realloc(pg->classes, (size_t)pg->capclasses * sizeof *pg->classes);
    }
    memset(&pg->classes[pg->nclasses], 0, sizeof *pg->classes);
    return pg->nclasses++;
}
static void class_add(BNRegexProgram *pg, int ci, int kind, int neg, uint32_t lo, uint32_t hi) {
    CharClass *c = &pg->classes[ci];
    if (c->n == c->cap) {
        c->cap = c->cap ? c->cap * 2 : 8;
        c->items = realloc(c->items, (size_t)c->cap * sizeof *c->items);
    }
    c->items[c->n++] = (ClassItem){(uint8_t)kind, (uint8_t)neg, lo, hi};
}

/* ---- parsing ------------------------------------------------------------------------------ */

static int peek(Parser *ps) { return ps->i < ps->n ? ps->p[ps->i] : -1; }
static int at_end(Parser *ps) { return ps->i >= ps->n; }
static uint32_t next_cp(Parser *ps) {
    uint32_t c = ps->p[ps->i++];
    if (c >= 0xd800 && c < 0xdc00 && ps->i < ps->n && ps->p[ps->i] >= 0xdc00 && ps->p[ps->i] < 0xe000)
        c = 0x10000 + ((c - 0xd800) << 10) + (ps->p[ps->i++] - 0xdc00);
    return c;
}
static void fail(Parser *ps, NSString *why) {
    if (!ps->error) ps->error = why;
}
static void skip_space(Parser *ps) {
    if (!(ps->flags & F_X)) return;
    for (;;) {
        int c = peek(ps);
        if (c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\f' || c == 0x0b) ps->i++;
        else if (c == '#') {
            while (!at_end(ps) && peek(ps) != '\n') ps->i++;
        } else break;
    }
}
static int hexval(int c) {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
}
static int read_hex(Parser *ps, int count, uint32_t *out) {
    uint32_t v = 0;
    for (int k = 0; k < count; k++) {
        int h = hexval(peek(ps));
        if (h < 0) return 0;
        v = v * 16 + (uint32_t)h;
        ps->i++;
    }
    *out = v;
    return 1;
}

/* A property name (\p{...} or [:name:]) as a class item kind; -1 if unknown. */
static int property_kind(NSString *name, int *neg) {
    NSString *n = [[name lowercaseString] stringByReplacingOccurrencesOfString:@"_" withString:@""];
    n = [n stringByReplacingOccurrencesOfString:@" " withString:@""];
    if ([n hasPrefix:@"^"]) { *neg = !*neg; n = [n substringFromIndex:1]; }
    if ([n hasPrefix:@"is"] && n.length > 2 && ![n isEqual:@"isolated"]) n = [n substringFromIndex:2];
    if ([n hasPrefix:@"generalcategory="]) n = [n substringFromIndex:16];
    if ([n hasPrefix:@"gc="]) n = [n substringFromIndex:3];
    static NSDictionary<NSString *, NSNumber *> *map;
    if (!map)
        map = @{
            @"l" : @(CI_LETTER), @"letter" : @(CI_LETTER), @"alpha" : @(CI_LETTER), @"alphabetic" : @(CI_LETTER),
            @"lu" : @(CI_UPPER), @"uppercaseletter" : @(CI_UPPER), @"upper" : @(CI_UPPER), @"uppercase" : @(CI_UPPER),
            @"ll" : @(CI_LOWER), @"lowercaseletter" : @(CI_LOWER), @"lower" : @(CI_LOWER), @"lowercase" : @(CI_LOWER),
            @"lt" : @(CI_UPPER), @"lm" : @(CI_LETTER), @"lo" : @(CI_LETTER),
            @"n" : @(CI_DIGIT), @"nd" : @(CI_DIGIT), @"number" : @(CI_DIGIT), @"digit" : @(CI_DIGIT),
            @"decimalnumber" : @(CI_DIGIT),
            @"p" : @(CI_PUNCT), @"punct" : @(CI_PUNCT), @"punctuation" : @(CI_PUNCT), @"pd" : @(CI_PUNCT),
            @"ps" : @(CI_PUNCT), @"pe" : @(CI_PUNCT), @"po" : @(CI_PUNCT), @"pc" : @(CI_PUNCT),
            @"s" : @(CI_SYMBOL), @"symbol" : @(CI_SYMBOL), @"sm" : @(CI_SYMBOL), @"sc" : @(CI_SYMBOL),
            @"sk" : @(CI_SYMBOL), @"so" : @(CI_SYMBOL),
            @"m" : @(CI_MARK), @"mark" : @(CI_MARK), @"mn" : @(CI_MARK), @"mc" : @(CI_MARK), @"me" : @(CI_MARK),
            @"z" : @(CI_SPACE), @"zs" : @(CI_HSPACE), @"separator" : @(CI_SPACE), @"space" : @(CI_SPACE),
            @"whitespace" : @(CI_SPACE), @"blank" : @(CI_HSPACE),
            @"any" : @(CI_ANY), @"ascii" : @(CI_ASCII), @"alnum" : @(CI_ALNUM), @"cntrl" : @(CI_CNTRL),
            @"cc" : @(CI_CNTRL), @"control" : @(CI_CNTRL), @"xdigit" : @(CI_XDIGIT), @"hexdigit" : @(CI_XDIGIT),
            @"graph" : @(CI_GRAPH), @"print" : @(CI_PRINT), @"word" : @(CI_WORD),
        };
    NSNumber *k = map[n];
    return k ? k.intValue : -1;
}

/* An escape that stands for one character (after the backslash); -1 if it
 * is not one. */
static int64_t escape_char(Parser *ps, int c) {
    uint32_t v;
    switch (c) {
    case 't': return '\t';
    case 'n': return '\n';
    case 'r': return '\r';
    case 'f': return '\f';
    case 'a': return 7;
    case 'e': return 27;
    case 'x':
        if (peek(ps) == '{') {
            ps->i++;
            v = 0;
            int k = 0;
            while (hexval(peek(ps)) >= 0 && k < 8) { v = v * 16 + (uint32_t)hexval(peek(ps)); ps->i++; k++; }
            if (peek(ps) != '}' || !k || v > 0x10ffff) { fail(ps, @"bad \\x{...} escape"); return 0; }
            ps->i++;
            return v;
        }
        if (!read_hex(ps, 2, &v)) { fail(ps, @"bad \\x escape"); return 0; }
        return v;
    case 'u':
        if (!read_hex(ps, 4, &v)) { fail(ps, @"bad \\u escape"); return 0; }
        return v;
    case 'U':
        if (!read_hex(ps, 8, &v) || v > 0x10ffff) { fail(ps, @"bad \\U escape"); return 0; }
        return v;
    case 'c':
        if (at_end(ps)) { fail(ps, @"bad \\c escape"); return 0; }
        return ps->p[ps->i++] & 0x1f;
    case '0': {
        v = 0;
        for (int k = 0; k < 3 && peek(ps) >= '0' && peek(ps) <= '7'; k++) v = v * 8 + (uint32_t)(ps->p[ps->i++] - '0');
        return v;
    }
    }
    if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9')) return -1;
    return c; /* an escaped symbol stands for itself */
}

/* \d \w \s \h \p{..} and their negations, as a class item; returns 0 if c
 * is not one of them. */
static int escape_class(Parser *ps, int c, int *kind, int *neg) {
    *neg = 0;
    switch (c) {
    case 'd': *kind = CI_DIGIT; return 1;
    case 'D': *kind = CI_DIGIT; *neg = 1; return 1;
    case 'w': *kind = CI_WORD; return 1;
    case 'W': *kind = CI_WORD; *neg = 1; return 1;
    case 's': *kind = CI_SPACE; return 1;
    case 'S': *kind = CI_SPACE; *neg = 1; return 1;
    case 'h': *kind = CI_HSPACE; return 1;
    case 'H': *kind = CI_HSPACE; *neg = 1; return 1;
    case 'p': case 'P': {
        *neg = c == 'P';
        NSString *name;
        if (peek(ps) == '{') {
            int start = ++ps->i;
            while (!at_end(ps) && peek(ps) != '}') ps->i++;
            if (at_end(ps)) { fail(ps, @"unterminated \\p{"); return 1; }
            name = [NSString stringWithCharacters:ps->p + start length:(NSUInteger)(ps->i - start)];
            ps->i++;
        } else if (!at_end(ps)) {
            name = [NSString stringWithCharacters:ps->p + ps->i length:1];
            ps->i++;
        } else {
            fail(ps, @"bad \\p");
            return 1;
        }
        *kind = property_kind(name, neg);
        if (*kind < 0) fail(ps, [NSString stringWithFormat:@"unknown property %@", name]);
        return 1;
    }
    }
    return 0;
}

static int parse_set(Parser *ps); /* returns the class index, after '[' */
static int parse_set(Parser *ps) {
    BNRegexProgram *pg = ps->prog;
    int ci = class_new(pg);
    pg->classes[ci].icase = (ps->flags & F_I) != 0;
    if (peek(ps) == '^') { pg->classes[ci].neg = 1; ps->i++; }
    int first = 1;
    for (;;) {
        if (at_end(ps)) { fail(ps, @"missing ]"); return ci; }
        int c = peek(ps);
        if (c == ']' && !first) { ps->i++; break; }
        first = 0;
        if (c == '[') {
            if (ps->i + 1 < ps->n && ps->p[ps->i + 1] == ':') { /* [:name:] */
                int start = ps->i + 2, j = start;
                while (j + 1 < ps->n && !(ps->p[j] == ':' && ps->p[j + 1] == ']')) j++;
                if (j + 1 < ps->n) {
                    NSString *name = [NSString stringWithCharacters:ps->p + start length:(NSUInteger)(j - start)];
                    int neg = 0, kind = property_kind(name, &neg);
                    if (kind < 0) { fail(ps, @"unknown [:class:]"); return ci; }
                    class_add(pg, ci, kind, neg, 0, 0);
                    ps->i = j + 2;
                    continue;
                }
            }
            ps->i++;
            int sub = parse_set(ps);
            /* parse_set may have moved the array */
            class_add(pg, ci, CI_SET, 0, (uint32_t)sub, 0);
            continue;
        }
        if (c == '&' && ps->i + 1 < ps->n && ps->p[ps->i + 1] == '&') { fail(ps, @"set intersection is not supported"); return ci; }
        uint32_t lo;
        if (c == '\\') {
            ps->i++;
            if (at_end(ps)) { fail(ps, @"trailing \\"); return ci; }
            int e = ps->p[ps->i++], kind, neg;
            if (escape_class(ps, e, &kind, &neg)) {
                class_add(pg, ci, kind, neg, 0, 0);
                continue;
            }
            if (e == 'b') lo = 8;
            else {
                int64_t v = escape_char(ps, e);
                if (v < 0) { fail(ps, [NSString stringWithFormat:@"bad escape \\%C in set", (unichar)e]); return ci; }
                lo = (uint32_t)v;
            }
        } else {
            lo = next_cp(ps);
        }
        /* a range? */
        if (peek(ps) == '-' && ps->i + 1 < ps->n && ps->p[ps->i + 1] != ']') {
            ps->i++;
            uint32_t hi;
            if (peek(ps) == '\\') {
                ps->i++;
                int e = at_end(ps) ? 0 : ps->p[ps->i++];
                int64_t v = escape_char(ps, e);
                if (v < 0) { fail(ps, @"bad range end"); return ci; }
                hi = (uint32_t)v;
            } else if (peek(ps) == '[') {
                fail(ps, @"bad range");
                return ci;
            } else {
                hi = next_cp(ps);
            }
            if (hi < lo) { fail(ps, @"range out of order"); return ci; }
            class_add(pg, ci, CI_RANGE, 0, lo, hi);
            continue;
        }
        class_add(pg, ci, CI_RANGE, 0, lo, lo);
    }
    return ci;
}

static Node *parse_alt(Parser *ps);

/* Characters whose case folding is several characters (CaseFolding.txt's
 * full foldings): case-insensitively, "ß" also matches "ss" and "SS", as
 * with ICU. */
static const char *full_fold(uint32_t c) {
    switch (c) {
    case 0xdf: case 0x1e9e: return "ss";
    case 0x149: return "\xca\xbcn"; /* ŉ -> ʼn */
    case 0xfb00: return "ff";
    case 0xfb01: return "fi";
    case 0xfb02: return "fl";
    case 0xfb03: return "ffi";
    case 0xfb04: return "ffl";
    case 0xfb05: case 0xfb06: return "st";
    default: return NULL;
    }
}

static Node *char_node(Parser *ps, uint32_t c) {
    Node *n = node_new(ps, N_CHAR);
    n->c = c;
    n->flag = (ps->flags & F_I) != 0;
    const char *fold = n->flag ? full_fold(c) : NULL;
    if (!fold) return n;
    /* the character itself, or its folding */
    Node *alt = node_new(ps, N_ALT), *seq = node_new(ps, N_CAT);
    for (const unsigned char *f = (const unsigned char *)fold; *f;) {
        uint32_t u = *f++;
        if (u >= 0xc0) { /* a two-byte UTF-8 sequence */
            u = ((u & 0x1f) << 6) | (*f++ & 0x3f);
        }
        Node *k = node_new(ps, N_CHAR);
        k->c = u;
        k->flag = 1;
        node_add(seq, k);
    }
    node_add(alt, n);
    node_add(alt, seq);
    return alt;
}
static Node *class_node(Parser *ps, int kind, int neg) {
    int ci = class_new(ps->prog);
    class_add(ps->prog, ci, kind, neg, 0, 0);
    ps->prog->classes[ci].icase = (ps->flags & F_I) != 0;
    Node *n = node_new(ps, N_CLASS);
    n->c = (uint32_t)ci;
    return n;
}
static Node *assert_node(Parser *ps, int kind) {
    Node *n = node_new(ps, N_ASSERT);
    n->c = (uint32_t)kind;
    n->flag = (ps->flags & F_UNIX) != 0;
    return n;
}

/* inline flags: i m s x w; returns 0 at a ')' or ':' after them */
static int parse_flags(Parser *ps, int *flags) {
    int on = 1;
    for (;;) {
        int c = peek(ps), bit = 0;
        if (c == ')' || c == ':') return 1;
        switch (c) {
        case 'i': bit = F_I; break;
        case 'm': bit = F_M; break;
        case 's': bit = F_S; break;
        case 'x': bit = F_X; break;
        case 'w': bit = 0; break;
        case '-': on = 0; ps->i++; continue;
        default: fail(ps, @"bad inline flag"); return 0;
        }
        ps->i++;
        if (on) *flags |= bit;
        else *flags &= ~bit;
    }
}

static int group_named(Parser *ps, NSString *name) {
    NSUInteger i = [ps->prog->names indexOfObject:name];
    return i == NSNotFound ? -1 : (int)i + 1;
}

static Node *parse_atom(Parser *ps) {
    skip_space(ps);
    int c = peek(ps);
    if (c < 0) return NULL;
    switch (c) {
    case '|': case ')': return NULL;
    case '(': {
        ps->i++;
        int saved = ps->flags;
        Node *g;
        if (peek(ps) == '?') {
            ps->i++;
            int k = peek(ps);
            if (k == '#') { /* comment */
                while (!at_end(ps) && peek(ps) != ')') ps->i++;
                if (at_end(ps)) { fail(ps, @"unterminated comment"); return NULL; }
                ps->i++;
                return node_new(ps, N_EMPTY);
            }
            if (k == ':') {
                ps->i++;
                g = node_new(ps, N_GROUP);
            } else if (k == '>') {
                ps->i++;
                g = node_new(ps, N_ATOMIC);
            } else if (k == '=' || k == '!') {
                ps->i++;
                g = node_new(ps, N_LOOK);
                g->c = k == '=' ? L_AHEAD : L_NAHEAD;
            } else if (k == '<' && ps->i + 1 < ps->n && (ps->p[ps->i + 1] == '=' || ps->p[ps->i + 1] == '!')) {
                g = node_new(ps, N_LOOK);
                g->c = ps->p[ps->i + 1] == '=' ? L_BEHIND : L_NBEHIND;
                ps->i += 2;
            } else if (k == '<' || k == '\'' || (k == 'P' && ps->i + 1 < ps->n && ps->p[ps->i + 1] == '<')) {
                if (k == 'P') ps->i++;
                int close = ps->p[ps->i++] == '<' ? '>' : '\'';
                int start = ps->i;
                while (!at_end(ps) && peek(ps) != close) ps->i++;
                if (at_end(ps) || ps->i == start) { fail(ps, @"bad group name"); return NULL; }
                NSString *name = [NSString stringWithCharacters:ps->p + start length:(NSUInteger)(ps->i - start)];
                ps->i++;
                if (group_named(ps, name) > 0) { fail(ps, @"duplicate group name"); return NULL; }
                g = node_new(ps, N_GROUP);
                g->group = ++ps->prog->ngroups;
                [ps->prog->names addObject:name];
            } else {
                int flags = ps->flags;
                if (!parse_flags(ps, &flags)) return NULL;
                if (peek(ps) == ')') { /* (?i) applies to the rest of the enclosing group */
                    ps->i++;
                    ps->flags = flags;
                    return node_new(ps, N_EMPTY);
                }
                ps->i++; /* ':' */
                ps->flags = flags;
                g = node_new(ps, N_GROUP);
            }
        } else {
            g = node_new(ps, N_GROUP);
            g->group = ++ps->prog->ngroups;
            [ps->prog->names addObject:@""];
        }
        Node *body = parse_alt(ps);
        if (ps->error) return NULL;
        if (peek(ps) != ')') { fail(ps, @"missing )"); return NULL; }
        ps->i++;
        ps->flags = saved;
        node_add(g, body);
        return g;
    }
    case '[': {
        ps->i++;
        int ci = parse_set(ps);
        Node *n = node_new(ps, N_CLASS);
        n->c = (uint32_t)ci;
        return n;
    }
    case '.': {
        ps->i++;
        Node *n = node_new(ps, N_ANY);
        n->flag = ((ps->flags & F_S) ? 1 : 0) | ((ps->flags & F_UNIX) ? 2 : 0);
        return n;
    }
    case '^': ps->i++; return assert_node(ps, (ps->flags & F_M) ? A_MBOL : A_BOL);
    case '$': ps->i++; return assert_node(ps, (ps->flags & F_M) ? A_MEOL : A_EOL);
    case '*': case '+': case '?': fail(ps, @"nothing to repeat"); return NULL;
    case '\\': {
        ps->i++;
        if (at_end(ps)) { fail(ps, @"trailing \\"); return NULL; }
        int e = ps->p[ps->i++], kind, neg;
        switch (e) {
        case 'A': return assert_node(ps, A_STRBEG);
        case 'z': return assert_node(ps, A_STREND);
        case 'Z': return assert_node(ps, A_STRENDNL);
        case 'b': return assert_node(ps, A_WORDB);
        case 'B': return assert_node(ps, A_NWORDB);
        case 'G': return assert_node(ps, A_SEARCHSTART);
        case 'Q': {
            Node *cat = node_new(ps, N_CAT);
            while (!at_end(ps)) {
                if (peek(ps) == '\\' && ps->i + 1 < ps->n && ps->p[ps->i + 1] == 'E') { ps->i += 2; break; }
                node_add(cat, char_node(ps, next_cp(ps)));
            }
            return cat;
        }
        case 'E': return node_new(ps, N_EMPTY);
        case 'R': { /* \r\n or one line break */
            Node *alt = node_new(ps, N_ALT), *crlf = node_new(ps, N_CAT);
            node_add(crlf, char_node(ps, '\r'));
            node_add(crlf, char_node(ps, '\n'));
            node_add(alt, crlf);
            int ci = class_new(ps->prog);
            class_add(ps->prog, ci, CI_RANGE, 0, '\n', '\r');
            class_add(ps->prog, ci, CI_RANGE, 0, 0x85, 0x85);
            class_add(ps->prog, ci, CI_RANGE, 0, 0x2028, 0x2029);
            Node *one = node_new(ps, N_CLASS);
            one->c = (uint32_t)ci;
            node_add(alt, one);
            Node *g = node_new(ps, N_ATOMIC);
            node_add(g, alt);
            return g;
        }
        case 'k': {
            if (peek(ps) != '<' && peek(ps) != '{' && peek(ps) != '\'') { fail(ps, @"bad \\k"); return NULL; }
            int close = ps->p[ps->i] == '<' ? '>' : ps->p[ps->i] == '{' ? '}' : '\'';
            int start = ++ps->i;
            while (!at_end(ps) && peek(ps) != close) ps->i++;
            if (at_end(ps)) { fail(ps, @"bad \\k"); return NULL; }
            NSString *name = [NSString stringWithCharacters:ps->p + start length:(NSUInteger)(ps->i - start)];
            ps->i++;
            int gi = group_named(ps, name);
            if (gi < 0) { fail(ps, @"unknown group name"); return NULL; }
            Node *n = node_new(ps, N_BACKREF);
            n->c = (uint32_t)gi;
            n->flag = (ps->flags & F_I) != 0;
            return n;
        }
        }
        if (e >= '1' && e <= '9') {
            int gi = e - '0';
            /* more digits while the group exists */
            while (peek(ps) >= '0' && peek(ps) <= '9' && gi * 10 + (peek(ps) - '0') <= ps->prog->ngroups)
                gi = gi * 10 + (ps->p[ps->i++] - '0');
            Node *n = node_new(ps, N_BACKREF);
            n->c = (uint32_t)gi;
            n->flag = (ps->flags & F_I) != 0;
            return n;
        }
        if (escape_class(ps, e, &kind, &neg)) return class_node(ps, kind, neg);
        int64_t v = escape_char(ps, e);
        if (v < 0) { fail(ps, [NSString stringWithFormat:@"bad escape \\%C", (unichar)e]); return NULL; }
        return char_node(ps, (uint32_t)v);
    }
    }
    return char_node(ps, next_cp(ps));
}

/* {n}, {n,}, {n,m}; returns 0 (and leaves the position) if this is not one */
static int parse_braces(Parser *ps, int *min, int *max) {
    int j = ps->i + 1, lo = 0, hi, digits = 0;
    while (j < ps->n && ps->p[j] >= '0' && ps->p[j] <= '9') { lo = lo * 10 + (ps->p[j++] - '0'); digits++; if (lo > 100000) return 0; }
    if (!digits) return 0;
    hi = lo;
    if (j < ps->n && ps->p[j] == ',') {
        j++;
        hi = -1;
        if (j < ps->n && ps->p[j] >= '0' && ps->p[j] <= '9') {
            hi = 0;
            while (j < ps->n && ps->p[j] >= '0' && ps->p[j] <= '9') { hi = hi * 10 + (ps->p[j++] - '0'); if (hi > 100000) return 0; }
        }
    }
    if (j >= ps->n || ps->p[j] != '}') return 0;
    ps->i = j + 1;
    *min = lo;
    *max = hi;
    return 1;
}

static Node *parse_cat(Parser *ps) {
    Node *cat = node_new(ps, N_CAT);
    for (;;) {
        Node *a = parse_atom(ps);
        if (ps->error) return NULL;
        if (!a) break;
        for (;;) {
            skip_space(ps);
            int c = peek(ps), min, max;
            if (c == '*') { ps->i++; min = 0; max = -1; }
            else if (c == '+') { ps->i++; min = 1; max = -1; }
            else if (c == '?') { ps->i++; min = 0; max = 1; }
            else if (c == '{' && parse_braces(ps, &min, &max)) {
                if (max >= 0 && max < min) { fail(ps, @"bad {m,n}"); return NULL; }
            } else break;
            if (a->type == N_ASSERT || a->type == N_LOOK || a->type == N_EMPTY) {
                /* repeating a zero-width item: once at most */
                if (min > 1) min = 1;
                if (max != 0) max = 1;
            }
            Node *r = node_new(ps, N_REPEAT);
            r->min = min;
            r->max = max;
            r->greedy = 1;
            if (peek(ps) == '?') { ps->i++; r->greedy = 0; }
            else if (peek(ps) == '+') { ps->i++; r->possessive = 1; }
            node_add(r, a);
            a = r;
        }
        node_add(cat, a);
    }
    return cat;
}

static Node *parse_alt(Parser *ps) {
    Node *first = parse_cat(ps);
    if (ps->error || peek(ps) != '|') return first;
    Node *alt = node_new(ps, N_ALT);
    node_add(alt, first);
    while (peek(ps) == '|') {
        ps->i++;
        Node *n = parse_cat(ps);
        if (ps->error) return NULL;
        node_add(alt, n);
    }
    return alt;
}

/* ---- code generation ------------------------------------------------------------------------ */

static int emit(BNRegexProgram *pg, int op, int flag, int a, int b) {
    if (pg->ncode == pg->capcode) {
        pg->capcode = pg->capcode ? pg->capcode * 2 : 64;
        pg->code = realloc(pg->code, (size_t)pg->capcode * sizeof *pg->code);
    }
    pg->code[pg->ncode] = (Inst){(uint8_t)op, (uint8_t)flag, a, b};
    return pg->ncode++;
}

/* minimum and maximum lengths a node matches (max -1 = unbounded) */
static void node_lengths(const Node *n, int *mn, int *mx) {
    int a, b;
    switch (n->type) {
    case N_CHAR: *mn = 1; *mx = n->c > 0xffff ? 2 : 1; return;
    case N_ANY: case N_CLASS: *mn = 1; *mx = 2; return;
    case N_EMPTY: case N_ASSERT: case N_LOOK: *mn = *mx = 0; return;
    case N_BACKREF: *mn = 0; *mx = -1; return;
    case N_GROUP: case N_ATOMIC: node_lengths(n->kids[0], mn, mx); return;
    case N_CAT:
        *mn = *mx = 0;
        for (int i = 0; i < n->nkids; i++) {
            node_lengths(n->kids[i], &a, &b);
            *mn += a;
            *mx = (*mx < 0 || b < 0) ? -1 : *mx + b;
        }
        return;
    case N_ALT:
        *mn = 1 << 30;
        *mx = 0;
        for (int i = 0; i < n->nkids; i++) {
            node_lengths(n->kids[i], &a, &b);
            if (a < *mn) *mn = a;
            *mx = (*mx < 0 || b < 0) ? -1 : (b > *mx ? b : *mx);
        }
        if (!n->nkids) *mn = 0;
        return;
    case N_REPEAT:
        node_lengths(n->kids[0], &a, &b);
        *mn = a * n->min;
        *mx = (n->max < 0 || b < 0) ? (b == 0 ? 0 : -1) : b * n->max;
        return;
    }
    *mn = 0;
    *mx = -1;
}

static int gen(BNRegexProgram *pg, const Node *n);
static int gen_sub(BNRegexProgram *pg, int op, int kind, const Node *body, int behind_max) {
    int at = emit(pg, op, kind, 0, behind_max);
    if (!gen(pg, body)) return 0;
    emit(pg, OP_SUBEND, 0, 0, 0);
    pg->code[at].a = pg->ncode; /* continue here */
    return 1;
}
static int gen(BNRegexProgram *pg, const Node *n) {
    if (pg->ncode > 200000) return 0;
    switch (n->type) {
    case N_EMPTY: return 1;
    case N_CHAR: emit(pg, OP_CHAR, n->flag, (int)(n->flag ? BNRegexFold(n->c) : n->c), 0); return 1;
    case N_ANY: emit(pg, OP_ANY, n->flag, 0, 0); return 1;
    case N_CLASS: emit(pg, OP_CLASS, 0, (int)n->c, 0); return 1;
    case N_ASSERT: emit(pg, OP_ASSERT, n->flag, (int)n->c, 0); return 1;
    case N_BACKREF: emit(pg, OP_BACKREF, n->flag, (int)n->c, 0); return 1;
    case N_CAT:
        for (int i = 0; i < n->nkids; i++)
            if (!gen(pg, n->kids[i])) return 0;
        return 1;
    case N_GROUP:
        if (n->group >= 0) emit(pg, OP_SAVE, 0, 2 * n->group, 0);
        if (!gen(pg, n->kids[0])) return 0;
        if (n->group >= 0) emit(pg, OP_SAVE, 0, 2 * n->group + 1, 0);
        return 1;
    case N_ALT: {
        /* SPLIT next, alt2; body1; JMP end; ... */
        int *jumps = calloc((size_t)n->nkids, sizeof *jumps);
        for (int i = 0; i < n->nkids; i++) {
            int split = -1;
            if (i < n->nkids - 1) split = emit(pg, OP_SPLIT, 0, 0, 0);
            if (split >= 0) pg->code[split].a = pg->ncode;
            if (!gen(pg, n->kids[i])) { free(jumps); return 0; }
            if (i < n->nkids - 1) {
                jumps[i] = emit(pg, OP_JMP, 0, 0, 0);
                pg->code[split].b = pg->ncode;
            }
        }
        for (int i = 0; i < n->nkids - 1; i++) pg->code[jumps[i]].a = pg->ncode;
        free(jumps);
        return 1;
    }
    case N_LOOK: {
        int mn, mx = 0;
        if (n->c == L_BEHIND || n->c == L_NBEHIND) node_lengths(n->kids[0], &mn, &mx);
        return gen_sub(pg, OP_LOOK, (int)n->c, n->kids[0], mx);
    }
    case N_ATOMIC: return gen_sub(pg, OP_ATOMIC, 0, n->kids[0], 0);
    case N_REPEAT: {
        if (n->possessive) {
            Node copy = *n;
            copy.possessive = 0;
            int at = emit(pg, OP_ATOMIC, 0, 0, 0);
            if (!gen(pg, &copy)) return 0;
            emit(pg, OP_SUBEND, 0, 0, 0);
            pg->code[at].a = pg->ncode;
            return 1;
        }
        const Node *k = n->kids[0];
        for (int i = 0; i < n->min; i++)
            if (!gen(pg, k)) return 0;
        if (n->max < 0) {
            /* L1: SPLIT L2, L3; L2: MARK c; k; PROGRESS c; JMP L1; L3: */
            int counter = pg->ncounters++;
            int l1 = emit(pg, OP_SPLIT, 0, 0, 0);
            emit(pg, OP_MARK, 0, counter, 0);
            int body = l1 + 1;
            if (!gen(pg, k)) return 0;
            emit(pg, OP_PROGRESS, 0, counter, 0);
            emit(pg, OP_JMP, 0, l1, 0);
            int l3 = pg->ncode;
            pg->code[l1].a = n->greedy ? body : l3;
            pg->code[l1].b = n->greedy ? l3 : body;
        } else {
            /* (k(k(k)?)?)? for the optional copies */
            int count = n->max - n->min;
            int *splits = calloc((size_t)(count > 0 ? count : 1), sizeof *splits);
            for (int i = 0; i < count; i++) {
                splits[i] = emit(pg, OP_SPLIT, 0, 0, 0);
                if (!gen(pg, k)) { free(splits); return 0; }
            }
            int end = pg->ncode;
            for (int i = 0; i < count; i++) {
                int body = splits[i] + 1;
                pg->code[splits[i]].a = n->greedy ? body : end;
                pg->code[splits[i]].b = n->greedy ? end : body;
            }
            free(splits);
        }
        return 1;
    }
    }
    return 0;
}

void BNRegexFree(BNRegexProgram *pg) {
    if (!pg) return;
    for (int i = 0; i < pg->nclasses; i++) free(pg->classes[i].items);
    free(pg->classes);
    free(pg->code);
    pg->names = nil;
    free(pg);
}

BNRegexProgram *BNRegexCompile(NSString *pattern, NSRegularExpressionOptions options, NSString **error) {
    BNRegexProgram *pg = calloc(1, sizeof *pg);
    pg->names = [NSMutableArray array];
    NSUInteger len = pattern.length;
    unichar *buf = malloc((len + 1) * sizeof(unichar));
    [pattern getCharacters:buf range:NSMakeRange(0, len)];
    Parser ps = {buf, (int)len, 0, 0, pg, nil, NULL, 0, 0};
    if (options & NSRegularExpressionCaseInsensitive) ps.flags |= F_I;
    if (options & NSRegularExpressionAllowCommentsAndWhitespace) ps.flags |= F_X;
    if (options & NSRegularExpressionDotMatchesLineSeparators) ps.flags |= F_S;
    if (options & NSRegularExpressionAnchorsMatchLines) ps.flags |= F_M;
    if (options & NSRegularExpressionUseUnixLineSeparators) ps.flags |= F_UNIX;
    pg->unix_lines = (options & NSRegularExpressionUseUnixLineSeparators) != 0;
    Node *root;
    if (options & NSRegularExpressionIgnoreMetacharacters) {
        root = node_new(&ps, N_CAT);
        while (!at_end(&ps)) node_add(root, char_node(&ps, next_cp(&ps)));
    } else {
        root = parse_alt(&ps);
        if (!ps.error && !at_end(&ps)) fail(&ps, @"unmatched )");
    }
    if (!ps.error) {
        /* group 0 around everything */
        emit(pg, OP_SAVE, 0, 0, 0);
        if (!gen(pg, root)) fail(&ps, @"pattern too large");
        emit(pg, OP_SAVE, 0, 1, 0);
        emit(pg, OP_MATCH, 0, 0, 0);
        /* anchored if the first real instruction is \A (or ^ without multi-line) */
        if (pg->ncode > 1 && pg->code[1].op == OP_ASSERT && (pg->code[1].a == A_STRBEG || pg->code[1].a == A_BOL))
            pg->anchored = 1;
    }
    parse_free(&ps);
    free(buf);
    if (ps.error) {
        if (error) *error = ps.error;
        BNRegexFree(pg);
        return NULL;
    }
    return pg;
}
