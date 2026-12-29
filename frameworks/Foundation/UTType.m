/* Uniform type identifiers for Objective-C and C programs: the UTType class
 * and its constants (UniformTypeIdentifiers.framework) and the older
 * kUTType strings and UTType functions (CoreServices). They live here
 * because every Objective-C program loads Foundation. The table is the
 * Swift library's (tools/gen-uttypes.py); a tag it does not know gives a
 * dynamic type that carries the tag in its name, as there. */
#import <Foundation/Foundation.h>

@interface UTType : NSObject <NSCopying, NSSecureCoding>
@property (readonly, copy) NSString *identifier;
@end

#include "UTTypeTable.h"
#include "UTTypeDeclarations.h"
#include <sys/stat.h>

NSString *const UTTagClassFilenameExtension = @"public.filename-extension";
NSString *const UTTagClassMIMEType = @"public.mime-type";
const CFStringRef kUTTagClassFilenameExtension = (__bridge CFStringRef)@"public.filename-extension";
const CFStringRef kUTTagClassMIMEType = (__bridge CFStringRef)@"public.mime-type";
const CFStringRef kUTTagClassNSPboardType = (__bridge CFStringRef)@"com.apple.nspboard-type";
const CFStringRef kUTTagClassOSType = (__bridge CFStringRef)@"com.apple.ostype";

/* ---- the table: identifier -> parents, extensions, MIME types, name ---- */

enum { PARENTS, EXTENSIONS, MIMES };
static NSMutableDictionary<NSString *, NSArray *> *table;
static NSArray<NSString *> *known; /* all identifiers, the preferred one for a tag first */
static NSArray<NSString *> *words(const char *s) {
    return *s ? [@(s) componentsSeparatedByString:@" "] : @[];
}
static NSMutableDictionary<NSString *, NSArray *> *types(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        table = [NSMutableDictionary dictionary];
        for (size_t i = 0; i < sizeof ut_table / sizeof *ut_table; i++)
            table[@(ut_table[i].ident)] = @[ words(ut_table[i].parents), words(ut_table[i].exts),
                                             words(ut_table[i].mimes), @(ut_table[i].name), @(ut_table[i].ident) ];
        NSMutableArray *order = [NSMutableArray array];
        for (size_t i = 0; i < sizeof ut_table / sizeof *ut_table; i++) [order addObject:@(ut_table[i].ident)];
        for (NSArray *e in bn_declared_types()) { /* the system's own cannot be declared anew */
            NSString *key = [e[4] lowercaseString];
            if (table[key]) continue;
            table[key] = e;
            [order addObject:e[4]];
        }
        known = order;
    });
    return table;
}
static NSArray *entry(NSString *ident) {
    NSMutableDictionary *t = types();
    @synchronized(t) { return t[ident.lowercaseString]; }
}
static BOOL is_dynamic(NSString *ident) { return [ident hasPrefix:@"dyn."]; }
static NSArray<NSString *> *parents_of(NSString *ident) {
    NSArray *e = entry(ident);
    if (e) return e[PARENTS];
    if (!is_dynamic(ident)) return @[];
    NSArray<NSString *> *parts = [ident componentsSeparatedByString:@"."]; /* dyn.<class>.<supertype>.<tag> */
    if (parts.count < 4) return @[ @"public.data" ];
    return @[ [[parts subarrayWithRange:NSMakeRange(2, parts.count - 3)] componentsJoinedByString:@"."] ];
}
static NSSet<NSString *> *supertypes_of(NSString *ident) {
    NSMutableSet *all = [NSMutableSet set];
    NSMutableArray *todo = [parents_of(ident) mutableCopy];
    while (todo.count) {
        NSString *p = todo.lastObject;
        [todo removeLastObject];
        if ([all containsObject:p]) continue;
        [all addObject:p];
        [todo addObjectsFromArray:parents_of(p)];
    }
    return all;
}
static BOOL conforms(NSString *ident, NSString *to) {
    return [ident caseInsensitiveCompare:to] == NSOrderedSame || [supertypes_of(ident) containsObject:to.lowercaseString];
}
static int tag_index(NSString *tagClass) {
    return [tagClass isEqual:UTTagClassFilenameExtension] ? EXTENSIONS : [tagClass isEqual:UTTagClassMIMEType] ? MIMES : -1;
}
static NSArray<NSString *> *identifiers_for_tag(NSString *tagClass, NSString *tag, NSString *supertype) {
    int which = tag_index(tagClass);
    NSMutableArray *found = [NSMutableArray array];
    if (which < 0) return found;
    tag = tag.lowercaseString;
    types();
    for (NSString *ident in known) {
        if ([entry(ident)[which] containsObject:tag] && (!supertype || conforms(ident, supertype))) [found addObject:ident];
    }
    return found;
}
static NSString *identifier_for_tag(NSString *tagClass, NSString *tag, NSString *supertype) {
    if (!tag.length || !tagClass) return nil;
    NSString *known = identifiers_for_tag(tagClass, tag, supertype).firstObject;
    if (known) return known;
    int which = tag_index(tagClass);
    return [NSString stringWithFormat:@"dyn.%@.%@.%@", which == EXTENSIONS ? @"ext" : which == MIMES ? @"mime" : @"tag",
                                      supertype ?: @"public.data", which < 0 ? tag : tag.lowercaseString];
}
static NSArray<NSString *> *tags_of(NSString *ident, NSString *tagClass) {
    int which = tag_index(tagClass);
    if (which < 0) return nil;
    NSArray *e = entry(ident);
    if (e) return e[which];
    NSString *prefix = which == EXTENSIONS ? @"dyn.ext." : @"dyn.mime.";
    return [ident hasPrefix:prefix] ? @[ [ident componentsSeparatedByString:@"."].lastObject ] : nil;
}

