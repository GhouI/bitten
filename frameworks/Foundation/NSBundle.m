/* NSBundle: a directory with an Info.plist and resources. macOS bundles keep
 * those under Contents/ (Contents/Info.plist, Contents/Resources,
 * Contents/MacOS/<executable>); flat bundles keep them at the top. The main
 * bundle is the .app around the running executable. */
#import "FoundationInternal.h"
#import "NSBundleSystem.h"
#include <dlfcn.h>
#include <limits.h>
#include <objc/runtime.h>
#include <stdlib.h>
#include <sys/stat.h>

int _NSGetExecutablePath(char *buf, uint32_t *size);

NSString *const NSBundleDidLoadNotification = @"NSBundleDidLoadNotification";
NSString *const NSLoadedClasses = @"NSLoadedClasses";

static NSMutableDictionary<NSString *, NSBundle *> *bundles_by_path;

static BOOL is_dir(NSString *path) {
    struct stat st;
    return stat(path.fileSystemRepresentation, &st) == 0 && S_ISDIR(st.st_mode);
}
static BOOL exists(NSString *path) {
    struct stat st;
    return stat(path.fileSystemRepresentation, &st) == 0;
}

/* Parses an old-style .strings file: "key" = "value"; with comments. */
static NSDictionary *parse_strings_text(NSString *text) {
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    NSUInteger n = text.length, i = 0;
    unichar *c = malloc((n + 1) * sizeof(unichar));
    [text getCharacters:c range:NSMakeRange(0, n)];
    NSString *pending_key = nil;
    while (i < n) {
        unichar ch = c[i];
        if (ch == '/' && i + 1 < n && c[i + 1] == '*') {
            i += 2;
            while (i + 1 < n && !(c[i] == '*' && c[i + 1] == '/')) i++;
            i += 2;
        } else if (ch == '/' && i + 1 < n && c[i + 1] == '/') {
            while (i < n && c[i] != '\n') i++;
        } else if (ch == '"') {
            NSMutableString *s = [NSMutableString string];
            i++;
            while (i < n && c[i] != '"') {
                unichar u = c[i++];
                if (u == '\\' && i < n) {
                    u = c[i++];
                    if (u == 'n') u = '\n';
                    else if (u == 't') u = '\t';
                    else if (u == 'r') u = '\r';
                    else if (u == 'U' || u == 'u') {
                        unsigned v = 0;
                        for (int k = 0; k < 4 && i < n; k++, i++) {
                            unichar h = c[i];
                            v = v * 16 + (h <= '9' ? h - '0' : (h | 0x20) - 'a' + 10);
                        }
                        u = (unichar)v;
                    }
                }
                [s appendString:[NSString stringWithCharacters:&u length:1]];
            }
            i++;
            if (pending_key) {
                d[pending_key] = s;
                pending_key = nil;
            } else {
                pending_key = s;
            }
        } else if (ch == ';') {
            if (pending_key) d[pending_key] = pending_key; /* "key"; */
            pending_key = nil;
            i++;
        } else {
            i++;
        }
    }
    free(c);
    return d;
}

static NSDictionary *read_table(NSString *path) {
    NSData *data = [NSData dataWithContentsOfFile:path];
    if (!data) return nil;
    id plist = [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:NULL];
    if ([plist isKindOfClass:[NSDictionary class]]) return plist;
    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (!text) text = [[NSString alloc] initWithData:data encoding:NSUTF16StringEncoding];
    return text ? parse_strings_text(text) : nil;
}

static NSString *canonical_legacy_language(NSString *lower) {
    static const struct { const char *name, *code; } map[] = {
        {"english", "en"}, {"french", "fr"}, {"german", "de"}, {"japanese", "ja"},
        {"dutch", "nl"}, {"italian", "it"}, {"spanish", "es"}, {"portuguese", "pt"},
        {"chinese", "zh"}, {"russian", "ru"}, {"korean", "ko"}, {"swedish", "sv"},
        {"danish", "da"}, {"finnish", "fi"}, {"norwegian", "nb"}, {"polish", "pl"},
        {"turkish", "tr"}, {"arabic", "ar"}, {"hebrew", "he"}, {"greek", "el"},
        {"czech", "cs"}, {"hungarian", "hu"}, {"thai", "th"},
    };
    const char *u = lower.UTF8String;
    if (!u) return lower;
    for (size_t i = 0; i < sizeof map / sizeof map[0]; i++)
        if (!strcmp(u, map[i].name)) return [NSString stringWithUTF8String:map[i].code];
    return lower;
}

