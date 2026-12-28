/* The node tree: NSXMLNode, NSXMLElement and NSXMLDTD. */
#import "NSXMLInternal.h"

static NSString *escape_text(NSString *s, BOOL attribute) {
    if (!s.length) return @"";
    NSMutableString *out = [NSMutableString stringWithCapacity:s.length];
    NSUInteger n = s.length;
    for (NSUInteger i = 0; i < n; i++) {
        unichar c = [s characterAtIndex:i];
        switch (c) {
        case '&': [out appendString:@"&amp;"]; break;
        case '<': [out appendString:@"&lt;"]; break;
        case '>': [out appendString:@"&gt;"]; break;
        case '"': [out appendString:attribute ? @"&quot;" : @"\""]; break;
        case '\r': [out appendString:@"&#xD;"]; break;
        case '\n': [out appendString:attribute ? @"&#xA;" : @"\n"]; break;
        case '\t': [out appendString:attribute ? @"&#x9;" : @"\t"]; break;
        default: [out appendString:[NSString stringWithCharacters:&c length:1]];
        }
    }
    return out;
}

@implementation NSXMLNode
- (instancetype)init { return [self initWithKind:NSXMLInvalidKind options:0]; }
- (instancetype)initWithKind:(NSXMLNodeKind)kind { return [self initWithKind:kind options:0]; }
- (instancetype)initWithKind:(NSXMLNodeKind)kind options:(NSXMLNodeOptions)options {
    if ((self = [super init])) {
        _kind = kind;
        _options = options;
        if (kind == NSXMLElementKind && ![self isKindOfClass:[NSXMLElement class]]) return [[NSXMLElement alloc] initWithKind:kind options:options];
        if (kind == NSXMLDocumentKind && ![self isKindOfClass:[NSXMLDocument class]]) return [[NSXMLDocument alloc] initWithKind:kind options:options];
        if (kind == NSXMLElementKind || kind == NSXMLDocumentKind) _children = [NSMutableArray array];
    }
    return self;
}
+ (id)document { return [[NSXMLDocument alloc] initWithKind:NSXMLDocumentKind options:0]; }
+ (id)documentWithRootElement:(NSXMLElement *)element { return [[NSXMLDocument alloc] initWithRootElement:element]; }
+ (id)elementWithName:(NSString *)name { return [[NSXMLElement alloc] initWithName:name]; }
+ (id)elementWithName:(NSString *)name URI:(NSString *)URI { return [[NSXMLElement alloc] initWithName:name URI:URI]; }
+ (id)elementWithName:(NSString *)name stringValue:(NSString *)string { return [[NSXMLElement alloc] initWithName:name stringValue:string]; }
+ (id)elementWithName:(NSString *)name children:(NSArray<NSXMLNode *> *)children attributes:(NSArray<NSXMLNode *> *)attributes {
    NSXMLElement *e = [[NSXMLElement alloc] initWithName:name];
    e.children = children;
    e.attributes = attributes;
    return e;
}
+ (id)attributeWithName:(NSString *)name stringValue:(NSString *)stringValue {
    NSXMLNode *n = [[NSXMLNode alloc] initWithKind:NSXMLAttributeKind];
    n->_name = [name copy];
    n->_value = [stringValue copy] ?: @"";
    return n;
}
+ (id)attributeWithName:(NSString *)name URI:(NSString *)URI stringValue:(NSString *)stringValue {
    NSXMLNode *n = [self attributeWithName:name stringValue:stringValue];
    n->_uri = [URI copy];
    return n;
}
+ (id)namespaceWithName:(NSString *)name stringValue:(NSString *)stringValue {
    NSXMLNode *n = [[NSXMLNode alloc] initWithKind:NSXMLNamespaceKind];
    n->_name = [name copy] ?: @"";
    n->_value = [stringValue copy] ?: @"";
    return n;
}
+ (id)processingInstructionWithName:(NSString *)name stringValue:(NSString *)stringValue {
    NSXMLNode *n = [[NSXMLNode alloc] initWithKind:NSXMLProcessingInstructionKind];
    n->_name = [name copy];
    n->_value = [stringValue copy] ?: @"";
    return n;
}
+ (id)commentWithStringValue:(NSString *)stringValue {
    NSXMLNode *n = [[NSXMLNode alloc] initWithKind:NSXMLCommentKind];
    n->_value = [stringValue copy] ?: @"";
    return n;
}
+ (id)textWithStringValue:(NSString *)stringValue {
    NSXMLNode *n = [[NSXMLNode alloc] initWithKind:NSXMLTextKind];
    n->_value = [stringValue copy] ?: @"";
    return n;
}
+ (NSString *)localNameForName:(NSString *)name {
    NSString *p, *l;
    BNXMLSplitName(name, &p, &l);
    return l;
}
+ (NSString *)prefixForName:(NSString *)name {
    NSString *p, *l;
    BNXMLSplitName(name, &p, &l);
    return p ?: @"";
}
+ (NSXMLNode *)predefinedNamespaceForPrefix:(NSString *)name {
    if ([name isEqual:@"xml"]) return [self namespaceWithName:@"xml" stringValue:BNXMLNamespace];
    if ([name isEqual:@"xs"]) return [self namespaceWithName:@"xs" stringValue:@"http://www.w3.org/2001/XMLSchema"];
    if ([name isEqual:@"xsi"]) return [self namespaceWithName:@"xsi" stringValue:@"http://www.w3.org/2001/XMLSchema-instance"];
    return nil;
}

