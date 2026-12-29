/* PrintCore (ApplicationServices): print sessions, page formats, settings
 * and papers as programs' own print panels use them. There are no
 * printers, so the printer list is empty and starting a document says so. */
#import <Foundation/Foundation.h>

typedef int OSStatus;
CFTypeRef CFAutorelease(CFTypeRef);

typedef struct { double top, left, bottom, right; } PMRect;
typedef struct { double h, v; } PMResolution;
enum {
    noErr = 0, kPMNoDefaultPrinter = -30872, kPMInvalidPrintSettings = -30875, kPMInvalidPageFormat = -30876,
    kPMValueOutOfRange = -30877, kPMInvalidPrintSession = -30879, kPMInvalidPrinter = -30880, kPMKeyNotFound = -9589, paramErr = -50,
};
enum { kPMPortrait = 1, kPMDestinationPrinter = 1, kPMDuplexNone = 1 };

@interface __BNPMPaper : NSObject {
  @public
    NSString *_ident, *_name;
    double _width, _height;
    PMRect _margins;
}
@end
@implementation __BNPMPaper
@end
@interface __BNPMPageFormat : NSObject {
  @public
    __BNPMPaper *_paper;
    uint16_t _orientation;
}
@end
@implementation __BNPMPageFormat
@end
@interface __BNPMPrintSettings : NSObject {
  @public
    uint32_t _copies, _first, _last, _rangeFirst, _rangeLast, _duplex;
    Boolean _collate;
    NSString *_job;
    NSMutableDictionary *_other;          /* what a program sets by a name that is none of these */
}
@end
@implementation __BNPMPrintSettings
@end
@interface __BNPMSession : NSObject {
  @public
    uint16_t _destination;
    NSString *_format;
    NSURL *_location;
    OSStatus _error;
}
@end
@implementation __BNPMSession
@end

static __BNPMPaper *make_paper(NSString *ident, NSString *name, double w, double h, PMRect margins) {
    __BNPMPaper *p = [__BNPMPaper new];
    p->_ident = [ident copy];
    p->_name = [name copy];
    p->_width = w;
    p->_height = h;
    p->_margins = margins;
    return p;
}
static __BNPMPaper *default_paper(void) {
    PMRect margins = {18, 18, 18, 18};
    NSString *country = NSLocale.currentLocale.countryCode;
    if (!country || [@[ @"US", @"CA", @"MX", @"PH", @"CL", @"CO", @"VE" ] containsObject:country])
        return make_paper(@"na-letter", @"US Letter", 612, 792, margins);
    return make_paper(@"iso-a4", @"A4", 595, 842, margins);
}
static void reset_settings(__BNPMPrintSettings *s) {
    s->_copies = s->_first = s->_rangeFirst = 1;
    s->_last = s->_rangeLast = INT32_MAX;
    s->_duplex = kPMDuplexNone;
    s->_collate = true;
    s->_other = [NSMutableDictionary new];
}
#define OBJ(type, p) ((__bridge __BNPM##type *)(p))
#define GIVE(out, object) (*(out) = (__bridge_retained void *)(object))

OSStatus PMRetain(void *object) {
    if (!object) return paramErr;
    CFRetain(object);
    return noErr;
}
OSStatus PMRelease(void *object) {
    if (!object) return paramErr;
    CFRelease(object);
    return noErr;
}

/* ---- sessions ---- */

