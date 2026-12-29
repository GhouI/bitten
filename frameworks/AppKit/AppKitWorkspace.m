/* NSWorkspace and NSRunningApplication: this application as the one running
 * app, its own notification centre, and opening URLs and files. There is no
 * Finder: opening is reported on stderr and handed to $BITTEN_OPEN (a command
 * given the URL) when that is set. Without it web and mail links go to the
 * Linux desktop's browser when there is one. */
#import <AppKit/AppKit.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <unistd.h>

extern char **environ;

@class UTType;
@implementation NSRunningApplication {
  @public
    pid_t _pid;
}
+ (instancetype)currentApplication {
    static NSRunningApplication *current;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        current = [NSRunningApplication new];
        current->_pid = getpid();
    });
    return current;
}
+ (nullable instancetype)runningApplicationWithProcessIdentifier:(pid_t)pid {
    return pid == getpid() ? [self currentApplication] : nil;
}
+ (NSArray<NSRunningApplication *> *)runningApplicationsWithBundleIdentifier:(NSString *)bundleIdentifier {
    NSRunningApplication *me = [self currentApplication];
    return [me.bundleIdentifier isEqualToString:bundleIdentifier] ? @[ me ] : @[];
}
- (pid_t)processIdentifier { return _pid; }
- (NSString *)bundleIdentifier { return [NSBundle mainBundle].bundleIdentifier; }
- (NSURL *)bundleURL { return [NSBundle mainBundle].bundleURL; }
- (NSURL *)executableURL { return [NSBundle mainBundle].executableURL; }
- (NSString *)localizedName {
    NSDictionary *info = [NSBundle mainBundle].infoDictionary;
    return info[@"CFBundleDisplayName"] ?: info[@"CFBundleName"] ?: [NSProcessInfo processInfo].processName;
}
- (NSImage *)icon { return nil; }
- (BOOL)isActive { return [NSApp isActive]; }
- (BOOL)isHidden { return NO; }
- (BOOL)isTerminated { return NO; }
- (BOOL)isFinishedLaunching { return YES; }
- (NSApplicationActivationPolicy)activationPolicy { return NSApplicationActivationPolicyRegular; }
- (NSDate *)launchDate { return nil; }
- (BOOL)activateWithOptions:(NSUInteger)options {
    [NSApp activate];
    return YES;
}
- (BOOL)activateFromApplication:(NSRunningApplication *)app options:(NSUInteger)options {
    return [self activateWithOptions:options];
}
- (BOOL)hide { return NO; }
- (BOOL)unhide { return YES; }
- (BOOL)terminate {
    [NSApp terminate:nil];
    return YES;
}
- (BOOL)forceTerminate { exit(0); }
@end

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
/* Hands a URL or file to what opens it, or just reports it. */
- (BOOL)_bn_open:(NSString *)what {
    fprintf(stderr, "bitten: open %s\n", what.UTF8String);
    NSString *opener = opener_for(what);
    if (!opener) return !getenv("BITTEN_OPEN") || !*getenv("BITTEN_OPEN");
    pid_t pid;
    char *argv[] = {(char *)opener.fileSystemRepresentation, (char *)what.UTF8String, NULL};
    return posix_spawn(&pid, argv[0], NULL, NULL, argv, environ) == 0;
}
- (BOOL)openURL:(NSURL *)url { return url ? [self _bn_open:url.absoluteString] : NO; }
- (void)openURL:(NSURL *)url configuration:(NSWorkspaceOpenConfiguration *)configuration
    completionHandler:(void (^)(NSRunningApplication *app, NSError *error))handler {
    BOOL ok = [self openURL:url];
    if (handler)
        dispatch_async(dispatch_get_main_queue(), ^{
            handler(ok ? [NSRunningApplication currentApplication] : nil,
                    ok ? nil : [NSError errorWithDomain:NSCocoaErrorDomain code:4 userInfo:nil]);
        });
}
- (void)openURLs:(NSArray<NSURL *> *)urls withApplicationAtURL:(NSURL *)appURL
    configuration:(NSWorkspaceOpenConfiguration *)configuration
    completionHandler:(void (^)(NSRunningApplication *app, NSError *error))handler {
    for (NSURL *u in urls) [self openURL:u];
    if (handler) dispatch_async(dispatch_get_main_queue(), ^{ handler(nil, nil); });
}
- (void)openApplicationAtURL:(NSURL *)appURL configuration:(NSWorkspaceOpenConfiguration *)configuration
           completionHandler:(void (^)(NSRunningApplication *app, NSError *error))handler {
    [self _bn_open:appURL.path ?: @""];
    if (handler) dispatch_async(dispatch_get_main_queue(), ^{ handler(nil, nil); });
}
- (BOOL)openFile:(NSString *)path { return [self _bn_open:path]; }
- (BOOL)selectFile:(NSString *)path inFileViewerRootedAtPath:(NSString *)root {
    return [self _bn_open:path ?: root];
}
- (void)activateFileViewerSelectingURLs:(NSArray<NSURL *> *)urls {
    for (NSURL *u in urls) [self _bn_open:u.path];
}
- (NSURL *)URLForApplicationWithBundleIdentifier:(NSString *)bundleIdentifier {
    if ([bundleIdentifier isEqualToString:[NSBundle mainBundle].bundleIdentifier]) return [NSBundle mainBundle].bundleURL;
    return nil;
}
- (NSURL *)URLForApplicationToOpenURL:(NSURL *)url {
    NSString *opener = opener_for(url.absoluteString);
    return opener ? [NSURL fileURLWithPath:opener] : nil;
}
- (NSURL *)URLForApplicationToOpenContentType:(UTType *)type { return nil; }
- (NSArray<NSURL *> *)URLsForApplicationsToOpenContentType:(UTType *)type { return @[]; }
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
- (NSArray<NSURL *> *)URLsForApplicationsToOpenURL:(NSURL *)url {
    NSURL *app = [self URLForApplicationToOpenURL:url];
    return app ? @[ app ] : @[];
}
- (NSString *)fullPathForApplication:(NSString *)appName { return nil; }
- (NSRunningApplication *)frontmostApplication { return [NSRunningApplication currentApplication]; }
- (NSRunningApplication *)menuBarOwningApplication { return [NSRunningApplication currentApplication]; }
- (NSArray<NSRunningApplication *> *)runningApplications { return @[ [NSRunningApplication currentApplication] ]; }
- (NSString *)absolutePathForAppBundleWithIdentifier:(NSString *)ident {
    return [self URLForApplicationWithBundleIdentifier:ident].path;
}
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
- (BOOL)isFilePackageAtPath:(NSString *)fullPath {
    struct stat st;
    if (stat(fullPath.fileSystemRepresentation, &st) != 0 || !S_ISDIR(st.st_mode)) return NO;
    NSString *ext = fullPath.pathExtension.lowercaseString;
    return [@[ @"app", @"bundle", @"framework", @"plugin", @"kext", @"rtfd" ] containsObject:ext];
}
- (void)recycleURLs:(NSArray<NSURL *> *)URLs completionHandler:(void (^)(NSDictionary<NSURL *, NSURL *> *, NSError *))handler {
    /* No Trash in the container: move them to ~/.Trash. */
    NSString *trash = [NSHomeDirectory() stringByAppendingPathComponent:@".Trash"];
    [[NSFileManager defaultManager] createDirectoryAtPath:trash withIntermediateDirectories:YES attributes:nil error:NULL];
    NSMutableDictionary *moved = [NSMutableDictionary dictionary];
    NSError *error = nil;
    for (NSURL *u in URLs) {
        NSString *dest = [trash stringByAppendingPathComponent:u.lastPathComponent];
        if ([[NSFileManager defaultManager] moveItemAtPath:u.path toPath:dest error:&error])
            moved[u] = [NSURL fileURLWithPath:dest];
    }
    if (handler) dispatch_async(dispatch_get_main_queue(), ^{ handler(moved, error); });
}
- (BOOL)accessibilityDisplayShouldReduceMotion { return NO; }
- (BOOL)accessibilityDisplayShouldIncreaseContrast { return NO; }
- (BOOL)accessibilityDisplayShouldReduceTransparency { return NO; }
- (BOOL)accessibilityDisplayShouldDifferentiateWithoutColor { return NO; }
- (BOOL)accessibilityDisplayShouldInvertColors { return NO; }
- (BOOL)isVoiceOverEnabled { return NO; }
- (BOOL)isSwitchControlEnabled { return NO; }
- (void)noteFileSystemChanged:(NSString *)path {}
- (BOOL)launchAppWithBundleIdentifier:(NSString *)identifier options:(NSUInteger)options
       additionalEventParamDescriptor:(id)descriptor launchIdentifier:(NSNumber **)launched {
    if (launched) *launched = nil;
    return NO;
}
- (BOOL)openFile:(NSString *)path withApplication:(NSString *)application { return [self openFile:path]; }
/* An application with arguments or an environment to start with is run from
 * here: what opens files has no way to be told them. */