- (NSXMLNodeKind)kind { return _kind; }
- (NSString *)name { return _kind == NSXMLTextKind || _kind == NSXMLCommentKind || _kind == NSXMLDocumentKind ? nil : _name; }
- (void)setName:(NSString *)name { _name = [name copy]; }
- (NSString *)localName { return _name ? [NSXMLNode localNameForName:_name] : nil; }
- (NSString *)prefix { return _name ? [NSXMLNode prefixForName:_name] : nil; }
- (NSString *)URI {
    if (_uri) return _uri;
    if (_kind == NSXMLElementKind || (_kind == NSXMLAttributeKind && self.prefix.length)) {
        /* resolve the prefix in scope */
        NSString *prefix = self.prefix ?: @"";
        NSXMLNode *e = _kind == NSXMLElementKind ? self : _parent;
        if ([prefix isEqual:@"xml"]) return BNXMLNamespace;
        for (; e; e = e->_parent)
            if (e->_kind == NSXMLElementKind)
                for (NSXMLNode *ns in ((NSXMLElement *)e)->_namespaces)
                    if ([ns->_name isEqual:prefix]) return ns->_value.length ? ns->_value : nil;
    }
    return nil;
}
- (void)setURI:(NSString *)URI { _uri = [URI copy]; }
- (NSUInteger)index {
    if (!_parent) return 0;
    NSUInteger i = [_parent->_children indexOfObjectIdenticalTo:self];
    return i == NSNotFound ? 0 : i;
}
- (NSUInteger)level {
    NSUInteger l = 0;
    for (NSXMLNode *p = _parent; p; p = p->_parent) l++;
    return l;
}
- (NSXMLDocument *)rootDocument {
    NSXMLNode *n = self;
    while (n->_parent) n = n->_parent;
    return n->_kind == NSXMLDocumentKind ? (NSXMLDocument *)n : nil;
}
- (NSXMLNode *)parent { return _parent; }
- (NSUInteger)childCount { return _children.count; }
- (NSArray<NSXMLNode *> *)children { return _children ? [_children copy] : nil; }
- (NSXMLNode *)childAtIndex:(NSUInteger)index { return index < _children.count ? _children[index] : nil; }
- (NSXMLNode *)previousSibling {
    if (!_parent || _kind == NSXMLAttributeKind || _kind == NSXMLNamespaceKind) return nil;
    NSUInteger i = [_parent->_children indexOfObjectIdenticalTo:self];
    return i != NSNotFound && i > 0 ? _parent->_children[i - 1] : nil;
}
- (NSXMLNode *)nextSibling {
    if (!_parent || _kind == NSXMLAttributeKind || _kind == NSXMLNamespaceKind) return nil;
    NSUInteger i = [_parent->_children indexOfObjectIdenticalTo:self];
    return i != NSNotFound && i + 1 < _parent->_children.count ? _parent->_children[i + 1] : nil;
}
- (NSXMLNode *)nextNode {
    if (_children.count) return _children[0];
    for (NSXMLNode *n = self; n; n = n->_parent) {
        NSXMLNode *s = n.nextSibling;
        if (s) return s;
    }
    return nil;
}
- (NSXMLNode *)previousNode {
    NSXMLNode *s = self.previousSibling;
    if (!s) return _parent;
    while (s->_children.count) s = s->_children.lastObject;
    return s;
}
- (void)detach {
    NSXMLNode *p = _parent;
    if (!p) return;
    if (_kind == NSXMLAttributeKind) [((NSXMLElement *)p)->_attributes removeObjectIdenticalTo:self];
    else if (_kind == NSXMLNamespaceKind) [((NSXMLElement *)p)->_namespaces removeObjectIdenticalTo:self];
    else [p->_children removeObjectIdenticalTo:self];
    _parent = nil;
}

