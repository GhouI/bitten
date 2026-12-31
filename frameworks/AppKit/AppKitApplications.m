/* The applications a program can find and start, and NSRunningApplication.
 * There is no database of them: they are those a program brings with it, the
 * ones it is inside of itself, and those in the Applications folders, read
 * when asked for. Those that run are this one, those it has started, and this
 * user's other processes that this loader runs. URLs for a new one go in its
 * environment. */
#include <limits.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "AppKitApplications.h"
#import <Foundation/NSAppleEvent.h>

@interface NSAppleEventManager (BittenDispatch)
- (NSAppleEventDescriptor *)_bn_dispatchEvent:(NSAppleEventDescriptor *)event;
@end

/* ---- finding them ---- */

static NSURL *own(void) { return [NSBundle mainBundle].bundleURL; }
static BOOL same_file(NSURL *a, NSURL *b) {
    return a && b && [a.path.stringByResolvingSymlinksInPath isEqualToString:b.path.stringByResolvingSymlinksInPath];
}
BOOL bn_is_application(NSURL *url) {
    if (!url.isFileURL || [url.pathExtension caseInsensitiveCompare:@"app"] != NSOrderedSame) return NO;
    NSURL *program = [NSBundle bundleWithURL:url].executableURL;
    return program && access(program.fileSystemRepresentation, X_OK) == 0;
}
static NSArray<NSString *> *applications_folders(void) {
    return @[ @"/Applications", @"/Applications/Utilities", [NSHomeDirectory() stringByAppendingPathComponent:@"Applications"],
              @"/System/Applications", @"/System/Applications/Utilities" ];
}
BOOL bn_link_may_start(NSURL *app) {
    char real[PATH_MAX], within[PATH_MAX];
    if (!realpath(app.fileSystemRepresentation, real)) return NO;
    for (NSString *folder in [applications_folders() arrayByAddingObject:own().path.length && bn_is_application(own()) ? own().path : @"/Applications"]) {
        if (!realpath(folder.fileSystemRepresentation, within)) continue;
        size_t n = strlen(within);
        if (!strncmp(real, within, n) && (real[n] == '/' || !real[n])) return YES;
    }
    return NO;
}
static NSArray<NSURL *> *applications(void) {
    NSMutableArray<NSURL *> *all = [NSMutableArray array];
    NSString *me = own().path;
    if (bn_is_application(own())) [all addObject:own()];
    for (NSString *around = me.stringByDeletingLastPathComponent; around.length > 1; around = around.stringByDeletingLastPathComponent)
        if (bn_is_application([NSURL fileURLWithPath:around])) [all addObject:[NSURL fileURLWithPath:around]];
    NSMutableArray<NSString *> *folders = [NSMutableArray array];
    for (NSString *within in @[ @"Contents/Library/LoginItems", @"Contents/Helpers", @"Contents/Applications", @"Contents/Resources", @"Contents/MacOS" ])
        [folders addObject:[me stringByAppendingPathComponent:within]];
    [folders addObjectsFromArray:applications_folders()];
    for (NSString *folder in folders)
        for (NSString *name in [[[NSFileManager defaultManager] contentsOfDirectoryAtPath:folder error:NULL] sortedArrayUsingSelector:@selector(compare:)]) {
            NSURL *url = [NSURL fileURLWithPath:[folder stringByAppendingPathComponent:name]];
            if (bn_is_application(url) && !same_file(url, own())) [all addObject:url];
        }
    return all;
}
NSArray<NSURL *> *bn_applications_with_identifier(NSString *identifier) {
    NSMutableArray *found = [NSMutableArray array];
    if (!identifier.length) return found;
    /* A program that is no bundle of its own may still have an identifier. */
    if ([[NSBundle mainBundle].bundleIdentifier isEqualToString:identifier]) [found addObject:own()];
    for (NSURL *url in applications())
        if (!same_file(url, own()) && [[NSBundle bundleWithURL:url].bundleIdentifier caseInsensitiveCompare:identifier] == NSOrderedSame) [found addObject:url];
    return found;
}
NSURL *bn_application_named(NSString *name) {
    if (!name.length) return nil;
    if (![name.pathExtension.lowercaseString isEqualToString:@"app"]) name = [name stringByAppendingPathExtension:@"app"];
    if (name.isAbsolutePath) {
        NSURL *url = [NSURL fileURLWithPath:name];
        return bn_is_application(url) ? url : nil;
    }
    for (NSURL *url in applications())
        if ([url.lastPathComponent caseInsensitiveCompare:name] == NSOrderedSame) return url;
    return nil;
}

