/* NSWorkspace: opening URLs and files, the applications that do, and what the
 * workspace knows of files and disks. What $BITTEN_OPEN names (a command given
 * the URL) opens everything but applications when that is set. Without it web
 * and mail links go to the Linux desktop's browser when there is one, and the
 * rest to the application that says it opens them (AppKitApplications.m).
 * There is no Finder and no desktop picture. */
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <unistd.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "AppKitApplications.h"

extern char **environ;
enum { AnyRole = 0xffffffff, ApplicationNotFound = -10814 /* kLSApplicationNotFoundErr */ };
typedef void (^OpenHandler)(NSRunningApplication *app, NSError *error);

@implementation NSWorkspaceOpenConfiguration
+ (instancetype)configuration { return [self new]; }
- (instancetype)init {
    if ((self = [super init])) {
        _promptsUserIfNeeded = _addsToRecentItems = _activates = _allowsRunningApplicationSubstitution = YES;
        _arguments = @[];
        _environment = @{};
        _architecture = -1; /* CPU_TYPE_ANY */
    }
    return self;
}
- (id)copyWithZone:(NSZone *)zone {
    NSWorkspaceOpenConfiguration *copy = [[self class] new];
    copy.promptsUserIfNeeded = _promptsUserIfNeeded;
    copy.addsToRecentItems = _addsToRecentItems;
    copy.activates = _activates;
    copy.hides = _hides;
    copy.hidesOthers = _hidesOthers;
    copy.forPrinting = _forPrinting;
    copy.createsNewApplicationInstance = _createsNewApplicationInstance;
    copy.allowsRunningApplicationSubstitution = _allowsRunningApplicationSubstitution;
    copy.requiresUniversalLinks = _requiresUniversalLinks;
    copy.arguments = _arguments;
    copy.environment = _environment;
    copy.appleEvent = _appleEvent;
    copy.architecture = _architecture;
    return copy;
}
@end

@implementation NSWorkspace {
    NSNotificationCenter *_center;
}
+ (NSWorkspace *)sharedWorkspace {
    static NSWorkspace *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        shared = [NSWorkspace new];
        shared->_center = [NSNotificationCenter new];
    });
    return shared;
}
- (NSNotificationCenter *)notificationCenter { return _center; }

/* ---- opening ---- */

/* What opens a URL or file: $BITTEN_OPEN, or for a web or mail link on a
 * Linux desktop the desktop's own choice. NULL when nothing does. */
static NSString *opener_for(NSString *what) {
    const char *set = getenv("BITTEN_OPEN");
    NSFileManager *files = [NSFileManager defaultManager];
    if (set && *set) {
        NSString *command = @(set);
        if ([command containsString:@"/"]) return [files isExecutableFileAtPath:command] ? command : nil;
        for (NSString *directory in [@(getenv("PATH") ?: "") componentsSeparatedByString:@":"]) {
            NSString *path = [directory stringByAppendingPathComponent:command];
            if ([files isExecutableFileAtPath:path]) return path;
        }
        return nil;
    }
    NSString *scheme = [[what componentsSeparatedByString:@":"][0] lowercaseString];
    if (![@[ @"http", @"https", @"mailto" ] containsObject:scheme] || (!getenv("DISPLAY") && !getenv("WAYLAND_DISPLAY"))) return nil;
    return [files isExecutableFileAtPath:@"/usr/bin/xdg-open"] ? @"/usr/bin/xdg-open" : nil;
}
static BOOL give(NSString *opener, NSString *what) {
    pid_t pid;
    char *argv[] = {(char *)opener.fileSystemRepresentation, (char *)what.UTF8String, NULL};
    return posix_spawn(&pid, argv[0], NULL, NULL, argv, environ) == 0;
}
static BOOL is_web_link(NSURL *url) { return [@[ @"http", @"https", @"mailto" ] containsObject:url.scheme.lowercaseString ?: @""]; }
static NSError *not_opened(NSURL *url) {
    NSError *why = [NSError errorWithDomain:NSOSStatusErrorDomain code:ApplicationNotFound userInfo:nil];
    return [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadUnknownError
                           userInfo:url ? @{NSURLErrorKey : url, NSUnderlyingErrorKey : why} : @{NSUnderlyingErrorKey : why}];
}
/* Opens one with what opens it, and says which application that is: this one
 * when it is no Mac program. A web link nothing opens is still shown to whoever
 * reads stderr, which is all a machine without a desktop has. */