NSString *bn_type_of_file(NSString *path) {
    struct stat st;
    if (lstat(path.fileSystemRepresentation, &st)) return nil;
    if (S_ISLNK(st.st_mode)) return @"public.symlink";
    NSString *ext = path.pathExtension;
    if (S_ISDIR(st.st_mode))
        return [path isEqualToString:@"/"] ? @"public.volume"
                                           : identifiers_for_tag(UTTagClassFilenameExtension, ext, @"public.directory").firstObject ?: @"public.folder";
    if (!S_ISREG(st.st_mode)) return @"public.item";
    if (ext.length) return identifier_for_tag(UTTagClassFilenameExtension, ext, @"public.data");
    return st.st_mode & 0111 ? @"public.unix-executable" : @"public.data";
}

/* ---- UTType ---- */

@implementation UTType
- (instancetype)_initWithIdentifier:(NSString *)ident {
    if ((self = [super init])) _identifier = [ident copy];
    return self;
}
static UTType *type_for(NSString *ident) { return ident ? [[UTType alloc] _initWithIdentifier:ident] : nil; }
+ (void)load {
    for (size_t i = 0; i < sizeof ut_constants / sizeof *ut_constants; i++)
        *ut_constants[i].slot = [[UTType alloc] _initWithIdentifier:@(ut_constants[i].ident)];
}
+ (UTType *)typeWithIdentifier:(NSString *)ident {
    NSArray *e = entry(ident);
    return e ? type_for(e[4]) : is_dynamic(ident) ? type_for(ident) : nil;
}
+ (UTType *)typeWithFilenameExtension:(NSString *)ext { return [self typeWithTag:ext tagClass:UTTagClassFilenameExtension conformingToType:UTTypeData]; }
+ (UTType *)typeWithFilenameExtension:(NSString *)ext conformingToType:(UTType *)super_ {
    return [self typeWithTag:ext tagClass:UTTagClassFilenameExtension conformingToType:super_];
}
+ (UTType *)typeWithMIMEType:(NSString *)mime { return [self typeWithTag:mime tagClass:UTTagClassMIMEType conformingToType:UTTypeData]; }
+ (UTType *)typeWithMIMEType:(NSString *)mime conformingToType:(UTType *)super_ {
    return [self typeWithTag:mime tagClass:UTTagClassMIMEType conformingToType:super_];
}
+ (UTType *)typeWithTag:(NSString *)tag tagClass:(NSString *)tagClass conformingToType:(UTType *)super_ {
    return type_for(identifier_for_tag(tagClass, tag, super_.identifier));
}
+ (NSArray<UTType *> *)typesWithTag:(NSString *)tag tagClass:(NSString *)tagClass conformingToType:(UTType *)super_ {
    NSMutableArray *found = [NSMutableArray array];
    for (NSString *ident in identifiers_for_tag(tagClass, tag, super_.identifier)) [found addObject:type_for(ident)];
    return found;
}
/* One that no Info.plist declares is taken as given, with the parent the program names. */
+ (UTType *)exportedTypeWithIdentifier:(NSString *)ident conformingToType:(UTType *)parent {
    NSMutableDictionary *t = types();
    @synchronized(t) {
        if (!t[ident.lowercaseString]) t[ident.lowercaseString] = @[ @[ parent.identifier ?: @"public.data" ], @[], @[], ident, ident ];
    }
    return type_for(ident);
}
+ (UTType *)exportedTypeWithIdentifier:(NSString *)ident { return [self exportedTypeWithIdentifier:ident conformingToType:nil]; }
+ (UTType *)importedTypeWithIdentifier:(NSString *)ident { return [self exportedTypeWithIdentifier:ident conformingToType:nil]; }
+ (UTType *)importedTypeWithIdentifier:(NSString *)ident conformingToType:(UTType *)parent {
    return [self exportedTypeWithIdentifier:ident conformingToType:parent];
}
- (NSString *)preferredFilenameExtension { return tags_of(_identifier, UTTagClassFilenameExtension).firstObject; }
- (NSString *)preferredMIMEType { return tags_of(_identifier, UTTagClassMIMEType).firstObject; }
- (NSString *)localizedDescription { return entry(_identifier)[3]; }
- (NSNumber *)version {
    id version = bn_declaration(entry(_identifier))[@"UTTypeVersion"];
    return version ? @([version integerValue]) : nil;
}
- (NSURL *)referenceURL {
    NSString *url = bn_declaration(entry(_identifier))[@"UTTypeReferenceURL"];
    return [url isKindOfClass:[NSString class]] ? [NSURL URLWithString:url] : nil;
}
- (BOOL)isDynamic { return is_dynamic(_identifier); }
- (BOOL)isDeclared { return entry(_identifier) != nil; }
- (BOOL)isPublicType { return [_identifier hasPrefix:@"public."]; }
- (NSDictionary<NSString *, NSArray<NSString *> *> *)tags {
    NSMutableDictionary *tags = [NSMutableDictionary dictionary];
    for (NSString *c in @[ UTTagClassFilenameExtension, UTTagClassMIMEType ]) {
        NSArray *list = tags_of(_identifier, c);
        if (list.count) tags[c] = list;
    }
    return tags;
}
- (NSSet<UTType *> *)supertypes {
    NSMutableSet *all = [NSMutableSet set];
    for (NSString *ident in supertypes_of(_identifier)) [all addObject:type_for(ident)];
    return all;
}
- (BOOL)conformsToType:(UTType *)type { return conforms(_identifier, type.identifier); }
- (BOOL)isSubtypeOfType:(UTType *)type { return ![self isEqual:type] && [self conformsToType:type]; }
- (BOOL)isSupertypeOfType:(UTType *)type { return [type isSubtypeOfType:self]; }
- (BOOL)isEqual:(id)other {
    return other == self || ([other isKindOfClass:[UTType class]] &&
                             [((UTType *)other)->_identifier caseInsensitiveCompare:_identifier] == NSOrderedSame);
}
- (NSUInteger)hash { return _identifier.lowercaseString.hash; }
- (NSString *)description { return _identifier; }
- (id)copyWithZone:(NSZone *)zone { return self; }
/* For CoreServices' C functions (coreservices.c), whose table is their own:
 * identifier, parents, extensions, MIME types, name, with a space after each word. */
