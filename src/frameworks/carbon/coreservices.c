/* CoreServices calls Mac programs still make from C: uniform type
 * identifiers, Launch Services lookups, file references, Memory Manager
 * handles, Gestalt, status names, and Carbon's event loop accessors.
 *
 * A file reference is 80 opaque bytes. Here they hold a number for a path in
 * a table that lives as long as the program, so a reference is good for as
 * long as macOS's is: until the process ends. */
#define _GNU_SOURCE
#include <errno.h>
#include <limits.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/stat.h>
#include <sys/statfs.h>
#include <time.h>
#include <unistd.h>

#include "../corefoundation/cf.h"
#include "dx_objc.h"
#include "uttypes.h"

typedef int32_t OSStatus;
typedef int16_t OSErr;
typedef void *id;
enum {
    noErr = 0, paramErr = -50, memFullErr = -108, nilHandleErr = -109, nsvErr = -35, fnfErr = -43, dirNFErr = -120,
    errFSRefsDifferent = -1420, gestaltUndefSelectorErr = -5551, noSuchIconErr = -2580,
    kLSUnknownErr = -10810, kLSApplicationNotFoundErr = -10814,
};
#define COUNT(a) (sizeof(a) / sizeof *(a))

static const void *constant(const char *s) { return d___CFStringMakeConstantString(s); }
static const void *msg(const void *target, const char *sel, const void *arg) {
    static const void *(*send)(const void *, dx_sel, const void *);
    if (!send) send = (const void *(*)(const void *, dx_sel, const void *))dx_registry_lookup("_objc_msgSend");
    return send && target ? send(target, dx_sel_register(sel), arg) : NULL;
}
static const void *workspace(void) { return msg(dx_objc_lookup_class("NSWorkspace"), "sharedWorkspace", NULL); }

/* ---- uniform type identifiers ---- */

#define TYPES(X) \
    X(kUTTypeItem, "public.item") X(kUTTypeContent, "public.content") X(kUTTypeCompositeContent, "public.composite-content") \
    X(kUTTypeMessage, "public.message") X(kUTTypeContact, "public.contact") X(kUTTypeArchive, "public.archive") \
    X(kUTTypeDiskImage, "public.disk-image") X(kUTTypeData, "public.data") X(kUTTypeDirectory, "public.directory") \
    X(kUTTypeResolvable, "com.apple.resolvable") X(kUTTypeSymLink, "public.symlink") X(kUTTypeExecutable, "public.executable") \
    X(kUTTypeMountPoint, "com.apple.mount-point") X(kUTTypeAliasFile, "com.apple.alias-file") \
    X(kUTTypeAliasRecord, "com.apple.alias-record") X(kUTTypeURLBookmarkData, "com.apple.bookmark") X(kUTTypeURL, "public.url") \
    X(kUTTypeFileURL, "public.file-url") X(kUTTypeText, "public.text") X(kUTTypePlainText, "public.plain-text") \
    X(kUTTypeUTF8PlainText, "public.utf8-plain-text") X(kUTTypeUTF16ExternalPlainText, "public.utf16-external-plain-text") \
    X(kUTTypeUTF16PlainText, "public.utf16-plain-text") X(kUTTypeDelimitedText, "public.delimited-values-text") \
    X(kUTTypeCommaSeparatedText, "public.comma-separated-values-text") X(kUTTypeTabSeparatedText, "public.tab-separated-values-text") \
    X(kUTTypeUTF8TabSeparatedText, "public.utf8-tab-separated-values-text") X(kUTTypeRTF, "public.rtf") X(kUTTypeHTML, "public.html") \
    X(kUTTypeXML, "public.xml") X(kUTTypeSourceCode, "public.source-code") X(kUTTypeAssemblyLanguageSource, "public.assembly-source") \
    X(kUTTypeCSource, "public.c-source") X(kUTTypeObjectiveCSource, "public.objective-c-source") X(kUTTypeSwiftSource, "public.swift-source") \
    X(kUTTypeCPlusPlusSource, "public.c-plus-plus-source") X(kUTTypeCHeader, "public.c-header") \
    X(kUTTypeCPlusPlusHeader, "public.c-plus-plus-header") X(kUTTypeJavaSource, "com.sun.java-source") X(kUTTypeScript, "public.script") \
    X(kUTTypeAppleScript, "com.apple.applescript.text") X(kUTTypeJavaScript, "com.netscape.javascript-source") \
    X(kUTTypeShellScript, "public.shell-script") X(kUTTypePerlScript, "public.perl-script") X(kUTTypePythonScript, "public.python-script") \
    X(kUTTypeRubyScript, "public.ruby-script") X(kUTTypePHPScript, "public.php-script") X(kUTTypeJSON, "public.json") \
    X(kUTTypePropertyList, "com.apple.property-list") X(kUTTypeXMLPropertyList, "com.apple.xml-property-list") \
    X(kUTTypeBinaryPropertyList, "com.apple.binary-property-list") X(kUTTypePDF, "com.adobe.pdf") X(kUTTypeRTFD, "com.apple.rtfd") \
    X(kUTTypeFlatRTFD, "com.apple.flat-rtfd") X(kUTTypeWebArchive, "com.apple.webarchive") X(kUTTypeImage, "public.image") \
    X(kUTTypeJPEG, "public.jpeg") X(kUTTypeJPEG2000, "public.jpeg-2000") X(kUTTypeTIFF, "public.tiff") X(kUTTypePICT, "com.apple.pict") \
    X(kUTTypeGIF, "com.compuserve.gif") X(kUTTypePNG, "public.png") X(kUTTypeQuickTimeImage, "com.apple.quicktime-image") \
    X(kUTTypeAppleICNS, "com.apple.icns") X(kUTTypeBMP, "com.microsoft.bmp") X(kUTTypeICO, "com.microsoft.ico") \
    X(kUTTypeRawImage, "public.camera-raw-image") X(kUTTypeScalableVectorGraphics, "public.svg-image") \
    X(kUTTypeAudiovisualContent, "public.audiovisual-content") X(kUTTypeMovie, "public.movie") X(kUTTypeVideo, "public.video") \
    X(kUTTypeAudio, "public.audio") X(kUTTypeQuickTimeMovie, "com.apple.quicktime-movie") X(kUTTypeMPEG, "public.mpeg") \
    X(kUTTypeMPEG2Video, "public.mpeg-2-video") X(kUTTypeMPEG2TransportStream, "public.mpeg-2-transport-stream") X(kUTTypeMP3, "public.mp3") \
    X(kUTTypeMPEG4, "public.mpeg-4") X(kUTTypeMPEG4Audio, "public.mpeg-4-audio") X(kUTTypeAVIMovie, "public.avi") \
    X(kUTTypeAudioInterchangeFileFormat, "public.aiff-audio") X(kUTTypeWaveformAudio, "com.microsoft.waveform-audio") \
    X(kUTTypeMIDIAudio, "public.midi-audio") X(kUTTypePlaylist, "public.playlist") X(kUTTypeM3UPlaylist, "public.m3u-playlist") \
    X(kUTTypeFolder, "public.folder") X(kUTTypeVolume, "public.volume") X(kUTTypePackage, "com.apple.package") \
    X(kUTTypeBundle, "com.apple.bundle") X(kUTTypePluginBundle, "com.apple.plugin") X(kUTTypeFramework, "com.apple.framework") \
    X(kUTTypeApplication, "com.apple.application") X(kUTTypeApplicationBundle, "com.apple.application-bundle") \
    X(kUTTypeApplicationFile, "com.apple.application-file") X(kUTTypeUnixExecutable, "public.unix-executable") \
    X(kUTTypeWindowsExecutable, "com.microsoft.windows-executable") X(kUTTypeSpreadsheet, "public.spreadsheet") \
    X(kUTTypePresentation, "public.presentation") X(kUTTypeDatabase, "public.database") X(kUTTypeVCard, "public.vcard") \
    X(kUTTypeToDoItem, "public.to-do-item") X(kUTTypeCalendarEvent, "public.calendar-event") X(kUTTypeEmailMessage, "public.email-message") \
    X(kUTTypeInternetLocation, "com.apple.internet-location") X(kUTTypeInkText, "com.apple.ink.inktext") X(kUTTypeFont, "public.font") \
    X(kUTTypeBookmark, "public.bookmark") X(kUTType3DContent, "public.3d-content") X(kUTTypePKCS12, "com.rsa.pkcs-12") \
    X(kUTTypeX509Certificate, "public.x509-certificate") X(kUTTypeElectronicPublication, "org.idpf.epub-container") X(kUTTypeLog, "public.log") \
    X(kUTTypeGNUZipArchive, "org.gnu.gnu-zip-archive") X(kUTTypeBzip2Archive, "public.bzip2-archive") X(kUTTypeZipArchive, "public.zip-archive") \
    X(kUTTagClassFilenameExtension, "public.filename-extension") X(kUTTagClassMIMEType, "public.mime-type") \
    X(kUTTagClassNSPboardType, "com.apple.nspboard-type") X(kUTTagClassOSType, "com.apple.ostype") \
    X(kUTTypeIdentifierKey, "UTTypeIdentifier") X(kUTTypeConformsToKey, "UTTypeConformsTo") X(kUTTypeDescriptionKey, "UTTypeDescription") \
    X(kUTTypeTagSpecificationKey, "UTTypeTagSpecification") X(kUTTypeIconFileKey, "UTTypeIconFile") \
    X(kUTTypeReferenceURLKey, "UTTypeReferenceURL") X(kUTTypeVersionKey, "UTTypeVersion") \
    X(kUTExportedTypeDeclarationsKey, "UTExportedTypeDeclarations") X(kUTImportedTypeDeclarationsKey, "UTImportedTypeDeclarations")
