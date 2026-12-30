/* System libraries that are the same open source library on both systems.
 * What a program imports from them is bound straight to the host's copy,
 * where the C interface and its types do not differ. Where a few calls do,
 * a file beside this one stands in front of them, and what it leaves out is
 * listed here as different, so that it is never bound by mistake:
 *
 *   ICU, expat    no difference
 *   libffi        ffi.c: the size of a closure
 *   ncurses       ncurses.c: characters with attributes, the mouse, streams
 *   panel         no difference; a PANEL is a pointer
 *   libedit       editline.c: the streams
 *   CUPS          no difference in what is bound: a job's options, a
 *                 destination, a PPD file are the same structures since CUPS
 *                 1.1 (cups/cups.h and cups/ppd.h, Apple's own then). Socket
 *                 addresses and streams are Darwin's, so calls with them are
 *                 left out.
 *   libxml2, libxslt, libexslt, SQLite
 *                 xml.c: the streams. Apple builds SQLite without extensions
 *                 that are loaded from files, which would be the host's here.
 *   MIT Kerberos  every structure is packed otherwise: only by way of
 *                 src/frameworks/kerberos
 *
 * On a system without the library a program stops at its first call, by name. */
#define _GNU_SOURCE
#include "hostlib.h"

#include <dlfcn.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>

enum { NEWEST_ICU = 99, OLDEST_ICU = 50 };

struct library {
    const char *macos;       /* how the file's name begins, after "lib" */
    const char *names[3];    /* the host's, the first there is */
    const char *different;   /* names between spaces: "x" itself, "^x" any that begins with it, "*x" any that holds it */
    void *handle;
};
static struct library libraries[] = {
    {"expat.", {"libexpat.so.1"}, "", NULL},
    {"ffi.", {"libffi.so.8", "libffi.so.7"}, "", NULL}, /* in 7 closures are as small as Apple's */
    {"ncurses.", {"libncursesw.so.6", "libncurses.so.6"},
     " ^_nc_ ^_trace *add_wch *in_wch *ins_wch *bkgrnd *border_set *box_set *hline_set *vline_set *echo_wchar *getcchar *setcchar"
     " *wunctrl *mousemask *getmouse *newterm *getwin *putwin ", NULL},
    {"panel.", {"libpanelw.so.6", "libpanel.so.6"}, "", NULL},
    {"edit.", {"libedit.so.2", "libedit.so.0"}, " rl_instream rl_outstream rl_getc_function el_init ", NULL},
    {"cups.", {"libcups.so.2"}, " ^httpAddr httpGetAddress httpError ppdOpen ^ppdEmit cupsAdminCreateWindowsPPD cupsAdminExportSamba ^_cups ", NULL},
    {"xml2.", {"libxml2.so.2"},
     " xmlDocDump xmlDocFormatDump xmlElemDump xmlBufferDump htmlDocDump ^htmlNodeDumpFile xmlOutputBufferCreateFile"
     " xmlParserInputBufferCreateFile xmlCatalogDump xmlACatalogDump xmlPrintURI xmlRegexpPrint ^xmlRelaxNGDump xmlSchemaDump"
     " ^xmlDebugDump xmlDebugCheckDocument xmlLsOneNode xmlShell ^xmlXPathDebugDump ^xmlMemDisplay xmlMemShow"
     " xmlSetGenericErrorFunc xmlThrDefSetGenericErrorFunc ", NULL},
    {"xslt.", {"libxslt.so.1"},
     " ^xsltSetGeneric xsltSaveResultToFile xsltSaveProfiling xsltDebugDumpExtensions xsltProfileStylesheet xsltApplyStylesheetUser"
     " xsltRunStylesheetUser ", NULL},
    {"exslt.", {"libexslt.so.0"}, "", NULL},
    {"sqlite3.", {"libsqlite3.so.0"}, " sqlite3_load_extension sqlite3_enable_load_extension sqlite3_system_errno ", NULL},
    {"krb5.", {"libkrb5.so.3"}, " ^ ", NULL},
    {"gssapi_krb5.", {"libgssapi_krb5.so.2"}, " ^ ", NULL},
    {"com_err.", {"libcom_err.so.2"}, " ^ ", NULL},
};
enum { LIBRARIES = sizeof libraries / sizeof *libraries };
static void *icu[2]; /* common, internationalization */
static int icu_version;
static pthread_once_t icu_once = PTHREAD_ONCE_INIT;
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;

static void open_icu(void) {
    char name[32];
    for (int v = NEWEST_ICU; v >= OLDEST_ICU && !icu[0]; v--) {
        snprintf(name, sizeof name, "libicuuc.so.%d", v);
        if (!(icu[0] = dlopen(name, RTLD_LAZY | RTLD_LOCAL))) continue;
        icu_version = v;
        snprintf(name, sizeof name, "libicui18n.so.%d", v);
        icu[1] = dlopen(name, RTLD_LAZY | RTLD_LOCAL);
    }
}
/* Linux builds of ICU carry the version in every name. */
static void *icu_symbol(const char *name) {
    char versioned[256];
    pthread_once(&icu_once, open_icu);
    if (!icu[0] || snprintf(versioned, sizeof versioned, "%s_%d", name, icu_version) >= (int)sizeof versioned) return NULL;
    void *found = dlsym(icu[0], versioned);
    return found || !icu[1] ? found : dlsym(icu[1], versioned);
}

static void *open_library(struct library *l) {
    pthread_mutex_lock(&lock);
    for (int i = 0; !l->handle && i < 3 && l->names[i]; i++) l->handle = dlopen(l->names[i], RTLD_LAZY | RTLD_LOCAL);
    pthread_mutex_unlock(&lock);
    return l->handle;
}
static bool listed(const char *list, const char *name) {
    size_t length = strlen(name);
    while (*(list += strspn(list, " "))) {
        size_t n = strcspn(list, " ");
        if (*list == '*' ? memmem(name, length, list + 1, n - 1) != NULL
                         : *list == '^' ? !strncmp(list + 1, name, n - 1) : n == length && !strncmp(list, name, n)) return true;
        list += n;
    }
    return false;
}

void *dx_host_library_call(const char *library, const char *name) {
    for (int i = 0; i < LIBRARIES; i++) {
        size_t n = strlen(library);
        if (strncmp(libraries[i].macos, library, n) || libraries[i].macos[n] != '.') continue;
        void *handle = open_library(&libraries[i]);
        return handle ? dlsym(handle, name) : NULL;
    }
    return NULL;
}
void *dx_host_library_symbol(const char *library, const char *symbol) {
    const char *base = library ? strrchr(library, '/') : NULL;
    base = base ? base + 1 : library;
    if (!base || strncmp(base, "lib", 3) || symbol[0] != '_') return NULL;
    if (!strncmp(base, "libicucore.", 11)) return icu_symbol(symbol + 1);
    for (int i = 0; i < LIBRARIES; i++) {
        if (strncmp(base + 3, libraries[i].macos, strlen(libraries[i].macos))) continue;
        void *handle = listed(libraries[i].different, symbol + 1) ? NULL : open_library(&libraries[i]);
        return handle ? dlsym(handle, symbol + 1) : NULL;
    }
    return NULL;
}
