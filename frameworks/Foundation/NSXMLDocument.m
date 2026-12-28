/* NSXMLDocument, and building its tree from the reader's events. */
#import "NSXMLInternal.h"

/* builds the tree from the reader's events */
@interface BNXMLTreeBuilder : NSObject <BNXMLSink> {
  @public
    NSXMLDocument *_doc;
    NSXMLNode *_current;
    NSUInteger _options;
}
@end
@implementation BNXMLTreeBuilder
- (BOOL)bn_stopped { return NO; }
- (void)bn_startDocument {}
- (void)bn_endDocument {}
- (void)bn_doctype:(NSString *)name publicID:(NSString *)publicID systemID:(NSString *)systemID {
    NSXMLDTD *dtd = [[NSXMLDTD alloc] initWithKind:NSXMLDTDKind options:0];
    dtd->_name = name;
    dtd.publicID = publicID;
    dtd.systemID = systemID;
    _doc->_dtd = dtd;
}
- (void)add:(NSXMLNode *)n {
    n->_parent = _current;
    [_current->_children addObject:n];
}
- (void)bn_startElement:(NSString *)qname local:(NSString *)local prefix:(NSString *)prefix uri:(NSString *)uri
             attributes:(NSArray<NSArray *> *)attrs namespaces:(NSArray<NSArray *> *)decls {
    NSXMLElement *e = [[NSXMLElement alloc] initWithName:qname];
    for (NSArray *d in decls) {
        NSXMLNode *ns = [NSXMLNode namespaceWithName:d[0] stringValue:d[1]];
        ns->_parent = e;
        [e->_namespaces addObject:ns];
    }
    for (NSArray *a in attrs) {
        NSXMLNode *at = [NSXMLNode attributeWithName:a[0] stringValue:a[4]];
        at->_parent = e;
        [e->_attributes addObject:at];
    }
    [self add:e];
    _current = e;
}
- (void)bn_endElement:(NSString *)qname local:(NSString *)local prefix:(NSString *)prefix uri:(NSString *)uri
           namespaces:(NSArray<NSArray *> *)decls {
    _current = _current->_parent;
}
- (void)bn_characters:(NSString *)text {
    if (_current == _doc) return;
    BOOL preserve = (_options & NSXMLNodePreserveWhitespace) != 0;
    if (!preserve && ![text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].length) return;
    NSXMLNode *last = _current->_children.lastObject;
    if (last && last->_kind == NSXMLTextKind && !(last->_options & NSXMLNodeIsCDATA)) {
        last->_value = [last->_value stringByAppendingString:text];
        return;
    }
    [self add:[NSXMLNode textWithStringValue:text]];
}
- (void)bn_cdata:(NSString *)text {
    NSXMLNode *t = [[NSXMLNode alloc] initWithKind:NSXMLTextKind options:(_options & NSXMLNodePreserveCDATA) ? NSXMLNodeIsCDATA : 0];
    t->_value = text;
    if (!(_options & NSXMLNodePreserveCDATA)) {
        NSXMLNode *last = _current->_children.lastObject;
        if (last && last->_kind == NSXMLTextKind && !(last->_options & NSXMLNodeIsCDATA)) {
            last->_value = [last->_value stringByAppendingString:text];
            return;
        }
    }
    [self add:t];
}
- (void)bn_comment:(NSString *)text { [self add:[NSXMLNode commentWithStringValue:text]]; }
- (void)bn_processingInstruction:(NSString *)target data:(NSString *)data {
    [self add:[NSXMLNode processingInstructionWithName:target stringValue:data]];
}
@end