#define X(name, value) static const void *d_##name; DX_EXPORT("_" #name, &d_##name);
TYPES(X)
#undef X
__attribute__((constructor)) static void type_constants(void) {
#define X(name, value) d_##name = constant(value);
    TYPES(X)
#undef X
}

#define DYNAMIC "dyn."
#define CONFORMING ".--."
static const char *text(const struct cf_string *s, char *buf, size_t n) {
    return s && d_CFStringGetCString(CF_STR(s), buf, (CFIndex)n, CF_UTF8) ? buf : NULL;
}
/* What the application's Info.plists declare, as Foundation reads them; ends with an empty entry. */
static const struct uttype *declared;
static void read_declared(void) {
    static const struct uttype none[1];
    const struct cf_array *all = msg(dx_objc_lookup_class("UTType"), "_bnDeclaredTypes", NULL);
    CFIndex n = all ? d_CFArrayGetCount(all) : 0;
    struct uttype *list = n ? calloc((size_t)n + 1, sizeof *list) : NULL;
    for (CFIndex i = 0; list && i < n; i++) {
        const char **field = (const char **)&list[i];
        for (CFIndex k = 0; k < 5; k++) {
            char word[1024];
            field[k] = strdup(text(d_CFArrayGetValueAtIndex(d_CFArrayGetValueAtIndex(all, i), k), word, sizeof word) ? word : "");
        }
    }
    declared = list ? list : none;
}
static const struct uttype *declared_types(void) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, read_declared);
    return declared;
}
static const struct uttype *type_named(const char *id) {
    for (size_t i = 0; id && i < COUNT(uttypes); i++)
        if (!strcasecmp(uttypes[i].id, id)) return &uttypes[i];
    for (const struct uttype *t = declared_types(); id && t->id; t++)
        if (!strcasecmp(t->id, id)) return t;
    return NULL;
}
static bool has(const char *list, const char *word) {
    size_t n = strlen(word);
    for (const char *p = list; *p; p += strcspn(p, " ") + 1)
        if (strcspn(p, " ") == n && !strncasecmp(p, word, n)) return true;
    return false;
}
static bool conforms(const char *id, const char *to) {
    if (!strcasecmp(id, to)) return true;
    const char *as = !strncmp(id, DYNAMIC, 4) ? strstr(id, CONFORMING) : NULL;
    if (as) return conforms(as + strlen(CONFORMING), to);
    const struct uttype *t = type_named(id);
    for (const char *p = t ? t->parents : ""; *p; p += strcspn(p, " ") + 1) {
        char parent[128];
        snprintf(parent, sizeof parent, "%.*s", (int)strcspn(p, " "), p);
        if (conforms(parent, to)) return true;
    }
    return false;
}
static Boolean d_UTTypeConformsTo(const struct cf_string *type, const struct cf_string *to) {
    char a[256], b[256];
    return text(type, a, sizeof a) && text(to, b, sizeof b) && conforms(a, b);
}
DX_FN(UTTypeConformsTo);
static Boolean d_UTTypeEqual(const struct cf_string *a, const struct cf_string *b) {
    char x[256], y[256];
    return text(a, x, sizeof x) && text(b, y, sizeof y) && !strcasecmp(x, y);
}
DX_FN(UTTypeEqual);
static Boolean d_UTTypeIsDynamic(const struct cf_string *type) {
    char id[256];
    return text(type, id, sizeof id) && !strncmp(id, DYNAMIC, 4);
}
DX_FN(UTTypeIsDynamic);
static Boolean d_UTTypeIsDeclared(const struct cf_string *type) {
    char id[256];
    return type_named(text(type, id, sizeof id)) != NULL;
}
DX_FN(UTTypeIsDeclared);