static BOOL is_ascii_alpha(NSString *s) {
    NSUInteger n = s.length;
    if (!n) return NO;
    for (NSUInteger i = 0; i < n; i++) {
        unichar c = [s characterAtIndex:i];
        if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z'))) return NO;
    }
    return YES;
}

static BOOL is_ascii_digits(NSString *s) {
    NSUInteger n = s.length;
    if (!n) return NO;
    for (NSUInteger i = 0; i < n; i++) {
        unichar c = [s characterAtIndex:i];
        if (c < '0' || c > '9') return NO;
    }
    return YES;
}

@interface _BNLocaleTag : NSObject {
  @public
    NSString *_raw;
    NSString *_tag;
    NSString *_lang;
    NSString *_script;
    NSString *_region;
}
@end
@implementation _BNLocaleTag
+ (instancetype)tagWithString:(NSString *)raw {
    if (![raw isKindOfClass:[NSString class]] || !raw.length) return nil;
    _BNLocaleTag *t = [self new];
    t->_raw = raw;
    NSString *norm = [[raw stringByReplacingOccurrencesOfString:@"_" withString:@"-"] lowercaseString];
    NSArray<NSString *> *parts = [norm componentsSeparatedByString:@"-"];
    NSString *lang = canonical_legacy_language(parts.firstObject ?: @"");
    t->_lang = lang;
    if (parts.count <= 1) {
        t->_tag = lang;
    } else {
        NSMutableArray<NSString *> *rebuilt = [NSMutableArray arrayWithObject:lang];
        for (NSUInteger i = 1; i < parts.count; i++) {
            NSString *sub = parts[i];
            if (!sub.length) continue;
            [rebuilt addObject:sub];
            if (!t->_script && sub.length == 4 && is_ascii_alpha(sub)) {
                t->_script = sub;
            } else if (!t->_region && ((sub.length == 2 && is_ascii_alpha(sub)) ||
                                       (sub.length == 3 && is_ascii_digits(sub)))) {
                t->_region = sub;
            }
        }
        t->_tag = [rebuilt componentsJoinedByString:@"-"];
    }
    if (!t->_script && [lang isEqualToString:@"zh"] && t->_region) {
        if ([t->_region isEqualToString:@"cn"] || [t->_region isEqualToString:@"sg"])
            t->_script = @"hans";
        else if ([t->_region isEqualToString:@"tw"] || [t->_region isEqualToString:@"hk"] ||
                 [t->_region isEqualToString:@"mo"])
            t->_script = @"hant";
    }
    return t;
}
@end

@implementation NSBundle {
    NSString *_path, *_contents, *_resources, *_executablePath;
    NSDictionary *_info;
    NSMutableDictionary *_tables;
    BOOL _main;
}

+ (NSBundle *)mainBundle {
    static NSBundle *main;
    @synchronized(self) {
        if (!main) {
            char buf[4096];
            uint32_t size = sizeof buf;
            NSString *exe = _NSGetExecutablePath(buf, &size) == 0 ? [NSString stringWithUTF8String:buf] : @"/";
            NSString *dir = exe.stringByDeletingLastPathComponent;
            NSString *path = dir;
            if ([dir.lastPathComponent isEqualToString:@"MacOS"] &&
                [dir.stringByDeletingLastPathComponent.lastPathComponent isEqualToString:@"Contents"])
                path = dir.stringByDeletingLastPathComponent.stringByDeletingLastPathComponent;
            main = [[NSBundle alloc] initWithPath:path];
            main->_executablePath = exe;
            main->_main = YES;
        }
    }
    return main;
}

