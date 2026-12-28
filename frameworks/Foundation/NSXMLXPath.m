/* nodesForXPath:error: evaluates XPath 1.0 location paths: the child,
 * descendant(-or-self), self, parent, attribute, ancestor and sibling axes,
 * name, *, node(), text() and comment() tests, and predicates with
 * positions, comparisons, and/or/not, last(), position(), count(),
 * contains(), starts-with(), string(), name(), local-name() and
 * normalize-space(). */
#import "NSXMLInternal.h"
#include <math.h>

typedef struct {
    NSString *s;
    NSUInteger i;
    NSString *error;
    NSXMLNode *context; /* for namespace prefixes */
} XP;

typedef enum { V_NODES, V_STRING, V_NUMBER, V_BOOL } VKind;
@interface BNXPValue : NSObject {
  @public
    VKind kind;
    NSArray<NSXMLNode *> *nodes;
    NSString *string;
    double number;
    BOOL boolean;
}
@end
@implementation BNXPValue
@end
static BNXPValue *v_nodes(NSArray *n) { BNXPValue *v = [BNXPValue new]; v->kind = V_NODES; v->nodes = n; return v; }
static BNXPValue *v_string(NSString *s) { BNXPValue *v = [BNXPValue new]; v->kind = V_STRING; v->string = s ?: @""; return v; }
static BNXPValue *v_number(double d) { BNXPValue *v = [BNXPValue new]; v->kind = V_NUMBER; v->number = d; return v; }
static BNXPValue *v_bool(BOOL b) { BNXPValue *v = [BNXPValue new]; v->kind = V_BOOL; v->boolean = b; return v; }
static NSString *as_string(BNXPValue *v) {
    switch (v->kind) {
    case V_NODES: return v->nodes.count ? v->nodes[0].stringValue : @"";
    case V_STRING: return v->string;
    case V_NUMBER: return v->number == (long long)v->number ? [NSString stringWithFormat:@"%lld", (long long)v->number] : [NSString stringWithFormat:@"%g", v->number];
    case V_BOOL: return v->boolean ? @"true" : @"false";
    }
    return @"";
}
static double as_number(BNXPValue *v) {
    switch (v->kind) {
    case V_NUMBER: return v->number;
    case V_BOOL: return v->boolean;
    default: {
        NSString *s = [as_string(v) stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (!s.length) return NAN;
        char *end;
        double d = strtod(s.UTF8String, &end);
        return *end ? NAN : d;
    }
    }
}
static BOOL as_bool(BNXPValue *v) {
    switch (v->kind) {
    case V_NODES: return v->nodes.count > 0;
    case V_STRING: return v->string.length > 0;
    case V_NUMBER: return v->number != 0 && !isnan(v->number);
    case V_BOOL: return v->boolean;
    }
    return NO;
}

static void xp_ws(XP *x) {
    while (x->i < x->s.length && [[NSCharacterSet whitespaceAndNewlineCharacterSet] characterIsMember:[x->s characterAtIndex:x->i]]) x->i++;
}
static unichar xp_peek(XP *x) { xp_ws(x); return x->i < x->s.length ? [x->s characterAtIndex:x->i] : 0; }
static BOOL xp_eat(XP *x, NSString *tok) {
    xp_ws(x);
    if ([x->s length] - x->i >= tok.length && [[x->s substringWithRange:NSMakeRange(x->i, tok.length)] isEqual:tok]) {
        x->i += tok.length;
        return YES;
    }
    return NO;
}
static NSString *xp_name(XP *x) {
    xp_ws(x);
    NSUInteger a = x->i;
    while (x->i < x->s.length) {
        unichar c = [x->s characterAtIndex:x->i];
        BOOL ok = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_' || c >= 0x80 || (x->i > a && ((c >= '0' && c <= '9') || c == '-' || c == '.'));
        if (c == ':' && x->i > a && x->i + 1 < x->s.length && [x->s characterAtIndex:x->i + 1] != ':') ok = YES;
        if (!ok) break;
        x->i++;
    }
    return x->i > a ? [x->s substringWithRange:NSMakeRange(a, x->i - a)] : nil;
}

typedef enum { AX_CHILD, AX_DESC, AX_DESC_SELF, AX_SELF, AX_PARENT, AX_ATTR, AX_ANCESTOR, AX_ANCESTOR_SELF, AX_FOLLOWING_SIB, AX_PRECEDING_SIB } Axis;

static void collect_desc(NSXMLNode *n, NSMutableArray *out) {
    for (NSXMLNode *c in n->_children) {
        [out addObject:c];
        collect_desc(c, out);
    }
}
static NSArray *axis_nodes(NSXMLNode *n, Axis ax) {
    NSMutableArray *out = [NSMutableArray array];
    switch (ax) {
    case AX_CHILD: if (n->_children) [out addObjectsFromArray:n->_children]; break;
    case AX_DESC: collect_desc(n, out); break;
    case AX_DESC_SELF: [out addObject:n]; collect_desc(n, out); break;
    case AX_SELF: [out addObject:n]; break;
    case AX_PARENT: if (n->_parent) [out addObject:n->_parent]; break;
    case AX_ATTR: if (n->_kind == NSXMLElementKind) [out addObjectsFromArray:((NSXMLElement *)n)->_attributes]; break;
    case AX_ANCESTOR_SELF: [out addObject:n]; /* fall through */
    case AX_ANCESTOR: for (NSXMLNode *p = n->_parent; p; p = p->_parent) [out addObject:p]; break;
    case AX_FOLLOWING_SIB: for (NSXMLNode *s = n.nextSibling; s; s = s.nextSibling) [out addObject:s]; break;
    case AX_PRECEDING_SIB: for (NSXMLNode *s = n.previousSibling; s; s = s.previousSibling) [out addObject:s]; break;
    }
    return out;
}

static BNXPValue *xp_expr(XP *x, NSXMLNode *ctx, NSUInteger pos, NSUInteger size);

/* name test against a node on an axis (attributes on the attribute axis, elements elsewhere) */
static BOOL name_test(XP *x, NSXMLNode *n, NSString *test, Axis ax) {
    NSXMLNodeKind want = ax == AX_ATTR ? NSXMLAttributeKind : NSXMLElementKind;
    if (n->_kind != want) return NO;
    if ([test isEqual:@"*"]) return YES;
    NSString *prefix = [NSXMLNode prefixForName:test], *local = [NSXMLNode localNameForName:test];
    if ([local isEqual:@"*"] && prefix.length) {
        NSString *uri = [x->context isKindOfClass:[NSXMLElement class]] ? [(NSXMLElement *)x->context resolvePrefixForNamespace:prefix] : nil;
        return uri ? [n.URI isEqual:uri] : [n.prefix isEqual:prefix];
    }
    if (![n.localName isEqual:local]) return NO;
    if (prefix.length) {
        /* the prefix as declared where the query runs (or on the node itself) */
        NSXMLElement *scope = (NSXMLElement *)([x->context isKindOfClass:[NSXMLElement class]] ? x->context : x->context.rootDocument.rootElement);
        NSString *uri = [scope resolvePrefixForNamespace:prefix];
        if (!uri && n->_kind == NSXMLElementKind) uri = [(NSXMLElement *)n resolvePrefixForNamespace:prefix];
        if (!uri && n->_kind == NSXMLAttributeKind && n->_parent) uri = [(NSXMLElement *)n->_parent resolvePrefixForNamespace:prefix];
        return uri ? [n.URI isEqual:uri] : [n.prefix isEqual:prefix];
    }
    return n.prefix.length == 0 && !n.URI.length; /* an unprefixed test means no namespace */
}

/* moves to the ']' closing a predicate whose '[' was just read */
static BOOL skip_predicate(XP *x) {
    int depth = 0;
    unichar q = 0;
    while (x->i < x->s.length) {
        unichar c = [x->s characterAtIndex:x->i];
        if (q) { if (c == q) q = 0; }
        else if (c == '"' || c == '\'') q = c;
        else if (c == '[') depth++;
        else if (c == ']') { if (!depth) return YES; depth--; }
        x->i++;
    }
    x->error = @"']' expected";
    return NO;
}

/* one step from each context node; returns nil on a syntax error */
static NSArray *xp_step(XP *x, NSArray *contexts, Axis defaultAxis) {
    Axis ax = defaultAxis;
    NSString *test = nil;
    int kindTest = 0; /* 1 node(), 2 text(), 3 comment(), 4 processing-instruction() */
    if (xp_eat(x, @"..")) { ax = AX_PARENT; kindTest = 1; }
    else if (xp_peek(x) == '.' && !(x->i + 1 < x->s.length && [x->s characterAtIndex:x->i + 1] == '.')) { x->i++; ax = defaultAxis == AX_DESC ? AX_DESC_SELF : AX_SELF; kindTest = 1; }
    else {
        if (xp_eat(x, @"@")) ax = AX_ATTR;
        else {
            NSUInteger save = x->i;
            NSString *axisName = xp_name(x);
            if (axisName && xp_eat(x, @"::")) {
                NSDictionary *axes = @{@"child" : @(AX_CHILD), @"descendant" : @(AX_DESC), @"descendant-or-self" : @(AX_DESC_SELF),
                                       @"self" : @(AX_SELF), @"parent" : @(AX_PARENT), @"attribute" : @(AX_ATTR),
                                       @"ancestor" : @(AX_ANCESTOR), @"ancestor-or-self" : @(AX_ANCESTOR_SELF),
                                       @"following-sibling" : @(AX_FOLLOWING_SIB), @"preceding-sibling" : @(AX_PRECEDING_SIB)};
                NSNumber *a = axes[axisName];
                if (!a) { x->error = [@"unsupported axis " stringByAppendingString:axisName]; return nil; }
                ax = (Axis)a.intValue;
                if (defaultAxis == AX_DESC && ax == AX_CHILD) ax = AX_DESC;
            } else {
                x->i = save;
            }
        }
        if (xp_eat(x, @"*")) test = @"*";
        else {
            test = xp_name(x);
            if (!test) { x->error = @"name expected"; return nil; }
            if (xp_eat(x, @"(")) {
                if (!xp_eat(x, @")")) { x->error = @"')' expected"; return nil; }
                if ([test isEqual:@"node"]) kindTest = 1;
                else if ([test isEqual:@"text"]) kindTest = 2;
                else if ([test isEqual:@"comment"]) kindTest = 3;
                else if ([test isEqual:@"processing-instruction"]) kindTest = 4;
                else { x->error = [@"unsupported node test " stringByAppendingString:test]; return nil; }
                test = nil;
            } else if (xp_eat(x, @":*")) {
                test = [test stringByAppendingString:@":*"];
            }
        }
    }
    NSMutableArray *result = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set]; /* nodes compare by identity */
    NSUInteger predStart = x->i;
    if (!contexts.count) { /* nothing to filter: just move past the predicates */
        while (xp_eat(x, @"[")) {
            if (!skip_predicate(x) || !xp_eat(x, @"]")) { if (!x->error) x->error = @"']' expected"; return nil; }
        }
        return result;
    }
    for (NSXMLNode *c in contexts) {
        NSMutableArray *matched = [NSMutableArray array];
        for (NSXMLNode *n in axis_nodes(c, ax)) {
            BOOL ok;
            switch (kindTest) {
            case 1: ok = YES; break;
            case 2: ok = n->_kind == NSXMLTextKind; break;
            case 3: ok = n->_kind == NSXMLCommentKind; break;
            case 4: ok = n->_kind == NSXMLProcessingInstructionKind; break;
            default: ok = name_test(x, n, test, ax);
            }
            if (ok) [matched addObject:n];
        }
        /* predicates, each over the previous one's result */
        x->i = predStart;
        while (xp_eat(x, @"[")) {
            NSUInteger exprStart = x->i;
            NSMutableArray *kept = [NSMutableArray array];
            NSUInteger size = matched.count;
            if (!size && !skip_predicate(x)) return nil;
            for (NSUInteger k = 0; k < size; k++) {
                x->i = exprStart;
                BNXPValue *v = xp_expr(x, matched[k], k + 1, size);
                if (!v) return nil;
                BOOL keep = v->kind == V_NUMBER ? (v->number == (double)(k + 1)) : as_bool(v);
                if (keep) [kept addObject:matched[k]];
            }
            if (x->error) return nil;
            if (!xp_eat(x, @"]")) { x->error = @"']' expected"; return nil; }
            matched = kept;
        }
        for (NSXMLNode *n in matched)
            if (![seen containsObject:n]) {
                [seen addObject:n];
                [result addObject:n];
            }
    }
    return result;
}