OSStatus PMCreateSession(void **out) {
    if (!out) return paramErr;
    __BNPMSession *s = [__BNPMSession new];
    s->_destination = kPMDestinationPrinter;
    GIVE(out, s);
    return noErr;
}
OSStatus PMSessionError(void *session) { return session ? OBJ(Session, session)->_error : kPMInvalidPrintSession; }
OSStatus PMSessionSetError(void *session, OSStatus error) {
    if (!session) return kPMInvalidPrintSession;
    OBJ(Session, session)->_error = error;
    return noErr;
}
OSStatus PMSessionGetCurrentPrinter(void *session, void **printer) {
    if (printer) *printer = NULL;
    return session ? kPMNoDefaultPrinter : kPMInvalidPrintSession;
}
OSStatus PMSessionSetCurrentPMPrinter(void *session, void *printer) { return kPMInvalidPrinter; }
OSStatus PMSessionSetDestination(void *session, void *settings, uint16_t type, CFStringRef format, CFURLRef location) {
    if (!session) return kPMInvalidPrintSession;
    __BNPMSession *s = OBJ(Session, session);
    s->_destination = type;
    s->_format = [(__bridge NSString *)format copy];
    s->_location = (__bridge NSURL *)location;
    return noErr;
}
OSStatus PMSessionGetDestinationType(void *session, void *settings, uint16_t *type) {
    if (!session) return kPMInvalidPrintSession;
    if (!type) return paramErr;
    *type = OBJ(Session, session)->_destination;
    return noErr;
}
OSStatus PMSessionCopyDestinationLocation(void *session, void *settings, CFURLRef *location) {
    if (!session) return kPMInvalidPrintSession;
    if (!location) return paramErr;
    *location = (__bridge_retained CFURLRef)OBJ(Session, session)->_location;
    return noErr;
}
OSStatus PMSessionCopyDestinationFormat(void *session, void *settings, CFStringRef *format) {
    if (!session) return kPMInvalidPrintSession;
    if (!format) return paramErr;
    *format = (__bridge_retained CFStringRef)OBJ(Session, session)->_format;
    return noErr;
}
static OSStatus no_document(void *session) {
    if (!session) return kPMInvalidPrintSession;
    return OBJ(Session, session)->_error = kPMNoDefaultPrinter;
}
OSStatus PMSessionBeginCGDocumentNoDialog(void *session, void *settings, void *format) { return no_document(session); }
OSStatus PMSessionEndDocumentNoDialog(void *session) { return no_document(session); }
OSStatus PMSessionBeginPageNoDialog(void *session, void *format, const PMRect *frame) { return no_document(session); }
OSStatus PMSessionEndPageNoDialog(void *session) { return no_document(session); }
OSStatus PMSessionGetCGGraphicsContext(void *session, void **context) {
    if (context) *context = NULL;
    return no_document(session);
}

/* ---- page formats ---- */