/* ---- what they open ---- */

NSString *bn_uti_of_file(NSString *path) {
    NSString *type = nil;
    if (path.length) [[NSURL fileURLWithPath:path] getResourceValue:&type forKey:NSURLTypeIdentifierKey error:NULL];
    return type;
}
/* An application's rank for one of its declared kinds: 0 for none. */
static int rank_of(NSDictionary *kind) {
    NSString *rank = kind[@"LSHandlerRank"];
    if ([rank isEqual:@"None"]) return 0;
    return [rank isEqual:@"Owner"] ? 3 : [rank isEqual:@"Alternate"] ? 1 : 2;
}
static BOOL has_role(NSDictionary *kind, uint32_t roles) {
    static NSDictionary *bits; /* LSRolesMask */
    if (!bits) bits = @{@"None" : @1, @"Viewer" : @2, @"Editor" : @4, @"Shell" : @8};
    NSNumber *bit = bits[kind[@"CFBundleTypeRole"] ?: @"Viewer"];
    return roles == 0xffffffff ? bit.unsignedIntValue != 1 : (bit.unsignedIntValue & roles) != 0;
}
/* Asked of an application's declared kinds: does one take it? */
typedef BOOL (^Claims)(NSDictionary *kind);
static NSArray *list(id value) { return [value isKindOfClass:[NSArray class]] ? value : @[]; }
static int rank(NSURL *app, NSString *key, Claims claims) {
    int best = 0;
    for (NSDictionary *kind in list([NSBundle bundleWithURL:app].infoDictionary[key]))
        if ([kind isKindOfClass:[NSDictionary class]] && claims(kind)) best = MAX(best, rank_of(kind));
    return best;
}
static NSArray<NSURL *> *ranked(NSString *key, Claims claims) {
    NSMutableArray<NSURL *> *by[4] = {nil, [NSMutableArray array], [NSMutableArray array], [NSMutableArray array]};
    for (NSURL *url in claims ? applications() : @[]) [by[rank(url, key, claims)] addObject:url];
    return [[by[3] arrayByAddingObjectsFromArray:by[2]] arrayByAddingObjectsFromArray:by[1]];
}
/* Folders are the Finder's, which is not here, though a program may say it takes them. */
static Claims claims_type(NSString *identifier, uint32_t roles) {
    UTType *type = identifier ? [UTType typeWithIdentifier:identifier] : nil;
    if (!identifier || [identifier isEqualToString:@"public.folder"] || [identifier isEqualToString:@"public.directory"]) return nil;
    return ^BOOL(NSDictionary *kind) {
        if (!has_role(kind, roles)) return NO;
        NSArray *types = list(kind[@"LSItemContentTypes"]);
        for (NSString *each in types) {
            if (![each isKindOfClass:[NSString class]]) continue;
            UTType *wide = [UTType typeWithIdentifier:each];
            if ([each caseInsensitiveCompare:identifier] == NSOrderedSame || (wide && [type conformsToType:wide])) return YES;
        }
        if (types.count) return NO; /* extensions count only without them */
        for (NSString *extension in list(kind[@"CFBundleTypeExtensions"])) {
            if (![extension isKindOfClass:[NSString class]]) continue;
            if ([extension isEqualToString:@"*"] || [[UTType typeWithFilenameExtension:extension].identifier isEqualToString:identifier]) return YES;
        }
        return NO;
    };
}
static Claims claims_scheme(NSString *scheme) {
    if (!scheme.length) return nil;
    return ^BOOL(NSDictionary *kind) {
        for (NSString *each in list(kind[@"CFBundleURLSchemes"]))
            if ([each isKindOfClass:[NSString class]] && [each caseInsensitiveCompare:scheme] == NSOrderedSame) return YES;
        return NO;
    };
}
static NSString *const documents = @"CFBundleDocumentTypes", *const links = @"CFBundleURLTypes";
static Claims claims_file(NSURL *url, uint32_t roles) { return claims_type(bn_uti_of_file(url.path.stringByResolvingSymlinksInPath), roles); }
NSArray<NSURL *> *bn_applications_for_type(NSString *type, uint32_t roles) { return ranked(documents, claims_type(type, roles)); }
NSArray<NSURL *> *bn_applications_for_scheme(NSString *scheme) { return ranked(links, claims_scheme(scheme)); }
NSArray<NSURL *> *bn_applications_for_url(NSURL *url, uint32_t roles) {
    return url.isFileURL ? ranked(documents, claims_file(url, roles)) : bn_applications_for_scheme(url.scheme);
}
BOOL bn_application_opens(NSURL *app, NSURL *url, uint32_t roles) {
    Claims claims = url.isFileURL ? claims_file(url, roles) : claims_scheme(url.scheme);
    return claims && bn_is_application(app) && rank(app, url.isFileURL ? documents : links, claims);
}

