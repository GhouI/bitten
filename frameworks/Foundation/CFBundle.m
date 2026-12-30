/* The rest of CFBundle and CFPreferences, over NSBundle and NSUserDefaults
 * (src/frameworks/corefoundation/bundle.c has the most used ones). */
#import "FoundationInternal.h"
#import <objc/runtime.h>

#define BUNDLE(ref) ((__bridge NSBundle *)(ref))
#define STRING(ref) ((__bridge NSString *)(ref))
#define GIVE(type, object) ((__bridge_retained type)(object))
#define URL(ref) ((__bridge NSURL *)(ref))

enum { BUNDLE_TYPE = 208 };
@implementation NSBundle (BittenCFTypeID)
- (CFTypeID)_cfTypeID { return BUNDLE_TYPE; }
@end
CFTypeID CFBundleGetTypeID(void) { return BUNDLE_TYPE; }

CFArrayRef CFBundleCopyExecutableArchitectures(CFBundleRef b) { return GIVE(CFArrayRef, BUNDLE(b).executableArchitectures); }
CFStringRef CFBundleCopyLocalizedString(CFBundleRef b, CFStringRef key, CFStringRef value, CFStringRef table) {
    return GIVE(CFStringRef, [[BUNDLE(b) localizedStringForKey:STRING(key) value:STRING(value) table:STRING(table)] copy]);
}
/* From the first of the languages that has the table and the key in it. */
CFStringRef CFBundleCopyLocalizedStringForLocalizations(CFBundleRef b, CFStringRef key, CFStringRef value, CFStringRef table, CFArrayRef languages) {
    NSString *name = STRING(table).length ? STRING(table) : @"Localizable";
    for (NSString *language in (__bridge NSArray *)languages) {
        NSString *path = [BUNDLE(b) pathForResource:name ofType:@"strings" inDirectory:nil forLocalization:language];
        NSData *data = path ? [NSData dataWithContentsOfFile:path] : nil;
        NSDictionary *strings = data ? [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:NULL] : nil;
        NSString *found = strings[STRING(key)];
        if (found) return GIVE(CFStringRef, found);
    }
    return GIVE(CFStringRef, [(STRING(value).length ? STRING(value) : STRING(key)) copy]);
}
CFArrayRef CFBundleCopyLocalizationsForURL(CFURLRef url) {
    NSBundle *b = [NSBundle bundleWithURL:URL(url)];
    return b.localizations.count ? GIVE(CFArrayRef, b.localizations) : NULL;
}
CFURLRef CFBundleCopyResourceURLInDirectory(CFURLRef url, CFStringRef name, CFStringRef type, CFStringRef folder) {
    return GIVE(CFURLRef, [NSBundle URLForResource:STRING(name) withExtension:STRING(type) subdirectory:STRING(folder) inBundleWithURL:URL(url)]);
}
CFArrayRef CFBundleCopyResourceURLsOfTypeInDirectory(CFURLRef url, CFStringRef type, CFStringRef folder) {
    return GIVE(CFArrayRef, [NSBundle URLsForResourcesWithExtension:STRING(type) subdirectory:STRING(folder) inBundleWithURL:URL(url)]);
}
CFURLRef CFBundleCopySharedFrameworksURL(CFBundleRef b) { return GIVE(CFURLRef, BUNDLE(b).sharedFrameworksURL); }
CFURLRef CFBundleCopySharedSupportURL(CFBundleRef b) { return GIVE(CFURLRef, BUNDLE(b).sharedSupportURL); }
/* The folder Info.plist is in. */
CFURLRef CFBundleCopySupportFilesDirectoryURL(CFBundleRef b) {
    NSURL *contents = [BUNDLE(b).bundleURL URLByAppendingPathComponent:@"Contents" isDirectory:YES];
    return GIVE(CFURLRef, [contents checkResourceIsReachableAndReturnError:NULL] ? contents : BUNDLE(b).bundleURL);
}
CFArrayRef CFBundleCreateBundlesFromDirectory(CFAllocatorRef a, CFURLRef directory, CFStringRef type) {
    NSMutableArray *bundles = [NSMutableArray array];
    for (NSString *path in [NSBundle pathsForResourcesOfType:STRING(type) inDirectory:URL(directory).path]) {
        NSBundle *b = [NSBundle bundleWithPath:path];
        if (b) [bundles addObject:b];
    }
    return GIVE(CFArrayRef, bundles);
}
void CFBundleGetDataPointersForNames(CFBundleRef b, CFArrayRef names, void *table[]) {
    for (CFIndex i = 0; i < CFArrayGetCount(names); i++) table[i] = CFBundleGetDataPointerForName(b, CFArrayGetValueAtIndex(names, i));
}
void CFBundleGetFunctionPointersForNames(CFBundleRef b, CFArrayRef names, void *table[]) { CFBundleGetDataPointersForNames(b, names, table); }
CFStringRef CFBundleGetDevelopmentRegion(CFBundleRef b) {
    return CFBundleGetValueForInfoDictionaryKey(b, kCFBundleDevelopmentRegionKey);
}
CFDictionaryRef CFBundleGetLocalInfoDictionary(CFBundleRef b) {
    static const char kept;
    NSDictionary *info = BUNDLE(b).localizedInfoDictionary;
    objc_setAssociatedObject(BUNDLE(b), &kept, info, OBJC_ASSOCIATION_RETAIN);
    return (__bridge CFDictionaryRef)info;
}
Boolean CFBundleIsExecutableLoaded(CFBundleRef b) { return BUNDLE(b).loaded; }
Boolean CFBundlePreflightExecutable(CFBundleRef b, CFErrorRef *error) {
    NSError *e = nil;
    BOOL ok = [BUNDLE(b) preflightAndReturnError:&e];
    if (error) *error = ok ? NULL : GIVE(CFErrorRef, e);
    return ok;
}
void CFBundleUnloadExecutable(CFBundleRef b) { [BUNDLE(b) unload]; }
/* This is an x86-64 Mac without Rosetta. */
enum { X86_64 = 0x01000007 };
Boolean CFBundleIsArchitectureLoadable(int32_t architecture) { return architecture == X86_64; }
Boolean CFBundleIsExecutableLoadable(CFBundleRef b) { return [BUNDLE(b).executableArchitectures containsObject:@(X86_64)]; }
Boolean CFBundleIsExecutableLoadableForURL(CFURLRef url) {
    NSArray *architectures = (__bridge_transfer NSArray *)CFBundleCopyExecutableArchitecturesForURL(url);
    return [architectures containsObject:@(X86_64)];
}