static const char *tags_of(const struct uttype *t, const char *class) {
    return !strcmp(class, "public.filename-extension") ? t->extensions : !strcmp(class, "public.mime-type") ? t->mimes : "";
}
static struct cf_array *list_of(const char *words) {
    const void *items[32];
    CFIndex n = 0;
    for (const char *p = words; *p && n < 32; p += strcspn(p, " ") + 1)
        items[n++] = d_CFStringCreateWithBytes(NULL, (const uint8_t *)p, (CFIndex)strcspn(p, " "), CF_UTF8, 0);
    struct cf_array *a = d_CFArrayCreate(NULL, items, n, &d_kCFTypeArrayCallBacks);
    while (n) d_CFRelease(items[--n]);
    return a;
}
static struct cf_string *d_UTTypeCopyPreferredTagWithClass(const struct cf_string *type, const struct cf_string *class) {
    char id[256], c[64];
    if (!text(type, id, sizeof id) || !text(class, c, sizeof c)) return NULL;
    /* A dynamic identifier spells out its tag and the type it was asked to
     * conform to, if any: dyn.<class initial>.<tag>[.--.<type>]. */
    char *as = !strncmp(id, DYNAMIC, 4) ? strstr(id, CONFORMING) : NULL;
    if (as) *as = 0;
    if (!strncmp(id, DYNAMIC, 4) && id[4] && id[5] == '.')
        return (id[4] == 'e') == !strcmp(c, "public.filename-extension") ? d_CFStringCreateWithCString(NULL, id + 6, CF_UTF8) : NULL;
    const struct uttype *t = type_named(id);
    const char *tags = t ? tags_of(t, c) : "";
    return *tags ? d_CFStringCreateWithBytes(NULL, (const uint8_t *)tags, (CFIndex)strcspn(tags, " "), CF_UTF8, 0) : NULL;
}
DX_FN(UTTypeCopyPreferredTagWithClass);
static struct cf_array *d_UTTypeCreateAllIdentifiersForTag(const struct cf_string *class, const struct cf_string *tag,
                                                           const struct cf_string *conforming) {
    char c[64], t[256], to[256];
    const void *found[16];
    CFIndex n = 0;
    if (!text(class, c, sizeof c) || !text(tag, t, sizeof t) || !*t) return NULL;
    const char *want = text(conforming, to, sizeof to);
    for (size_t i = 0; i < COUNT(uttypes) && n < 16; i++)
        if (has(tags_of(&uttypes[i], c), t) && (!want || conforms(uttypes[i].id, want))) found[n++] = constant(uttypes[i].id);
    for (const struct uttype *d = declared_types(); d->id && n < 16; d++)
        if (type_named(d->id) == d && has(tags_of(d, c), t) && (!want || conforms(d->id, want))) found[n++] = constant(d->id);
    if (!n) {
        char made[600];
        snprintf(made, sizeof made, DYNAMIC "%c.%s%s%s", !strcmp(c, "public.filename-extension") ? 'e' : 'm', t,
                 want ? CONFORMING : "", want ? want : "");
        found[n++] = constant(made);
    }
    return d_CFArrayCreate(NULL, found, n, &d_kCFTypeArrayCallBacks);
}
DX_FN(UTTypeCreateAllIdentifiersForTag);
static const void *d_UTTypeCreatePreferredIdentifierForTag(const struct cf_string *class, const struct cf_string *tag,
                                                           const struct cf_string *conforming) {
    struct cf_array *all = d_UTTypeCreateAllIdentifiersForTag(class, tag, conforming);
    const void *first = all ? d_CFRetain(d_CFArrayGetValueAtIndex(all, 0)) : NULL;
    d_CFRelease(all);
    return first;
}
DX_FN(UTTypeCreatePreferredIdentifierForTag);
static struct cf_string *d_UTTypeCopyDescription(const struct cf_string *type) {
    char id[256];
    const struct uttype *t = type_named(text(type, id, sizeof id));
    return t ? d_CFStringCreateWithCString(NULL, t->description, CF_UTF8) : NULL;
}
DX_FN(UTTypeCopyDescription);
static const void *d_UTTypeCopyDeclaration(const struct cf_string *type) {
    char id[256];
    const struct uttype *t = type_named(text(type, id, sizeof id));
    if (!t) return NULL;
    const void *said = msg(dx_objc_lookup_class("UTType"), "_bnDeclaration:", type);
    if (said) return d_CFRetain(said);
    const void *classes[] = {d_kUTTagClassFilenameExtension, d_kUTTagClassMIMEType}, *tags[] = {list_of(t->extensions), list_of(t->mimes)};
    const void *spec = d_CFDictionaryCreate(NULL, classes, tags, 2, &d_kCFTypeDictionaryKeyCallBacks, &d_kCFTypeDictionaryValueCallBacks);
    const void *keys[] = {d_kUTTypeIdentifierKey, d_kUTTypeDescriptionKey, d_kUTTypeConformsToKey, d_kUTTypeTagSpecificationKey};
    const void *values[] = {constant(t->id), constant(t->description), list_of(t->parents), spec};
    const void *made = d_CFDictionaryCreate(NULL, keys, values, 4, &d_kCFTypeDictionaryKeyCallBacks, &d_kCFTypeDictionaryValueCallBacks);
    d_CFRelease(tags[0]);
    d_CFRelease(tags[1]);
    d_CFRelease(spec);
    d_CFRelease(values[2]);
    return made;
}
DX_FN(UTTypeCopyDeclaration);
static const void *d_UTTypeCopyDeclaringBundleURL(const struct cf_string *type) {
    const void *url = type ? msg(dx_objc_lookup_class("UTType"), "_bnDeclaringBundle:", type) : NULL;
    return url ? d_CFRetain(url) : NULL;
}
DX_FN(UTTypeCopyDeclaringBundleURL);
static struct cf_string *d_UTCreateStringForOSType(uint32_t code) {
    uint8_t c[4] = {(uint8_t)(code >> 24), (uint8_t)(code >> 16), (uint8_t)(code >> 8), (uint8_t)code};
    return d_CFStringCreateWithBytes(NULL, c, 4, 0 /* Mac Roman */, 0);
}
DX_FN(UTCreateStringForOSType);
static uint32_t d_UTGetOSTypeFromString(const struct cf_string *s) {
    char c[8] = "";
    if (!s || !d_CFStringGetCString(CF_STR(s), c, sizeof c, 0) || strlen(c) != 4) return 0;
    return (uint32_t)(uint8_t)c[0] << 24 | (uint32_t)(uint8_t)c[1] << 16 | (uint32_t)(uint8_t)c[2] << 8 | (uint8_t)c[3];
}
DX_FN(UTGetOSTypeFromString);