OSStatus PMSessionDefaultPageFormat(void *session, void *format) {
    if (!format) return kPMInvalidPageFormat;
    OBJ(PageFormat, format)->_paper = default_paper();
    OBJ(PageFormat, format)->_orientation = kPMPortrait;
    return noErr;
}
OSStatus PMCreatePageFormat(void **out) {
    if (!out) return paramErr;
    GIVE(out, [__BNPMPageFormat new]);
    return PMSessionDefaultPageFormat(NULL, *out);
}
OSStatus PMCreatePageFormatWithPMPaper(void **out, void *paper) {
    if (!out || !paper) return paramErr;
    OSStatus r = PMCreatePageFormat(out);
    OBJ(PageFormat, *out)->_paper = OBJ(Paper, paper);
    return r;
}
OSStatus PMCopyPageFormat(void *from, void *to) {
    if (!from || !to) return kPMInvalidPageFormat;
    OBJ(PageFormat, to)->_paper = OBJ(PageFormat, from)->_paper;
    OBJ(PageFormat, to)->_orientation = OBJ(PageFormat, from)->_orientation;
    return noErr;
}
OSStatus PMSessionValidatePageFormat(void *session, void *format, Boolean *changed) {
    if (changed) *changed = false;
    return format ? noErr : kPMInvalidPageFormat;
}
OSStatus PMGetOrientation(void *format, uint16_t *orientation) {
    if (!format) return kPMInvalidPageFormat;
    if (!orientation) return paramErr;
    *orientation = OBJ(PageFormat, format)->_orientation;
    return noErr;
}
OSStatus PMSetOrientation(void *format, uint16_t orientation, Boolean lock) {
    if (!format) return kPMInvalidPageFormat;
    if (orientation < kPMPortrait || orientation > 4) return kPMValueOutOfRange;
    OBJ(PageFormat, format)->_orientation = orientation;
    return noErr;
}
OSStatus PMGetPageFormatPaper(void *format, void **paper) { /* not retained */
    if (!format) return kPMInvalidPageFormat;
    if (!paper) return paramErr;
    *paper = (__bridge void *)OBJ(PageFormat, format)->_paper;
    return noErr;
}
static BOOL landscape(__BNPMPageFormat *f) { return f->_orientation == 2 || f->_orientation == 4; }
/* Both rectangles have the page area's corner at zero. */
OSStatus PMGetAdjustedPageRect(void *format, PMRect *out) {
    if (!format) return kPMInvalidPageFormat;
    if (!out) return paramErr;
    __BNPMPaper *p = OBJ(PageFormat, format)->_paper;
    double w = p->_width - p->_margins.left - p->_margins.right, h = p->_height - p->_margins.top - p->_margins.bottom;
    BOOL turned = landscape(OBJ(PageFormat, format));
    *out = (PMRect){0, 0, turned ? w : h, turned ? h : w};
    return noErr;
}
OSStatus PMGetAdjustedPaperRect(void *format, PMRect *out) {
    if (!format) return kPMInvalidPageFormat;
    if (!out) return paramErr;
    __BNPMPaper *p = OBJ(PageFormat, format)->_paper;
    PMRect m = p->_margins;
    *out = landscape(OBJ(PageFormat, format))
               ? (PMRect){-m.left, -m.top, p->_width - m.left, p->_height - m.top}
               : (PMRect){-m.top, -m.left, p->_height - m.top, p->_width - m.left};
    return noErr;
}
OSStatus PMGetUnadjustedPaperRect(void *format, PMRect *out) {
    if (!format) return kPMInvalidPageFormat;
    if (!out) return paramErr;
    __BNPMPaper *p = OBJ(PageFormat, format)->_paper;
    PMRect m = p->_margins;
    *out = (PMRect){-m.top, -m.left, p->_height - m.top, p->_width - m.left};
    return noErr;
}

OSStatus PMGetUnadjustedPageRect(void *format, PMRect *out) {
    if (!format) return kPMInvalidPageFormat;
    if (!out) return paramErr;
    __BNPMPaper *p = OBJ(PageFormat, format)->_paper;
    *out = (PMRect){0, 0, p->_height - p->_margins.top - p->_margins.bottom, p->_width - p->_margins.left - p->_margins.right};
    return noErr;
}

/* ---- as data, to be read back ---- */

static OSStatus give_data(NSDictionary *what, CFDataRef *out) {
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:what format:NSPropertyListXMLFormat_v1_0 options:0 error:NULL];
    if (!data) return paramErr;
    *out = (__bridge_retained CFDataRef)data;
    return noErr;
}
/* The dictionary of a kind that a value of ours was written as; one a Mac
 * wrote has other keys and is not taken for it. */