/* ---- those that run ---- */

/* <libproc.h> */
enum { PROC_UID_ONLY = 4, PROC_PIDTBSDINFO = 3 };
struct proc_bsdinfo {
    uint32_t pbi_flags, pbi_status, pbi_xstatus, pbi_pid, pbi_ppid, pbi_uid, pbi_gid, pbi_ruid, pbi_rgid, pbi_svuid, pbi_svgid, rfu_1;
    char pbi_comm[16], pbi_name[32];
    uint32_t pbi_nfiles, pbi_pgid, pbi_pjobc, e_tdev, e_tpgid;
    int32_t pbi_nice;
    uint64_t pbi_start_tvsec, pbi_start_tvusec;
};
int proc_listpids(uint32_t type, uint32_t which, void *buffer, int size), proc_pidpath(int pid, void *buffer, uint32_t size);
int proc_pidinfo(int pid, int flavor, uint64_t arg, void *buffer, int size);

@interface NSRunningApplication ()
+ (instancetype)_bn_applicationAt:(NSURL *)url;
- (void)_bn_watch:(pid_t)pid;
- (void)_bn_ended;
@end
@implementation NSRunningApplication {
    pid_t _pid;
    NSURL *_url;   /* of any but this program */
    NSString *_program; /* of one that something else started */
    dispatch_source_t _end;
    NSTask *_task;
    NSDate *_launched;
    BOOL _ended;
}
static NSMutableArray<NSRunningApplication *> *started(void) {
    static NSMutableArray *all;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ all = [NSMutableArray array]; });
    return all;
}
/* What the process runs, a Mac program's own path when this loader runs it. */
static NSString *program_of(pid_t pid) {
    char path[4096]; /* PROC_PIDPATHINFO_MAXSIZE */
    return proc_pidpath(pid, path, sizeof path) > 0 ? [NSString stringWithUTF8String:path] : nil;
}
/* The application a program is the main one of. */
static NSURL *application_of(NSString *program) {
    NSString *folder = program.stringByDeletingLastPathComponent, *contents = folder.stringByDeletingLastPathComponent;
    if (![folder.lastPathComponent isEqualToString:@"MacOS"] || ![contents.lastPathComponent isEqualToString:@"Contents"]) return nil;
    NSURL *app = [NSURL fileURLWithPath:contents.stringByDeletingLastPathComponent];
    return bn_is_application(app) && same_file([NSBundle bundleWithURL:app].executableURL, [NSURL fileURLWithPath:program]) ? app : nil;
}
/* This user's others, whoever started them, by process number. A process that
 * its own program started is a part of that one: it may not even be an
 * application yet, between fork and exec. */