/* ---- Launch Services ---- */

/* Where the extension begins in a name; ULONG_MAX when it has none. */
static OSStatus d_LSGetExtensionInfo(unsigned long n, const uint16_t *name, unsigned long *start) {
    if (!start || (n && !name)) return paramErr;
    *start = ULONG_MAX;
    for (unsigned long i = n; i > 1; i--) {
        uint16_t c = name[i - 1];
        if (c == '/' || c == ' ') break;
        if (c == '.') {
            if (i < n) *start = i;
            break;
        }
    }
    return noErr;
}
DX_FN(LSGetExtensionInfo);

static const void *retained(const void *object) { return object ? d_CFRetain(object) : NULL; }
static const void *application_for(const void *url) { return retained(msg(workspace(), "URLForApplicationToOpenURL:", url)); }
static OSStatus d_LSOpenCFURLRef(const void *url, const void **launched) {
    if (launched) *launched = NULL;
    if (!url) return paramErr;
    if (!(uint8_t)(uintptr_t)msg(workspace(), "openURL:", url)) return kLSApplicationNotFoundErr;
    if (launched) *launched = application_for(url);
    return noErr;
}
DX_FN(LSOpenCFURLRef);
struct launch_spec {
    const void *app, *items;
    const void *params;
    uint32_t flags;
    void *async;
};
static OSStatus d_LSOpenFromURLSpec(const struct launch_spec *spec, const void **launched) {
    if (launched) *launched = NULL;
    if (!spec) return paramErr;
    CFIndex n = spec->items ? d_CFArrayGetCount(spec->items) : 0;
    if (!n) return spec->app ? d_LSOpenCFURLRef(spec->app, launched) : paramErr;
    if (spec->app) return kLSApplicationNotFoundErr; /* the opener picks the application; none can be chosen for it */
    OSStatus status = noErr;
    for (CFIndex i = 0; i < n && !status; i++) status = d_LSOpenCFURLRef(d_CFArrayGetValueAtIndex(spec->items, i), NULL);
    return status;
}
DX_FN(LSOpenFromURLSpec);
static const void *no_application(struct cf_error **error) {
    if (error) *error = (struct cf_error *)msg(dx_objc_lookup_class("NSError"), "alloc", NULL);
    if (error && *error) {
        id (*init)(id, dx_sel, const void *, long, const void *) =
            (id (*)(id, dx_sel, const void *, long, const void *))dx_registry_lookup("_objc_msgSend");
        *error = init(*error, dx_sel_register("initWithDomain:code:userInfo:"), constant("NSOSStatusErrorDomain"), kLSApplicationNotFoundErr, NULL);
    }
    return NULL;
}
static const void *d_LSCopyDefaultApplicationURLForURL(const void *url, uint32_t roles, struct cf_error **error) {
    (void)roles;
    if (error) *error = NULL;
    const void *app = url ? application_for(url) : NULL;
    return app ? app : no_application(error);
}
DX_FN(LSCopyDefaultApplicationURLForURL);
/* The host's associations are by file, not by type, so no application claims one. */
static const void *d_LSCopyDefaultApplicationURLForContentType(const void *type, uint32_t roles, struct cf_error **error) {
    (void)type; (void)roles;
    return no_application(error);
}
DX_FN(LSCopyDefaultApplicationURLForContentType);
static const void *d_LSCopyApplicationURLsForBundleIdentifier(const void *identifier, struct cf_error **error) {
    if (error) *error = NULL;
    const void *app = identifier ? msg(workspace(), "URLForApplicationWithBundleIdentifier:", identifier) : NULL;
    return app ? retained(msg(dx_objc_lookup_class("NSArray"), "arrayWithObject:", app)) : no_application(error);
}
DX_FN(LSCopyApplicationURLsForBundleIdentifier);
/* No application is registered for a scheme, and none can be made the default. */
static const void *d_LSCopyDefaultHandlerForURLScheme(const void *scheme) { (void)scheme; return NULL; }
DX_FN(LSCopyDefaultHandlerForURLScheme);
static const void *d_LSCopyAllHandlersForURLScheme(const void *scheme) { (void)scheme; return NULL; }
DX_FN(LSCopyAllHandlersForURLScheme);
static OSStatus d_LSGetApplicationForInfo(uint32_t type, uint32_t creator, const void *extension, uint32_t roles, void *ref, const void **url) {
    (void)type; (void)creator; (void)extension; (void)roles;
    if (ref) memset(ref, 0, 80);
    if (url) *url = NULL;
    return kLSApplicationNotFoundErr;
}
DX_FN(LSGetApplicationForInfo);

/* ---- file references ---- */

struct fs_ref { uint32_t magic, number; uint8_t rest[72]; };
_Static_assert(sizeof(struct fs_ref) == 80, "FSRef is 80 bytes");
#define REF_MAGIC 0x42465352u

static pthread_mutex_t paths_lock = PTHREAD_MUTEX_INITIALIZER;
/* A reference is to a file, not to its name: once another file has the
 * name, or none does, the reference no longer resolves. */
static struct place { char *path; dev_t device; ino_t inode; } *places;
static uint32_t place_count;