+ (NSDictionary *)_bnDeclaration:(NSString *)type { return bn_declaration(entry(type)); }
+ (NSURL *)_bnDeclaringBundle:(NSString *)type {
    NSString *path = bn_declaring_bundle(entry(type));
    return path ? [NSURL fileURLWithPath:path isDirectory:YES] : nil;
}
+ (NSArray<NSArray<NSString *> *> *)_bnDeclaredTypes {
    NSMutableArray *all = [NSMutableArray array];
    for (NSArray *e in bn_declared_types()) {
        NSMutableArray *row = [NSMutableArray arrayWithObject:e[4]];
        for (int which = PARENTS; which <= MIMES; which++)
            [row addObject:[e[which] count] ? [[e[which] componentsJoinedByString:@" "] stringByAppendingString:@" "] : @""];
        [row addObject:e[3]];
        [all addObject:row];
    }
    return all;
}
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)c { [c encodeObject:_identifier forKey:@"identifier"]; }
- (instancetype)initWithCoder:(NSCoder *)c { return [self _initWithIdentifier:[c decodeObjectForKey:@"identifier"]]; }
@end

/* ---- CoreServices ---- */

#define NSSTR(s) ((__bridge NSString *)(s))
Boolean UTTypeEqual(CFStringRef a, CFStringRef b) {
    return a == b || (a && b && [NSSTR(a) caseInsensitiveCompare:NSSTR(b)] == NSOrderedSame);
}
Boolean UTTypeConformsTo(CFStringRef type, CFStringRef to) { return type && to && conforms(NSSTR(type), NSSTR(to)); }
CFStringRef UTTypeCreatePreferredIdentifierForTag(CFStringRef tagClass, CFStringRef tag, CFStringRef to) {
    return (__bridge_retained CFStringRef)identifier_for_tag(NSSTR(tagClass), NSSTR(tag), NSSTR(to));
}
CFArrayRef UTTypeCreateAllIdentifiersForTag(CFStringRef tagClass, CFStringRef tag, CFStringRef to) {
    NSArray *all = identifiers_for_tag(NSSTR(tagClass), NSSTR(tag), NSSTR(to));
    if (!all.count) {
        NSString *made = identifier_for_tag(NSSTR(tagClass), NSSTR(tag), NSSTR(to));
        all = made ? @[ made ] : nil;
    }
    return (__bridge_retained CFArrayRef)all;
}
CFStringRef UTTypeCopyPreferredTagWithClass(CFStringRef type, CFStringRef tagClass) {
    return (__bridge_retained CFStringRef)tags_of(NSSTR(type), NSSTR(tagClass)).firstObject;
}
CFArrayRef UTTypeCopyAllTagsWithClass(CFStringRef type, CFStringRef tagClass) {
    NSArray *tags = tags_of(NSSTR(type), NSSTR(tagClass));
    return (__bridge_retained CFArrayRef)(tags.count ? tags : nil);
}
CFStringRef UTTypeCopyDescription(CFStringRef type) { return (__bridge_retained CFStringRef)entry(NSSTR(type))[3]; }
CFDictionaryRef UTTypeCopyDeclaration(CFStringRef type) {
    NSArray *e = entry(NSSTR(type));
    if (!e) return NULL;
    if (bn_declaration(e)) return (__bridge_retained CFDictionaryRef)bn_declaration(e);
    return (__bridge_retained CFDictionaryRef)@{
        @"UTTypeIdentifier" : e[4], @"UTTypeConformsTo" : e[PARENTS], @"UTTypeDescription" : e[3],
        @"UTTypeTagSpecification" : @{(__bridge id)kUTTagClassFilenameExtension : e[EXTENSIONS], (__bridge id)kUTTagClassMIMEType : e[MIMES]}
    };
}
CFURLRef UTTypeCopyDeclaringBundleURL(CFStringRef type) {
    return (__bridge_retained CFURLRef)[UTType _bnDeclaringBundle:NSSTR(type)];
}
Boolean UTTypeIsDeclared(CFStringRef type) { return type && entry(NSSTR(type)) != nil; }
Boolean UTTypeIsDynamic(CFStringRef type) { return type && is_dynamic(NSSTR(type)); }