static NSArray<NSRunningApplication *> *others(NSArray<NSRunningApplication *> *known) {
    static NSMutableDictionary<NSNumber *, NSRunningApplication *> *seen;
    if (!seen) seen = [NSMutableDictionary dictionary];
    NSMutableDictionary *now = [NSMutableDictionary dictionary];
    NSSet *listed = [NSSet setWithArray:[known valueForKey:@"processIdentifier"]];
    NSMutableData *pids = [NSMutableData dataWithLength:(NSUInteger)MAX(proc_listpids(PROC_UID_ONLY, geteuid(), NULL, 0), 0) + 256];
    int count = proc_listpids(PROC_UID_ONLY, geteuid(), pids.mutableBytes, (int)pids.length) / (int)sizeof(pid_t);
    for (int i = 0; i < count; i++) {
        pid_t pid = ((const pid_t *)pids.bytes)[i];
        NSString *program = [listed containsObject:@(pid)] ? nil : program_of(pid);
        NSURL *app = program ? application_of(program) : nil;
        struct proc_bsdinfo info;
        if (!app || proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, sizeof info) != sizeof info || [program_of((pid_t)info.pbi_ppid) isEqualToString:program]) continue;
        NSRunningApplication *one = seen[@(pid)];
        if (!one || ![one->_program isEqualToString:program]) {
            one = [NSRunningApplication _bn_applicationAt:app];
            one->_program = program;
            one->_launched = [NSDate dateWithTimeIntervalSince1970:(double)info.pbi_start_tvsec + (double)info.pbi_start_tvusec / 1e6];
            [one _bn_watch:pid];
        }
        now[@(pid)] = one;
    }
    for (NSNumber *pid in seen) {
        NSRunningApplication *gone = seen[pid];
        if (now[pid] != gone) dispatch_async(dispatch_get_main_queue(), ^{ [gone _bn_ended]; });
    }
    seen = now;
    return [now.allValues sortedArrayUsingComparator:^(NSRunningApplication *a, NSRunningApplication *b) { return [a->_launched compare:b->_launched]; }];
}
NSArray<NSRunningApplication *> *bn_running_applications(void) {
    @synchronized(started()) {
        NSArray *known = [@[ [NSRunningApplication currentApplication] ] arrayByAddingObjectsFromArray:started()];
        return [known arrayByAddingObjectsFromArray:others(known)];
    }
}
- (void)_bn_watch:(pid_t)pid {
    _pid = pid;
    __weak NSRunningApplication *app = self;
    _end = dispatch_source_create(DISPATCH_SOURCE_TYPE_PROC, (uintptr_t)pid, DISPATCH_PROC_EXIT, dispatch_get_main_queue());
    if (!_end) return;
    dispatch_source_set_event_handler(_end, ^{ [app _bn_ended]; });
    dispatch_resume(_end);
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
    for (NSRunningApplication *app in bn_running_applications())
        if (app->_pid == pid) return app;
    return nil;
}
+ (NSArray<NSRunningApplication *> *)runningApplicationsWithBundleIdentifier:(NSString *)bundleIdentifier {
    NSMutableArray *found = [NSMutableArray array];
    for (NSRunningApplication *app in bn_running_applications())
        if (bundleIdentifier && [app.bundleIdentifier isEqualToString:bundleIdentifier]) [found addObject:app];
    return found;
}
+ (void)terminateAutomaticallyTerminableApplications {}
- (BOOL)_bn_isOwn { return !_url; }
- (NSBundle *)_bn_bundle { return _url ? [NSBundle bundleWithURL:_url] : [NSBundle mainBundle]; }
- (BOOL)isEqual:(id)other { return self == other || ([other isKindOfClass:[NSRunningApplication class]] && ((NSRunningApplication *)other)->_pid == _pid); }
- (NSUInteger)hash { return (NSUInteger)_pid; }
- (pid_t)processIdentifier { return _pid; }
- (NSString *)bundleIdentifier { return self._bn_bundle.bundleIdentifier; }
- (NSURL *)bundleURL { return self._bn_bundle.bundleURL; }
- (NSURL *)executableURL { return self._bn_bundle.executableURL; }
- (NSInteger)executableArchitecture { return 0x01000007; } /* x86-64 */
- (NSString *)localizedName {
    NSDictionary *info = self._bn_bundle.localizedInfoDictionary ?: @{}, *plain = self._bn_bundle.infoDictionary;
    NSString *name = info[@"CFBundleDisplayName"] ?: info[@"CFBundleName"] ?: plain[@"CFBundleDisplayName"] ?: plain[@"CFBundleName"];
    return name ?: _url ? _url.lastPathComponent.stringByDeletingPathExtension : [NSProcessInfo processInfo].processName;
}
- (NSImage *)icon { return self.bundleURL.path ? [[NSWorkspace sharedWorkspace] iconForFile:self.bundleURL.path] : nil; }
- (BOOL)isActive { return !_url && [NSApp isActive]; }
- (BOOL)isHidden { return !_url && [NSApp isHidden]; }
- (BOOL)isTerminated { return _ended || (_program && ![program_of(_pid) isEqualToString:_program]); }
- (BOOL)isFinishedLaunching { return YES; }
- (BOOL)ownsMenuBar { return !_url; }
- (NSApplicationActivationPolicy)activationPolicy {
    if (!_url) return NSApp ? NSApp.activationPolicy : NSApplicationActivationPolicyRegular;
    NSDictionary *info = self._bn_bundle.infoDictionary;
    return [info[@"LSBackgroundOnly"] boolValue] ? NSApplicationActivationPolicyProhibited
           : [info[@"LSUIElement"] boolValue]    ? NSApplicationActivationPolicyAccessory
                                                 : NSApplicationActivationPolicyRegular;
}
- (NSDate *)launchDate { return _launched; }
/* Another program's windows cannot be brought forward or hidden from here. */
- (BOOL)activateWithOptions:(NSUInteger)options {
    if (_url) return NO;
    [NSApp activate];
    return YES;
}
- (BOOL)activateFromApplication:(NSRunningApplication *)app options:(NSUInteger)options { return [self activateWithOptions:options]; }
- (BOOL)hide {
    if (_url) return NO;
    [NSApp hide:nil];
    return YES;
}
- (BOOL)unhide {
    if (_url) return NO;
    [NSApp unhide:nil];
    return YES;
}
- (BOOL)terminate {
    if (_url) return !self.terminated && kill(_pid, SIGTERM) == 0;
    [NSApp terminate:nil];
    return YES;
}
- (BOOL)forceTerminate {
    if (_url) return !self.terminated && kill(_pid, SIGKILL) == 0;
    exit(0);
}