static OSStatus make_ref(const char *path, struct fs_ref *out) {
    char full[PATH_MAX];
    if (!path || !out) return paramErr;
    /* The file itself must exist, but a link stays a link. */
    char *copy = strdup(path), *slash = copy ? strrchr(copy, '/') : NULL;
    struct stat st;
    OSStatus status = !copy ? memFullErr : lstat(path, &st) ? fnfErr : noErr;
    if (!status && slash && slash[1] && strcmp(slash + 1, ".") && strcmp(slash + 1, "..")) {
        *slash = 0;
        if (!realpath(slash == copy ? "/" : copy, full)) status = dirNFErr;
        else if (snprintf(full + strlen(full), sizeof full - strlen(full), "%s%s", strcmp(full, "/") ? "/" : "", slash + 1) >= PATH_MAX) status = paramErr;
    } else if (!status && (!realpath(path, full) || stat(full, &st))) {
        status = fnfErr;
    }
    free(copy);
    if (status) return status;
    pthread_mutex_lock(&paths_lock);
    uint32_t i = 0;
    while (i < place_count && (places[i].device != st.st_dev || places[i].inode != st.st_ino || strcmp(places[i].path, full))) i++;
    if (i == place_count) {
        struct place *more = place_count % 64 ? places : realloc(places, (place_count + 64) * sizeof *places);
        char *kept = strdup(full);
        if (more) places = more;
        if (more && kept) places[place_count++] = (struct place){kept, st.st_dev, st.st_ino};
        else { free(kept); status = memFullErr; }
    }
    pthread_mutex_unlock(&paths_lock);
    if (!status) *out = (struct fs_ref){REF_MAGIC, i, {0}};
    return status;
}
static const char *path_of(const struct fs_ref *ref) {
    if (!ref || ref->magic != REF_MAGIC) return NULL;
    pthread_mutex_lock(&paths_lock);
    struct place p = ref->number < place_count ? places[ref->number] : (struct place){0};
    pthread_mutex_unlock(&paths_lock);
    struct stat st;
    return p.path && !lstat(p.path, &st) && st.st_dev == p.device && st.st_ino == p.inode ? p.path : NULL;
}
static OSStatus d_FSPathMakeRef(const char *path, struct fs_ref *ref, Boolean *dir) {
    struct stat st;
    OSStatus status = make_ref(path, ref);
    if (!status && dir) *dir = !stat(path, &st) && S_ISDIR(st.st_mode);
    return status;
}
DX_FN(FSPathMakeRef);
static OSStatus d_FSPathMakeRefWithOptions(const char *path, uint32_t options, struct fs_ref *ref, Boolean *dir) {
    char full[PATH_MAX];
    /* Links are followed unless option 1 says not to. */
    return d_FSPathMakeRef(options & 1 || !path || !realpath(path, full) ? path : full, ref, dir);
}
DX_FN(FSPathMakeRefWithOptions);
static OSStatus d_FSRefMakePath(const struct fs_ref *ref, char *out, uint32_t size) {
    const char *p = path_of(ref);
    if (!p || !out) return p ? paramErr : fnfErr;
    if (strlen(p) >= size) return -2110; /* pathTooLongErr */
    strcpy(out, p);
    return noErr;
}
DX_FN(FSRefMakePath);
static OSErr d_FSCompareFSRefs(const struct fs_ref *a, const struct fs_ref *b) {
    const char *x = path_of(a), *y = path_of(b);
    return !x || !y ? paramErr : strcmp(x, y) ? errFSRefsDifferent : noErr;
}
DX_FN(FSCompareFSRefs);
typedef Boolean (*url_to_path)(const void *, Boolean, uint8_t *, CFIndex);
typedef const void *(*path_to_url)(const void *, const uint8_t *, CFIndex, Boolean);
static Boolean d_CFURLGetFSRef(const void *url, struct fs_ref *ref) {
    char path[PATH_MAX];
    static url_to_path get;
    if (!get) get = (url_to_path)dx_registry_lookup("_CFURLGetFileSystemRepresentation");
    return url && ref && get(url, 1, (uint8_t *)path, sizeof path) && !make_ref(path, ref);
}
DX_FN(CFURLGetFSRef);
static const void *url_for(const char *path) {
    struct stat st;
    static path_to_url make;
    if (!make) make = (path_to_url)dx_registry_lookup("_CFURLCreateFromFileSystemRepresentation");
    return make(NULL, (const uint8_t *)path, (CFIndex)strlen(path), !stat(path, &st) && S_ISDIR(st.st_mode));
}
static const void *d_CFURLCreateFromFSRef(const void *allocator, const struct fs_ref *ref) {
    (void)allocator;
    const char *p = path_of(ref);
    return p ? url_for(p) : NULL;
}
DX_FN(CFURLCreateFromFSRef);

