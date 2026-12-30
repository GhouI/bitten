/* CoreServices calls Mac programs still make from C: uniform type
 * identifiers, Launch Services lookups, Memory Manager handles, Gestalt,
 * status names, and Carbon's event loop accessors. */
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
#include "carbon.h"
#include "dx_objc.h"
#include "uttypes.h"

typedef void *id;
enum {
    nilHandleErr = -109, gestaltUndefSelectorErr = -5551,
    kLSUnknownErr = -10810, kLSApplicationNotFoundErr = -10814,
};
#define COUNT(a) (sizeof(a) / sizeof *(a))

static const void *constant(const char *s) { return d___CFStringMakeConstantString(s); }
static const void *msg(const void *target, const char *sel, const void *arg) {
    static const void *(*send)(const void *, dx_sel, const void *);
    if (!send) send = (const void *(*)(const void *, dx_sel, const void *))dx_registry_lookup("_objc_msgSend");
    return send && target ? send(target, dx_sel_register(sel), arg) : NULL;
}
static const void *msg_roles(const void *target, const char *sel, const void *arg, uint32_t roles) {
    static const void *(*send)(const void *, dx_sel, const void *, uint32_t);
    if (!send) send = (const void *(*)(const void *, dx_sel, const void *, uint32_t))dx_registry_lookup("_objc_msgSend");
    return send && target ? send(target, dx_sel_register(sel), arg, roles) : NULL;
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

/* The applications there are, and what each opens, are NSWorkspace's to say. */
static const void *retained(const void *object) { return object ? d_CFRetain(object) : NULL; }
static const void *first_of(const void *all) { return all && d_CFArrayGetCount(all) ? d_CFRetain(d_CFArrayGetValueAtIndex(all, 0)) : NULL; }
static const void *some_of(const void *all) { return all && d_CFArrayGetCount(all) ? d_CFRetain(all) : NULL; }
static const void *applications_for(const void *url, uint32_t roles) { return url ? msg_roles(workspace(), "_bn_applicationsForURL:roles:", url, roles) : NULL; }
static const void *applications_for_type(const void *type, uint32_t roles) {
    return type ? msg_roles(workspace(), "_bn_applicationsForType:roles:", type, roles) : NULL;
}
enum { AllRoles = 0xffffffff };
static const void *application_for(const void *url) { return first_of(applications_for(url, AllRoles)); }
struct launch_spec {
    const void *app, *items;
    const void *params;
    uint32_t flags;
    void *async;
};
/* The flags are NSWorkspaceLaunchOptions' own. */
static OSStatus d_LSOpenFromURLSpec(const struct launch_spec *spec, const void **launched) {
    typedef const void *(*open_one)(const void *, dx_sel, const void *, unsigned long, const void *, void *);
    typedef const void *(*open_with)(const void *, dx_sel, const void *, const void *, unsigned long, const void *, void *);
    void *send = dx_registry_lookup("_objc_msgSend");
    if (launched) *launched = NULL;
    CFIndex n = spec && spec->items ? d_CFArrayGetCount(spec->items) : 0;
    if (!spec || (!n && !spec->app)) return paramErr;
    const void *running = NULL;
    if (!workspace()) return kLSApplicationNotFoundErr;
    if (spec->app)
        running = ((open_with)send)(workspace(), dx_sel_register("openURLs:withApplicationAtURL:options:configuration:error:"),
                                    spec->items, spec->app, spec->flags, NULL, NULL);
    for (CFIndex i = 0; !spec->app && i < n; i++) {
        running = ((open_one)send)(workspace(), dx_sel_register("openURL:options:configuration:error:"), d_CFArrayGetValueAtIndex(spec->items, i),
                                   spec->flags, NULL, NULL);
        if (!running) break;
    }
    if (!running) return kLSApplicationNotFoundErr;
    if (launched) {
        const void *url = spec->app ? NULL : d_CFArrayGetValueAtIndex(spec->items, 0);
        *launched = spec->app ? retained(spec->app) : application_for(url);
        const void *extension = url && !*launched ? msg(url, "pathExtension", NULL) : NULL;
        if (extension && d_CFEqual(extension, constant("app"))) *launched = d_CFRetain(url);
    }
    return noErr;
}
DX_FN(LSOpenFromURLSpec);
static OSStatus d_LSOpenCFURLRef(const void *url, const void **launched) {
    if (launched) *launched = NULL;
    if (!url) return paramErr;
    struct launch_spec spec = {.items = d_CFArrayCreate(NULL, &url, 1, &d_kCFTypeArrayCallBacks)};
    OSStatus status = d_LSOpenFromURLSpec(&spec, launched);
    d_CFRelease(spec.items);
    return status;
}
DX_FN(LSOpenCFURLRef);
static const void *no_application(struct cf_error **error) {
    if (error) *error = (struct cf_error *)msg(dx_objc_lookup_class("NSError"), "alloc", NULL);
    if (error && *error) {
        id (*init)(id, dx_sel, const void *, long, const void *) =
            (id (*)(id, dx_sel, const void *, long, const void *))dx_registry_lookup("_objc_msgSend");
        *error = init(*error, dx_sel_register("initWithDomain:code:userInfo:"), constant("NSOSStatusErrorDomain"), kLSApplicationNotFoundErr, NULL);
    }
    return NULL;
}
static const void *found_or(const void *found, struct cf_error **error) {
    if (error) *error = NULL;
    return found ? found : no_application(error);
}
static const void *d_LSCopyDefaultApplicationURLForURL(const void *url, uint32_t roles, struct cf_error **error) {
    return found_or(first_of(applications_for(url, roles)), error);
}
DX_FN(LSCopyDefaultApplicationURLForURL);
static const void *d_LSCopyDefaultApplicationURLForContentType(const void *type, uint32_t roles, struct cf_error **error) {
    return found_or(first_of(applications_for_type(type, roles)), error);
}
DX_FN(LSCopyDefaultApplicationURLForContentType);
static const void *d_LSCopyApplicationURLsForURL(const void *url, uint32_t roles) { return some_of(applications_for(url, roles)); }
DX_FN(LSCopyApplicationURLsForURL);
static const void *d_LSCopyApplicationURLsForBundleIdentifier(const void *identifier, struct cf_error **error) {
    return found_or(identifier ? some_of(msg(workspace(), "URLsForApplicationsWithBundleIdentifier:", identifier)) : NULL, error);
}
DX_FN(LSCopyApplicationURLsForBundleIdentifier);
static const void *handlers_for_type(const void *type, uint32_t roles) {
    return type ? msg_roles(workspace(), "_bn_identifiersForType:roles:", type, roles) : NULL;
}
static const void *handlers_for_scheme(const void *scheme) { return scheme ? msg(workspace(), "_bn_identifiersForScheme:", scheme) : NULL; }
static const void *d_LSCopyDefaultHandlerForURLScheme(const void *scheme) { return first_of(handlers_for_scheme(scheme)); }
DX_FN(LSCopyDefaultHandlerForURLScheme);
static const void *d_LSCopyAllHandlersForURLScheme(const void *scheme) { return some_of(handlers_for_scheme(scheme)); }
DX_FN(LSCopyAllHandlersForURLScheme);
static const void *d_LSCopyDefaultRoleHandlerForContentType(const void *type, uint32_t roles) { return first_of(handlers_for_type(type, roles)); }
DX_FN(LSCopyDefaultRoleHandlerForContentType);
static const void *d_LSCopyAllRoleHandlersForContentType(const void *type, uint32_t roles) { return some_of(handlers_for_type(type, roles)); }
DX_FN(LSCopyAllRoleHandlersForContentType);

/* Gives an application found, which is let go, as a file reference and a URL. */
static OSStatus give_application(const void *app, struct fs_ref *ref, const void **url) {
    Boolean (*to_ref)(const void *, struct fs_ref *) = dx_registry_lookup("_CFURLGetFSRef");
    if (ref) memset(ref, 0, sizeof *ref);
    if (url) *url = NULL;
    if (!app) return kLSApplicationNotFoundErr;
    if (ref && to_ref) to_ref(app, ref);
    if (url) *url = app;
    else d_CFRelease(app);
    return noErr;
}
static const void *type_for_tag(const void *class, const void *tag) {
    return tag ? d_UTTypeCreatePreferredIdentifierForTag(class, tag, NULL) : NULL;
}
static OSStatus d_LSCopyApplicationForMIMEType(const void *mime, uint32_t roles, const void **out) {
    if (out) *out = NULL;
    if (!mime || !out) return paramErr;
    const void *type = type_for_tag(d_kUTTagClassMIMEType, mime);
    OSStatus status = give_application(first_of(applications_for_type(type, roles)), NULL, out);
    if (type) d_CFRelease(type);
    return status;
}
DX_FN(LSCopyApplicationForMIMEType);
/* Files here have no type or creator codes, so only the extension counts. */
static OSStatus d_LSGetApplicationForInfo(uint32_t code, uint32_t creator, const void *extension, uint32_t roles, struct fs_ref *ref, const void **url) {
    (void)code; (void)creator;
    const void *type = type_for_tag(d_kUTTagClassFilenameExtension, extension);
    OSStatus status = give_application(first_of(applications_for_type(type, roles)), ref, url);
    if (type) d_CFRelease(type);
    return status;
}
DX_FN(LSGetApplicationForInfo);
static OSStatus d_LSGetApplicationForURL(const void *item, uint32_t roles, struct fs_ref *ref, const void **url) {
    return item ? give_application(first_of(applications_for(item, roles)), ref, url) : paramErr;
}
DX_FN(LSGetApplicationForURL);
static OSStatus d_LSFindApplicationForInfo(uint32_t creator, const void *identifier, const void *name, struct fs_ref *ref, const void **url) {
    (void)creator;
    const void *app = identifier ? msg(workspace(), "URLForApplicationWithBundleIdentifier:", identifier) : NULL;
    if (!app && name) app = msg(workspace(), "_bn_applicationNamed:", name);
    return give_application(retained(app), ref, url);
}
DX_FN(LSFindApplicationForInfo);
static OSStatus d_LSCanURLAcceptURL(const void *item, const void *target, uint32_t roles, uint32_t flags, Boolean *accepts) {
    typedef Boolean (*asks)(const void *, dx_sel, const void *, const void *, uint32_t);
    (void)flags;
    if (!item || !target || !accepts) return paramErr;
    asks ask = (asks)dx_registry_lookup("_objc_msgSend");
    *accepts = workspace() && ask(workspace(), dx_sel_register("_bn_application:opensURL:roles:"), target, item, roles);
    return noErr;
}
DX_FN(LSCanURLAcceptURL);
static OSStatus d_LSCopyKindStringForTypeInfo(uint32_t code, uint32_t creator, const void *extension, const void **out) {
    (void)code; (void)creator;
    if (!out) return paramErr;
    const void *type = type_for_tag(d_kUTTagClassFilenameExtension, extension);
    *out = type ? d_UTTypeCopyDescription(type) : NULL;
    if (type) d_CFRelease(type);
    return *out ? noErr : kLSApplicationNotFoundErr;
}
DX_FN(LSCopyKindStringForTypeInfo);

/* ---- Memory Manager ---- */

/* A handle points at a pointer to its block; the size is kept beside it. */
static __thread OSErr memory_error;

struct handle *d_NewHandleClear(long size) {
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

/* ---- URL schemes and the zoom of the accessibility settings ---- */

/* Which application opens a scheme's URLs is the host's to say. */
static OSStatus d_LSSetDefaultHandlerForURLScheme(const struct cf_string *scheme, const struct cf_string *bundle) {
    return scheme && bundle ? kLSUnknownErr : paramErr;
}
DX_FN(LSSetDefaultHandlerForURLScheme);
/* So is which opens a type's files. */
static OSStatus d_LSSetDefaultRoleHandlerForContentType(const struct cf_string *type, uint32_t role, const struct cf_string *bundle) {
    return type && bundle ? kLSUnknownErr : paramErr;
}
DX_FN(LSSetDefaultRoleHandlerForContentType);
static uint8_t d_UAZoomEnabled(void) { return 0; }
DX_FN(UAZoomEnabled);
static OSStatus d_UAZoomChangeFocus(const void *focus, const void *highlight, uint32_t type) { return 0; }
DX_FN(UAZoomChangeFocus);

/* ---- Launch Services by file reference ---- */

struct item_info { uint32_t flags, type, creator; const void *extension; };
static OSStatus d_LSCopyItemInfoForRef(const struct fs_ref *ref, uint32_t which, struct item_info *out) {
    enum { WantExtension = 1, PlainFile = 1, Package = 2, Application = 4, Container = 8, Invisible = 0x40 };
    const char *p = carbon_path_of(ref);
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
    const char *p = carbon_path_of(ref);
    if (!out) return paramErr;
    *out = NULL;
    if (!p) return fnfErr;
    const char *name = strrchr(p, '/') && p[1] ? strrchr(p, '/') + 1 : p;
    *out = d_CFStringCreateWithCString(NULL, name, 0x08000100 /* UTF-8 */);
    return *out ? noErr : memFullErr;
}
DX_FN(LSCopyDisplayNameForRef);
#define LS_ITEMS(X) \
    X(ContentType) X(FileType) X(FileCreator) X(Extension) X(DisplayName) X(DisplayKind) X(RoleHandlerDisplayName) X(IsInvisible) \
    X(ExtensionIsHidden) X(QuarantineProperties)
#define LS_ITEM(name) static const void *d_kLSItem##name; DX_EXPORT("_kLSItem" #name, &d_kLSItem##name);
LS_ITEMS(LS_ITEM)
#undef LS_ITEM
__attribute__((constructor)) static void name_item_attributes(void) {
#define LS_ITEM(name) d_kLSItem##name = constant("LSItem" #name);
    LS_ITEMS(LS_ITEM)
#undef LS_ITEM
}
static const void *resource_value(const void *url, const char *key) {
    const void *value = NULL;
    const struct cf_string *const *name = dx_registry_lookup(key);
    Boolean (*copy)(const void *, const void *, const void *, struct cf_error **) = dx_registry_lookup("_CFURLCopyResourcePropertyForKey");
    if (name && copy) copy(url, *name, &value, NULL);
    return value;
}
static const void *url_of_ref(const struct fs_ref *ref) {
    const void *(*make)(const void *, const struct fs_ref *) = dx_registry_lookup("_CFURLCreateFromFSRef");
    return ref ? make(NULL, ref) : NULL;
}
/* Files here have no old type and creator codes. */
static OSStatus d_LSCopyItemAttribute(const struct fs_ref *ref, uint32_t roles, const struct cf_string *name, const void **out) {
    enum { attributeNotFound = -10662 };
    static const struct { const void *const *name; const char *key; } same[] = {
        {&d_kLSItemContentType, "_kCFURLTypeIdentifierKey"}, {&d_kLSItemDisplayName, "_kCFURLLocalizedNameKey"},
        {&d_kLSItemDisplayKind, "_kCFURLLocalizedTypeDescriptionKey"}, {&d_kLSItemIsInvisible, "_kCFURLIsHiddenKey"},
        {&d_kLSItemExtensionIsHidden, "_kCFURLHasHiddenExtensionKey"}, {&d_kLSItemQuarantineProperties, "_kCFURLQuarantinePropertiesKey"}};
    (void)roles;
    if (!out || !name) return paramErr;
    *out = NULL;
    const char *p = carbon_path_of(ref);
    struct stat st;
    if (!p || stat(p, &st)) return fnfErr;
    const void *url = url_of_ref(ref);
    if (d_CFEqual(name, d_kLSItemExtension)) {
        const char *base = strrchr(p, '/') ? strrchr(p, '/') + 1 : p, *dot = strrchr(base, '.');
        if (dot && dot != base && dot[1]) *out = d_CFStringCreateWithCString(NULL, dot + 1, 0x08000100 /* UTF-8 */);
    }
    if (d_CFEqual(name, d_kLSItemRoleHandlerDisplayName)) {
        const void *app = application_for(url);
        if (app) *out = resource_value(app, "_kCFURLLocalizedNameKey");
        if (app) d_CFRelease(app);
    }
    for (size_t i = 0; i < COUNT(same); i++)
        if (d_CFEqual(name, *same[i].name)) *out = resource_value(url, same[i].key);
    d_CFRelease(url);
    return *out ? noErr : attributeNotFound;
}
DX_FN(LSCopyItemAttribute);
static OSStatus d_LSCopyItemAttributes(const struct fs_ref *ref, uint32_t roles, const struct cf_array *names, const void **out) {
    if (!out || !names) return paramErr;
    *out = NULL;
    if (!carbon_path_of(ref)) return fnfErr;
    void *all = d_CFDictionaryCreateMutable(NULL, 0, &d_kCFTypeDictionaryKeyCallBacks, &d_kCFTypeDictionaryValueCallBacks);
    for (CFIndex i = 0; i < d_CFArrayGetCount(names); i++) {
        const void *name = d_CFArrayGetValueAtIndex(names, i), *value = NULL;
        if (!d_LSCopyItemAttribute(ref, roles, name, &value)) d_CFDictionarySetValue(all, name, value);
        if (value) d_CFRelease(value);
    }
    *out = all;
    return noErr;
}
DX_FN(LSCopyItemAttributes);
static OSStatus copied_value(const void *url, const char *key, const void **out) {
    if (!url || !out) return paramErr;
    *out = resource_value(url, key);
    return *out ? noErr : fnfErr;
}
static OSStatus d_LSCopyDisplayNameForURL(const void *url, const void **out) { return copied_value(url, "_kCFURLLocalizedNameKey", out); }
DX_FN(LSCopyDisplayNameForURL);
static OSStatus d_LSCopyKindStringForURL(const void *url, const void **out) { return copied_value(url, "_kCFURLLocalizedTypeDescriptionKey", out); }
DX_FN(LSCopyKindStringForURL);
static OSStatus d_LSCopyKindStringForRef(const struct fs_ref *ref, const void **out) {
    const void *url = carbon_path_of(ref) ? url_of_ref(ref) : NULL;
    OSStatus status = url ? copied_value(url, "_kCFURLLocalizedTypeDescriptionKey", out) : fnfErr;
    if (url) d_CFRelease(url);
    return status;
}
DX_FN(LSCopyKindStringForRef);
static OSStatus d_LSGetApplicationForItem(const struct fs_ref *item, uint32_t roles, struct fs_ref *ref, const void **app) {
    const void *url = carbon_path_of(item) ? url_of_ref(item) : NULL;
    if (!url) return fnfErr;
    OSStatus status = d_LSGetApplicationForURL(url, roles, ref, app);
    d_CFRelease(url);
    return status;
}
DX_FN(LSGetApplicationForItem);
struct ref_launch_spec {
    const struct fs_ref *app;
    unsigned long count;
    const struct fs_ref *items;
    const void *params;
    uint32_t flags;
    void *async;
};
static OSStatus d_LSOpenFromRefSpec(const struct ref_launch_spec *spec, struct fs_ref *launched) {
    if (launched) *launched = (struct fs_ref){0};
    if (!spec || (spec->count && !spec->items)) return paramErr;
    struct cf_array *items = d_CFArrayCreateMutable(NULL, 0, &d_kCFTypeArrayCallBacks);
    for (unsigned long i = 0; i < spec->count; i++) {
        const void *url = url_of_ref(&spec->items[i]);
        if (!url) continue;
        d_CFArrayAppendValue(items, url);
        d_CFRelease(url);
    }
    struct launch_spec same = {url_of_ref(spec->app), items, spec->params, spec->flags, spec->async};
    OSStatus status = (unsigned long)d_CFArrayGetCount(items) < spec->count ? fnfErr : d_LSOpenFromURLSpec(&same, NULL);
    d_CFRelease(items);
    if (same.app) d_CFRelease(same.app);
    return status;
}
DX_FN(LSOpenFromRefSpec);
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
