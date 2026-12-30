/* The property lists of OpenStep, text like { key = value; list = (a, b); },
 * and .strings files, which are such a dictionary without its braces. All
 * values are strings, data (<0fbd77>), arrays or dictionaries. */
#import "FoundationInternal.h"

struct reader { const unichar *c; NSUInteger n, i; };
enum { DEEPEST = 512 };

/* Past spaces and comments; NO for a comment that is not closed. */
static BOOL skip(struct reader *r) {
    while (r->i < r->n) {
        unichar c = r->c[r->i], next = r->i + 1 < r->n ? r->c[r->i + 1] : 0;
        if (c == ' ' || (c >= 9 && c <= 13) || c == 0x2028 || c == 0x2029) {
            r->i++;
        } else if (c == '/' && next == '/') {
            while (r->i < r->n && r->c[r->i] != '\n' && r->c[r->i] != '\r' && r->c[r->i] != 0x2028) r->i++;
        } else if (c == '/' && next == '*') {
            for (r->i += 2; r->i + 1 < r->n && !(r->c[r->i] == '*' && r->c[r->i + 1] == '/');) r->i++;
            if (r->i + 1 >= r->n) return NO;
            r->i += 2;
        } else {
            break;
        }
    }
    return YES;
}
static BOOL take(struct reader *r, unichar c) {
    if (!skip(r) || r->i >= r->n || r->c[r->i] != c) return NO;
    r->i++;
    return YES;
}
static int hex(unichar c) { return c >= '0' && c <= '9' ? c - '0' : (c | 32) >= 'a' && (c | 32) <= 'f' ? (c | 32) - 'a' + 10 : -1; }
static BOOL is_bare(unichar c) {
    return (c >= '0' && c <= '9') || ((c | 32) >= 'a' && (c | 32) <= 'z' && c < 128) || c == '_' || c == '$' || c == '/' || c == ':' || c == '.' || c == '-';
}

static unichar escaped(struct reader *r) {
    unichar c = r->c[r->i++];
    switch (c) {
    case 'a': return 7;
    case 'b': return 8;
    case 'f': return 12;
    case 'n': return '\n';
    case 'r': return '\r';
    case 't': return '\t';
    case 'v': return 11;
    }
    if (c == 'U' || c == 'u') {
        unichar v = 0;
        for (int k = 0, h; k < 4 && r->i < r->n && (h = hex(r->c[r->i])) >= 0; k++, r->i++) v = (unichar)(v << 4 | h);
        return v;
    }
    if (c >= '0' && c <= '7') { /* a byte of NeXTSTEP's character set */
        int v = c - '0';
        for (int k = 0; k < 2 && r->i < r->n && r->c[r->i] >= '0' && r->c[r->i] <= '7'; k++) v = v * 8 + r->c[r->i++] - '0';
        uint8_t byte = (uint8_t)v;
        NSString *s = [[NSString alloc] initWithBytes:&byte length:1 encoding:NSNEXTSTEPStringEncoding];
        return s.length ? [s characterAtIndex:0] : 0xfffd;
    }
    return c;
}
static NSString *string(struct reader *r) {
    if (!skip(r) || r->i >= r->n) return nil;
    unichar quote = r->c[r->i];
    if (quote != '"' && quote != '\'') {
        NSUInteger from = r->i;
        while (r->i < r->n && is_bare(r->c[r->i])) r->i++;
        return r->i > from ? [NSString stringWithCharacters:r->c + from length:r->i - from] : nil;
    }
    unichar *out = malloc((r->n - r->i) * sizeof *out);
    NSUInteger count = 0;
    r->i++;
    while (r->i < r->n && r->c[r->i] != quote) {
        unichar c = r->c[r->i++];
        out[count++] = c == '\\' && r->i < r->n ? escaped(r) : c;
    }
    NSString *s = r->i < r->n ? [NSString stringWithCharacters:out length:count] : nil;
    free(out);
    r->i++;
    return s;
}

static id value(struct reader *r, int depth);
/* key = value; and key; which stands for key = key, up to `end` or the end. */
static NSDictionary *pairs(struct reader *r, BOOL braces, int depth) {
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    for (;;) {
        if (!skip(r)) return nil;
        if (r->i >= r->n) return braces ? nil : d;
        if (braces && take(r, '}')) return d;
        NSString *key = string(r);
        id v = key;
        if (key && take(r, '=')) v = value(r, depth + 1);
        if (!v) return nil;
        if (!d[key]) d[key] = v;
        if (!take(r, ';')) return nil;
    }
}
static id value(struct reader *r, int depth) {
    if (depth > DEEPEST || !skip(r) || r->i >= r->n) return nil;
    if (take(r, '{')) return pairs(r, YES, depth);
    if (take(r, '(')) {
        NSMutableArray *a = [NSMutableArray array];
        while (!take(r, ')')) {
            id v = value(r, depth + 1);
            if (!v) return nil;
            [a addObject:v];
            if (!take(r, ',')) return take(r, ')') ? a : nil;
        }
        return a;
    }
    if (take(r, '<')) {
        NSMutableData *d = [NSMutableData data];
        while (!take(r, '>')) {
            int high = r->i < r->n ? hex(r->c[r->i]) : -1, low = r->i + 1 < r->n ? hex(r->c[r->i + 1]) : -1;
            if (high < 0 || low < 0) return nil;
            uint8_t byte = (uint8_t)(high << 4 | low);
            [d appendBytes:&byte length:1];
            r->i += 2;
        }
        return d;
    }
    return string(r);
}

id BNOpenStepPropertyList(NSData *data) {
    NSArray *unicode = @[ @(NSUTF8StringEncoding), @(NSUTF16StringEncoding), @(NSUTF16LittleEndianStringEncoding), @(NSUTF16BigEndianStringEncoding) ];
    NSString *text = nil;
    [NSString stringEncodingForData:data
                    encodingOptions:@{NSStringEncodingDetectionSuggestedEncodingsKey : unicode, NSStringEncodingDetectionUseOnlySuggestedEncodingsKey : @YES,
                                      NSStringEncodingDetectionAllowLossyKey : @NO}
                    convertedString:&text usedLossyConversion:NULL];
    NSUInteger n = text.length;
    if (!n) return nil;
    unichar *c = malloc(n * sizeof *c);
    [text getCharacters:c range:NSMakeRange(0, n)];
    struct reader r = {c, n, 0};
    id v = nil;
    if (skip(&r)) {
        if (r.i >= n) {
            v = @{};
        } else {
            NSUInteger start = r.i;
            v = value(&r, 0);
            BOOL whole = v && skip(&r) && r.i >= n;
            if (!whole) {
                BOOL named = [v isKindOfClass:[NSString class]];
                r.i = start;
                v = named ? pairs(&r, NO, 0) : nil;
            }
        }
    }
    free(c);
    return v;
}