/* a location path from the context; absolute when it starts with '/' */
static NSArray *xp_path(XP *x, NSXMLNode *ctx) {
    NSArray *nodes;
    Axis next = AX_CHILD;
    xp_ws(x);
    if (xp_eat(x, @"//")) {
        NSXMLNode *root = ctx;
        while (root->_parent) root = root->_parent;
        nodes = @[ root ];
        next = AX_DESC;
    } else if (xp_eat(x, @"/")) {
        NSXMLNode *root = ctx;
        while (root->_parent) root = root->_parent;
        nodes = @[ root ];
        unichar c = xp_peek(x);
        if (!c || c == '|' || c == ')' || c == ']') return nodes; /* just "/" */
    } else {
        nodes = @[ ctx ];
    }
    for (;;) {
        nodes = xp_step(x, nodes, next);
        if (!nodes) return nil;
        if (xp_eat(x, @"//")) next = AX_DESC;
        else if (xp_eat(x, @"/")) next = AX_CHILD;
        else break;
    }
    return nodes;
}

static BOOL compare(BNXPValue *a, BNXPValue *b, NSString *op) {
    /* node-sets compare by any member's string value */
    if (a->kind == V_NODES || b->kind == V_NODES) {
        BNXPValue *ns = a->kind == V_NODES ? a : b, *other = a->kind == V_NODES ? b : a;
        BOOL flip = a->kind != V_NODES;
        for (NSXMLNode *n in ns->nodes) {
            BNXPValue *s = v_string(n.stringValue);
            if (other->kind == V_NODES) {
                for (NSXMLNode *m in other->nodes)
                    if (compare(s, v_string(m.stringValue), op)) return YES;
                continue;
            }
            if (other->kind == V_NUMBER) s = v_number(as_number(s));
            if (flip ? compare(other, s, op) : compare(s, other, op)) return YES;
        }
        return NO;
    }
    if ([op isEqual:@"="] || [op isEqual:@"!="]) {
        BOOL eq;
        if (a->kind == V_BOOL || b->kind == V_BOOL) eq = as_bool(a) == as_bool(b);
        else if (a->kind == V_NUMBER || b->kind == V_NUMBER) eq = as_number(a) == as_number(b);
        else eq = [as_string(a) isEqual:as_string(b)];
        return [op isEqual:@"="] ? eq : !eq;
    }
    double l = as_number(a), r = as_number(b);
    if ([op isEqual:@"<"]) return l < r;
    if ([op isEqual:@"<="]) return l <= r;
    if ([op isEqual:@">"]) return l > r;
    return l >= r;
}