static NSRunningApplication *open_url(NSURL *url, NSString *what, NSWorkspaceOpenConfiguration *how, NSError **error) {
    if (bn_is_application(url)) {
        BOOL may = bn_link_may_start(url);
        fprintf(stderr, may ? "bitten: open %s\n" : "bitten: not opened, as a link starts only what is in an Applications folder or in this program: %s\n", what.UTF8String);
        if (may) return bn_launch(url, nil, how, error);
        if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadNoPermissionError userInfo:@{NSURLErrorKey : url}];
        return nil;
    }
    if (!url || (url.isFileURL && ![[NSFileManager defaultManager] fileExistsAtPath:url.path])) {
        if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileNoSuchFileError userInfo:url ? @{NSURLErrorKey : url} : nil];
        return nil;
    }
    fprintf(stderr, "bitten: open %s\n", what.UTF8String);
    NSString *opener = opener_for(what);
    const char *set = getenv("BITTEN_OPEN");
    if (opener ? give(opener, what) : is_web_link(url) && !(set && *set) && !bn_applications_for_url(url, AnyRole).count)
        return [NSRunningApplication currentApplication];
    NSURL *app = opener || (set && *set) ? nil : bn_applications_for_url(url, AnyRole).firstObject;
    if (app) return bn_launch(app, @[ url ], how, error);
    if (error) *error = not_opened(url);
    return nil;
}
static NSRunningApplication *open_with(NSArray<NSURL *> *urls, NSURL *app, NSWorkspaceOpenConfiguration *how, NSError **error) {
    NSString *opener = urls.count ? opener_for(urls[0].absoluteString) : nil;
    if (!opener || ![app.path isEqualToString:opener]) return bn_launch(app, urls, how, error);
    for (NSURL *url in urls)
        if (!open_url(url, url.absoluteString, how, error)) return nil;
    return [NSRunningApplication currentApplication];
}
static void answer(OpenHandler handler, NSRunningApplication *app, NSError *error) {
    if (handler) dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{ handler(app, app ? nil : error); });
}
- (BOOL)openURL:(NSURL *)url { return open_url(url, url.absoluteString, nil, NULL) != nil; }
- (void)openURL:(NSURL *)url configuration:(NSWorkspaceOpenConfiguration *)configuration completionHandler:(OpenHandler)handler {
    NSError *error = nil;
    NSRunningApplication *app = open_url(url, url.absoluteString, configuration, &error);
    answer(handler, app, error);
}
- (void)openURLs:(NSArray<NSURL *> *)urls withApplicationAtURL:(NSURL *)appURL configuration:(NSWorkspaceOpenConfiguration *)configuration
    completionHandler:(OpenHandler)handler {
    NSError *error = nil;
    NSRunningApplication *app = open_with(urls, appURL, configuration, &error);
    answer(handler, app, error);
}
- (void)openApplicationAtURL:(NSURL *)appURL configuration:(NSWorkspaceOpenConfiguration *)configuration completionHandler:(OpenHandler)handler {
    NSError *error = nil;
    NSRunningApplication *app = bn_launch(appURL, nil, configuration, &error);
    answer(handler, app, error);
}
- (BOOL)openFile:(NSString *)path { return path.length && open_url([NSURL fileURLWithPath:path], path, nil, NULL); }
- (BOOL)openTempFile:(NSString *)path { return [self openFile:path]; }
- (BOOL)openFile:(NSString *)path withApplication:(NSString *)application {
    if (!application.length) return [self openFile:path];
    NSURL *app = bn_application_named(application);
    return app && path.length && [[NSFileManager defaultManager] fileExistsAtPath:path] && bn_launch(app, @[ [NSURL fileURLWithPath:path] ], nil, NULL);
}
- (BOOL)openFile:(NSString *)path withApplication:(NSString *)application andDeactivate:(BOOL)deactivate {
    return [self openFile:path withApplication:application];
}
/* Showing a file is the Finder's: only $BITTEN_OPEN can. */
- (BOOL)selectFile:(NSString *)path inFileViewerRootedAtPath:(NSString *)root {
    NSString *what = path ?: root, *opener = opener_for(what ?: @"");
    fprintf(stderr, "bitten: show %s\n", what.UTF8String ?: "");
    return what && opener && give(opener, what);
}
- (void)activateFileViewerSelectingURLs:(NSArray<NSURL *> *)urls {
    for (NSURL *url in urls) [self selectFile:url.path inFileViewerRootedAtPath:@""];
}