- (NSString *)stringValue {
    switch (_kind) {
    case NSXMLElementKind: case NSXMLDocumentKind: {
        NSMutableString *s = [NSMutableString string];
        for (NSXMLNode *c in _children)
            if (c->_kind == NSXMLTextKind || c->_kind == NSXMLElementKind) [s appendString:c.stringValue];
        return s;
    }
    default: return _value ?: @"";
    }
}
- (void)setStringValue:(NSString *)string {
    if (_kind == NSXMLElementKind || _kind == NSXMLDocumentKind) {
        for (NSXMLNode *c in _children) c->_parent = nil;
        [_children removeAllObjects];
        if (string.length) {
            NSXMLNode *t = [NSXMLNode textWithStringValue:string];
            t->_parent = self;
            [_children addObject:t];
        }
    } else {
        _value = [string copy] ?: @"";
    }
}
- (void)setStringValue:(NSString *)string resolvingEntities:(BOOL)resolve { [self setStringValue:string]; }
- (id)objectValue { return _objectValue ?: self.stringValue; }
- (void)setObjectValue:(id)value {
    _objectValue = value;
    self.stringValue = [value description];
}

- (NSString *)XMLString { return [self XMLStringWithOptions:NSXMLNodeOptionsNone]; }
- (NSString *)_bn_xml:(NSUInteger)options indent:(NSUInteger)depth {
    BOOL pretty = (options & NSXMLNodePrettyPrint) != 0;
    switch (_kind) {
    case NSXMLTextKind:
        if (_options & NSXMLNodeIsCDATA) return [NSString stringWithFormat:@"<![CDATA[%@]]>", _value ?: @""];
        return (options & NSXMLNodeNeverEscapeContents) ? (_value ?: @"") : escape_text(_value, NO);
    case NSXMLCommentKind: return [NSString stringWithFormat:@"<!--%@-->", _value ?: @""];
    case NSXMLProcessingInstructionKind:
        return _value.length ? [NSString stringWithFormat:@"<?%@ %@?>", _name, _value] : [NSString stringWithFormat:@"<?%@?>", _name];
    case NSXMLAttributeKind: {
        BOOL single = (options & NSXMLNodeUseSingleQuotes) != 0;
        NSString *v = escape_text(_value, YES);
        return single ? [NSString stringWithFormat:@"%@='%@'", _name, [v stringByReplacingOccurrencesOfString:@"'" withString:@"&apos;"]]
                      : [NSString stringWithFormat:@"%@=\"%@\"", _name, v];
    }
    case NSXMLNamespaceKind: {
        NSString *n = _name.length ? [@"xmlns:" stringByAppendingString:_name] : @"xmlns";
        return [NSString stringWithFormat:@"%@=\"%@\"", n, escape_text(_value, YES)];
    }
    case NSXMLElementKind: {
        NSXMLElement *e = (NSXMLElement *)self;
        NSMutableString *s = [NSMutableString stringWithFormat:@"<%@", _name];
        for (NSXMLNode *ns in e->_namespaces) [s appendFormat:@" %@", [ns _bn_xml:options indent:0]];
        for (NSXMLNode *a in e->_attributes) [s appendFormat:@" %@", [a _bn_xml:options indent:0]];
        if (!_children.count) {
            BOOL compact = (options & NSXMLNodeCompactEmptyElement) || ((_options & NSXMLNodeCompactEmptyElement) && !(options & NSXMLNodeExpandEmptyElement));
            if (compact) [s appendString:@"/>"];
            else [s appendFormat:@"></%@>", _name];
            return s;
        }
        [s appendString:@">"];
        BOOL elementsOnly = pretty;
        for (NSXMLNode *c in _children)
            if (c->_kind == NSXMLTextKind) elementsOnly = NO;
        for (NSXMLNode *c in _children) {
            if (elementsOnly) [s appendFormat:@"\n%@", [@"" stringByPaddingToLength:(depth + 1) * 4 withString:@" " startingAtIndex:0]];
            [s appendString:[c _bn_xml:options indent:depth + 1]];
        }
        if (elementsOnly) [s appendFormat:@"\n%@", [@"" stringByPaddingToLength:depth * 4 withString:@" " startingAtIndex:0]];
        [s appendFormat:@"</%@>", _name];
        return s;
    }
    case NSXMLDocumentKind: {
        NSXMLDocument *d = (NSXMLDocument *)self;
        NSMutableString *s = [NSMutableString string];
        [s appendFormat:@"<?xml version=\"%@\"", d->_version ?: @"1.0"];
        if (d->_encoding) [s appendFormat:@" encoding=\"%@\"", d->_encoding];
        if (d->_standalone) [s appendString:@" standalone=\"yes\""];
        [s appendString:@"?>"];
        for (NSXMLNode *c in _children) {
            [s appendString:@"\n"];
            [s appendString:[c _bn_xml:options indent:0]];
        }
        return s;
    }
    default: return @"";
    }
}
- (NSString *)XMLStringWithOptions:(NSXMLNodeOptions)options { return [self _bn_xml:options indent:0]; }
- (NSString *)canonicalXMLStringPreservingComments:(BOOL)comments { return [self XMLStringWithOptions:NSXMLNodeCompactEmptyElement]; }
- (NSString *)description { return self.XMLString; }