static BNXPValue *xp_primary(XP *x, NSXMLNode *ctx, NSUInteger pos, NSUInteger size) {
    unichar c = xp_peek(x);
    if (c == '(') {
        x->i++;
        BNXPValue *v = xp_expr(x, ctx, pos, size);
        if (!v || !xp_eat(x, @")")) { if (!x->error) x->error = @"')' expected"; return nil; }
        return v;
    }
    if (c == '"' || c == '\'') {
        NSUInteger a = ++x->i;
        while (x->i < x->s.length && [x->s characterAtIndex:x->i] != c) x->i++;
        if (x->i >= x->s.length) { x->error = @"unterminated string"; return nil; }
        NSString *lit = [x->s substringWithRange:NSMakeRange(a, x->i - a)];
        x->i++;
        return v_string(lit);
    }
    if ((c >= '0' && c <= '9') || (c == '.' && x->i + 1 < x->s.length && [x->s characterAtIndex:x->i + 1] >= '0' && [x->s characterAtIndex:x->i + 1] <= '9')) {
        NSUInteger a = x->i;
        while (x->i < x->s.length && (([x->s characterAtIndex:x->i] >= '0' && [x->s characterAtIndex:x->i] <= '9') || [x->s characterAtIndex:x->i] == '.')) x->i++;
        return v_number([[x->s substringWithRange:NSMakeRange(a, x->i - a)] doubleValue]);
    }
    if (c == '-') {
        x->i++;
        BNXPValue *v = xp_primary(x, ctx, pos, size);
        return v ? v_number(-as_number(v)) : nil;
    }
    /* a function call? */
    NSUInteger save = x->i;
    NSString *name = xp_name(x);
    if (name && xp_peek(x) == '(' && ![name isEqual:@"node"] && ![name isEqual:@"text"] && ![name isEqual:@"comment"] &&
        ![name isEqual:@"processing-instruction"]) {
        x->i++;
        NSMutableArray<BNXPValue *> *args = [NSMutableArray array];
        if (!xp_eat(x, @")")) {
            for (;;) {
                BNXPValue *a = xp_expr(x, ctx, pos, size);
                if (!a) return nil;
                [args addObject:a];
                if (xp_eat(x, @")")) break;
                if (!xp_eat(x, @",")) { x->error = @"',' expected"; return nil; }
            }
        }
        NSUInteger n = args.count;
        if ([name isEqual:@"last"]) return v_number(size);
        if ([name isEqual:@"position"]) return v_number(pos);
        if ([name isEqual:@"true"]) return v_bool(YES);
        if ([name isEqual:@"false"]) return v_bool(NO);
        if ([name isEqual:@"not"] && n == 1) return v_bool(!as_bool(args[0]));
        if ([name isEqual:@"boolean"] && n == 1) return v_bool(as_bool(args[0]));
        if ([name isEqual:@"number"]) return v_number(n ? as_number(args[0]) : as_number(v_string(ctx.stringValue)));
        if ([name isEqual:@"string"]) return v_string(n ? as_string(args[0]) : ctx.stringValue);
        if ([name isEqual:@"count"] && n == 1) return v_number(args[0]->kind == V_NODES ? args[0]->nodes.count : 0);
        if ([name isEqual:@"contains"] && n == 2) {
            NSString *h = as_string(args[0]), *nd = as_string(args[1]);
            return v_bool(!nd.length || [h rangeOfString:nd].location != NSNotFound);
        }
        if ([name isEqual:@"starts-with"] && n == 2) return v_bool([as_string(args[0]) hasPrefix:as_string(args[1])]);
        if ([name isEqual:@"concat"]) {
            NSMutableString *s = [NSMutableString string];
            for (BNXPValue *a in args) [s appendString:as_string(a)];
            return v_string(s);
        }
        if ([name isEqual:@"string-length"]) return v_number((n ? as_string(args[0]) : ctx.stringValue).length);
        if ([name isEqual:@"normalize-space"]) {
            NSString *s = n ? as_string(args[0]) : ctx.stringValue;
            NSMutableArray *words = [NSMutableArray array];
            for (NSString *w in [s componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]])
                if (w.length) [words addObject:w];
            return v_string([words componentsJoinedByString:@" "]);
        }
        if ([name isEqual:@"name"] || [name isEqual:@"local-name"] || [name isEqual:@"namespace-uri"]) {
            NSXMLNode *t = n ? (args[0]->kind == V_NODES && args[0]->nodes.count ? args[0]->nodes[0] : nil) : ctx;
            if ([name isEqual:@"name"]) return v_string(t.name);
            if ([name isEqual:@"local-name"]) return v_string(t.localName);
            return v_string(t.URI);
        }
        x->error = [NSString stringWithFormat:@"unsupported function %@()", name];
        return nil;
    }
    x->i = save;
    NSArray *nodes = xp_path(x, ctx);
    return nodes ? v_nodes(nodes) : nil;
}