+ (NSBundle *)bundleWithPath:(NSString *)path { return [[self alloc] initWithPath:path]; }
+ (NSBundle *)bundleWithURL:(NSURL *)url { return url.isFileURL ? [self bundleWithPath:url.path] : nil; }
+ (NSBundle *)bundleForClass:(Class)cls {
    NSBundle *main = [self mainBundle];
    if (!cls) return main;
    const char *img = class_getImageName(cls);
    if (!img || !img[0]) return main;
    NSString *exe = [NSString stringWithUTF8String:img];
    NSString *dir = exe.stringByDeletingLastPathComponent;
    while (dir.length > 1) {
        NSString *ext = dir.pathExtension.lowercaseString;
        if ([ext isEqualToString:@"framework"] || [ext isEqualToString:@"app"] ||
            [ext isEqualToString:@"bundle"] || [ext isEqualToString:@"xctest"] ||
            [ext isEqualToString:@"appex"] || [ext isEqualToString:@"xpc"] ||
            [ext isEqualToString:@"plugin"]) {
            NSBundle *b = [self bundleWithPath:dir];
            if (b) {
                if (!b->_executablePath) b->_executablePath = [exe copy];
                return b;
            }
        }
        if ([dir.lastPathComponent isEqualToString:@"MacOS"] &&
            [dir.stringByDeletingLastPathComponent.lastPathComponent isEqualToString:@"Contents"]) {
            NSString *app = dir.stringByDeletingLastPathComponent.stringByDeletingLastPathComponent;
            NSBundle *b = [self bundleWithPath:app];
            if (b) {
                if (!b->_executablePath) b->_executablePath = [exe copy];
                return b;
            }
        }
        NSString *parent = dir.stringByDeletingLastPathComponent;
        if ([parent isEqualToString:dir]) break;
        dir = parent;
    }
    return main;
}
+ (NSBundle *)bundleWithIdentifier:(NSString *)identifier {
    if ([[self mainBundle].bundleIdentifier isEqualToString:identifier]) return [self mainBundle];
    @synchronized([NSBundle class]) {
        for (NSBundle *b in bundles_by_path.allValues)
            if ([b.bundleIdentifier isEqualToString:identifier]) return b;
    }
    NSString *system = bn_system_framework_path(identifier);
    return system ? [self bundleWithPath:system] : nil;
}
+ (NSArray<NSBundle *> *)allBundles {
    [self mainBundle];
    @synchronized([NSBundle class]) {
        return bundles_by_path.allValues ?: @[ [self mainBundle] ];
    }
}
+ (NSArray<NSBundle *> *)allFrameworks {
    @synchronized([NSBundle class]) {
        NSMutableArray *out = [NSMutableArray array];
        for (NSBundle *b in bundles_by_path.allValues)
            if ([b.bundlePath.pathExtension.lowercaseString isEqualToString:@"framework"]) [out addObject:b];
        return out;
    }
}

- (instancetype)initWithPath:(NSString *)path {
    if (!path) return nil;
    BOOL there = is_dir(path);
    path = path.stringByStandardizingPath;
    if (!there && !bn_system_framework_info(path)) return nil;
    @synchronized([NSBundle class]) {
        if (!bundles_by_path) bundles_by_path = [NSMutableDictionary dictionary];
        NSBundle *existing = bundles_by_path[path];
        if (existing) return existing;
        if (!(self = [super init])) return nil;
        _path = [path copy];
        NSString *contents = [path stringByAppendingPathComponent:@"Contents"];
        NSString *topRes = [path stringByAppendingPathComponent:@"Resources"];
        if (is_dir(contents)) {
            _contents = contents;
            _resources = [contents stringByAppendingPathComponent:@"Resources"];
        } else if (is_dir(topRes)) {
            _contents = _path;
            _resources = topRes;
        } else {
            _contents = _path;
            _resources = _path;
        }
        _tables = [NSMutableDictionary dictionary];
        bundles_by_path[path] = self;
    }
    return self;
}
- (instancetype)initWithURL:(NSURL *)url { return url.isFileURL ? [self initWithPath:url.path] : nil; }

- (NSString *)bundlePath { return _path; }
- (NSURL *)bundleURL { return [NSURL fileURLWithPath:_path isDirectory:YES]; }
- (NSString *)resourcePath {
    return _resources ?: _path;
}
- (NSURL *)resourceURL { return [NSURL fileURLWithPath:self.resourcePath isDirectory:YES]; }
- (NSString *)executablePath {
    if (_executablePath) return _executablePath;
    NSString *name = self.infoDictionary[@"CFBundleExecutable"];
    if (!name) return nil;
    NSString *p = _contents == _path ? [_path stringByAppendingPathComponent:name]
                                     : [[_contents stringByAppendingPathComponent:@"MacOS"] stringByAppendingPathComponent:name];
    return exists(p) ? p : nil;
}
- (NSURL *)executableURL {
    NSString *p = self.executablePath;
    return p ? [NSURL fileURLWithPath:p] : nil;
}
- (NSString *)privateFrameworksPath { return [_contents stringByAppendingPathComponent:@"Frameworks"]; }
- (NSURL *)privateFrameworksURL { return [NSURL fileURLWithPath:self.privateFrameworksPath isDirectory:YES]; }
- (NSString *)sharedFrameworksPath { return [_contents stringByAppendingPathComponent:@"SharedFrameworks"]; }
- (NSURL *)sharedFrameworksURL { return [NSURL fileURLWithPath:self.sharedFrameworksPath isDirectory:YES]; }
- (NSString *)sharedSupportPath { return [_contents stringByAppendingPathComponent:@"SharedSupport"]; }
- (NSURL *)sharedSupportURL { return [NSURL fileURLWithPath:self.sharedSupportPath isDirectory:YES]; }
- (NSString *)builtInPlugInsPath { return [_contents stringByAppendingPathComponent:@"PlugIns"]; }
- (NSURL *)builtInPlugInsURL { return [NSURL fileURLWithPath:self.builtInPlugInsPath isDirectory:YES]; }
- (NSURL *)appStoreReceiptURL {
    return [NSURL fileURLWithPath:[_contents stringByAppendingPathComponent:@"_MASReceipt/receipt"]];
}