/* The older ways to say how: NSWorkspaceLaunchOptions and a dictionary. */
static NSWorkspaceOpenConfiguration *how_from(NSWorkspaceLaunchOptions options, NSDictionary *configuration) {
    NSWorkspaceOpenConfiguration *how = [NSWorkspaceOpenConfiguration configuration];
    how.activates = !(options & NSWorkspaceLaunchWithoutActivation);
    how.addsToRecentItems = !(options & NSWorkspaceLaunchWithoutAddingToRecents);
    how.forPrinting = (options & NSWorkspaceLaunchAndPrint) != 0;
    how.hides = (options & NSWorkspaceLaunchAndHide) != 0;
    how.hidesOthers = (options & NSWorkspaceLaunchAndHideOthers) != 0;
    how.createsNewApplicationInstance = (options & NSWorkspaceLaunchNewInstance) != 0;
    NSArray *arguments = configuration[NSWorkspaceLaunchConfigurationArguments];
    NSDictionary *environment = configuration[NSWorkspaceLaunchConfigurationEnvironment];
    if ([arguments isKindOfClass:[NSArray class]]) how.arguments = arguments;
    if ([environment isKindOfClass:[NSDictionary class]]) how.environment = environment;
    how.appleEvent = configuration[NSWorkspaceLaunchConfigurationAppleEvent];
    return how;
}
- (NSRunningApplication *)launchApplicationAtURL:(NSURL *)url options:(NSWorkspaceLaunchOptions)options configuration:(NSDictionary *)configuration
                                           error:(NSError **)error {
    return bn_launch(url, nil, how_from(options, configuration), error);
}
- (NSRunningApplication *)openURL:(NSURL *)url options:(NSWorkspaceLaunchOptions)options configuration:(NSDictionary *)configuration error:(NSError **)error {
    return open_url(url, url.absoluteString, how_from(options, configuration), error);
}
- (NSRunningApplication *)openURLs:(NSArray<NSURL *> *)urls withApplicationAtURL:(NSURL *)app options:(NSWorkspaceLaunchOptions)options
                     configuration:(NSDictionary *)configuration error:(NSError **)error {
    return open_with(urls, app, how_from(options, configuration), error);
}
- (BOOL)openURLs:(NSArray<NSURL *> *)urls withAppBundleIdentifier:(NSString *)identifier options:(NSWorkspaceLaunchOptions)options
    additionalEventParamDescriptor:(NSAppleEventDescriptor *)descriptor launchIdentifiers:(NSArray<NSNumber *> **)launched {
    if (launched) *launched = nil;
    NSWorkspaceOpenConfiguration *how = how_from(options, nil);
    if (identifier) {
        NSURL *app = bn_applications_with_identifier(identifier).firstObject;
        return app && bn_launch(app, urls, how, NULL);
    }
    BOOL ok = urls.count != 0;
    for (NSURL *url in urls) ok = open_url(url, url.absoluteString, how, NULL) && ok;
    return ok;
}
- (BOOL)launchAppWithBundleIdentifier:(NSString *)identifier options:(NSWorkspaceLaunchOptions)options
       additionalEventParamDescriptor:(id)descriptor launchIdentifier:(NSNumber **)launched {
    if (launched) *launched = nil;
    NSURL *app = bn_applications_with_identifier(identifier).firstObject;
    return app && bn_launch(app, nil, how_from(options, nil), NULL);
}
- (BOOL)launchApplication:(NSString *)name {
    NSURL *app = bn_application_named(name);
    return app && bn_launch(app, nil, nil, NULL);
}
- (BOOL)launchApplication:(NSString *)name showIcon:(BOOL)show autolaunch:(BOOL)automatic { return [self launchApplication:name]; }

/* ---- the applications ---- */