- (void)_bn_post:(NSString *)name {
    if (self.activationPolicy != NSApplicationActivationPolicyRegular) return;
    NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
    [workspace.notificationCenter postNotificationName:name object:workspace userInfo:@{NSWorkspaceApplicationKey : self}];
}
- (void)_bn_ended {
    if (_ended) return;
    [self willChangeValueForKey:@"isTerminated"];
    [self willChangeValueForKey:@"terminated"];
    _ended = YES;
    [self didChangeValueForKey:@"terminated"];
    [self didChangeValueForKey:@"isTerminated"];
    NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
    [workspace willChangeValueForKey:@"runningApplications"];
    @synchronized(started()) { [started() removeObjectIdenticalTo:self]; }
    [workspace didChangeValueForKey:@"runningApplications"];
    [self _bn_post:NSWorkspaceDidTerminateApplicationNotification];
    _task = nil;
    if (_end) dispatch_source_cancel(_end);
    _end = nil;
}
/* A new one, not in the list until it runs. */
+ (instancetype)_bn_applicationAt:(NSURL *)url {
    NSRunningApplication *app = [NSRunningApplication new];
    app->_url = url;
    return app;
}
- (BOOL)_bn_startWithArguments:(NSArray<NSString *> *)arguments environment:(NSDictionary *)environment error:(NSError **)error {
    [self _bn_post:NSWorkspaceWillLaunchApplicationNotification];
    NSTask *task = [NSTask new];
    task.executableURL = self.executableURL;
    task.arguments = arguments ?: @[];
    task.environment = environment;
    __weak NSRunningApplication *app = self;
    task.terminationHandler = ^(NSTask *t) { dispatch_async(dispatch_get_main_queue(), ^{ [app _bn_ended]; }); };
    if (![task launchAndReturnError:error]) return NO;
    _task = task;
    _pid = task.processIdentifier;
    _launched = [NSDate date];
    NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
    [workspace willChangeValueForKey:@"runningApplications"];
    @synchronized(started()) { [started() addObject:self]; }
    [workspace didChangeValueForKey:@"runningApplications"];
    [self _bn_post:NSWorkspaceDidLaunchApplicationNotification];
    return YES;
}
@end

/* ---- starting them ---- */

/* To this program, as another would send them. */
void bn_receive_urls(NSArray<NSURL *> *urls) {
    NSAppleEventManager *manager = [NSAppleEventManager sharedAppleEventManager];
    NSAppleEventDescriptor *files = [NSAppleEventDescriptor listDescriptor];
    for (NSURL *url in urls) {
        if (url.isFileURL) {
            [files insertDescriptor:[NSAppleEventDescriptor descriptorWithFileURL:url] atIndex:0];
            continue;
        }
        NSAppleEventDescriptor *event = [NSAppleEventDescriptor appleEventWithEventClass:kInternetEventClass eventID:kAEGetURL targetDescriptor:nil
                                                                                returnID:kAutoGenerateReturnID transactionID:kAnyTransactionID];
        [event setParamDescriptor:[NSAppleEventDescriptor descriptorWithString:url.absoluteString] forKeyword:keyDirectObject];
        [manager _bn_dispatchEvent:event];
    }
    if (!files.numberOfItems) return;
    NSAppleEventDescriptor *event = [NSAppleEventDescriptor appleEventWithEventClass:kCoreEventClass eventID:kAEOpenDocuments targetDescriptor:nil
                                                                            returnID:kAutoGenerateReturnID transactionID:kAnyTransactionID];
    [event setParamDescriptor:files forKeyword:keyDirectObject];
    [manager _bn_dispatchEvent:event];
}
/* The event an application started for these has first: to open them, or
 * just to open. */