- (NSDictionary<NSString *, id> *)infoDictionary {
    @synchronized(self) {
        if (!_info) {
            NSData *data = [NSData dataWithContentsOfFile:[_contents stringByAppendingPathComponent:@"Info.plist"]];
            if (!data && _resources && _resources != _contents)
                data = [NSData dataWithContentsOfFile:[_resources stringByAppendingPathComponent:@"Info.plist"]];
            id plist = data ? [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:NULL] : nil;
            _info = [plist isKindOfClass:[NSDictionary class]] ? plist : bn_system_framework_info(_path) ?: @{};
        }
        return _info;
    }
}
- (NSDictionary<NSString *, id> *)localizedInfoDictionary {
    NSMutableDictionary *d = [self.infoDictionary mutableCopy];
    NSDictionary *loc = [self _table:@"InfoPlist"];
    if (loc) [d addEntriesFromDictionary:loc];
    return d;
}
- (id)objectForInfoDictionaryKey:(NSString *)key {
    id v = [self _table:@"InfoPlist"][key];
    return v ?: self.infoDictionary[key];
}
- (NSString *)bundleIdentifier { return self.infoDictionary[@"CFBundleIdentifier"]; }
- (NSString *)developmentLocalization { return self.infoDictionary[@"CFBundleDevelopmentRegion"] ?: @"en"; }
- (NSArray<NSString *> *)localizations {
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *f in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:self.resourcePath error:NULL])
        if ([f.pathExtension isEqualToString:@"lproj"]) [out addObject:f.stringByDeletingPathExtension];
    return out;
}
- (NSArray<NSString *> *)preferredLocalizations { return @[ self.developmentLocalization ]; }
+ (NSArray<NSString *> *)preferredLocalizationsFromArray:(NSArray<NSString *> *)localizations {
    return [self preferredLocalizationsFromArray:localizations forPreferences:nil];
}
+ (NSArray<NSString *> *)preferredLocalizationsFromArray:(NSArray<NSString *> *)localizations
                                         forPreferences:(NSArray<NSString *> *)preferences {
    if (!localizations.count) return @[];
    NSMutableArray<_BNLocaleTag *> *candidates = [NSMutableArray arrayWithCapacity:localizations.count];
    for (NSString *have in localizations) {
        _BNLocaleTag *ct = [_BNLocaleTag tagWithString:have];
        if (ct) [candidates addObject:ct];
    }
    for (NSString *wanted in preferences ?: [NSLocale preferredLanguages]) {
        _BNLocaleTag *wt = [_BNLocaleTag tagWithString:wanted];
        if (!wt) continue;
        /* Tier 1: exact normalized tag match (e.g. fr-ca <-> fr_CA). */
        for (_BNLocaleTag *ct in candidates)
            if ([ct->_tag isEqualToString:wt->_tag]) return @[ ct->_raw ];
        /* Tier 2: progressive BCP-47 prefix fallback (zh-Hans-CN -> zh-Hans -> zh, en-US -> en). */
        NSArray<NSString *> *wparts = [wt->_tag componentsSeparatedByString:@"-"];
        for (NSUInteger len = wparts.count; len > 1; len--) {
            NSString *prefix = [[wparts subarrayWithRange:NSMakeRange(0, len - 1)] componentsJoinedByString:@"-"];
            for (_BNLocaleTag *ct in candidates)
                if ([ct->_tag isEqualToString:prefix]) return @[ ct->_raw ];
        }
        /* Tier 3: same language + same effective script (e.g. zh-CN -> zh-Hans, zh-Hans-SG -> zh-Hans-CN). */
        if (wt->_script) {
            for (_BNLocaleTag *ct in candidates)
                if ([ct->_lang isEqualToString:wt->_lang] && ct->_script &&
                    [ct->_script isEqualToString:wt->_script] && !ct->_region)
                    return @[ ct->_raw ];
            for (_BNLocaleTag *ct in candidates)
                if ([ct->_lang isEqualToString:wt->_lang] && ct->_script &&
                    [ct->_script isEqualToString:wt->_script])
                    return @[ ct->_raw ];
        }
        /* Tier 4: same base language, different region, without conflicting scripts (e.g. pt-PT -> pt_BR). */
        for (_BNLocaleTag *ct in candidates) {
            if (![ct->_lang isEqualToString:wt->_lang]) continue;
            if (wt->_script && ct->_script && ![wt->_script isEqualToString:ct->_script]) continue;
            return @[ ct->_raw ];
        }
    }
    for (NSString *fallback in @[ @"en", @"English", @"Base" ])
        if ([localizations containsObject:fallback]) return @[ fallback ];
    for (NSString *fallback in @[ @"en", @"English", @"Base" ]) {
        for (NSString *have in localizations)
            if ([have isKindOfClass:[NSString class]] && [have caseInsensitiveCompare:fallback] == NSOrderedSame)
                return @[ have ];
    }
    return @[ localizations.firstObject ];
}
- (NSString *)pathForAuxiliaryExecutable:(NSString *)name {
    NSString *dir = self.executablePath.stringByDeletingLastPathComponent;
    NSString *p = dir && name.length ? [dir stringByAppendingPathComponent:name] : nil;
    return p && [[NSFileManager defaultManager] fileExistsAtPath:p] ? p : nil;
}
- (NSURL *)URLForAuxiliaryExecutable:(NSString *)name {
    NSString *p = [self pathForAuxiliaryExecutable:name];
    return p ? [NSURL fileURLWithPath:p] : nil;
}
/* ---- code ---- */