#define K(name, ident) const CFStringRef kUTType##name = (__bridge CFStringRef)@ident;
K(Item, "public.item") K(Content, "public.content") K(CompositeContent, "public.composite-content")
K(Message, "public.message") K(Contact, "public.contact") K(Archive, "public.archive")
K(DiskImage, "public.disk-image") K(Data, "public.data") K(Directory, "public.directory")
K(Resolvable, "com.apple.resolvable") K(SymLink, "public.symlink") K(Executable, "public.executable")
K(MountPoint, "com.apple.mount-point") K(AliasFile, "com.apple.alias-file") K(AliasRecord, "com.apple.alias-record")
K(URLBookmarkData, "com.apple.bookmark") K(URL, "public.url") K(FileURL, "public.file-url")
K(Text, "public.text") K(PlainText, "public.plain-text") K(UTF8PlainText, "public.utf8-plain-text")
K(UTF16ExternalPlainText, "public.utf16-external-plain-text") K(UTF16PlainText, "public.utf16-plain-text")
K(DelimitedText, "public.delimited-values-text") K(CommaSeparatedText, "public.comma-separated-values-text")
K(TabSeparatedText, "public.tab-separated-values-text") K(UTF8TabSeparatedText, "public.utf8-tab-separated-values-text")
K(RTF, "public.rtf") K(HTML, "public.html") K(XML, "public.xml") K(SourceCode, "public.source-code")
K(AssemblyLanguageSource, "public.assembly-source") K(CSource, "public.c-source")
K(ObjectiveCSource, "public.objective-c-source") K(SwiftSource, "public.swift-source")
K(CPlusPlusSource, "public.c-plus-plus-source") K(ObjectiveCPlusPlusSource, "public.objective-c-plus-plus-source")
K(CHeader, "public.c-header") K(CPlusPlusHeader, "public.c-plus-plus-header") K(JavaSource, "com.sun.java-source")
K(Script, "public.script") K(AppleScript, "com.apple.applescript.text") K(OSAScript, "com.apple.applescript.script")
K(OSAScriptBundle, "com.apple.applescript.script-bundle") K(JavaScript, "com.netscape.javascript-source")
K(ShellScript, "public.shell-script") K(PerlScript, "public.perl-script") K(PythonScript, "public.python-script")
K(RubyScript, "public.ruby-script") K(PHPScript, "public.php-script") K(JSON, "public.json")
K(PropertyList, "com.apple.property-list") K(XMLPropertyList, "com.apple.xml-property-list")
K(BinaryPropertyList, "com.apple.binary-property-list") K(PDF, "com.adobe.pdf") K(RTFD, "com.apple.rtfd")
K(FlatRTFD, "com.apple.flat-rtfd") K(WebArchive, "com.apple.webarchive") K(Image, "public.image")
K(JPEG, "public.jpeg") K(JPEG2000, "public.jpeg-2000") K(TIFF, "public.tiff") K(PICT, "com.apple.pict")
K(GIF, "com.compuserve.gif") K(PNG, "public.png") K(QuickTimeImage, "com.apple.quicktime-image")
K(AppleICNS, "com.apple.icns") K(BMP, "com.microsoft.bmp") K(ICO, "com.microsoft.ico")
K(RawImage, "public.camera-raw-image") K(ScalableVectorGraphics, "public.svg-image")
K(AudiovisualContent, "public.audiovisual-content") K(Movie, "public.movie") K(Video, "public.video")
K(Audio, "public.audio") K(QuickTimeMovie, "com.apple.quicktime-movie") K(MPEG, "public.mpeg")
K(MPEG2Video, "public.mpeg-2-video") K(MPEG2TransportStream, "public.mpeg-2-transport-stream") K(MP3, "public.mp3")
K(MPEG4, "public.mpeg-4") K(MPEG4Audio, "public.mpeg-4-audio") K(AVIMovie, "public.avi")
K(AudioInterchangeFileFormat, "public.aiff-audio") K(WaveformAudio, "com.microsoft.waveform-audio")
K(MIDIAudio, "public.midi-audio") K(Playlist, "public.playlist") K(M3UPlaylist, "public.m3u-playlist")
K(Folder, "public.folder") K(Volume, "public.volume") K(Package, "com.apple.package") K(Bundle, "com.apple.bundle")
K(PluginBundle, "com.apple.plugin") K(Framework, "com.apple.framework") K(Application, "com.apple.application")
K(ApplicationBundle, "com.apple.application-bundle") K(ApplicationFile, "com.apple.application-file")
K(UnixExecutable, "public.unix-executable") K(WindowsExecutable, "com.microsoft.windows-executable")
K(JavaClass, "com.sun.java-class") K(JavaArchive, "com.sun.java-archive")
K(GNUZipArchive, "org.gnu.gnu-zip-archive") K(Bzip2Archive, "public.bzip2-archive") K(ZipArchive, "public.zip-archive")
K(Spreadsheet, "public.spreadsheet") K(Presentation, "public.presentation") K(Database, "public.database")
K(VCard, "public.vcard") K(ToDoItem, "public.to-do-item") K(CalendarEvent, "public.calendar-event")
K(EmailMessage, "public.email-message") K(InternetLocation, "com.apple.internet-location") K(Font, "public.font")
K(Bookmark, "public.bookmark") K(3DContent, "public.3d-content") K(PKCS12, "com.rsa.pkcs-12")
K(X509Certificate, "public.x509-certificate") K(ElectronicPublication, "org.idpf.epub-container") K(Log, "public.log")
