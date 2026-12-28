/* vis(3) and unvis(3): text with its invisible characters spelled out, and
 * back. */
#include <ctype.h>
#include <stdbool.h>
#include <string.h>

#include "dx.h"

enum {
    VIS_OCTAL = 1, VIS_CSTYLE = 2, VIS_SP = 4, VIS_TAB = 8, VIS_NL = 0x10, VIS_SAFE = 0x20, VIS_NOSLASH = 0x40,
    VIS_HTTPSTYLE = 0x80, VIS_GLOB = 0x100,
};

static bool octal(int c) { return c >= '0' && c <= '7'; }
static bool visible(int c, int flags) {
    if ((flags & VIS_GLOB) && c && strchr("*?[#", c)) return false;
    return (c < 128 && isgraph(c)) || (c == ' ' && !(flags & VIS_SP)) || (c == '\t' && !(flags & VIS_TAB)) ||
           (c == '\n' && !(flags & VIS_NL)) || ((flags & VIS_SAFE) && (c == '\b' || c == '\a' || c == '\r'));
}
static char *d_vis(char *out, int wide, int flags, int following) {
    unsigned char c = (unsigned char)wide;
    if (flags & VIS_HTTPSTYLE) {
        if (c < 128 && (isalnum(c) || strchr("$-_.+!*'(),", c)) && c) *out++ = (char)c;
        else {
            *out++ = '%';
            *out++ = "0123456789abcdef"[c >> 4];
            *out++ = "0123456789abcdef"[c & 15];
        }
        *out = 0;
        return out;
    }
    if (visible(c, flags)) {
        *out++ = (char)c;
        if (c == '\\' && !(flags & VIS_NOSLASH)) *out++ = '\\';
        *out = 0;
        return out;
    }
    if (flags & VIS_CSTYLE) {
        static const char from[] = "\n\r\b\a\v\t\f ", to[] = "nrbavtfs";
        const char *at = c ? strchr(from, c) : NULL;
        if (at || (!c && !octal(following & 0xff))) {
            *out++ = '\\';
            *out++ = at ? to[at - from] : '0';
            *out = 0;
            return out;
        }
        if (!c) {
            memcpy(out, "\\000", 5);
            return out + 4;
        }
    }
    if ((c & 0177) == ' ' || (flags & VIS_OCTAL) || ((flags & VIS_GLOB) && c < 128 && isgraph(c))) {
        *out++ = '\\';
        *out++ = (char)('0' + (c >> 6));
        *out++ = (char)('0' + (c >> 3 & 7));
        *out++ = (char)('0' + (c & 7));
        *out = 0;
        return out;
    }
    if (!(flags & VIS_NOSLASH)) *out++ = '\\';
    if (c & 0200) {
        c &= 0177;
        *out++ = 'M';
    }
    if (iscntrl(c)) {
        *out++ = '^';
        *out++ = (char)(c == 0177 ? '?' : c + '@');
    } else {
        *out++ = '-';
        *out++ = (char)c;
    }
    *out = 0;
    return out;
}
DX_FN(vis);
static int d_strvis(char *out, const char *s, int flags) {
    char *start = out;
    for (*out = 0; *s; s++) out = d_vis(out, *s, flags, s[1]);
    return (int)(out - start);
}
DX_FN(strvis);
static int d_strvisx(char *out, const char *s, size_t n, int flags) {
    char *start = out;
    for (*out = 0; n; s++, n--) out = d_vis(out, *s, flags, n > 1 ? s[1] : 0);
    return (int)(out - start);
}
DX_FN(strvisx);

/* One character of what vis wrote; -1 when it did not. A line end or \$ gives none. */
static int decode(const char **at, bool *none) {
    const char *s = *at;
    unsigned char c = (unsigned char)*s++;
    if (c == '\\') {
        static const char from[] = "\\nrbavtfsE", to[] = "\\\n\r\b\a\v\t\f \033";
        int high = 0;
        c = (unsigned char)*s++;
        const char *known = c ? strchr(from, c) : NULL;
        if (known) c = (unsigned char)to[known - from];
        else if (octal(c)) {
            c -= '0';
            for (int i = 0; i < 2 && octal(*s); i++) c = (unsigned char)(c * 8 + *s++ - '0');
        } else if (c == '\n' || c == '$') *none = true;
        else if (c == 'M' || c == '^') {
            if (c == 'M') {
                high = 0200;
                c = (unsigned char)*s++;
                if (c != '^' && c != '-') return -1;
            }
            bool control = c == '^';
            if (!(c = (unsigned char)*s++)) return -1;
            if (control) c = c == '?' ? 0177 : c & 037;
            c |= high;
        } else return -1;
    }
    *at = s;
    return c;
}
static int d_strunvis(char *out, const char *s) {
    char *start = out;
    while (*s) {
        bool none = false;
        int c = decode(&s, &none);
        if (c < 0) {
            *out = 0;
            return -1;
        }
        if (!none) *out++ = (char)c;
    }
    *out = 0;
    return (int)(out - start);
}
DX_FN(strunvis);