/* The file dlopen takes for this bundle's code. macOS's own frameworks have none on disk. */
- (NSString *)_binary {
    NSString *path = self.executablePath;
    if (path || !bn_system_framework_info(_path)) return path;
    return [_path stringByAppendingPathComponent:_path.lastPathComponent.stringByDeletingPathExtension];
}
/* Two bundles may export the same name, so a bundle's handle finds its own
 * symbols only. The system's frameworks re-export each other's. */
- (void *)_handle:(int)mode {
    NSString *binary = _main ? nil : [self _binary];
    if (_main) return RTLD_DEFAULT;
    return binary ? dlopen(binary.fileSystemRepresentation, mode | RTLD_LAZY | (bn_system_framework_info(_path) ? 0 : RTLD_FIRST)) : NULL;
}
/* For CFBundleGetFunctionPointerForName, which loads the bundle first. */
- (void *)_bn_symbol:(const char *)name {
    if (![self load]) return NULL;
    void *handle = [self _handle:RTLD_NOLOAD];
    return handle ? dlsym(handle, name) : NULL;
}
- (NSArray<NSNumber *> *)executableArchitectures {
    NSString *binary = self.executablePath;
    NSData *head = binary ? [[NSFileHandle fileHandleForReadingAtPath:binary] readDataOfLength:4096] : nil;
    const uint32_t *words = head.bytes;
    NSUInteger count = head.length / 4;
    if (count < 2) return nil;
    if (words[0] == 0xfeedfacf || words[0] == 0xfeedface) return @[ @(words[1]) ];
    BOOL wide = words[0] == 0xbfbafeca;
    if (!wide && words[0] != 0xbebafeca) return nil;
    NSMutableArray *found = [NSMutableArray array];
    for (NSUInteger i = 0, at = 2; i < __builtin_bswap32(words[1]) && at < count; i++, at += wide ? 8 : 5)
        [found addObject:@(__builtin_bswap32(words[at]))];
    return found;
}
- (BOOL)preflightAndReturnError:(NSError **)error {
    if (error) *error = nil;
    if (self.isLoaded) return YES;
    NSString *binary = [self _binary];
    NSInteger code = !binary ? NSFileNoSuchFileError : 0;
    if (binary && self.executablePath) {
        NSArray *kinds = self.executableArchitectures;
        if (!kinds) code = NSExecutableNotLoadableError;
        else if (![kinds containsObject:@(NSBundleExecutableArchitectureX86_64)]) code = NSExecutableArchitectureMismatchError;
    }
    if (code && error) *error = [self _loadError:code reason:nil];
    return !code;
}
- (NSError *)_loadError:(NSInteger)code reason:(NSString *)reason {
    NSMutableDictionary *info = [@{NSFilePathErrorKey: self.executablePath ?: _path, @"NSBundlePath": _path} mutableCopy];
    info[NSLocalizedDescriptionKey] = [NSString stringWithFormat:@"The bundle “%@” couldn’t be loaded%@.", _path.lastPathComponent,
                                       code == NSFileNoSuchFileError ? @" because its executable couldn’t be located" : @""];
    if (reason) info[@"NSDebugDescription"] = reason;
    return [NSError errorWithDomain:NSCocoaErrorDomain code:code userInfo:info];
}
- (BOOL)isLoaded { return _main || [self _handle:RTLD_NOLOAD] != NULL; }
- (NSArray<NSString *> *)_classNames {
    NSString *binary = [self _binary];
    char real[PATH_MAX];
    unsigned count = 0;
    const char **names = binary && realpath(binary.fileSystemRepresentation, real) ? objc_copyClassNamesForImage(real, &count) : NULL;
    NSMutableArray *found = [NSMutableArray array];
    for (unsigned i = 0; i < count; i++) [found addObject:@(names[i])];
    free(names);
    return found;
}
- (BOOL)load { return [self loadAndReturnError:NULL]; }
- (BOOL)loadAndReturnError:(NSError **)error {
    if (![self preflightAndReturnError:error]) return NO;
    if (self.isLoaded) return YES;
    if (![self _handle:0]) {
        const char *why = dlerror();
        if (error) *error = [self _loadError:NSExecutableLoadError reason:why ? @(why) : nil];
        return NO;
    }
    [NSNotificationCenter.defaultCenter postNotificationName:NSBundleDidLoadNotification object:self
                                                    userInfo:@{NSLoadedClasses: [self _classNames]}];
    return YES;
}
/* Code is never unmapped, as on macOS where any Objective-C is in it. */
- (BOOL)unload { return NO; }
- (Class)principalClass {
    if (![self load]) return Nil;
    NSString *name = self.infoDictionary[@"NSPrincipalClass"];
    return NSClassFromString(name.length ? name : [self _classNames].firstObject);
}
- (Class)classNamed:(NSString *)name {
    if (![self load]) return Nil;
    Class found = NSClassFromString(name);
    return found && ([[self _classNames] containsObject:name] || bn_system_framework_info(_path)) ? found : Nil;
}