static NSDictionary *read_data(CFDataRef data, NSString *kind) {
    NSDictionary *d = data ? [NSPropertyListSerialization propertyListWithData:(__bridge NSData *)data options:NSPropertyListImmutable format:NULL error:NULL] : nil;
    return [d isKindOfClass:[NSDictionary class]] && [d[@"kind"] isEqual:kind] ? d : nil;
}
OSStatus PMPageFormatCreateDataRepresentation(void *format, CFDataRef *out, uint32_t how) {
    if (!format) return kPMInvalidPageFormat;
    if (!out) return paramErr;
    __BNPMPaper *p = OBJ(PageFormat, format)->_paper;
    PMRect m = p->_margins;
    return give_data(@{
        @"kind" : @"page format", @"orientation" : @(OBJ(PageFormat, format)->_orientation), @"paper" : p->_ident, @"paper name" : p->_name,
        @"size" : @[ @(p->_width), @(p->_height) ], @"margins" : @[ @(m.top), @(m.left), @(m.bottom), @(m.right) ]
    }, out);
}
OSStatus PMPageFormatCreateWithDataRepresentation(CFDataRef data, void **out) {
    if (!out) return paramErr;
    *out = NULL;
    NSDictionary *d = read_data(data, @"page format");
    NSArray<NSNumber *> *size = d[@"size"], *m = d[@"margins"];
    if (size.count != 2 || m.count != 4) return kPMInvalidPageFormat;
    PMCreatePageFormat(out);
    OBJ(PageFormat, *out)->_orientation = [d[@"orientation"] unsignedShortValue];
    OBJ(PageFormat, *out)->_paper = make_paper(d[@"paper"], d[@"paper name"], size[0].doubleValue, size[1].doubleValue,
                                               (PMRect){m[0].doubleValue, m[1].doubleValue, m[2].doubleValue, m[3].doubleValue});
    return noErr;
}

/* ---- papers ---- */

OSStatus PMPaperCreateCustom(void *printer, CFStringRef ident, CFStringRef name, double width, double height,
                             const PMRect *margins, void **out) {
    if (!ident || !name || !margins || !out) return paramErr;
    GIVE(out, make_paper((__bridge NSString *)ident, (__bridge NSString *)name, width, height, *margins));
    return noErr;
}
OSStatus PMPaperGetID(void *paper, CFStringRef *ident) {
    if (!paper || !ident) return paramErr;
    *ident = (__bridge CFStringRef)OBJ(Paper, paper)->_ident;
    return noErr;
}
OSStatus PMPaperGetPPDPaperName(void *paper, CFStringRef *name) {
    if (!paper || !name) return paramErr;
    NSString *ident = OBJ(Paper, paper)->_ident;
    *name = (__bridge CFStringRef)([ident isEqual:@"na-letter"] ? @"Letter" : [ident isEqual:@"iso-a4"] ? @"A4" : ident);
    return noErr;
}
OSStatus PMPaperCreateLocalizedName(void *paper, void *printer, CFStringRef *name) {
    if (!paper || !name) return paramErr;
    *name = (__bridge_retained CFStringRef)OBJ(Paper, paper)->_name;
    return noErr;
}
OSStatus PMPaperGetWidth(void *paper, double *width) {
    if (!paper || !width) return paramErr;
    *width = OBJ(Paper, paper)->_width;
    return noErr;
}
OSStatus PMPaperGetHeight(void *paper, double *height) {
    if (!paper || !height) return paramErr;
    *height = OBJ(Paper, paper)->_height;
    return noErr;
}
OSStatus PMPaperGetMargins(void *paper, PMRect *margins) {
    if (!paper || !margins) return paramErr;
    *margins = OBJ(Paper, paper)->_margins;
    return noErr;
}

/* ---- settings ---- */

OSStatus PMSessionDefaultPrintSettings(void *session, void *settings) {
    if (!settings) return kPMInvalidPrintSettings;
    reset_settings(OBJ(PrintSettings, settings));
    return noErr;
}
OSStatus PMCreatePrintSettings(void **out) {
    if (!out) return paramErr;
    GIVE(out, [__BNPMPrintSettings new]);
    return PMSessionDefaultPrintSettings(NULL, *out);
}
OSStatus PMSessionValidatePrintSettings(void *session, void *settings, Boolean *changed) {
    if (changed) *changed = false;
    return settings ? noErr : kPMInvalidPrintSettings;
}
#define SETTING(name, type, field)                                   \
    OSStatus PMGet##name(void *settings, type *value) {              \
        if (!settings) return kPMInvalidPrintSettings;               \
        if (!value) return paramErr;                                 \
        *value = OBJ(PrintSettings, settings)->field;                \
        return noErr;                                                \
    }