- (NSArray<NSURL *> *)URLsForApplicationsWithBundleIdentifier:(NSString *)identifier { return bn_applications_with_identifier(identifier); }
- (NSURL *)URLForApplicationWithBundleIdentifier:(NSString *)identifier { return bn_applications_with_identifier(identifier).firstObject; }
- (NSString *)absolutePathForAppBundleWithIdentifier:(NSString *)identifier { return bn_applications_with_identifier(identifier).firstObject.path; }
- (NSString *)fullPathForApplication:(NSString *)name { return bn_application_named(name).path; }
/* Launch Services' too. Its opener comes first, as it is what opens the URL. */
- (NSArray<NSURL *> *)_bn_applicationsForURL:(NSURL *)url roles:(uint32_t)roles {
    NSArray *apps = url ? bn_applications_for_url(url, roles) : @[];
    NSString *opener = url ? opener_for(url.absoluteString) : nil;
    return opener ? [@[ [NSURL fileURLWithPath:opener] ] arrayByAddingObjectsFromArray:apps] : apps;
}
- (NSArray<NSURL *> *)_bn_applicationsForType:(NSString *)type roles:(uint32_t)roles { return bn_applications_for_type(type, roles); }
- (BOOL)_bn_application:(NSURL *)app opensURL:(NSURL *)url roles:(uint32_t)roles { return bn_application_opens(app, url, roles); }
static NSArray<NSString *> *identifiers(NSArray<NSURL *> *apps) {
    NSMutableOrderedSet *all = [NSMutableOrderedSet orderedSet];
    for (NSURL *app in apps) {
        NSString *identifier = [NSBundle bundleWithURL:app].bundleIdentifier;
        if (identifier) [all addObject:identifier];
    }
    return all.array;
}
- (NSURL *)_bn_applicationNamed:(NSString *)name { return bn_application_named(name); }
- (NSArray<NSString *> *)_bn_identifiersForType:(NSString *)type roles:(uint32_t)roles { return identifiers(bn_applications_for_type(type, roles)); }
- (NSArray<NSString *> *)_bn_identifiersForScheme:(NSString *)scheme { return identifiers(bn_applications_for_scheme(scheme)); }
- (NSArray<NSURL *> *)URLsForApplicationsToOpenURL:(NSURL *)url { return [self _bn_applicationsForURL:url roles:AnyRole]; }
- (NSURL *)URLForApplicationToOpenURL:(NSURL *)url { return [self _bn_applicationsForURL:url roles:AnyRole].firstObject; }
- (NSArray<NSURL *> *)URLsForApplicationsToOpenContentType:(UTType *)type { return bn_applications_for_type(type.identifier, AnyRole); }
- (NSURL *)URLForApplicationToOpenContentType:(UTType *)type { return bn_applications_for_type(type.identifier, AnyRole).firstObject; }
/* Which program opens what is the desktop's to say, not changed from here. */
static void refuse(void (^completion)(NSError *)) {
    if (!completion) return;
    NSError *error = [NSError errorWithDomain:NSCocoaErrorDomain code:3328 /* NSFeatureUnsupportedError */
                                     userInfo:@{NSLocalizedDescriptionKey : @"The default application can’t be changed."}];
    dispatch_async(dispatch_get_main_queue(), ^{ completion(error); });
}
- (void)setDefaultApplicationAtURL:(NSURL *)app toOpenContentType:(UTType *)type completionHandler:(void (^)(NSError *))completion {
    refuse(completion);
}
- (void)setDefaultApplicationAtURL:(NSURL *)app toOpenURLsWithScheme:(NSString *)scheme completionHandler:(void (^)(NSError *))completion {
    refuse(completion);
}
- (void)setDefaultApplicationAtURL:(NSURL *)app toOpenContentTypeOfFileAtURL:(NSURL *)file completionHandler:(void (^)(NSError *))completion {
    refuse(completion);
}
- (void)setDefaultApplicationAtURL:(NSURL *)app toOpenFileAtURL:(NSURL *)file completionHandler:(void (^)(NSError *))completion {
    refuse(completion);
}
- (NSRunningApplication *)frontmostApplication { return [NSRunningApplication currentApplication]; }
- (NSRunningApplication *)menuBarOwningApplication { return [NSRunningApplication currentApplication]; }
- (NSArray<NSRunningApplication *> *)runningApplications { return bn_running_applications(); }
static NSDictionary *described(NSRunningApplication *app) {
    NSMutableDictionary *all = [NSMutableDictionary dictionary];
    all[@"NSApplicationPath"] = app.bundleURL.path;
    all[@"NSApplicationName"] = app.localizedName;
    all[@"NSApplicationBundleIdentifier"] = app.bundleIdentifier;
    all[@"NSApplicationProcessIdentifier"] = @(app.processIdentifier);
    return all;
}
- (NSDictionary *)activeApplication { return described(self.frontmostApplication); }
- (NSArray<NSDictionary *> *)launchedApplications {
    NSMutableArray *all = [NSMutableArray array];
    for (NSRunningApplication *app in bn_running_applications())
        if (app.activationPolicy == NSApplicationActivationPolicyRegular) [all addObject:described(app)];
    return all;
}
- (void)hideOtherApplications { [NSApp hideOtherApplications:nil]; }
- (NSInteger)extendPowerOffBy:(NSInteger)requested { return 0; }