/* ---- preferences ---- */

extern const CFStringRef kCFPreferencesCurrentApplication;
static NSUserDefaults *own_defaults(void) { return [NSUserDefaults standardUserDefaults]; }
static BOOL is_own(CFStringRef app) { return !app || CFEqual(app, kCFPreferencesCurrentApplication) || CFEqual(app, (__bridge CFStringRef)([NSBundle mainBundle].bundleIdentifier ?: @"")); }
/* A suite is looked in after the program's own preferences. */
void CFPreferencesAddSuitePreferencesToApp(CFStringRef app, CFStringRef suite) { if (is_own(app)) [own_defaults() addSuiteNamed:STRING(suite)]; }
void CFPreferencesRemoveSuitePreferencesFromApp(CFStringRef app, CFStringRef suite) { if (is_own(app)) [own_defaults() removeSuiteNamed:STRING(suite)]; }
/* Whether an administrator's profile decides it: no Mac is managed here. */
Boolean CFPreferencesAppValueIsForced(CFStringRef key, CFStringRef app) { return false; }
/* Everyone who has a preferences file. */
CFArrayRef CFPreferencesCopyApplicationList(CFStringRef user, CFStringRef host) {
    NSMutableArray *apps = [NSMutableArray array];
    NSString *folder = [NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES).firstObject stringByAppendingPathComponent:@"Preferences"];
    for (NSString *path in [NSBundle pathsForResourcesOfType:@"plist" inDirectory:folder])
        [apps addObject:path.lastPathComponent.stringByDeletingPathExtension];
    return apps.count ? GIVE(CFArrayRef, apps) : NULL;
}
