/* libxml2 bridge: forwards Darwin /usr/lib/libxml2.2.dylib calls directly to
 * the host Linux libxml2.so.2 via dlopen/dlsym. */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <pthread.h>
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>

#include "dx.h"

static void *xml2_handle;
static pthread_mutex_t xml2_lock = PTHREAD_MUTEX_INITIALIZER;

static void *xml2_sym(const char *name) {
    pthread_mutex_lock(&xml2_lock);
    if (!xml2_handle) {
        xml2_handle = dlopen("libxml2.so.2", RTLD_LAZY | RTLD_LOCAL);
        if (!xml2_handle) xml2_handle = dlopen("libxml2.so.16", RTLD_LAZY | RTLD_LOCAL);
        if (!xml2_handle) xml2_handle = dlopen("libxml2.so", RTLD_LAZY | RTLD_LOCAL);
    }
    void *h = xml2_handle;
    pthread_mutex_unlock(&xml2_lock);
    return h ? dlsym(h, name) : NULL;
}

#define XML_SYM(name, ret, params, args, fallback)                      \
    static ret d_##name params {                                        \
        static ret (*fn) params;                                        \
        if (!fn) fn = (ret (*) params)xml2_sym(#name);                  \
        return fn ? fn args : (fallback);                               \
    }                                                                   \
    DX_FN(name)

#define XML_SYM_VOID(name, params, args)                                \
    static void d_##name params {                                       \
        static void (*fn) params;                                       \
        if (!fn) fn = (void (*) params)xml2_sym(#name);                 \
        if (fn) fn args;                                                \
    }                                                                   \
    DX_FN(name)

/* Global allocator hook (xmlFree is an exported function-pointer variable in libxml2) */
static void (*d_xmlFree)(void *) = free;
DX_EXPORT("_xmlFree", &d_xmlFree);
static void *(*d_xmlMalloc)(size_t) = malloc;
DX_EXPORT("_xmlMalloc", &d_xmlMalloc);

/* Parser lifecycle & reading */
XML_SYM_VOID(xmlInitParser, (void), ());
XML_SYM_VOID(xmlCleanupParser, (void), ());
XML_SYM_VOID(xmlCheckVersion, (int version), (version));
XML_SYM(xmlKeepBlanksDefault, int, (int val), (val), 1);
XML_SYM(xmlReadMemory, void *, (const char *buf, int size, const char *url, const char *enc, int opts),
        (buf, size, url, enc, opts), NULL);
XML_SYM(xmlReadFile, void *, (const char *filename, const char *enc, int opts), (filename, enc, opts), NULL);
XML_SYM(xmlReadDoc, void *, (const unsigned char *cur, const char *url, const char *enc, int opts),
        (cur, url, enc, opts), NULL);
XML_SYM(xmlParseMemory, void *, (const char *buf, int size), (buf, size), NULL);
XML_SYM(xmlParseFile, void *, (const char *filename), (filename), NULL);
XML_SYM(xmlParseDoc, void *, (const unsigned char *cur), (cur), NULL);
XML_SYM(htmlReadMemory, void *, (const char *buf, int size, const char *url, const char *enc, int opts),
        (buf, size, url, enc, opts), NULL);
XML_SYM(htmlReadFile, void *, (const char *filename, const char *enc, int opts), (filename, enc, opts), NULL);

/* Document & DOM tree manipulation */
XML_SYM_VOID(xmlFreeDoc, (void *doc), (doc));
XML_SYM(xmlNewDoc, void *, (const unsigned char *version), (version), NULL);
XML_SYM(xmlDocGetRootElement, void *, (const void *doc), (doc), NULL);
XML_SYM(xmlDocSetRootElement, void *, (void *doc, void *root), (doc, root), NULL);
XML_SYM(xmlNewNode, void *, (void *ns, const unsigned char *name), (ns, name), NULL);
XML_SYM(xmlNewChild, void *, (void *parent, void *ns, const unsigned char *name, const unsigned char *content),
        (parent, ns, name, content), NULL);