static BNXPValue *xp_union(XP *x, NSXMLNode *ctx, NSUInteger pos, NSUInteger size) {
    BNXPValue *v = xp_primary(x, ctx, pos, size);
    while (v && xp_peek(x) == '|') {
        x->i++;
        BNXPValue *w = xp_primary(x, ctx, pos, size);
        if (!w) return nil;
        if (v->kind != V_NODES || w->kind != V_NODES) { x->error = @"'|' needs node-sets"; return nil; }
        NSMutableArray *all = [v->nodes mutableCopy];
        for (NSXMLNode *n in w->nodes)
            if ([all indexOfObjectIdenticalTo:n] == NSNotFound) [all addObject:n];
        v = v_nodes(all);
    }
    return v;
}
static BNXPValue *xp_arith(XP *x, NSXMLNode *ctx, NSUInteger pos, NSUInteger size) {
    BNXPValue *v = xp_union(x, ctx, pos, size);
    for (;;) {
        if (!v) return nil;
        unichar c = xp_peek(x);
        if (c == '+' || (c == '-' && x->i + 1 < x->s.length)) {
            x->i++;
            BNXPValue *w = xp_union(x, ctx, pos, size);
            if (!w) return nil;
            v = v_number(c == '+' ? as_number(v) + as_number(w) : as_number(v) - as_number(w));
        } else if (xp_eat(x, @"div ") || xp_eat(x, @"mod ")) {
            BOOL div = [[x->s substringWithRange:NSMakeRange(x->i - 4, 3)] isEqual:@"div"];
            BNXPValue *w = xp_union(x, ctx, pos, size);
            if (!w) return nil;
            v = v_number(div ? as_number(v) / as_number(w) : fmod(as_number(v), as_number(w)));
        } else return v;
    }
}
static BNXPValue *xp_cmp(XP *x, NSXMLNode *ctx, NSUInteger pos, NSUInteger size) {
    BNXPValue *a = xp_arith(x, ctx, pos, size);
    if (!a) return nil;
    for (NSString *op in @[ @"!=", @"<=", @">=", @"=", @"<", @">" ]) {
        if (xp_eat(x, op)) {
            BNXPValue *b = xp_arith(x, ctx, pos, size);
            return b ? v_bool(compare(a, b, op)) : nil;
        }
    }
    return a;
}
static BNXPValue *xp_and(XP *x, NSXMLNode *ctx, NSUInteger pos, NSUInteger size) {
    BNXPValue *v = xp_cmp(x, ctx, pos, size);
    while (v && xp_eat(x, @"and ")) {
        BNXPValue *w = xp_cmp(x, ctx, pos, size);
        if (!w) return nil;
        v = v_bool(as_bool(v) && as_bool(w));
    }
    return v;
}
static BNXPValue *xp_expr(XP *x, NSXMLNode *ctx, NSUInteger pos, NSUInteger size) {
    BNXPValue *v = xp_and(x, ctx, pos, size);
    while (v && xp_eat(x, @"or ")) {
        BNXPValue *w = xp_and(x, ctx, pos, size);
        if (!w) return nil;
        v = v_bool(as_bool(v) || as_bool(w));
    }
    return v;
}