#define CODE(a, b, c, d) ((uint32_t)(a) << 24 | (uint32_t)(b) << 16 | (uint32_t)(c) << 8 | (uint32_t)(d))
static OSErr d_FSFindFolder(int16_t volume, uint32_t type, Boolean create, struct fs_ref *ref) {
    static const struct { uint32_t code; const char *home, *shared; } folders[] = {
        {CODE('p', 'r', 'e', 'f'), "Library/Preferences", "/Library/Preferences"},
        {CODE('a', 's', 'u', 'p'), "Library/Application Support", "/Library/Application Support"},
        {CODE('c', 'a', 'c', 'h'), "Library/Caches", "/Library/Caches"},
        {CODE('d', 'e', 's', 'k'), "Desktop", NULL}, {CODE('s', 'd', 's', 'k'), "Desktop", NULL},
        {CODE('d', 'o', 'c', 's'), "Documents", NULL}, {CODE('d', 'o', 'w', 'n'), "Downloads", NULL},
        {CODE(0xb5, 'd', 'o', 'c'), "Music", NULL}, {CODE('p', 'd', 'o', 'c'), "Pictures", NULL}, {CODE('m', 'd', 'o', 'c'), "Movies", NULL},
        {CODE('c', 'u', 's', 'r'), "", NULL}, {CODE('d', 'l', 'i', 'b'), "Library", "/Library"}, {CODE('l', 'o', 'g', 's'), "Library/Logs", "/Library/Logs"},
        {CODE('f', 'o', 'n', 't'), "Library/Fonts", "/Library/Fonts"}, {CODE('t', 'r', 's', 'h'), ".Trash", NULL},
        {CODE('c', 'm', 'p', 'd'), "Library/Audio/Plug-Ins/Components", "/Library/Audio/Plug-Ins/Components"},
        {CODE('a', 'p', 'p', 's'), "Applications", "/Applications"}, {CODE('t', 'e', 'm', 'p'), NULL, "/tmp"}, {CODE('r', 'o', 'o', 't'), NULL, "/"},
        {CODE('u', 's', 'r', 's'), NULL, "/Users"}, {CODE('s', 'd', 'a', 't'), NULL, "/Users/Shared"}};
    for (size_t i = 0; i < COUNT(folders); i++) {
        if (folders[i].code != type) continue;
        char path[PATH_MAX];
        const char *home = getenv("HOME");
        bool shared = !folders[i].home || (volume != -32763 && volume != -32768 && folders[i].shared); /* user domain, boot disk */
        if (shared) snprintf(path, sizeof path, "%s", folders[i].shared);
        else snprintf(path, sizeof path, "%s%s%s", home ? home : "", *folders[i].home ? "/" : "", folders[i].home);
        if (create)
            for (char *p = path + 1; *p; p++) {
                char c = p[1];
                if (c && c != '/') continue;
                p[1] = 0;
                mkdir(path, 0755);
                p[1] = c;
                if (!c) break;
            }
        return (OSErr)make_ref(path, ref);
    }
    return dirNFErr;
}
DX_FN(FSFindFolder);
static OSErr d_FSResolveAliasFile(struct fs_ref *ref, Boolean chains, Boolean *dir, Boolean *aliased) {
    (void)chains;
    char full[PATH_MAX];
    struct stat st;
    const char *p = path_of(ref);
    if (dir) *dir = 0;
    if (aliased) *aliased = 0;
    if (!p || stat(p, &st) || !realpath(p, full)) return fnfErr;
    if (dir) *dir = S_ISDIR(st.st_mode);
    if (aliased) *aliased = strcmp(p, full) != 0;
    return (OSErr)make_ref(full, ref);
}
DX_FN(FSResolveAliasFile);
/* The volumes are the host's root alone: its details are not kept, only its name and place. */
static OSErr d_FSGetVolumeInfo(int16_t volume, unsigned long index, int16_t *actual, uint32_t which, void *info, uint16_t *name, struct fs_ref *root) {
    static const char title[] = "Macintosh HD";
    if (index > 1 || (!index && volume && volume != -100)) return nsvErr;
    if (which && info) return paramErr;
    if (actual) *actual = -100;
    if (name) {
        name[0] = sizeof title - 1;
        for (size_t i = 0; i + 1 < sizeof title; i++) name[i + 1] = (uint16_t)title[i];
    }
    return root ? (OSErr)make_ref("/", root) : noErr;
}
DX_FN(FSGetVolumeInfo);
/* No volume's device or abilities are known. */
static OSStatus d_FSGetVolumeParms(int16_t volume, void *info, size_t size) {
    if (info) memset(info, 0, size);
    return volume && volume != -100 ? nsvErr : paramErr;
}
DX_FN(FSGetVolumeParms);
#pragma pack(push, 2)
struct utc_time { uint16_t high; uint32_t low; uint16_t fraction; }; /* seconds since 1904 */
struct catalog_info {
    uint16_t flags;
    int16_t volume;
    uint32_t parent, node;
    uint8_t sharing, privileges, reserved[2];
    struct utc_time created, modified, changed, accessed, backed_up;
    uint32_t user, group;
    uint8_t reserved_access, access;
    uint16_t mode;
    void *security;
    uint8_t finder[32];
    uint64_t data_size, data_on_disk, resource_size, resource_on_disk;
    uint32_t valence, encoding;
};
#pragma pack(pop)
_Static_assert(sizeof(struct catalog_info) == 148, "FSCatalogInfo is 148 bytes");
static struct utc_time utc_time(struct timespec t) {
    uint64_t s = (uint64_t)t.tv_sec + 2082844800u;
    return (struct utc_time){(uint16_t)(s >> 32), (uint32_t)s, (uint16_t)((uint64_t)t.tv_nsec * 65536 / 1000000000)};
}
/* All that is known, whichever parts are asked for. FSSpecs are not made. */
static OSErr d_FSGetCatalogInfo(const struct fs_ref *ref, uint32_t which, struct catalog_info *info, uint16_t *name, void *spec, struct fs_ref *parent) {
    const char *p = path_of(ref);
    struct stat st;
    if (!p || lstat(p, &st)) return fnfErr;
    if (spec) return paramErr;
    const char *last = strrchr(p, '/');
    if (name) {
        const struct cf_string *text = d_CFStringCreateWithCString(NULL, p[1] ? last + 1 : "Macintosh HD", CF_UTF8);
        CFIndex n = text ? d_CFStringGetLength(text) : 0;
        if (n > 255) n = 255;
        name[0] = (uint16_t)n;
        if (n) d_CFStringGetCharacters(text, (CFRange){0, n}, name + 1);
        if (text) d_CFRelease(text);
    }
    if (which && info) {
        *info = (struct catalog_info){
            .flags = S_ISDIR(st.st_mode) ? 0x10 : 0, .volume = -100, .node = (uint32_t)st.st_ino,
            .created = utc_time(st.st_mtim), .modified = utc_time(st.st_mtim), .changed = utc_time(st.st_ctim), .accessed = utc_time(st.st_atim),
            .user = st.st_uid, .group = st.st_gid, .mode = (uint16_t)st.st_mode,
            .data_size = S_ISDIR(st.st_mode) ? 0 : (uint64_t)st.st_size, .data_on_disk = S_ISDIR(st.st_mode) ? 0 : (uint64_t)st.st_blocks * 512};
        info->access = (uint8_t)(!access(p, R_OK) << 2 | !access(p, W_OK) << 1 | !access(p, X_OK));
    }
    if (!parent) return noErr;
    char up[PATH_MAX];
    snprintf(up, sizeof up, "%.*s", last == p ? 1 : (int)(last - p), p);
    return p[1] ? (OSErr)make_ref(up, parent) : noErr;
}
DX_FN(FSGetCatalogInfo);

/* ---- Memory Manager ---- */

/* A handle points at a pointer to its block; the size is kept beside it. */
struct handle { char *block; long size; };
static __thread OSErr memory_error;