/* ---- resources ---- */

- (NSArray<NSString *> *)_searchDirectories:(NSString *)subpath localization:(NSString *)localization {
    NSMutableArray<NSString *> *dirs = [NSMutableArray array];
    NSString *root = self.resourcePath;
    NSString *base = subpath.length ? [root stringByAppendingPathComponent:subpath] : root;
    if (!localization.length) [dirs addObject:base];
    NSMutableArray<NSString *> *langs = [NSMutableArray array];
    if (localization.length) {
        [langs addObject:localization];
    } else {
        NSArray<NSString *> *avail = self.localizations;
        if (avail.count) {
            NSArray<NSString *> *pref = [NSBundle preferredLocalizationsFromArray:avail];
            for (NSString *l in pref)
                if (![langs containsObject:l]) [langs addObject:l];
        }
        NSString *dev = self.developmentLocalization;
        if (dev.length && ![langs containsObject:dev]) [langs addObject:dev];
        if (![langs containsObject:@"Base"]) [langs addObject:@"Base"];
    }
    for (NSString *lang in langs) {
        NSString *lproj = [lang stringByAppendingPathExtension:@"lproj"];
        NSString *top = [root stringByAppendingPathComponent:lproj];
        if (subpath.length) top = [top stringByAppendingPathComponent:subpath];
        if (![dirs containsObject:top]) [dirs addObject:top];
        if (subpath.length) {
            NSString *nested = [base stringByAppendingPathComponent:lproj];
            if (![dirs containsObject:nested]) [dirs addObject:nested];
        }
    }
    return dirs;
}
- (NSString *)pathForResource:(NSString *)name ofType:(NSString *)ext inDirectory:(NSString *)subpath
              forLocalization:(NSString *)localization {
    if ([ext hasPrefix:@"."]) ext = [ext substringFromIndex:1];
    if (!name.length && !ext.length) return nil;
    NSArray<NSString *> *dirs = [self _searchDirectories:subpath localization:localization];
    if (!name.length) {
        for (NSString *dir in dirs) {
            for (NSString *f in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:NULL])
                if ([f.pathExtension isEqualToString:ext]) return [dir stringByAppendingPathComponent:f];
        }
        return nil;
    }
    NSString *file = ext.length ? [name stringByAppendingPathExtension:ext] : name;
    for (NSString *dir in dirs) {
        NSString *p = [dir stringByAppendingPathComponent:file];
        if (exists(p)) return p;
    }
    return nil;
}
- (NSString *)pathForResource:(NSString *)name ofType:(NSString *)ext inDirectory:(NSString *)subpath {
    return [self pathForResource:name ofType:ext inDirectory:subpath forLocalization:nil];
}
/* In a directory that need not be a bundle's: a name found there, or in the
 * language folders beside it. */
