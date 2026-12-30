/* libxml2, libxslt and SQLite where they take the program's streams, which
 * are Darwin's, or hand out errno. Everything else in them is bound straight
 * to the host's copy. */
#include "dx.h"
#include "dx_stdio.h"
#include "hostlib.h"

#define HOST(library, name) ({ static void *f_; if (!f_) f_ = dx_host_library_call(library, name); f_; })
#define FORWARD(type, library, name, params, ...)     \
    static type d_##name params {                     \
        type(*fn) params = HOST(library, #name);      \
        return fn(__VA_ARGS__);                       \
    }                                                 \
    DX_FN(name)

/* Without a stream they write to standard output, or not at all. */
static void *stream(void *f) { return f ? dx_file_host(f) : NULL; }

FORWARD(int, "xml2", xmlDocDump, (void *f, void *doc), stream(f), doc);
FORWARD(int, "xml2", xmlDocFormatDump, (void *f, void *doc, int format), stream(f), doc, format);
FORWARD(void, "xml2", xmlElemDump, (void *f, void *doc, void *node), stream(f), doc, node);
FORWARD(int, "xml2", xmlBufferDump, (void *f, void *buffer), stream(f), buffer);
FORWARD(int, "xml2", htmlDocDump, (void *f, void *doc), stream(f), doc);
FORWARD(void, "xml2", htmlNodeDumpFile, (void *f, void *doc, void *node), stream(f), doc, node);
FORWARD(int, "xml2", htmlNodeDumpFileFormat, (void *f, void *doc, void *node, const char *encoding, int format),
        stream(f), doc, node, encoding, format);
FORWARD(void *, "xml2", xmlOutputBufferCreateFile, (void *f, void *encoder), stream(f), encoder);
FORWARD(void *, "xml2", xmlParserInputBufferCreateFile, (void *f, int encoding), stream(f), encoding);
FORWARD(void, "xml2", xmlCatalogDump, (void *f), stream(f));
FORWARD(void, "xml2", xmlACatalogDump, (void *catalog, void *f), catalog, stream(f));
FORWARD(void, "xml2", xmlPrintURI, (void *f, void *uri), stream(f), uri);
FORWARD(void, "xml2", xmlRegexpPrint, (void *f, void *regexp), stream(f), regexp);
FORWARD(void, "xml2", xmlRelaxNGDump, (void *f, void *schema), stream(f), schema);
FORWARD(void, "xml2", xmlRelaxNGDumpTree, (void *f, void *schema), stream(f), schema);
FORWARD(void, "xml2", xmlSchemaDump, (void *f, void *schema), stream(f), schema);
FORWARD(void, "xml2", xmlDebugDumpString, (void *f, const unsigned char *text), stream(f), text);
FORWARD(void, "xml2", xmlDebugDumpAttr, (void *f, void *attribute, int depth), stream(f), attribute, depth);
FORWARD(void, "xml2", xmlDebugDumpAttrList, (void *f, void *attribute, int depth), stream(f), attribute, depth);
FORWARD(void, "xml2", xmlDebugDumpOneNode, (void *f, void *node, int depth), stream(f), node, depth);
FORWARD(void, "xml2", xmlDebugDumpNode, (void *f, void *node, int depth), stream(f), node, depth);
FORWARD(void, "xml2", xmlDebugDumpNodeList, (void *f, void *node, int depth), stream(f), node, depth);
FORWARD(void, "xml2", xmlDebugDumpDocumentHead, (void *f, void *doc), stream(f), doc);
FORWARD(void, "xml2", xmlDebugDumpDocument, (void *f, void *doc), stream(f), doc);
FORWARD(void, "xml2", xmlDebugDumpDTD, (void *f, void *dtd), stream(f), dtd);
FORWARD(void, "xml2", xmlDebugDumpEntities, (void *f, void *doc), stream(f), doc);
FORWARD(int, "xml2", xmlDebugCheckDocument, (void *f, void *doc), stream(f), doc);
FORWARD(void, "xml2", xmlLsOneNode, (void *f, void *node), stream(f), node);
FORWARD(void, "xml2", xmlShell, (void *doc, char *path, char *(*input)(char *), void *f), doc, path, input, stream(f));
FORWARD(void, "xml2", xmlXPathDebugDumpObject, (void *f, void *object, int depth), stream(f), object, depth);
FORWARD(void, "xml2", xmlXPathDebugDumpCompExpr, (void *f, void *expression, int depth), stream(f), expression, depth);
FORWARD(void, "xml2", xmlMemDisplay, (void *f), stream(f));
FORWARD(void, "xml2", xmlMemDisplayLast, (void *f, long bytes), stream(f), bytes);
FORWARD(void, "xml2", xmlMemShow, (void *f, int count), stream(f), count);

/* The context of the library's own handler, chosen with NULL, is a stream. */
typedef void handler(void *, const char *, ...);
FORWARD(void, "xml2", xmlSetGenericErrorFunc, (void *context, handler *h), h ? context : stream(context), h);
FORWARD(void, "xml2", xmlThrDefSetGenericErrorFunc, (void *context, handler *h), h ? context : stream(context), h);
FORWARD(void, "xslt", xsltSetGenericErrorFunc, (void *context, handler *h), h ? context : stream(context), h);
FORWARD(void, "xslt", xsltSetGenericDebugFunc, (void *context, handler *h), h ? context : stream(context), h);

FORWARD(int, "xslt", xsltSaveResultToFile, (void *f, void *result, void *style), stream(f), result, style);
FORWARD(void, "xslt", xsltSaveProfiling, (void *context, void *f), context, stream(f));
FORWARD(void, "xslt", xsltDebugDumpExtensions, (void *f), stream(f));
FORWARD(void *, "xslt", xsltProfileStylesheet, (void *style, void *doc, const char **parameters, void *f),
        style, doc, parameters, stream(f));
FORWARD(void *, "xslt", xsltApplyStylesheetUser,
        (void *style, void *doc, const char **parameters, const char *output, void *f, void *context),
        style, doc, parameters, output, stream(f), context);
FORWARD(int, "xslt", xsltRunStylesheetUser,
        (void *style, void *doc, const char **parameters, const char *output, void *sax, void *buffer, void *f, void *context),
        style, doc, parameters, output, sax, buffer, stream(f), context);

static int d_sqlite3_system_errno(void *db) {
    int (*fn)(void *) = HOST("sqlite3", "sqlite3_system_errno");
    return dx_errno_to_darwin(fn(db));
}
DX_FN(sqlite3_system_errno);