- (NSString *)XPath {
    if (_kind == NSXMLDocumentKind) return @"/";
    if (!_parent) return nil;
    NSString *step;
    switch (_kind) {
    case NSXMLAttributeKind: step = [@"@" stringByAppendingString:_name]; break;
    case NSXMLTextKind: case NSXMLCommentKind: case NSXMLElementKind: case NSXMLProcessingInstructionKind: {
        NSString *test = _kind == NSXMLTextKind ? @"text()" : _kind == NSXMLCommentKind ? @"comment()" :
                         _kind == NSXMLProcessingInstructionKind ? @"processing-instruction()" : _name;
        NSUInteger pos = 0, count = 0;
        for (NSXMLNode *c in _parent->_children) {
            BOOL same = c->_kind == _kind && (_kind != NSXMLElementKind || [c->_name isEqual:_name]);
            if (same) {
                count++;
                if (c == self) pos = count;
            }
        }
        step = [NSString stringWithFormat:@"%@[%lu]", test, (unsigned long)pos];
        break;
    }
    default: return nil;
    }
    NSString *up = _parent.XPath;
    if ([up isEqual:@"/"]) return [@"/" stringByAppendingString:step];
    return up ? [NSString stringWithFormat:@"%@/%@", up, step] : step;
}
- (NSArray<__kindof NSXMLNode *> *)nodesForXPath:(NSString *)xpath error:(NSError **)error {
    NSString *why = nil;
    NSArray *r = BNXMLNodesForXPath(self, xpath, &why);
    if (!r && error)
        *error = [NSError errorWithDomain:NSXMLParserErrorDomain code:1
                                 userInfo:@{NSLocalizedDescriptionKey : why ?: @"invalid XPath", @"NSXMLXPathExpression" : xpath ?: @""}];
    return r;
}
- (NSArray *)objectsForXQuery:(NSString *)xquery error:(NSError **)error { return [self nodesForXPath:xquery error:error]; }
- (id)copyWithZone:(NSZone *)zone {
    NSXMLNode *n = [[[self class] alloc] initWithKind:_kind options:_options];
    n->_name = _name;
    n->_value = _value;
    n->_uri = _uri;
    n->_objectValue = _objectValue;
    for (NSXMLNode *c in _children) {
        NSXMLNode *cc = [c copy];
        cc->_parent = n;
        [n->_children addObject:cc];
    }
    return n;
}
- (BOOL)isEqual:(id)other { return self == other; }
- (NSUInteger)hash { return (NSUInteger)(__bridge void *)self >> 4; }
@end

void BNXMLAdopt(NSXMLNode *parent, NSXMLNode *child) {
    if (child->_parent)
        [NSException raise:NSInternalInconsistencyException format:@"Cannot add a child that has a parent; detach or copy first"];
    child->_parent = parent;
}

