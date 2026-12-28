/* The XML 1.0 reader under NSXMLParser and NSXMLDocument: the declaration and
 * its encoding, comments, processing instructions, CDATA, DOCTYPE with
 * internal entity declarations, character and entity references, namespaces,
 * and the well-formedness errors under NSXMLParserErrorDomain with libxml2's
 * numbering (which NSXMLParser reports). External entities and DTD
 * validation are not supported. */
#import "NSXMLInternal.h"

static BOOL rfail(BNXMLReader *r, int code, NSString *msg) {
    if (!r->errcode) {
        r->errcode = code;
        r->errmsg = msg;
        r->errat = r->p;
    }
    return NO;
}
static NSString *str(const char *a, size_t n) {
    return [[NSString alloc] initWithBytes:a length:n encoding:NSUTF8StringEncoding] ?: @"";
}
static BOOL is_ws(char c) { return c == ' ' || c == '\t' || c == '\n' || c == '\r'; }
static void skip_ws(BNXMLReader *r) { while (r->p < r->end && is_ws(*r->p)) r->p++; }
static BOOL starts(BNXMLReader *r, const char *lit) {
    size_t n = strlen(lit);
    return (size_t)(r->end - r->p) >= n && memcmp(r->p, lit, n) == 0;
}
static BOOL name_start(unsigned char c) { return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_' || c == ':' || c >= 0x80; }
static BOOL name_char(unsigned char c) { return name_start(c) || (c >= '0' && c <= '9') || c == '-' || c == '.'; }
static NSString *read_name(BNXMLReader *r) {
    const char *a = r->p;
    if (r->p >= r->end || !name_start((unsigned char)*r->p)) return nil;
    while (r->p < r->end && name_char((unsigned char)*r->p)) r->p++;
    return str(a, (size_t)(r->p - a));
}
static void append_cp(NSMutableString *out, uint32_t cp) {
    if (cp < 0x10000) {
        unichar c = (unichar)cp;
        [out appendString:[NSString stringWithCharacters:&c length:1]];
    } else {
        cp -= 0x10000;
        unichar pair[2] = {(unichar)(0xd800 + (cp >> 10)), (unichar)(0xdc00 + (cp & 0x3ff))};
        [out appendString:[NSString stringWithCharacters:pair length:2]];
    }
}
/* &...; at r->p (after '&'); appends its text */
static BOOL read_reference(BNXMLReader *r, NSMutableString *out) {
    if (r->p < r->end && *r->p == '#') {
        r->p++;
        uint32_t v = 0;
        int digits = 0, hex = r->p < r->end && *r->p == 'x';
        if (hex) r->p++;
        while (r->p < r->end && *r->p != ';') {
            char c = *r->p;
            int d = c >= '0' && c <= '9' ? c - '0' : hex && c >= 'a' && c <= 'f' ? c - 'a' + 10 : hex && c >= 'A' && c <= 'F' ? c - 'A' + 10 : -1;
            if (d < 0) return rfail(r, hex ? 6 : 7, hex ? @"invalid hexadecimal character reference" : @"invalid decimal character reference");
            v = v * (hex ? 16 : 10) + (uint32_t)d;
            if (v > 0x10ffff) return rfail(r, 8, @"character reference out of range");
            digits++;
            r->p++;
        }
        if (r->p >= r->end) return rfail(r, 10, @"character reference at end of input");
        if (!digits || v == 0 || (v >= 0xd800 && v < 0xe000)) return rfail(r, 8, @"invalid character reference");
        r->p++;
        append_cp(out, v);
        return YES;
    }
    NSString *name = read_name(r);
    if (!name) return rfail(r, 68, @"entity name expected");
    if (r->p >= r->end || *r->p != ';') return rfail(r, 23, @"';' expected after entity reference");
    r->p++;
    static NSDictionary *predefined;
    if (!predefined) predefined = @{@"lt" : @"<", @"gt" : @">", @"amp" : @"&", @"apos" : @"'", @"quot" : @"\""};
    NSString *v = predefined[name] ?: r->entities[name];
    if (!v) return rfail(r, 26, [NSString stringWithFormat:@"Entity '%@' not defined", name]);
    [out appendString:v];
    return YES;
}
/* text up to (not including) stop chars, line ends normalized, references decoded */
static void append_bytes(NSMutableString *out, const char *a, const char *b) {
    /* \r\n and \r become \n */
    const char *seg = a;
    for (const char *q = a; q < b; q++) {
        if (*q == '\r') {
            [out appendString:str(seg, (size_t)(q - seg))];
            [out appendString:@"\n"];
            if (q + 1 < b && q[1] == '\n') q++;
            seg = q + 1;
        }
    }
    if (seg < b) [out appendString:str(seg, (size_t)(b - seg))];
}
static NSString *read_quoted(BNXMLReader *r, BOOL attribute) {
    if (r->p >= r->end || (*r->p != '"' && *r->p != '\'')) {
        rfail(r, attribute ? 39 : 43, attribute ? @"attribute value expected" : @"quoted literal expected");
        return nil;
    }
    char q = *r->p++;
    NSMutableString *out = [NSMutableString string];
    const char *seg = r->p;
    while (r->p < r->end && *r->p != q) {
        char c = *r->p;
        if (attribute && c == '<') { rfail(r, 38, @"'<' in attribute value"); return nil; }
        if (attribute && c == '&') {
            append_bytes(out, seg, r->p);
            r->p++;
            if (!read_reference(r, out)) return nil;
            seg = r->p;
            continue;
        }
        r->p++;
    }
    if (r->p >= r->end) { rfail(r, attribute ? 40 : 44, attribute ? @"attribute value not finished" : @"literal not finished"); return nil; }
    append_bytes(out, seg, r->p);
    r->p++;
    if (attribute) { /* attribute-value normalization: whitespace characters become spaces */
        for (NSUInteger i = 0; i < out.length; i++) {
            unichar c = [out characterAtIndex:i];
            if (c == '\t' || c == '\n') [out replaceCharactersInRange:NSMakeRange(i, 1) withString:@" "];
        }
    }
    return out;
}

static BOOL read_comment(BNXMLReader *r, BOOL report) {
    r->p += 4; /* <!-- */
    const char *a = r->p;
    while (r->p + 2 < r->end && !(r->p[0] == '-' && r->p[1] == '-' && r->p[2] == '>')) r->p++;
    if (r->p + 2 >= r->end) return rfail(r, 45, @"Comment not terminated");
    NSString *text = str(a, (size_t)(r->p - a));
    r->p += 3;
    if (report) [r->sink bn_comment:text];
    return YES;
}
static BOOL read_pi(BNXMLReader *r, BOOL report) {
    r->p += 2; /* <? */
    NSString *target = read_name(r);
    if (!target) return rfail(r, 46, @"processing instruction target expected");
    if ([target caseInsensitiveCompare:@"xml"] == NSOrderedSame) return rfail(r, 64, @"XML declaration allowed only at the start of the document");
    skip_ws(r);
    const char *a = r->p;
    while (r->p + 1 < r->end && !(r->p[0] == '?' && r->p[1] == '>')) r->p++;
    if (r->p + 1 >= r->end) return rfail(r, 47, @"processing instruction not terminated");
    NSString *data = str(a, (size_t)(r->p - a));
    r->p += 2;
    if (report) [r->sink bn_processingInstruction:target data:data];
    return YES;
}
static BOOL at_xmldecl(BNXMLReader *r) {
    return starts(r, "<?xml") && r->p + 5 < r->end && (is_ws(r->p[5]) || r->p[5] == '?');
}
static BOOL read_xmldecl(BNXMLReader *r) {
    r->p += 5; /* <?xml */
    for (;;) {
        skip_ws(r);
        if (starts(r, "?>")) { r->p += 2; return YES; }
        NSString *name = read_name(r);
        if (!name) return rfail(r, 57, @"malformed XML declaration");
        skip_ws(r);
        if (r->p >= r->end || *r->p != '=') return rfail(r, 75, @"'=' expected in XML declaration");
        r->p++;
        skip_ws(r);
        NSString *v = read_quoted(r, NO);
        if (!v) return NO;
        if ([name isEqual:@"version"]) r->version = v;
        else if ([name isEqual:@"encoding"]) r->encoding = v;
        else if ([name isEqual:@"standalone"]) r->standalone = [v isEqual:@"yes"];
    }
}
static BOOL read_doctype(BNXMLReader *r) {
    r->p += 9; /* <!DOCTYPE */
    skip_ws(r);
    NSString *name = read_name(r), *publicID = nil, *systemID = nil;
    if (!name) return rfail(r, 68, @"DOCTYPE name expected");
    skip_ws(r);
    if (starts(r, "SYSTEM")) {
        r->p += 6;
        skip_ws(r);
        if (!(systemID = read_quoted(r, NO))) return NO;
    } else if (starts(r, "PUBLIC")) {
        r->p += 6;
        skip_ws(r);
        if (!(publicID = read_quoted(r, NO))) return NO;
        skip_ws(r);
        if (r->p < r->end && (*r->p == '"' || *r->p == '\'') && !(systemID = read_quoted(r, NO))) return NO;
    }
    skip_ws(r);
    if (r->p < r->end && *r->p == '[') {
        r->p++;
        for (;;) {
            skip_ws(r);
            if (r->p >= r->end) return rfail(r, 61, @"DOCTYPE internal subset not finished");
            if (*r->p == ']') { r->p++; break; }
            if (starts(r, "<!--")) { if (!read_comment(r, NO)) return NO; continue; }
            if (starts(r, "<?")) { if (!read_pi(r, NO)) return NO; continue; }
            if (starts(r, "<!ENTITY")) {
                r->p += 8;
                skip_ws(r);
                BOOL parameter = r->p < r->end && *r->p == '%';
                if (parameter) { r->p++; skip_ws(r); }
                NSString *ename = read_name(r);
                if (!ename) return rfail(r, 68, @"entity name expected");
                skip_ws(r);
                if (r->p < r->end && (*r->p == '"' || *r->p == '\'')) {
                    /* the value's character references are expanded now */
                    NSString *raw = read_quoted(r, NO);
                    if (!raw) return NO;
                    if (!parameter && !r->entities[ename]) {
                        NSMutableString *v = [NSMutableString string];
                        NSData *bytes = [raw dataUsingEncoding:NSUTF8StringEncoding];
                        BNXMLReader sub = *r;
                        sub.s = sub.p = bytes.bytes;
                        sub.end = sub.p + bytes.length;
                        const char *seg = sub.p;
                        while (sub.p < sub.end) {
                            if (*sub.p == '&' && sub.p + 1 < sub.end && sub.p[1] == '#') {
                                append_bytes(v, seg, sub.p);
                                sub.p++;
                                if (!read_reference(&sub, v)) return rfail(r, sub.errcode, sub.errmsg);
                                seg = sub.p;
                            } else sub.p++;
                        }
                        append_bytes(v, seg, sub.p);
                        r->entities[ename] = v;
                    }
                }
                /* external entities (SYSTEM/PUBLIC) are skipped, as with external loading off */
            }
            /* any other declaration: skip to its '>' outside quotes */
            char q = 0;
            while (r->p < r->end) {
                char c = *r->p++;
                if (q) { if (c == q) q = 0; }
                else if (c == '"' || c == '\'') q = c;
                else if (c == '>') break;
            }
        }
        skip_ws(r);
    }
    if (r->p >= r->end || *r->p != '>') return rfail(r, 61, @"DOCTYPE not finished");
    r->p++;
    [r->sink bn_doctype:name publicID:publicID systemID:systemID];
    return YES;
}

static NSString *lookup_ns(BNXMLReader *r, NSString *prefix) {
    if ([prefix isEqual:@"xml"]) return BNXMLNamespace;
    for (NSInteger i = (NSInteger)r->nsStack.count - 1; i >= 0; i--) {
        NSString *u = r->nsStack[(NSUInteger)i][prefix];
        if (u) return u.length || prefix.length == 0 ? u : nil;
    }
    return nil;
}
void BNXMLSplitName(NSString *q, NSString **prefix, NSString **local) {
    NSRange c = [q rangeOfString:@":"];
    if (c.location == NSNotFound || c.location == 0 || c.location + 1 == q.length) {
        *prefix = nil;
        *local = q;
    } else {
        *prefix = [q substringToIndex:c.location];
        *local = [q substringFromIndex:c.location + 1];
    }
}

static BOOL read_element(BNXMLReader *r, int depth);
static BOOL read_content(BNXMLReader *r, NSString *qname, int depth) {
    NSMutableString *text = nil;
    const char *seg = r->p;
#define FLUSH_TEXT()                                                    \
    do {                                                                \
        if (seg < r->p) {                                               \
            if (!text) text = [NSMutableString string];                 \
            append_bytes(text, seg, r->p);                              \
        }                                                               \
        if (text.length) [r->sink bn_characters:text];                  \
        text = nil;                                                     \
        if ([r->sink bn_stopped]) return NO;                            \
    } while (0)
    for (;;) {
        if (r->p >= r->end) {
            return rfail(r, 5, [NSString stringWithFormat:@"Premature end of data in tag %@", qname]);
        }
        char c = *r->p;
        if (c == '&') {
            if (!text) text = [NSMutableString string];
            append_bytes(text, seg, r->p);
            r->p++;
            if (!read_reference(r, text)) return NO;
            seg = r->p;
            continue;
        }
        if (c != '<') {
            if (c == ']' && starts(r, "]]>")) return rfail(r, 62, @"Sequence ']]>' not allowed in content");
            r->p++;
            continue;
        }
        FLUSH_TEXT();
        if (starts(r, "</")) {
            r->p += 2;
            NSString *end = read_name(r);
            if (!end) return rfail(r, 74, @"end tag name expected");
            if (![end isEqual:qname])
                return rfail(r, 76, [NSString stringWithFormat:@"Opening and ending tag mismatch: %@ and %@", qname, end]);
            skip_ws(r);
            if (r->p >= r->end || *r->p != '>') return rfail(r, 73, @"'>' expected");
            r->p++;
            return YES;
        }
        if (starts(r, "<!--")) {
            if (!read_comment(r, YES)) return NO;
        } else if (starts(r, "<![CDATA[")) {
            r->p += 9;
            const char *a = r->p;
            while (r->p + 2 < r->end && !(r->p[0] == ']' && r->p[1] == ']' && r->p[2] == '>')) r->p++;
            if (r->p + 2 >= r->end) return rfail(r, 63, @"CDATA section not finished");
            NSMutableString *cd = [NSMutableString string];
            append_bytes(cd, a, r->p);
            r->p += 3;
            [r->sink bn_cdata:cd];
        } else if (starts(r, "<?")) {
            if (!read_pi(r, YES)) return NO;
        } else if (starts(r, "<!")) {
            return rfail(r, 68, @"markup declaration not allowed in content");
        } else {
            if (!read_element(r, depth + 1)) return NO;
        }
        if ([r->sink bn_stopped]) return NO;
        seg = r->p;
    }
#undef FLUSH_TEXT
}

static BOOL read_element(BNXMLReader *r, int depth) {
    if (depth > 4000) return rfail(r, 1, @"elements nested too deeply");
    r->p++; /* < */
    NSString *qname = read_name(r);
    if (!qname) return rfail(r, 68, @"StartTag: invalid element name");
    NSMutableArray<NSArray *> *raw = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    BOOL empty = NO;
    for (;;) {
        BOOL hadSpace = r->p < r->end && is_ws(*r->p);
        skip_ws(r);
        if (r->p >= r->end) return rfail(r, 5, [NSString stringWithFormat:@"Couldn't find end of Start Tag %@", qname]);
        if (*r->p == '>') { r->p++; break; }
        if (starts(r, "/>")) { r->p += 2; empty = YES; break; }
        if (!hadSpace) return rfail(r, 65, @"attributes construct error");
        NSString *an = read_name(r);
        if (!an) return rfail(r, 73, [NSString stringWithFormat:@"Couldn't find end of Start Tag %@", qname]);
        skip_ws(r);
        if (r->p >= r->end || *r->p != '=') return rfail(r, 41, [NSString stringWithFormat:@"Specification mandates value for attribute %@", an]);
        r->p++;
        skip_ws(r);
        NSString *v = read_quoted(r, YES);
        if (!v) return NO;
        if ([seen containsObject:an]) return rfail(r, 42, [NSString stringWithFormat:@"Attribute %@ redefined", an]);
        [seen addObject:an];
        [raw addObject:@[ an, v ]];
    }
    /* namespace declarations on this element */
    NSMutableDictionary *scope = [NSMutableDictionary dictionary];
    NSMutableArray<NSArray *> *decls = [NSMutableArray array];
    for (NSArray *a in raw) {
        NSString *n = a[0];
        if ([n isEqual:@"xmlns"]) { scope[@""] = a[1]; [decls addObject:@[ @"", a[1] ]]; }
        else if ([n hasPrefix:@"xmlns:"]) {
            NSString *p = [n substringFromIndex:6];
            scope[p] = a[1];
            [decls addObject:@[ p, a[1] ]];
        }
    }
    [r->nsStack addObject:scope];
    NSString *prefix, *local;
    BNXMLSplitName(qname, &prefix, &local);
    NSString *uri = lookup_ns(r, prefix ?: @"");
    NSMutableArray<NSArray *> *attrs = [NSMutableArray array];
    for (NSArray *a in raw) {
        NSString *an = a[0], *ap, *al;
        BOOL isDecl = [an isEqual:@"xmlns"] || [an hasPrefix:@"xmlns:"];
        if (isDecl && r->namespaces) continue; /* reported as mappings instead */
        BNXMLSplitName(an, &ap, &al);
        NSString *au = ap && !isDecl ? lookup_ns(r, ap) : nil;
        [attrs addObject:@[ an, al, ap ?: @"", au ?: @"", a[1] ]];
    }
    [r->sink bn_startElement:qname local:local prefix:prefix ?: @"" uri:uri ?: @"" attributes:attrs namespaces:decls];
    if ([r->sink bn_stopped]) return NO;
    if (!empty && !read_content(r, qname, depth)) return NO;
    [r->sink bn_endElement:qname local:local prefix:prefix ?: @"" uri:uri ?: @"" namespaces:decls];
    [r->nsStack removeLastObject];
    return ![r->sink bn_stopped];
}

/* A whole document. Returns NO (and fills r->err*) on an error. */
BOOL BNXMLReadDocument(BNXMLReader *r) {
    if (at_xmldecl(r) && !read_xmldecl(r)) return NO;
    [r->sink bn_startDocument];
    if ([r->sink bn_stopped]) return NO;
    skip_ws(r);
    if (r->p >= r->end) return rfail(r, 4, @"Document is empty");
    BOOL root = NO;
    for (;;) {
        skip_ws(r);
        if (r->p >= r->end) break;
        if (*r->p != '<') return rfail(r, root ? 5 : 4, root ? @"Extra content at the end of the document" : @"Start tag expected, '<' not found");
        if (at_xmldecl(r))
            return rfail(r, 64, @"XML declaration allowed only at the start of the document");
        if (starts(r, "<!--")) { if (!read_comment(r, YES)) return NO; }
        else if (starts(r, "<?")) { if (!read_pi(r, YES)) return NO; }
        else if (starts(r, "<!DOCTYPE")) {
            if (root) return rfail(r, 5, @"Extra content at the end of the document");
            if (!read_doctype(r)) return NO;
        } else if (starts(r, "<!")) return rfail(r, 3, @"markup declaration not allowed here");
        else {
            if (root) return rfail(r, 5, @"Extra content at the end of the document");
            if (!read_element(r, 0)) return NO;
            root = YES;
        }
        if ([r->sink bn_stopped]) return NO;
    }
    if (!root) return rfail(r, 5, @"Start tag expected, '<' not found");
    [r->sink bn_endDocument];
    return YES;
}

/* The document's bytes as UTF-8, by BOM or declared encoding; also the
 * encoding name found. */
NSData *BNXMLUTF8Bytes(NSData *data, NSString **found) {
    const unsigned char *b = data.bytes;
    NSUInteger n = data.length;
    NSStringEncoding enc = 0;
    if (n >= 3 && b[0] == 0xef && b[1] == 0xbb && b[2] == 0xbf) return [data subdataWithRange:NSMakeRange(3, n - 3)];
    if (n >= 2 && b[0] == 0xff && b[1] == 0xfe) enc = NSUTF16LittleEndianStringEncoding;
    else if (n >= 2 && b[0] == 0xfe && b[1] == 0xff) enc = NSUTF16BigEndianStringEncoding;
    else if (n >= 4 && b[0] == '<' && b[1] == 0 && b[2] == '?' && b[3] == 0) enc = NSUTF16LittleEndianStringEncoding;
    else if (n >= 4 && b[0] == 0 && b[1] == '<' && b[2] == 0 && b[3] == '?') enc = NSUTF16BigEndianStringEncoding;
    if (enc) {
        NSData *body = (b[0] == 0xff || b[0] == 0xfe) ? [data subdataWithRange:NSMakeRange(2, n - 2)] : data;
        NSString *s = [[NSString alloc] initWithData:body encoding:enc];
        if (found) *found = @"UTF-16";
        return [s dataUsingEncoding:NSUTF8StringEncoding];
    }
    /* a declared single-byte encoding */
    if (n >= 6 && memcmp(b, "<?xml", 5) == 0) {
        const unsigned char *e = memchr(b, '>', n < 200 ? n : 200);
        NSString *decl = e ? [[NSString alloc] initWithBytes:b length:(NSUInteger)(e - b) encoding:NSASCIIStringEncoding] : nil;
        NSRange r = [decl rangeOfString:@"encoding"];
        if (r.location != NSNotFound) {
            NSString *rest = [decl substringFromIndex:NSMaxRange(r)];
            NSCharacterSet *quotes = [NSCharacterSet characterSetWithCharactersInString:@"\"'"];
            NSArray *parts = [rest componentsSeparatedByCharactersInSet:quotes];
            NSString *name = parts.count > 1 ? [parts[1] lowercaseString] : nil;
            NSStringEncoding single = 0;
            if ([name isEqual:@"iso-8859-1"] || [name isEqual:@"latin1"] || [name isEqual:@"iso_8859-1"]) single = NSISOLatin1StringEncoding;
            else if ([name isEqual:@"windows-1252"] || [name isEqual:@"cp1252"]) single = NSISOLatin1StringEncoding;
            else if ([name isEqual:@"us-ascii"] || [name isEqual:@"ascii"]) single = NSASCIIStringEncoding;
            if (single && single != NSASCIIStringEncoding) {
                NSString *s = [[NSString alloc] initWithData:data encoding:single];
                return [s dataUsingEncoding:NSUTF8StringEncoding];
            }
        }
    }
    return data;
}

void BNXMLPosition(const char *s, const char *at, NSInteger *line, NSInteger *column) {
    NSInteger l = 1, c = 1;
    for (const char *q = s; q < at; q++) {
        if (*q == '\n') { l++; c = 1; }
        else if (((unsigned char)*q & 0xc0) != 0x80) c++;
    }
    *line = l;
    *column = c;
}