NSAppleEventDescriptor *bn_launch_event(NSArray<NSURL *> *urls) {
    BOOL link = urls.count && !urls[0].isFileURL;
    NSAppleEventDescriptor *event = [NSAppleEventDescriptor appleEventWithEventClass:link ? kInternetEventClass : kCoreEventClass
                                                                             eventID:link ? kAEGetURL : urls.count ? kAEOpenDocuments : kAEOpenApplication
                                                                    targetDescriptor:nil returnID:kAutoGenerateReturnID transactionID:kAnyTransactionID];
    NSAppleEventDescriptor *files = [NSAppleEventDescriptor listDescriptor];
    if (link) [event setParamDescriptor:[NSAppleEventDescriptor descriptorWithString:urls[0].absoluteString] forKeyword:keyDirectObject];
    for (NSURL *url in urls) if (url.isFileURL) [files insertDescriptor:[NSAppleEventDescriptor descriptorWithFileURL:url] atIndex:0];
    if (!link && urls.count) [event setParamDescriptor:files forKeyword:keyDirectObject];
    return event;
}
#define LAUNCH_URLS "BITTEN_LAUNCH_URLS"
#define LAUNCH_LINKS "BITTEN_LAUNCH_LINKS"
NSArray<NSURL *> *bn_launch_urls(void) {
    const char *given = getenv(LAUNCH_URLS);
    NSMutableArray *urls = [NSMutableArray array];
    for (NSString *each in given ? [@(given) componentsSeparatedByString:@"\n"] : @[]) {
        NSURL *url = [NSURL URLWithString:each];
        if (url) [urls addObject:url];
    }
    unsetenv(LAUNCH_URLS); /* not for what this program starts */
    return urls;
}
NSRunningApplication *bn_launch(NSURL *app, NSArray<NSURL *> *urls, NSWorkspaceOpenConfiguration *how, NSError **error) {
    if (same_file(app, own()) && !how.createsNewApplicationInstance) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!how || how.activates) [NSApp activate];
            bn_receive_urls(urls);
        });
        return [NSRunningApplication currentApplication];
    }
    if (!bn_is_application(app)) {
        BOOL there = app.isFileURL && [[NSFileManager defaultManager] fileExistsAtPath:app.path];
        if (error)
            *error = [NSError errorWithDomain:NSCocoaErrorDomain code:there ? NSExecutableNotLoadableError : NSFileNoSuchFileError
                                     userInfo:app ? @{NSURLErrorKey : app} : nil];
        return nil;
    }
    /* What runs already cannot be told of URLs from here: another takes them.
     * So two that send each other links would never end, but for a limit. */
    enum { LinksInARow = 8 };
    int links = MAX(atoi(getenv(LAUNCH_LINKS) ?: "0"), 0) + (urls.count != 0);
    if (urls.count && links > LinksInARow) {
        fprintf(stderr, "bitten: not opened, as %d programs in a row were started to open something for the last: %s\n", LinksInARow, urls[0].absoluteString.UTF8String);
        if (error)
            *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadUnknownError
                                     userInfo:@{NSURLErrorKey : urls[0], NSLocalizedDescriptionKey : @"Too many applications opened one another."}];
        return nil;
    }
    if (!how.createsNewApplicationInstance && !urls.count)
        for (NSRunningApplication *running in bn_running_applications())
            if (!running.terminated && same_file(running.bundleURL, app)) return running;
    NSMutableDictionary *environment = [NSProcessInfo.processInfo.environment mutableCopy];
    [environment addEntriesFromDictionary:how.environment ?: @{}];
    environment[@LAUNCH_URLS] = urls.count ? [[urls valueForKey:@"absoluteString"] componentsJoinedByString:@"\n"] : nil;
    environment[@LAUNCH_LINKS] = links ? @(links).stringValue : nil;
    NSRunningApplication *made = [NSRunningApplication _bn_applicationAt:app];
    return [made _bn_startWithArguments:how.arguments environment:environment error:error] ? made : nil;
}
