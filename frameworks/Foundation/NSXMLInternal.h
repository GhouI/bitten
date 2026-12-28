/* Shared by the XML files: NSXMLReader.m (reading XML), NSXMLParser.m (its
 * events), NSXMLNode.m and NSXMLDocument.m (the tree) and NSXMLXPath.m. */
#import "FoundationInternal.h"

@protocol BNXMLSink
- (void)bn_startDocument;
- (void)bn_endDocument;
- (void)bn_doctype:(NSString *)name publicID:(NSString *)publicID systemID:(NSString *)systemID;
/* attrs: [qname, local, prefix, uri, value] each; nsDecls: [prefix, uri] each */
- (void)bn_startElement:(NSString *)qname local:(NSString *)local prefix:(NSString *)prefix uri:(NSString *)uri
             attributes:(NSArray<NSArray *> *)attrs namespaces:(NSArray<NSArray *> *)nsDecls;
- (void)bn_endElement:(NSString *)qname local:(NSString *)local prefix:(NSString *)prefix uri:(NSString *)uri
           namespaces:(NSArray<NSArray *> *)nsDecls;
- (void)bn_characters:(NSString *)text;
- (void)bn_cdata:(NSString *)text;
- (void)bn_comment:(NSString *)text;
- (void)bn_processingInstruction:(NSString *)target data:(NSString *)data;
- (BOOL)bn_stopped;
@end

typedef struct {
    const char *s, *p, *end;
    id<BNXMLSink> sink;
    int errcode;
    NSString *errmsg;
    const char *errat;
    NSMutableDictionary<NSString *, NSString *> *entities;
    NSMutableArray<NSMutableDictionary<NSString *, NSString *> *> *nsStack;
    BOOL namespaces;      /* resolve prefixes */
    NSString *encoding, *version;
    int standalone;       /* -1 unset */
} BNXMLReader;

#define BNXMLNamespace @"http://www.w3.org/XML/1998/namespace"

/* A whole document, its declaration first if it has one. Returns NO (and
 * fills err*) on an error. */
BOOL BNXMLReadDocument(BNXMLReader *r);
/* The document's bytes as UTF-8, by BOM or declared encoding; also the
 * encoding name found. */
NSData *BNXMLUTF8Bytes(NSData *data, NSString **found);
void BNXMLPosition(const char *s, const char *at, NSInteger *line, NSInteger *column);
void BNXMLSplitName(NSString *q, NSString **prefix, NSString **local);

@interface NSXMLNode () {
  @public
    NSXMLNodeKind _kind;
    NSString *_name;
    NSString *_value;        /* text, comment, attribute, namespace, PI */
    NSString *_uri;
    NSMutableArray<NSXMLNode *> *_children;
    __weak NSXMLNode *_parent;
    NSUInteger _options;
    id _objectValue;
}
- (instancetype)initWithKind:(NSXMLNodeKind)kind options:(NSXMLNodeOptions)options;
@end

@interface NSXMLElement () {
  @public
    NSMutableArray<NSXMLNode *> *_attributes;
    NSMutableArray<NSXMLNode *> *_namespaces;
}
- (NSString *)resolvePrefixForNamespace:(NSString *)prefix;
@end

@interface NSXMLDocument () {
  @public
    NSString *_encoding, *_version, *_mime;
    BOOL _standalone;
    NSXMLDocumentContentKind _contentKind;
    NSXMLDTD *_dtd;
}
@end

void BNXMLAdopt(NSXMLNode *parent, NSXMLNode *child); /* NSXMLNode.m */
NSArray *BNXMLNodesForXPath(NSXMLNode *context, NSString *xpath, NSString **why);