/* ---- the desktop picture and disks: neither is here ---- */

static BOOL unsupported(NSError **error, NSURL *url) {
    if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFeatureUnsupportedError userInfo:url ? @{NSURLErrorKey : url} : nil];
    return NO;
}
- (NSURL *)desktopImageURLForScreen:(NSScreen *)screen { return nil; }
- (NSDictionary *)desktopImageOptionsForScreen:(NSScreen *)screen { return nil; }
- (BOOL)setDesktopImageURL:(NSURL *)url forScreen:(NSScreen *)screen options:(NSDictionary *)options error:(NSError **)error {
    return unsupported(error, url);
}
- (BOOL)unmountAndEjectDeviceAtURL:(NSURL *)url error:(NSError **)error { return unsupported(error, url); }
- (BOOL)unmountAndEjectDeviceAtPath:(NSString *)path { return NO; }
- (NSArray<NSString *> *)mountedRemovableMedia { return @[]; }
- (NSArray<NSString *> *)mountedLocalVolumePaths { return @[ @"/" ]; }
- (BOOL)getFileSystemInfoForPath:(NSString *)path isRemovable:(BOOL *)removable isWritable:(BOOL *)writable
                   isUnmountable:(BOOL *)unmountable description:(NSString **)description type:(NSString **)type {
    if (![[NSFileManager defaultManager] fileExistsAtPath:path]) return NO;
    if (removable) *removable = NO;
    if (writable) *writable = [[NSFileManager defaultManager] isWritableFileAtPath:path];
    if (unmountable) *unmountable = NO;
    if (description) *description = @"hard";
    if (type) *type = @"apfs";
    return YES;
}
- (BOOL)setIcon:(NSImage *)image forFile:(NSString *)fullPath options:(NSUInteger)options { return NO; }

/* ---- files ---- */

