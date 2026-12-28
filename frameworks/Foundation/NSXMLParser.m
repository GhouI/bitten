/* NSXMLParser: the reader's events as messages to a delegate. */
#import "NSXMLInternal.h"

NSString *const NSXMLParserErrorDomain = @"NSXMLParserErrorDomain";

@interface NSXMLParser () <BNXMLSink>
@end

@implementation NSXMLParser {
    NSData *_data;
    BOOL _aborted, _parsing;
    NSError *_error;
    BNXMLReader *_reader;
    NSInteger _line, _column;
}
@synthesize delegate = _delegate, shouldProcessNamespaces = _shouldProcessNamespaces,
            shouldReportNamespacePrefixes = _shouldReportNamespacePrefixes,
            shouldResolveExternalEntities = _shouldResolveExternalEntities,
            externalEntityResolvingPolicy = _externalEntityResolvingPolicy,
            allowedExternalEntityURLs = _allowedExternalEntityURLs;
- (instancetype)initWithData:(NSData *)data {
    if ((self = [super init])) {
        _data = [data copy] ?: [NSData data];
        _externalEntityResolvingPolicy = NSXMLParserResolveExternalEntitiesNever;
    }
    return self;
}
- (instancetype)initWithContentsOfURL:(NSURL *)url {
    NSData *d = url.isFileURL ? [NSData dataWithContentsOfFile:url.path] : nil;
    if (!d) return nil;
    return [self initWithData:d];
}
- (instancetype)initWithStream:(NSInputStream *)stream {
    NSMutableData *d = [NSMutableData data];
    [stream open];
    uint8_t buf[16384];
    NSInteger n;
    while ((n = [stream read:buf maxLength:sizeof buf]) > 0) [d appendBytes:buf length:(NSUInteger)n];
    [stream close];
    return [self initWithData:d];
}
- (NSError *)parserError { return _error; }
- (NSString *)publicID { return nil; }
- (NSString *)systemID { return nil; }
- (NSInteger)lineNumber {
    if (_reader) BNXMLPosition(_reader->s, _reader->p, &_line, &_column);
    return _line;
}
- (NSInteger)columnNumber {
    if (_reader) BNXMLPosition(_reader->s, _reader->p, &_line, &_column);
    return _column;
}
- (void)abortParsing {
    if (!_parsing) return;
    _aborted = YES;
}

- (BOOL)parse {
    if (_parsing) return NO;
    _parsing = YES;
    _aborted = NO;
    _error = nil;
    NSString *enc = nil;
    NSData *bytes = BNXMLUTF8Bytes(_data, &enc);
    BNXMLReader r = {0};
    r.s = r.p = bytes.bytes;
    r.end = r.p + bytes.length;
    r.sink = self;
    r.entities = [NSMutableDictionary dictionary];
    r.nsStack = [NSMutableArray array];
    r.namespaces = _shouldProcessNamespaces;
    r.standalone = -1;
    _reader = &r;
    BOOL ok = BNXMLReadDocument(&r);
    BNXMLPosition(r.s, r.errat ?: r.p, &_line, &_column);
    _reader = NULL;
    if (_aborted) {
        _error = [NSError errorWithDomain:NSXMLParserErrorDomain code:NSXMLParserDelegateAbortedParseError userInfo:nil];
        ok = NO;
    } else if (!ok) {
        NSString *msg = r.errmsg ?: @"parse error";
        _error = [NSError errorWithDomain:NSXMLParserErrorDomain code:r.errcode ?: 1
                                 userInfo:@{NSLocalizedDescriptionKey : [NSString stringWithFormat:
                                     @"The operation couldn’t be completed. (NSXMLParserErrorDomain error %d.)", r.errcode ?: 1],
                                            @"NSXMLParserErrorMessage" : [msg stringByAppendingString:@"\n"],
                                            @"NSXMLParserErrorLineNumber" : @(_line),
                                            @"NSXMLParserErrorColumn" : @(_column)}];
        if ([_delegate respondsToSelector:@selector(parser:parseErrorOccurred:)]) [_delegate parser:self parseErrorOccurred:_error];
    }
    _parsing = NO;
    return ok;
}

/* sink */
- (BOOL)bn_stopped { return _aborted; }
- (void)bn_startDocument {
    if ([_delegate respondsToSelector:@selector(parserDidStartDocument:)]) [_delegate parserDidStartDocument:self];
}
- (void)bn_endDocument {
    if ([_delegate respondsToSelector:@selector(parserDidEndDocument:)]) [_delegate parserDidEndDocument:self];
}
- (void)bn_doctype:(NSString *)name publicID:(NSString *)publicID systemID:(NSString *)systemID {}
- (void)bn_startElement:(NSString *)qname local:(NSString *)local prefix:(NSString *)prefix uri:(NSString *)uri
             attributes:(NSArray<NSArray *> *)attrs namespaces:(NSArray<NSArray *> *)decls {
    if (_shouldReportNamespacePrefixes && [_delegate respondsToSelector:@selector(parser:didStartMappingPrefix:toURI:)])
        for (NSArray *d in decls) {
            [_delegate parser:self didStartMappingPrefix:d[0] toURI:d[1]];
            if (_aborted) return;
        }
    if (![_delegate respondsToSelector:@selector(parser:didStartElement:namespaceURI:qualifiedName:attributes:)]) return;
    NSMutableDictionary *dict = [NSMutableDictionary dictionaryWithCapacity:attrs.count];
    for (NSArray *a in attrs) dict[a[0]] = a[4];
    if (_shouldProcessNamespaces)
        [_delegate parser:self didStartElement:local namespaceURI:uri qualifiedName:qname attributes:dict];
    else
        [_delegate parser:self didStartElement:qname namespaceURI:nil qualifiedName:nil attributes:dict];
}
- (void)bn_endElement:(NSString *)qname local:(NSString *)local prefix:(NSString *)prefix uri:(NSString *)uri
           namespaces:(NSArray<NSArray *> *)decls {
    if ([_delegate respondsToSelector:@selector(parser:didEndElement:namespaceURI:qualifiedName:)]) {
        if (_shouldProcessNamespaces) [_delegate parser:self didEndElement:local namespaceURI:uri qualifiedName:qname];
        else [_delegate parser:self didEndElement:qname namespaceURI:nil qualifiedName:nil];
    }
    if (_shouldReportNamespacePrefixes && [_delegate respondsToSelector:@selector(parser:didEndMappingPrefix:)])
        for (NSArray *d in decls) {
            if (_aborted) return;
            [_delegate parser:self didEndMappingPrefix:d[0]];
        }
}
- (void)bn_characters:(NSString *)text {
    if ([_delegate respondsToSelector:@selector(parser:foundCharacters:)]) [_delegate parser:self foundCharacters:text];
}
- (void)bn_cdata:(NSString *)text {
    if ([_delegate respondsToSelector:@selector(parser:foundCDATA:)])
        [_delegate parser:self foundCDATA:[text dataUsingEncoding:NSUTF8StringEncoding]];
    else if ([_delegate respondsToSelector:@selector(parser:foundCharacters:)])
        [_delegate parser:self foundCharacters:text];
}
- (void)bn_comment:(NSString *)text {
    if ([_delegate respondsToSelector:@selector(parser:foundComment:)]) [_delegate parser:self foundComment:text];
}
- (void)bn_processingInstruction:(NSString *)target data:(NSString *)data {
    if ([_delegate respondsToSelector:@selector(parser:foundProcessingInstructionWithTarget:data:)])
        [_delegate parser:self foundProcessingInstructionWithTarget:target data:data];
}
@end