+ (NSString *)pathForResource:(NSString *)name ofType:(NSString *)ext inDirectory:(NSString *)directory {
    NSString *file = ext.length ? [name stringByAppendingPathExtension:ext] : name;
    if (!file.length || !directory) return nil;
    NSString *path = [directory stringByAppendingPathComponent:file];
    if (exists(path)) return path;
    for (NSString *language in [NSBundle mainBundle].preferredLocalizations) {
        path = [[directory stringByAppendingPathComponent:[language stringByAppendingPathExtension:@"lproj"]] stringByAppendingPathComponent:file];
        if (exists(path)) return path;
    }
    return nil;
}
+ (NSArray<NSString *> *)pathsForResourcesOfType:(NSString *)ext inDirectory:(NSString *)directory {
    NSMutableArray<NSString *> *found = [NSMutableArray array];
    for (NSString *file in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:directory error:NULL])
        if (!ext.length || [file.pathExtension isEqualToString:ext]) [found addObject:[directory stringByAppendingPathComponent:file]];
    return found;
}
+ (NSURL *)URLForResource:(NSString *)name withExtension:(NSString *)ext subdirectory:(NSString *)subpath inBundleWithURL:(NSURL *)url {
    return [[NSBundle bundleWithURL:url] URLForResource:name withExtension:ext subdirectory:subpath];
}
+ (NSArray<NSURL *> *)URLsForResourcesWithExtension:(NSString *)ext subdirectory:(NSString *)subpath inBundleWithURL:(NSURL *)url {
    return [[NSBundle bundleWithURL:url] URLsForResourcesWithExtension:ext subdirectory:subpath];
}
/* There is no AppleScript to load classes from. */
- (void)loadAppleScriptObjectiveCScripts {}
- (NSAttributedString *)localizedAttributedStringForKey:(NSString *)key value:(NSString *)value table:(NSString *)table {
    return [[NSAttributedString alloc] initWithString:[self localizedStringForKey:key value:value table:table]];
}
- (NSString *)pathForResource:(NSString *)name ofType:(NSString *)ext {
    return [self pathForResource:name ofType:ext inDirectory:nil forLocalization:nil];
}
- (NSArray<NSString *> *)pathsForResourcesOfType:(NSString *)ext inDirectory:(NSString *)subpath
                                 forLocalization:(NSString *)localization {
    if ([ext hasPrefix:@"."]) ext = [ext substringFromIndex:1];
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *dir in [self _searchDirectories:subpath localization:localization])
        for (NSString *f in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:NULL])
            if (!ext.length || [f.pathExtension isEqualToString:ext]) [out addObject:[dir stringByAppendingPathComponent:f]];
    return out;
}
- (NSArray<NSString *> *)pathsForResourcesOfType:(NSString *)ext inDirectory:(NSString *)subpath {
    return [self pathsForResourcesOfType:ext inDirectory:subpath forLocalization:nil];
}
- (NSURL *)URLForResource:(NSString *)name withExtension:(NSString *)ext subdirectory:(NSString *)subpath
             localization:(NSString *)localization {
    NSString *p = [self pathForResource:name ofType:ext inDirectory:subpath forLocalization:localization];
    return p ? [NSURL fileURLWithPath:p] : nil;
}
- (NSURL *)URLForResource:(NSString *)name withExtension:(NSString *)ext subdirectory:(NSString *)subpath {
    return [self URLForResource:name withExtension:ext subdirectory:subpath localization:nil];
}
- (NSURL *)URLForResource:(NSString *)name withExtension:(NSString *)ext {
    return [self URLForResource:name withExtension:ext subdirectory:nil localization:nil];
}
- (NSArray<NSURL *> *)URLsForResourcesWithExtension:(NSString *)ext subdirectory:(NSString *)subpath
                                       localization:(NSString *)localization {
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *p in [self pathsForResourcesOfType:ext inDirectory:subpath forLocalization:localization])
        [out addObject:[NSURL fileURLWithPath:p]];
    return out;
}
- (NSArray<NSURL *> *)URLsForResourcesWithExtension:(NSString *)ext subdirectory:(NSString *)subpath {
    return [self URLsForResourcesWithExtension:ext subdirectory:subpath localization:nil];
}