static struct handle *d_NewHandleClear(long size) {
    struct handle *h = size >= 0 ? malloc(sizeof *h) : NULL;
    if (h) *h = (struct handle){calloc(1, (size_t)size + 1), size};
    if (h && !h->block) { free(h); h = NULL; }
    memory_error = h ? noErr : memFullErr;
    return h;
}
DX_FN(NewHandleClear);
DX_EXPORT("_NewHandle", d_NewHandleClear);
static void d_DisposeHandle(struct handle *h) {
    if (h) free(h->block);
    free(h);
    memory_error = noErr;
}
DX_FN(DisposeHandle);
static long d_GetHandleSize(struct handle *h) {
    memory_error = h ? noErr : nilHandleErr;
    return h ? h->size : 0;
}
DX_FN(GetHandleSize);
static void d_SetHandleSize(struct handle *h, long size) {
    char *block = h && size >= 0 ? realloc(h->block, (size_t)size + 1) : NULL;
    memory_error = !h ? nilHandleErr : block ? noErr : memFullErr;
    if (block) *h = (struct handle){block, size};
}
DX_FN(SetHandleSize);
static void d_HLock(struct handle *h) { memory_error = h ? noErr : nilHandleErr; } /* blocks never move */
DX_FN(HLock);
DX_EXPORT("_HUnlock", d_HLock);
static OSErr d_PtrToHand(const void *from, struct handle **to, long size) {
    if (!to || size < 0 || (size && !from)) return memory_error = paramErr;
    if ((*to = d_NewHandleClear(size)) && size) memcpy((*to)->block, from, (size_t)size);
    return memory_error;
}
DX_FN(PtrToHand);
static OSErr d_PtrAndHand(const void *from, struct handle *to, long size) {
    if (!to || size < 0 || (size && !from)) return memory_error = to ? paramErr : nilHandleErr;
    long before = to->size;
    d_SetHandleSize(to, before + size);
    if (!memory_error && size) memcpy(to->block + before, from, (size_t)size);
    return memory_error;
}
DX_FN(PtrAndHand);
static OSErr d_HandToHand(struct handle **h) { return h && *h ? d_PtrToHand((*h)->block, h, (*h)->size) : (memory_error = nilHandleErr); }
DX_FN(HandToHand);
static void *d_NewPtrClear(long size) {
    void *p = size >= 0 ? calloc(1, (size_t)size + 1) : NULL;
    memory_error = p ? noErr : memFullErr;
    return p;
}
DX_FN(NewPtrClear);
DX_EXPORT("_NewPtr", d_NewPtrClear);
static void d_DisposePtr(void *p) { free(p); memory_error = noErr; }
DX_FN(DisposePtr);
static OSErr d_MemError(void) { return memory_error; }
DX_FN(MemError);

/* ---- the system ---- */

static OSErr d_Gestalt(uint32_t selector, int32_t *out) {
    char version[32] = "15.0";
    size_t n = sizeof version;
    int (*get)(const char *, void *, size_t *, void *, size_t) = (int (*)(const char *, void *, size_t *, void *, size_t))dx_registry_lookup("_sysctlbyname");
    int major = 15, minor = 0, bug = 0;
    if (!out) return paramErr;
    if (get) get("kern.osproductversion", version, &n, NULL, 0);
    sscanf(version, "%d.%d.%d", &major, &minor, &bug);
    switch (selector) {
    case CODE('s', 'y', 's', 'v'): *out = major > 10 ? 0x1090 : 0x1000 | minor << 4 | bug; return noErr; /* it stopped counting there */
    case CODE('s', 'y', 's', '1'): *out = major; return noErr;
    case CODE('s', 'y', 's', '2'): *out = minor; return noErr;
    case CODE('s', 'y', 's', '3'): *out = bug; return noErr;
    case CODE('r', 'a', 'm', ' '): case CODE('l', 'r', 'a', 'm'): {
        long long bytes = (long long)sysconf(_SC_PHYS_PAGES) * sysconf(_SC_PAGESIZE);
        *out = bytes > INT32_MAX ? INT32_MAX : (int32_t)bytes;
        return noErr;
    }
    case CODE('r', 'a', 'm', 'm'): *out = (int32_t)((long long)sysconf(_SC_PHYS_PAGES) * sysconf(_SC_PAGESIZE) >> 20); return noErr;
    case CODE('p', 'g', 's', 'z'): *out = 4096; return noErr;
    case CODE('s', 'y', 's', 'a'): *out = 10; return noErr; /* Intel */
    }
    *out = 0;
    return gestaltUndefSelectorErr;
}
DX_FN(Gestalt);

static const struct { OSStatus code; const char *name, *comment; } statuses[] = {
    {0, "noErr", "No error"}, {-4, "unimpErr", "Unimplemented core routine"}, {-35, "nsvErr", "No such volume"},
    {-36, "ioErr", "I/O error"}, {-43, "fnfErr", "File not found"}, {-47, "fBsyErr", "File is busy"}, {-48, "dupFNErr", "Duplicate filename"},
    {-50, "paramErr", "Error in user parameter list"}, {-54, "permErr", "Permissions error"}, {-61, "wrPermErr", "Write permissions error"},
    {-108, "memFullErr", "Not enough room in heap zone"}, {-109, "nilHandleErr", "Handle was NIL"}, {-120, "dirNFErr", "Directory not found"},
    {-128, "userCanceledErr", "User canceled"}, {-600, "procNotFound", "No eligible process with specified descriptor"},
    {-1708, "errAEEventNotHandled", "The Apple event was not handled"}, {-9874, "eventNotHandledErr", "The event was not handled"},
    {-10810, "kLSUnknownErr", "Unexpected internal error"}, {-10814, "kLSApplicationNotFoundErr", "No application claims the file"}};
static const char *d_GetMacOSStatusErrorString(OSStatus code) {
    for (size_t i = 0; i < COUNT(statuses); i++) if (statuses[i].code == code) return statuses[i].name;
    return "";
}
DX_FN(GetMacOSStatusErrorString);
static const char *d_GetMacOSStatusCommentString(OSStatus code) {
    for (size_t i = 0; i < COUNT(statuses); i++) if (statuses[i].code == code) return statuses[i].comment;
    return "";
}
DX_FN(GetMacOSStatusCommentString);

/* Absolute time counts nanoseconds, as it does on every Intel Mac. */
static uint64_t same_time(uint64_t t) { return t; }
DX_EXPORT("_AbsoluteToNanoseconds", same_time);
DX_EXPORT("_NanosecondsToAbsolute", same_time);
static uint64_t d_UpTime(void) {
    static uint64_t (*now)(void);
    if (!now) now = (uint64_t (*)(void))dx_registry_lookup("_mach_absolute_time");
    return now();
}
DX_FN(UpTime);
static void d_InstallDebugAssertOutputHandler(void *handler) { (void)handler; } /* nothing asserts through it */
DX_FN(InstallDebugAssertOutputHandler);

/* There are no Icon Services icons; callers draw their own or use NSWorkspace's. */
static OSErr d_GetIconRef(int16_t volume, uint32_t creator, uint32_t type, void **out) {
    (void)volume; (void)creator; (void)type;
    if (out) *out = NULL;
    return noSuchIconErr;
}
DX_FN(GetIconRef);
static OSErr d_ReleaseIconRef(void *icon) { return icon ? noSuchIconErr : paramErr; }
DX_FN(ReleaseIconRef);

/* ---- Carbon's event loop and full-screen modes ---- */