#define LOCKABLE(name, type, field)                                  \
    SETTING(name, type, field)                                       \
    OSStatus PMSet##name(void *settings, type value, Boolean lock) { \
        if (!settings) return kPMInvalidPrintSettings;               \
        OBJ(PrintSettings, settings)->field = value;                 \
        return noErr;                                                \
    }
LOCKABLE(Copies, uint32_t, _copies)
LOCKABLE(FirstPage, uint32_t, _first)
LOCKABLE(LastPage, uint32_t, _last)
SETTING(Collate, Boolean, _collate)
SETTING(Duplex, uint32_t, _duplex)
OSStatus PMSetCollate(void *settings, Boolean collate) {
    if (!settings) return kPMInvalidPrintSettings;
    OBJ(PrintSettings, settings)->_collate = collate;
    return noErr;
}
OSStatus PMSetDuplex(void *settings, uint32_t duplex) {
    if (!settings) return kPMInvalidPrintSettings;
    OBJ(PrintSettings, settings)->_duplex = duplex;
    return noErr;
}
OSStatus PMSetPageRange(void *settings, uint32_t first, uint32_t last) {
    if (!settings) return kPMInvalidPrintSettings;
    if (first < 1 || last < first) return kPMValueOutOfRange;
    OBJ(PrintSettings, settings)->_rangeFirst = first;
    OBJ(PrintSettings, settings)->_rangeLast = last;
    return noErr;
}
OSStatus PMGetPageRange(void *settings, uint32_t *first, uint32_t *last) {
    if (!settings) return kPMInvalidPrintSettings;
    if (!first || !last) return paramErr;
    *first = OBJ(PrintSettings, settings)->_rangeFirst;
    *last = OBJ(PrintSettings, settings)->_rangeLast;
    return noErr;
}
OSStatus PMPrintSettingsSetJobName(void *settings, CFStringRef name) {
    if (!settings) return kPMInvalidPrintSettings;
    OBJ(PrintSettings, settings)->_job = [(__bridge NSString *)name copy];
    return noErr;
}
OSStatus PMPrintSettingsGetJobName(void *settings, CFStringRef *name) {
    if (!settings) return kPMInvalidPrintSettings;
    if (!name) return paramErr;
    *name = (__bridge CFStringRef)OBJ(PrintSettings, settings)->_job;
    return noErr;
}

