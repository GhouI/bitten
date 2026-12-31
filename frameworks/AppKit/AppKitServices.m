/* Services: what programs offer to do with a pasteboard. This program's own
 * are performed: those in its Info.plist and in .service bundles that name
 * it or a provider it registered. Services of other programs would need them
 * started and spoken to, which nothing here does, so they are not found. */
#import <AppKit/AppKit.h>
#import <objc/message.h>

static NSArray<NSDictionary *> *g_services;             /* nil until read */
static NSMutableDictionary<NSString *, id> *g_providers; /* by port name */

static void add_from(NSMutableArray *all, NSDictionary *info) {
    id list = info[@"NSServices"];
    if (![list isKindOfClass:NSArray.class]) return;
    for (id s in list)
        if ([s isKindOfClass:NSDictionary.class]) [all addObject:s];
}
static NSArray<NSDictionary *> *services(void) {
    if (g_services) return g_services;
    NSMutableArray *all = [NSMutableArray array];
    add_from(all, NSBundle.mainBundle.infoDictionary);
    for (NSString *library in NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask | NSLocalDomainMask, YES)) {
        NSString *folder = [library stringByAppendingPathComponent:@"Services"];
        for (NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:folder error:NULL]) {
            if (![name.pathExtension isEqualToString:@"service"]) continue;
            NSString *plist = [[folder stringByAppendingPathComponent:name] stringByAppendingPathComponent:@"Contents/Info.plist"];
            add_from(all, [NSDictionary dictionaryWithContentsOfFile:plist]);
        }
    }
    return g_services = [all copy];
}
static id provider(NSString *port) {
    id p = port ? g_providers[port] : nil;
    if (p) return p;
    NSBundle *b = NSBundle.mainBundle;
    BOOL own = !port || [port isEqual:NSProcessInfo.processInfo.processName] || [port isEqual:[b objectForInfoDictionaryKey:@"CFBundleName"]]
               || [port isEqual:b.bundlePath.lastPathComponent.stringByDeletingPathExtension];
    return own ? NSApp.servicesProvider : nil;
}
/* A service without either list needs nothing sent. */
static BOOL has_what_it_needs(NSDictionary *service, NSPasteboard *pasteboard) {
    NSArray *types = service[@"NSSendTypes"], *files = service[@"NSSendFileTypes"];
    if (!types.count && !files.count) return YES;
    if (types.count && [pasteboard availableTypeFromArray:types]) return YES;
    return files.count && [pasteboard canReadObjectForClasses:@[ NSURL.class ] options:@{
        NSPasteboardURLReadingFileURLsOnlyKey : @YES,
        NSPasteboardURLReadingContentsConformToTypesKey : files
    }];
}

void NSUpdateDynamicServices(void) {
    @synchronized(NSPasteboard.class) { g_services = nil; }
}
void NSRegisterServicesProvider(id p, NSString *name) {
    if (!name) return;
    @synchronized(NSPasteboard.class) {
        if (!g_providers) g_providers = [NSMutableDictionary dictionary];
        g_providers[name] = p;
    }
}
void NSUnregisterServicesProvider(NSString *name) { NSRegisterServicesProvider(nil, name); }
/* Both deprecated, and documented to answer just this. */
NSInteger NSSetShowsServicesMenuItem(NSString *name, BOOL enabled) { return 0; }
BOOL NSShowsServicesMenuItem(NSString *name) { return YES; }

BOOL NSPerformService(NSString *name, NSPasteboard *pasteboard) {
    NSArray *all;
    @synchronized(NSPasteboard.class) { all = services(); }
    for (NSDictionary *s in all) {
        /* The title in any language. */
        NSDictionary *titles = s[@"NSMenuItem"];
        if (![titles isKindOfClass:NSDictionary.class] || ![titles.allValues containsObject:name]) continue;
        NSString *message = s[@"NSMessage"];
        id p;
        @synchronized(NSPasteboard.class) { p = provider(s[@"NSPortName"]); }
        SEL sel = message ? NSSelectorFromString([message stringByAppendingString:@":userData:error:"]) : NULL;
        if (!sel || ![p respondsToSelector:sel] || !has_what_it_needs(s, pasteboard)) continue;
        NSString *error = nil;
        ((void (*)(id, SEL, NSPasteboard *, NSString *, NSString *__autoreleasing *))objc_msgSend)(p, sel, pasteboard, s[@"NSUserData"], &error);
        return error == nil;
    }
    return NO;
}