- (NSString *)typeOfFile:(NSString *)path error:(NSError **)error {
    NSString *type = bn_uti_of_file(path);
    if (!type && error)
        *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadNoSuchFileError userInfo:path ? @{NSFilePathErrorKey : path} : nil];
    return type;
}
- (NSString *)localizedDescriptionForType:(NSString *)type { return type ? [UTType typeWithIdentifier:type].localizedDescription : nil; }
- (NSString *)preferredFilenameExtensionForType:(NSString *)type { return type ? [UTType typeWithIdentifier:type].preferredFilenameExtension : nil; }
- (BOOL)filenameExtension:(NSString *)extension isValidForType:(NSString *)type {
    UTType *wanted = type ? [UTType typeWithIdentifier:type] : nil;
    return extension.length && wanted && [UTType typesWithTag:extension tagClass:UTTagClassFilenameExtension conformingToType:wanted].count != 0;
}
- (BOOL)type:(NSString *)first conformsToType:(NSString *)second {
    UTType *type = first ? [UTType typeWithIdentifier:first] : nil, *wide = second ? [UTType typeWithIdentifier:second] : nil;
    return type && wide && [type conformsToType:wide];
}
- (BOOL)getInfoForFile:(NSString *)path application:(NSString **)application type:(NSString **)type {
    if (!path || ![[NSFileManager defaultManager] fileExistsAtPath:path]) return NO;
    if (application) *application = [self URLForApplicationToOpenURL:[NSURL fileURLWithPath:path]].path;
    if (type) *type = path.pathExtension;
    return YES;
}
- (BOOL)isFilePackageAtPath:(NSString *)path {
    struct stat st;
    if (!path || stat(path.fileSystemRepresentation, &st) != 0 || !S_ISDIR(st.st_mode)) return NO;
    if ([@[ @"app", @"bundle", @"framework", @"plugin", @"kext", @"rtfd" ] containsObject:path.pathExtension.lowercaseString]) return YES;
    return [self type:bn_uti_of_file(path.stringByResolvingSymlinksInPath) conformsToType:@"com.apple.package"];
}
- (void)recycleURLs:(NSArray<NSURL *> *)urls completionHandler:(void (^)(NSDictionary<NSURL *, NSURL *> *, NSError *))handler {
    NSMutableDictionary *moved = [NSMutableDictionary dictionary];
    NSError *error = nil;
    for (NSURL *url in urls) {
        NSURL *now = nil;
        if ([[NSFileManager defaultManager] trashItemAtURL:url resultingItemURL:&now error:&error]) moved[url] = now;
    }
    if (handler) dispatch_async(dispatch_get_main_queue(), ^{ handler(moved, error); });
}
/* "a copy.txt", then "a copy 2.txt". */
static NSURL *duplicate(NSURL *url, NSError **error) {
    NSString *folder = url.path.stringByDeletingLastPathComponent, *extension = url.pathExtension;
    NSString *name = url.lastPathComponent.stringByDeletingPathExtension;
    for (int i = 1;; i++) {
        NSString *copy = i == 1 ? [name stringByAppendingString:@" copy"] : [name stringByAppendingFormat:@" copy %d", i];
        if (extension.length) copy = [copy stringByAppendingPathExtension:extension];
        copy = [folder stringByAppendingPathComponent:copy];
        if ([[NSFileManager defaultManager] fileExistsAtPath:copy]) continue;
        return [[NSFileManager defaultManager] copyItemAtPath:url.path toPath:copy error:error] ? [NSURL fileURLWithPath:copy] : nil;
    }
}
- (void)duplicateURLs:(NSArray<NSURL *> *)urls completionHandler:(void (^)(NSDictionary<NSURL *, NSURL *> *, NSError *))handler {
    NSMutableDictionary *made = [NSMutableDictionary dictionary];
    NSError *error = nil;
    for (NSURL *url in urls) made[url] = duplicate(url, &error);
    if (handler) dispatch_async(dispatch_get_main_queue(), ^{ handler(made, error); });
}
- (BOOL)performFileOperation:(NSString *)operation source:(NSString *)source destination:(NSString *)destination files:(NSArray *)names tag:(NSInteger *)tag {
    NSFileManager *files = [NSFileManager defaultManager];
    BOOL ok = YES;
    for (NSString *name in names) {
        NSString *from = [source stringByAppendingPathComponent:name], *to = [destination stringByAppendingPathComponent:name];
        BOOL done = NO; /* compressing and encrypting are no longer done on a Mac either */
        if ([operation isEqualToString:NSWorkspaceMoveOperation]) done = destination.length && [files moveItemAtPath:from toPath:to error:NULL];
        else if ([operation isEqualToString:NSWorkspaceCopyOperation]) done = destination.length && [files copyItemAtPath:from toPath:to error:NULL];
        else if ([operation isEqualToString:NSWorkspaceLinkOperation]) done = destination.length && [files linkItemAtPath:from toPath:to error:NULL];
        else if ([operation isEqualToString:NSWorkspaceDestroyOperation]) done = [files removeItemAtPath:from error:NULL];
        else if ([operation isEqualToString:NSWorkspaceRecycleOperation])
            done = [files trashItemAtURL:[NSURL fileURLWithPath:from] resultingItemURL:NULL error:NULL];
        else if ([operation isEqualToString:NSWorkspaceDuplicateOperation]) done = duplicate([NSURL fileURLWithPath:from], NULL) != nil;
        ok = ok && done;
    }
    if (tag) *tag = ok ? 0 : -1;
    [_center postNotificationName:NSWorkspaceDidPerformFileOperationNotification object:self userInfo:@{@"NSOperationNumber" : @(ok ? 0 : -1)}];
    return ok;
}

/* ---- accessibility ---- */

- (BOOL)accessibilityDisplayShouldReduceMotion { return NO; }
- (BOOL)accessibilityDisplayShouldIncreaseContrast { return NO; }
- (BOOL)accessibilityDisplayShouldReduceTransparency { return NO; }
- (BOOL)accessibilityDisplayShouldDifferentiateWithoutColor { return NO; }
- (BOOL)accessibilityDisplayShouldInvertColors { return NO; }
- (BOOL)isVoiceOverEnabled { return NO; }
- (BOOL)isSwitchControlEnabled { return NO; }
- (void)noteFileSystemChanged:(NSString *)path {}
@end

NSString *NSFileTypeForHFSTypeCode(uint32_t hfsFileTypeCode) {
    char s[5] = {
        (char)((hfsFileTypeCode >> 24) & 0xff),
        (char)((hfsFileTypeCode >> 16) & 0xff),
        (char)((hfsFileTypeCode >> 8) & 0xff),
        (char)(hfsFileTypeCode & 0xff),
        0,
    };
    return [NSString stringWithFormat:@"'%s'", s];
}