@implementation NSXMLElement
- (instancetype)initWithKind:(NSXMLNodeKind)kind options:(NSXMLNodeOptions)options {
    if ((self = [super initWithKind:NSXMLElementKind options:options])) {
        _attributes = [NSMutableArray array];
        _namespaces = [NSMutableArray array];
    }
    return self;
}
- (instancetype)initWithName:(NSString *)name { return [self initWithName:name URI:nil]; }
- (instancetype)initWithName:(NSString *)name URI:(NSString *)URI {
    if ((self = [self initWithKind:NSXMLElementKind options:0])) {
        _name = [name copy];
        _uri = [URI copy];
    }
    return self;
}
- (instancetype)initWithName:(NSString *)name stringValue:(NSString *)string {
    if ((self = [self initWithName:name])) self.stringValue = string;
    return self;
}
- (instancetype)initWithXMLString:(NSString *)string error:(NSError **)error {
    NSXMLDocument *d = [[NSXMLDocument alloc] initWithXMLString:string options:0 error:error];
    NSXMLElement *root = d.rootElement;
    if (!root) return nil;
    [root detach];
    return root;
}
- (NSArray<NSXMLElement *> *)elementsForName:(NSString *)name {
    NSMutableArray *out = [NSMutableArray array];
    NSString *uri = nil;
    NSString *prefix = [NSXMLNode prefixForName:name];
    if (prefix.length) uri = [self resolvePrefixForNamespace:prefix];
    for (NSXMLNode *c in _children) {
        if (c->_kind != NSXMLElementKind) continue;
        if ([c->_name isEqual:name] || (uri && [c.localName isEqual:[NSXMLNode localNameForName:name]] && [c.URI isEqual:uri]))
            [out addObject:c];
    }
    return out;
}
- (NSString *)resolvePrefixForNamespace:(NSString *)prefix {
    for (NSXMLNode *e = self; e; e = e->_parent)
        if (e->_kind == NSXMLElementKind)
            for (NSXMLNode *ns in ((NSXMLElement *)e)->_namespaces)
                if ([ns->_name isEqual:prefix]) return ns->_value;
    return [prefix isEqual:@"xml"] ? BNXMLNamespace : nil;
}
- (NSArray<NSXMLElement *> *)elementsForLocalName:(NSString *)localName URI:(NSString *)URI {
    NSMutableArray *out = [NSMutableArray array];
    for (NSXMLNode *c in _children)
        if (c->_kind == NSXMLElementKind && [c.localName isEqual:localName] && ((!URI.length && !c.URI.length) || [c.URI isEqual:URI]))
            [out addObject:c];
    return out;
}
- (NSArray<NSXMLNode *> *)attributes { return _attributes.count ? [_attributes copy] : nil; }
- (void)setAttributes:(NSArray<NSXMLNode *> *)attributes {
    for (NSXMLNode *a in _attributes) a->_parent = nil;
    [_attributes removeAllObjects];
    for (NSXMLNode *a in attributes) [self addAttribute:a];
}
- (void)setAttributesWithDictionary:(NSDictionary<NSString *, NSString *> *)attributes {
    NSMutableArray *a = [NSMutableArray array];
    for (NSString *k in attributes) [a addObject:[NSXMLNode attributeWithName:k stringValue:attributes[k]]];
    self.attributes = a;
}
- (void)setAttributesAsDictionary:(NSDictionary *)attributes { [self setAttributesWithDictionary:attributes]; }
- (void)addAttribute:(NSXMLNode *)attribute {
    if ([self attributeForName:attribute->_name]) return; /* an existing attribute wins, as documented */
    BNXMLAdopt(self, attribute);
    [_attributes addObject:attribute];
}
- (void)removeAttributeForName:(NSString *)name {
    NSXMLNode *a = [self attributeForName:name];
    if (a) {
        a->_parent = nil;
        [_attributes removeObjectIdenticalTo:a];
    }
}
- (NSXMLNode *)attributeForName:(NSString *)name {
    for (NSXMLNode *a in _attributes)
        if ([a->_name isEqual:name]) return a;
    return nil;
}
- (NSXMLNode *)attributeForLocalName:(NSString *)localName URI:(NSString *)URI {
    for (NSXMLNode *a in _attributes)
        if ([a.localName isEqual:localName] && ((!URI.length && !a.URI.length) || [a.URI isEqual:URI])) return a;
    return nil;
}
- (NSArray<NSXMLNode *> *)namespaces { return _namespaces.count ? [_namespaces copy] : nil; }
- (void)setNamespaces:(NSArray<NSXMLNode *> *)namespaces {
    for (NSXMLNode *n in _namespaces) n->_parent = nil;
    [_namespaces removeAllObjects];
    for (NSXMLNode *n in namespaces) [self addNamespace:n];
}
- (void)addNamespace:(NSXMLNode *)aNamespace {
    for (NSXMLNode *n in _namespaces)
        if ([n->_name isEqual:aNamespace->_name]) return;
    BNXMLAdopt(self, aNamespace);
    [_namespaces addObject:aNamespace];
}
- (void)removeNamespaceForPrefix:(NSString *)name {
    for (NSXMLNode *n in [_namespaces copy])
        if ([n->_name isEqual:name]) {
            n->_parent = nil;
            [_namespaces removeObjectIdenticalTo:n];
        }
}
- (NSXMLNode *)namespaceForPrefix:(NSString *)name {
    for (NSXMLNode *e = self; e; e = e->_parent)
        if (e->_kind == NSXMLElementKind)
            for (NSXMLNode *n in ((NSXMLElement *)e)->_namespaces)
                if ([n->_name isEqual:name ?: @""]) return n;
    return [NSXMLNode predefinedNamespaceForPrefix:name];
}
- (NSXMLNode *)resolveNamespaceForName:(NSString *)name { return [self namespaceForPrefix:[NSXMLNode prefixForName:name]]; }
- (NSString *)resolvePrefixForNamespaceURI:(NSString *)namespaceURI {
    for (NSXMLNode *e = self; e; e = e->_parent)
        if (e->_kind == NSXMLElementKind)
            for (NSXMLNode *n in ((NSXMLElement *)e)->_namespaces)
                if ([n->_value isEqual:namespaceURI]) return n->_name;
    return nil;
}
- (void)insertChild:(NSXMLNode *)child atIndex:(NSUInteger)index {
    BNXMLAdopt(self, child);
    [_children insertObject:child atIndex:index];
}
- (void)insertChildren:(NSArray<NSXMLNode *> *)children atIndex:(NSUInteger)index {
    for (NSXMLNode *c in children) [self insertChild:c atIndex:index++];
}
- (void)removeChildAtIndex:(NSUInteger)index {
    NSXMLNode *c = _children[index];
    c->_parent = nil;
    [_children removeObjectAtIndex:index];
}
- (void)setChildren:(NSArray<NSXMLNode *> *)children {
    for (NSXMLNode *c in _children) c->_parent = nil;
    [_children removeAllObjects];
    for (NSXMLNode *c in children) [self addChild:c];
}
- (void)addChild:(NSXMLNode *)child {
    BNXMLAdopt(self, child);
    [_children addObject:child];
}
- (void)replaceChildAtIndex:(NSUInteger)index withNode:(NSXMLNode *)node {
    NSXMLNode *old = _children[index];
    BNXMLAdopt(self, node);
    old->_parent = nil;
    _children[index] = node;
}
- (void)normalizeAdjacentTextNodesPreservingCDATA:(BOOL)preserve {
    for (NSUInteger i = 0; i + 1 < _children.count;) {
        NSXMLNode *a = _children[i], *b = _children[i + 1];
        BOOL cdata = preserve && ((a->_options | b->_options) & NSXMLNodeIsCDATA);
        if (a->_kind == NSXMLTextKind && b->_kind == NSXMLTextKind && !cdata) {
            a->_value = [a->_value stringByAppendingString:b->_value];
            b->_parent = nil;
            [_children removeObjectAtIndex:i + 1];
        } else i++;
    }
    for (NSXMLNode *c in _children)
        if (c->_kind == NSXMLElementKind) [(NSXMLElement *)c normalizeAdjacentTextNodesPreservingCDATA:preserve];
}
- (id)copyWithZone:(NSZone *)zone {
    NSXMLElement *e = [super copyWithZone:zone];
    for (NSXMLNode *a in _attributes) [e addAttribute:[a copy]];
    for (NSXMLNode *n in _namespaces) [e addNamespace:[n copy]];
    return e;
}
@end

@implementation NSXMLDTD
@end