XML_SYM(xmlNewText, void *, (const unsigned char *content), (content), NULL);
XML_SYM(xmlAddChild, void *, (void *parent, void *cur), (parent, cur), NULL);
XML_SYM_VOID(xmlUnlinkNode, (void *cur), (cur));
XML_SYM_VOID(xmlFreeNode, (void *cur), (cur));
XML_SYM(xmlNewProp, void *, (void *node, const unsigned char *name, const unsigned char *value), (node, name, value), NULL);
XML_SYM(xmlSetProp, void *, (void *node, const unsigned char *name, const unsigned char *value), (node, name, value), NULL);
XML_SYM(xmlGetProp, unsigned char *, (const void *node, const unsigned char *name), (node, name), NULL);
XML_SYM(xmlHasProp, void *, (const void *node, const unsigned char *name), (node, name), NULL);
XML_SYM(xmlNodeGetContent, unsigned char *, (const void *cur), (cur), NULL);
XML_SYM_VOID(xmlNodeSetContent, (void *cur, const unsigned char *content), (cur, content));
XML_SYM_VOID(xmlDocDumpMemory, (void *doc, unsigned char **mem, int *size), (doc, mem, size));
XML_SYM_VOID(xmlDocDumpFormatMemory, (void *doc, unsigned char **mem, int *size, int format), (doc, mem, size, format));
XML_SYM_VOID(xmlDocDumpFormatMemoryEnc, (void *doc, unsigned char **mem, int *size, const char *enc, int format),
             (doc, mem, size, enc, format));
XML_SYM(xmlSaveFormatFileEnc, int, (const char *filename, void *doc, const char *enc, int format),
        (filename, doc, enc, format), -1);

/* XPath */
XML_SYM(xmlXPathNewContext, void *, (void *doc), (doc), NULL);
XML_SYM_VOID(xmlXPathFreeContext, (void *ctxt), (ctxt));
XML_SYM(xmlXPathEvalExpression, void *, (const unsigned char *str, void *ctxt), (str, ctxt), NULL);
XML_SYM(xmlXPathEval, void *, (const unsigned char *str, void *ctxt), (str, ctxt), NULL);
XML_SYM_VOID(xmlXPathFreeObject, (void *obj), (obj));
XML_SYM(xmlXPathRegisterNs, int, (void *ctxt, const unsigned char *prefix, const unsigned char *uri),
        (ctxt, prefix, uri), -1);

/* Strings, buffers & errors */
XML_SYM(xmlStrcmp, int, (const unsigned char *s1, const unsigned char *s2), (s1, s2), -1);
XML_SYM(xmlStrcasecmp, int, (const unsigned char *s1, const unsigned char *s2), (s1, s2), -1);
XML_SYM(xmlStrEqual, int, (const unsigned char *s1, const unsigned char *s2), (s1, s2), 0);
XML_SYM(xmlStrlen, int, (const unsigned char *s), (s), 0);
XML_SYM(xmlStrdup, unsigned char *, (const unsigned char *s), (s), NULL);
XML_SYM(xmlBufferCreate, void *, (void), (), NULL);
XML_SYM_VOID(xmlBufferFree, (void *buf), (buf));
XML_SYM(xmlBufferContent, const unsigned char *, (const void *buf), (buf), NULL);
XML_SYM(xmlBufferLength, int, (const void *buf), (buf), 0);
XML_SYM(xmlNodeDump, int, (void *buf, void *doc, void *cur, int level, int format), (buf, doc, cur, level, format), -1);
XML_SYM(xmlGetLastError, void *, (void), (), NULL);
XML_SYM_VOID(xmlResetLastError, (void), ());
XML_SYM_VOID(xmlSetGenericErrorFunc, (void *ctx, void *handler), (ctx, handler));