static BOOL run_application(NSURL *url, NSDictionary *configuration, NSError **error) {
    NSTask *task = [NSTask new];
    task.executableURL = [NSBundle bundleWithURL:url].executableURL;
    NSArray *arguments = configuration[NSWorkspaceLaunchConfigurationArguments];
    NSDictionary *more = configuration[NSWorkspaceLaunchConfigurationEnvironment];
    if ([arguments isKindOfClass:[NSArray class]]) task.arguments = arguments;
    if ([more isKindOfClass:[NSDictionary class]]) {
        NSMutableDictionary *all = [NSProcessInfo.processInfo.environment mutableCopy];
        [all addEntriesFromDictionary:more];
        task.environment = all;
    }
    return [task launchAndReturnError:error];
}
/* What was started is not known here, so success has no application either. */
- (NSRunningApplication *)launchApplicationAtURL:(NSURL *)url options:(NSUInteger)options configuration:(NSDictionary *)configuration
                                           error:(NSError **)error {
    if ((configuration[NSWorkspaceLaunchConfigurationArguments] || configuration[NSWorkspaceLaunchConfigurationEnvironment]) &&
        [NSBundle bundleWithURL:url].executableURL) {
        run_application(url, configuration, error);
        return nil;
    }
    if (![self openFile:url.path] && error)
        *error = [NSError errorWithDomain:NSCocoaErrorDomain code:256 userInfo:url ? @{NSURLErrorKey : url} : nil];
    return nil;
}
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