NSArray *BNXMLNodesForXPath(NSXMLNode *context, NSString *xpath, NSString **why) {
    XP x = {xpath ?: @"", 0, nil, context};
    BNXPValue *v = xp_expr(&x, context, 1, 1);
    xp_ws(&x);
    if (!x.error && x.i < x.s.length) x.error = [NSString stringWithFormat:@"unexpected '%@'", [x.s substringFromIndex:x.i]];
    if (!v || x.error) {
        if (why) *why = x.error ?: @"invalid XPath";
        return nil;
    }
    if (v->kind != V_NODES) {
        if (why) *why = @"the expression is not a node-set";
        return nil;
    }
    /* document order */
    if (v->nodes.count > 1) {
        NSMutableArray *order = [NSMutableArray array];
        NSXMLNode *root = context;
        while (root->_parent) root = root->_parent;
        [order addObject:root];
        __block void (^walk)(NSXMLNode *) = nil;
        void (^w)(NSXMLNode *) = ^(NSXMLNode *n) {
            if (n->_kind == NSXMLElementKind) {
                [order addObjectsFromArray:((NSXMLElement *)n)->_namespaces];
                [order addObjectsFromArray:((NSXMLElement *)n)->_attributes];
            }
            for (NSXMLNode *c in n->_children) {
                [order addObject:c];
                walk(c);
            }
        };
        walk = w;
        walk(root);
        walk = nil;
        return [v->nodes sortedArrayUsingComparator:^NSComparisonResult(NSXMLNode *a, NSXMLNode *b) {
            NSUInteger i = [order indexOfObjectIdenticalTo:a], j = [order indexOfObjectIdenticalTo:b];
            return i < j ? NSOrderedAscending : i > j ? NSOrderedDescending : NSOrderedSame;
        }];
    }
    return v->nodes;
}