@implementation NSXMLDocument
- (instancetype)init { return [self initWithKind:NSXMLDocumentKind options:0]; }
- (instancetype)initWithKind:(NSXMLNodeKind)kind options:(NSXMLNodeOptions)options {
    if ((self = [super initWithKind:NSXMLDocumentKind options:options])) {
        _children = [NSMutableArray array];
        _version = @"1.0";
    }
    return self;
}
- (instancetype)initWithXMLString:(NSString *)string options:(NSXMLNodeOptions)mask error:(NSError **)error {
    return [self initWithData:[string dataUsingEncoding:NSUTF8StringEncoding] ?: [NSData data] options:mask error:error];
}
- (instancetype)initWithContentsOfURL:(NSURL *)url options:(NSXMLNodeOptions)mask error:(NSError **)error {
    NSData *d = url.isFileURL ? [NSData dataWithContentsOfFile:url.path] : nil;
    if (!d) {
        if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:260 userInfo:@{NSURLErrorKey : url ?: (id)[NSNull null]}];
        return nil;
    }
    return [self initWithData:d options:mask error:error];
}
- (instancetype)initWithData:(NSData *)data options:(NSXMLNodeOptions)mask error:(NSError **)error {
    if (!(self = [self initWithKind:NSXMLDocumentKind options:mask])) return nil;
    NSString *enc = nil;
    NSData *bytes = BNXMLUTF8Bytes(data ?: [NSData data], &enc);
    BNXMLTreeBuilder *b = [BNXMLTreeBuilder new];
    b->_doc = self;
    b->_current = self;
    b->_options = mask;
    BNXMLReader r = {0};
    r.s = r.p = bytes.bytes;
    r.end = r.p + bytes.length;
    r.sink = b;
    r.entities = [NSMutableDictionary dictionary];
    r.nsStack = [NSMutableArray array];
    r.namespaces = YES;
    r.standalone = -1;
    if (!BNXMLReadDocument(&r)) {
        NSInteger line, column;
        BNXMLPosition(r.s, r.errat ?: r.p, &line, &column);
        if (error)
            *error = [NSError errorWithDomain:NSXMLParserErrorDomain code:r.errcode ?: 1
                                     userInfo:@{NSLocalizedDescriptionKey : [NSString stringWithFormat:@"%@ at line %ld",
                                                                                r.errmsg ?: @"parse error", (long)line]}];
        return nil;
    }
    _version = r.version ?: @"1.0";
    _encoding = r.encoding ?: enc;
    _standalone = r.standalone == 1;
    return self;
}
- (instancetype)initWithRootElement:(NSXMLElement *)element {
    if ((self = [self initWithKind:NSXMLDocumentKind options:0]) && element) [self setRootElement:element];
    return self;
}
+ (Class)replacementClassForClass:(Class)cls { return cls; }
- (NSXMLElement *)rootElement {
    for (NSXMLNode *c in _children)
        if (c->_kind == NSXMLElementKind) return (NSXMLElement *)c;
    return nil;
}
- (void)setRootElement:(NSXMLElement *)root {
    for (NSXMLNode *c in _children) c->_parent = nil;
    [_children removeAllObjects];
    if (root) [self addChild:root];
}
- (NSString *)characterEncoding { return _encoding; }
- (void)setCharacterEncoding:(NSString *)e { _encoding = [e copy]; }
- (NSString *)version { return _version; }
- (void)setVersion:(NSString *)v { _version = [v copy]; }
- (BOOL)isStandalone { return _standalone; }
- (void)setStandalone:(BOOL)s { _standalone = s; }
- (NSXMLDocumentContentKind)documentContentKind { return _contentKind; }
- (void)setDocumentContentKind:(NSXMLDocumentContentKind)k { _contentKind = k; }
- (NSString *)MIMEType { return _mime; }
- (void)setMIMEType:(NSString *)m { _mime = [m copy]; }
- (NSXMLDTD *)DTD { return _dtd; }
- (void)setDTD:(NSXMLDTD *)dtd { _dtd = dtd; }
- (void)addChild:(NSXMLNode *)child {
    BNXMLAdopt(self, child);
    [_children addObject:child];
}
- (void)insertChild:(NSXMLNode *)child atIndex:(NSUInteger)index {
    BNXMLAdopt(self, child);
    [_children insertObject:child atIndex:index];
}
- (void)insertChildren:(NSArray<NSXMLNode *> *)children atIndex:(NSUInteger)index {
    for (NSXMLNode *c in children) [self insertChild:c atIndex:index++];
}
- (void)removeChildAtIndex:(NSUInteger)index {
    _children[index]->_parent = nil;
    [_children removeObjectAtIndex:index];
}
- (void)setChildren:(NSArray<NSXMLNode *> *)children {
    for (NSXMLNode *c in _children) c->_parent = nil;
    [_children removeAllObjects];
    for (NSXMLNode *c in children) [self addChild:c];
}
- (void)replaceChildAtIndex:(NSUInteger)index withNode:(NSXMLNode *)node {
    BNXMLAdopt(self, node);
    _children[index]->_parent = nil;
    _children[index] = node;
}
- (NSData *)XMLData { return [self XMLDataWithOptions:NSXMLNodeOptionsNone]; }
- (NSData *)XMLDataWithOptions:(NSXMLNodeOptions)options {
    return [[self XMLStringWithOptions:options] dataUsingEncoding:NSUTF8StringEncoding];
}
- (BOOL)validateAndReturnError:(NSError **)error { return YES; }
- (id)copyWithZone:(NSZone *)zone {
    NSXMLDocument *d = [super copyWithZone:zone];
    d->_encoding = _encoding;
    d->_version = _version;
    d->_standalone = _standalone;
    d->_contentKind = _contentKind;
    d->_mime = _mime;
    return d;
}
@end