- (NSDictionary *)_table:(NSString *)table {
    @synchronized(self) {
        id cached = _tables[table];
        if (cached) return cached == [NSNull null] ? nil : cached;
        NSString *p = [self pathForResource:table ofType:@"strings"];
        NSDictionary *d = p ? read_table(p) : nil;
        _tables[table] = d ?: (id)[NSNull null];
        return d;
    }
}
- (NSString *)localizedStringForKey:(NSString *)key value:(NSString *)value table:(NSString *)table {
    if (!key) return value ?: @"";
    NSString *s = [self _table:table.length ? table : @"Localizable"][key];
    if ([s isKindOfClass:[NSString class]]) return s;
    return value.length ? value : key;
}
- (NSString *)description { return [NSString stringWithFormat:@"NSBundle <%@>%@", _path, self.isLoaded ? @" (loaded)" : @" (not yet loaded)"]; }
@end

CFArrayRef CFBundleCopyLocalizationsForPreferences(CFArrayRef localizations, CFArrayRef preferences) {
    if (!localizations) return NULL;
    NSArray<NSString *> *result = [NSBundle
        preferredLocalizationsFromArray:(__bridge NSArray *)localizations
                         forPreferences:(__bridge NSArray *)preferences];
    return (__bridge_retained CFArrayRef)result;
}

CFArrayRef CFBundleCopyPreferredLocalizationsFromArray(CFArrayRef localizations) {
    return CFBundleCopyLocalizationsForPreferences(localizations, NULL);
}

/* The Script Manager's numbers for localizations. */
static const struct { const char *name; SInt32 language, region, script; } script_codes[] = {
    {"en", 0, 0, 0}, {"en_GB", 0, 2, 0}, {"fr", 1, 1, 0}, {"de", 2, 3, 0}, {"it", 3, 4, 0}, {"nl", 4, 6, 0}, {"sv", 5, 7, 0},
    {"es", 6, 8, 0}, {"da", 7, 9, 0}, {"pt_PT", 8, 10, 0}, {"pt", 8, 71, 0}, {"no", 9, 12, 0}, {"he", 10, 13, 5},
    {"ja", 11, 14, 1}, {"ar", 12, 16, 4}, {"fi", 13, 17, 0}, {"el", 14, 20, 6}, {"tr", 17, 24, 35}, {"zh_TW", 19, 53, 2},
    {"ko", 23, 51, 3}, {"pl", 25, 42, 29}, {"hu", 26, 43, 29}, {"ru", 32, 49, 7}, {"zh_CN", 33, 52, 25}, {"cs", 38, 56, 29},
};
Boolean CFBundleGetLocalizationInfoForLocalization(CFStringRef name, SInt32 *language, SInt32 *region, SInt32 *script, CFStringEncoding *encoding) {
    NSString *want = name ? [(__bridge NSString *)name stringByReplacingOccurrencesOfString:@"-" withString:@"_"]
                          : [NSBundle mainBundle].preferredLocalizations.firstObject ?: @"en";
    for (int whole = 1; whole >= 0; whole--) {
        NSString *part = whole ? want : [want componentsSeparatedByString:@"_"].firstObject;
        for (size_t i = 0; i < sizeof script_codes / sizeof *script_codes; i++) {
            if (![part isEqualToString:@(script_codes[i].name)]) continue;
            if (language) *language = script_codes[i].language;
            if (region) *region = script_codes[i].region;
            if (script) *script = script_codes[i].script;
            if (encoding) *encoding = (CFStringEncoding)script_codes[i].script;
            return true;
        }
    }
    if (language) *language = -1;
    if (region) *region = -1;
    if (script) *script = -1;
    if (encoding) *encoding = (CFStringEncoding)-1;
    return false;
}
CFStringRef CFBundleCopyLocalizationForLocalizationInfo(SInt32 language, SInt32 region, SInt32 script, CFStringEncoding encoding) {
    for (int pass = 0; pass < 3; pass++) /* by region, else by language, else by script */
        for (size_t i = 0; i < sizeof script_codes / sizeof *script_codes; i++)
            if (pass == 0 ? region >= 0 && script_codes[i].region == region && (language < 0 || script_codes[i].language == language)
                : pass == 1 ? script_codes[i].language == language : script >= 0 && script_codes[i].script == script)
                return (__bridge_retained CFStringRef) @(script_codes[i].name);
    return NULL;
}