OSStatus PMCopyPrintSettings(void *from, void *to) {
    if (!from || !to) return kPMInvalidPrintSettings;
    __BNPMPrintSettings *a = OBJ(PrintSettings, from), *b = OBJ(PrintSettings, to);
    b->_copies = a->_copies, b->_first = a->_first, b->_last = a->_last, b->_rangeFirst = a->_rangeFirst, b->_rangeLast = a->_rangeLast;
    b->_duplex = a->_duplex, b->_collate = a->_collate, b->_job = a->_job, b->_other = [a->_other mutableCopy];
    return noErr;
}
/* The settings with functions of their own have names too. */
#define NAMED(X) X("PMCopies", _copies) X("PMFirstPage", _first) X("PMLastPage", _last) X("PMDuplexing", _duplex) X("PMCopyCollate", _collate)
#define PREFIX @"com.apple.print.PrintSettings."
OSStatus PMPrintSettingsSetValue(void *settings, CFStringRef key, CFTypeRef value, Boolean locked) {
    if (!settings) return kPMInvalidPrintSettings;
    if (!key) return paramErr;
    __BNPMPrintSettings *s = OBJ(PrintSettings, settings);
    NSString *name = (__bridge NSString *)key;
    id v = (__bridge id)value;
#define X(own, field) if ([name isEqual:PREFIX @own]) { if (![v isKindOfClass:[NSNumber class]]) return paramErr; s->field = (__typeof__(s->field))[v unsignedIntValue]; return noErr; }
    NAMED(X)
#undef X
    s->_other[name] = v;                  /* without a value it is taken away */
    return noErr;
}
OSStatus PMPrintSettingsGetValue(void *settings, CFStringRef key, CFTypeRef *value) { /* not retained */
    if (value) *value = NULL;
    if (!settings) return kPMInvalidPrintSettings;
    if (!key || !value) return paramErr;
    __BNPMPrintSettings *s = OBJ(PrintSettings, settings);
    NSString *name = (__bridge NSString *)key;
#define X(own, field) if ([name isEqual:PREFIX @own]) { *value = CFAutorelease((__bridge_retained CFTypeRef)@(s->field)); return noErr; }
    NAMED(X)
#undef X
    *value = (__bridge CFTypeRef)s->_other[name];
    return *value ? noErr : kPMKeyNotFound;
}
OSStatus PMPrintSettingsCreateDataRepresentation(void *settings, CFDataRef *out, uint32_t how) {
    if (!settings) return kPMInvalidPrintSettings;
    if (!out) return paramErr;
    __BNPMPrintSettings *s = OBJ(PrintSettings, settings);
    return give_data(@{
        @"kind" : @"print settings", @"copies" : @(s->_copies), @"first" : @(s->_first), @"last" : @(s->_last), @"range" : @[ @(s->_rangeFirst), @(s->_rangeLast) ],
        @"duplex" : @(s->_duplex), @"collate" : @(s->_collate), @"job" : s->_job ?: @"", @"other" : s->_other
    }, out);
}
OSStatus PMPrintSettingsCreateWithDataRepresentation(CFDataRef data, void **out) {
    if (!out) return paramErr;
    *out = NULL;
    NSDictionary *d = read_data(data, @"print settings");
    NSArray<NSNumber *> *range = d[@"range"];
    if (range.count != 2) return kPMInvalidPrintSettings;
    PMCreatePrintSettings(out);
    __BNPMPrintSettings *s = OBJ(PrintSettings, *out);
    s->_copies = [d[@"copies"] unsignedIntValue], s->_first = [d[@"first"] unsignedIntValue], s->_last = [d[@"last"] unsignedIntValue];
    s->_rangeFirst = range[0].unsignedIntValue, s->_rangeLast = range[1].unsignedIntValue, s->_duplex = [d[@"duplex"] unsignedIntValue], s->_collate = [d[@"collate"] boolValue];
    s->_job = [d[@"job"] length] ? d[@"job"] : nil;
    s->_other = [d[@"other"] mutableCopy];
    return noErr;
}

/* ---- printers: none ---- */

OSStatus PMServerCreatePrinterList(void *server, CFArrayRef *list) {
    if (!list) return paramErr;
    *list = (__bridge_retained CFArrayRef)[NSArray new];
    return noErr;
}
void *PMPrinterCreateFromPrinterID(CFStringRef ident) { return NULL; }
CFStringRef PMPrinterGetID(void *printer) { return NULL; }
CFStringRef PMPrinterGetName(void *printer) { return NULL; }
CFStringRef PMPrinterGetLocation(void *printer) { return NULL; }
Boolean PMPrinterIsDefault(void *printer) { return false; }
#define NO_PRINTER(name, ...) \
    OSStatus PMPrinter##name(void *printer, __VA_ARGS__) { return kPMInvalidPrinter; }
NO_PRINTER(CopyDescriptionURL, CFStringRef type, CFURLRef *url)
NO_PRINTER(GetMakeAndModelName, CFStringRef *name)
NO_PRINTER(GetMimeTypes, void *settings, CFArrayRef *types)
NO_PRINTER(GetPaperList, CFArrayRef *papers)
NO_PRINTER(GetState, uint16_t *state)
NO_PRINTER(IsRemote, Boolean *remote)
NO_PRINTER(GetPrinterResolutionCount, uint32_t *count)
NO_PRINTER(GetIndexedPrinterResolution, uint32_t index, PMResolution *resolution)
NO_PRINTER(GetOutputResolution, void *settings, PMResolution *resolution)
NO_PRINTER(SetOutputResolution, void *settings, const PMResolution *resolution)