static uint32_t ui_mode, ui_options;
static OSStatus d_SetSystemUIMode(uint32_t mode, uint32_t options) {
    if (mode > 4) return paramErr;
    ui_mode = mode;
    ui_options = options;
    return noErr;
}
DX_FN(SetSystemUIMode);
static void d_GetSystemUIMode(uint32_t *mode, uint32_t *options) {
    if (mode) *mode = ui_mode;
    if (options) *options = ui_options;
}
DX_FN(GetSystemUIMode);
/* An event loop is its thread's run loop. */
static void *current_loop(void) {
    static void *(*get)(void);
    if (!get) get = (void *(*)(void))dx_global_lookup("_CFRunLoopGetCurrent");
    return get ? get() : NULL;
}
DX_EXPORT("_GetCurrentEventLoop", current_loop);
static void *main_loop(void) {
    static void *(*get)(void);
    if (!get) get = (void *(*)(void))dx_global_lookup("_CFRunLoopGetMain");
    return get ? get() : NULL;
}
DX_EXPORT("_GetMainEventLoop", main_loop);
static void *d_GetCFRunLoopFromEventLoop(void *loop) { return loop; }
DX_FN(GetCFRunLoopFromEventLoop);
/* Events reach a program through its NSApplication, never through this queue. */
static void *event_queue(void) {
    static char queue;
    return &queue;
}
DX_EXPORT("_GetMainEventQueue", event_queue);
DX_EXPORT("_GetCurrentEventQueue", event_queue);
static unsigned long d_GetNumEventsInQueue(void *queue) { return 0; }
DX_FN(GetNumEventsInQueue);

/* No other program reads this one's keys, secure or not. */
static int secure_input;
static OSStatus d_EnableSecureEventInput(void) {
    __atomic_add_fetch(&secure_input, 1, __ATOMIC_RELAXED);
    return 0;
}
DX_FN(EnableSecureEventInput);
static OSStatus d_DisableSecureEventInput(void) {
    if (__atomic_sub_fetch(&secure_input, 1, __ATOMIC_RELAXED) < 0) __atomic_store_n(&secure_input, 0, __ATOMIC_RELAXED);
    return 0;
}
DX_FN(DisableSecureEventInput);
static Boolean d_IsSecureEventInputEnabled(void) { return __atomic_load_n(&secure_input, __ATOMIC_RELAXED) > 0; }
DX_FN(IsSecureEventInputEnabled);

/* Apple events reach programs through NSAppleEventManager; a C handler is
 * accepted and not called. */
static OSErr d_AEInstallEventHandler(uint32_t class, uint32_t id, void *handler, long context, Boolean system) { return handler ? 0 : -50; }
DX_FN(AEInstallEventHandler);
static OSErr d_AERemoveEventHandler(uint32_t class, uint32_t id, void *handler, Boolean system) { return 0; }
DX_FN(AERemoveEventHandler);
static double d_GetCurrentEventTime(void) { return (double)d_UpTime() / 1e9; }
DX_FN(GetCurrentEventTime);
static double d_GetEventTime(void *event) { return event ? d_GetCurrentEventTime() : 0; }
DX_FN(GetEventTime);

/* ---- URL schemes and the zoom of the accessibility settings ---- */

/* Which application opens a scheme's URLs is the host's to say. */
static OSStatus d_LSSetDefaultHandlerForURLScheme(const struct cf_string *scheme, const struct cf_string *bundle) {
    return scheme && bundle ? kLSUnknownErr : paramErr;
}
DX_FN(LSSetDefaultHandlerForURLScheme);
static uint8_t d_UAZoomEnabled(void) { return 0; }
DX_FN(UAZoomEnabled);
static OSStatus d_UAZoomChangeFocus(const void *focus, const void *highlight, uint32_t type) { return 0; }
DX_FN(UAZoomChangeFocus);

/* ---- Launch Services by file reference ---- */

struct item_info { uint32_t flags, type, creator; const void *extension; };
static OSStatus d_LSCopyItemInfoForRef(const struct fs_ref *ref, uint32_t which, struct item_info *out) {
    enum { WantExtension = 1, PlainFile = 1, Package = 2, Application = 4, Container = 8, Invisible = 0x40 };
    const char *p = path_of(ref);
    struct stat st;
    if (!p || stat(p, &st)) return fnfErr;
    if (!out) return paramErr;
    *out = (struct item_info){0};
    const char *name = strrchr(p, '/') ? strrchr(p, '/') + 1 : p, *dot = strrchr(name, '.');
    if (dot == name || (dot && !dot[1])) dot = NULL;
    out->flags = !S_ISDIR(st.st_mode) ? PlainFile : dot && !strcmp(dot, ".app") ? Package | Application | Container : Container;
    if (*name == '.') out->flags |= Invisible;
    if (which & WantExtension && dot) out->extension = d_CFStringCreateWithCString(NULL, dot + 1, 0x08000100 /* UTF-8 */);
    return noErr;
}
DX_FN(LSCopyItemInfoForRef);
static OSStatus d_LSCopyDisplayNameForRef(const struct fs_ref *ref, const void **out) {
    const char *p = path_of(ref);
    if (!out) return paramErr;
    *out = NULL;
    if (!p) return fnfErr;
    const char *name = strrchr(p, '/') && p[1] ? strrchr(p, '/') + 1 : p;
    *out = d_CFStringCreateWithCString(NULL, name, 0x08000100 /* UTF-8 */);
    return *out ? noErr : memFullErr;
}
DX_FN(LSCopyDisplayNameForRef);
static OSErr d_FSResolveAliasFileWithMountFlags(struct fs_ref *ref, Boolean chains, Boolean *dir, Boolean *aliased, unsigned long flags) {
    (void)flags;
    return d_FSResolveAliasFile(ref, chains, dir, aliased);
}
DX_FN(FSResolveAliasFileWithMountFlags);
static OSStatus d_LSOpenURLsWithRole(const void *urls, uint32_t roles, const void *event, const void *params, void *processes, CFIndex limit) {
    (void)roles; (void)event; (void)params;
    if (processes && limit > 0) memset(processes, 0, 8 * (size_t)limit);
    CFIndex n = urls ? d_CFArrayGetCount(urls) : 0;
    OSStatus status = n ? noErr : paramErr;
    for (CFIndex i = 0; i < n && !status; i++) status = d_LSOpenCFURLRef(d_CFArrayGetValueAtIndex(urls, i), NULL);
    return status;
}
DX_FN(LSOpenURLsWithRole);
static const void *d_CSCopyMachineName(void) {
    char name[256] = "";
    gethostname(name, sizeof name - 1);
    char *dot = strchr(name, '.');
    if (dot) *dot = 0;
    return d_CFStringCreateWithCString(NULL, name, 0x08000100 /* UTF-8 */);
}
DX_FN(CSCopyMachineName);
