/* Window restoration: what responders and documents record of how they look,
 * and the windows a program had when it quit coming back at its next launch.
 * macOS closes windows for good when a program quits unless its user says
 * otherwise (NSQuitAlwaysKeepsWindows), and so does this. */
#import <AppKit/AppKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import "AppKitAssociated.h"

@interface NSDocument : NSObject
@property (copy) NSURL *fileURL;
@property (copy) NSString *fileType;
@property (copy) NSString *displayName;
@property (readonly, copy) NSArray<NSWindowController *> *windowControllers;
@end

@interface NSDocumentController (Opening)
- (void)openDocumentWithContentsOfURL:(NSURL *)url display:(BOOL)displayDocument
                    completionHandler:(void (^)(NSDocument *, BOOL, NSError *))completionHandler;
@end

static NSString *key_for(NSString *path) { return [@"NSRestorableKeyPath." stringByAppendingString:path]; }
static BOOL keeps_windows(void) { return [[NSUserDefaults standardUserDefaults] boolForKey:@"NSQuitAlwaysKeepsWindows"]; }
static void later(void) {
    static BOOL waiting;
    if (waiting || !NSApp || !keeps_windows()) return;
    waiting = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        waiting = NO;
        [NSApp _bn_saveWindows];
    });
}

@implementation NSResponder (NSRestorableState)
+ (NSArray<NSString *> *)restorableStateKeyPaths { return @[]; }
+ (NSArray<Class> *)allowedClassesForRestorableStateKeyPath:(NSString *)keyPath { return @[]; }
- (void)encodeRestorableStateWithCoder:(NSCoder *)coder {}
- (void)encodeRestorableStateWithCoder:(NSCoder *)coder backgroundQueue:(NSOperationQueue *)queue {}
- (void)restoreStateWithCoder:(NSCoder *)coder {}
- (void)invalidateRestorableState { later(); }
@end

@implementation NSWindow (NSRestorableState)
- (void)encodeRestorableStateWithCoder:(NSCoder *)coder {
    [super encodeRestorableStateWithCoder:coder];
    [coder encodeRect:self.frame forKey:@"NSWindowFrame"];
    [coder encodeBool:self.isMiniaturized forKey:@"NSWindowMiniaturized"];
    [coder encodeBool:self.isZoomed forKey:@"NSWindowZoomed"];
    id<NSWindowDelegate> d = self.delegate;
    if ([d respondsToSelector:@selector(window:willEncodeRestorableState:)]) [d window:self willEncodeRestorableState:coder];
}
- (void)restoreStateWithCoder:(NSCoder *)coder {
    [super restoreStateWithCoder:coder];
    if ([coder containsValueForKey:@"NSWindowFrame"]) {
        NSRect frame = [coder decodeRectForKey:@"NSWindowFrame"];
        if (!(self.styleMask & NSWindowStyleMaskResizable)) frame.size = self.frame.size;
        if (!NSIsEmptyRect(frame)) [self setFrame:[self constrainFrameRect:frame toScreen:self.screen ?: [NSScreen mainScreen]] display:YES];
        if ([coder decodeBoolForKey:@"NSWindowZoomed"] != self.isZoomed) [self zoom:nil];
        if ([coder decodeBoolForKey:@"NSWindowMiniaturized"]) [self miniaturize:nil];
    }
    id<NSWindowDelegate> d = self.delegate;
    if ([d respondsToSelector:@selector(window:didDecodeRestorableState:)]) [d window:self didDecodeRestorableState:coder];
}
/* A document's windows come back with it unless they say how. */
- (Class)restorationClass {
    Class c = assoc(self, @selector(restorationClass));
    return c ?: [(NSWindowController *)self.windowController document] ? [NSDocumentController class] : nil;
}
- (void)setRestorationClass:(Class)c { set_assoc(self, @selector(restorationClass), c); }
@end

@implementation NSTabView (NSRestorableState)
- (void)encodeRestorableStateWithCoder:(NSCoder *)coder {
    [super encodeRestorableStateWithCoder:coder];
    NSTabViewItem *item = self.selectedTabViewItem;
    if (item) [coder encodeInteger:[self indexOfTabViewItem:item] forKey:@"NSTabViewSelectedIndex"];
}
- (void)restoreStateWithCoder:(NSCoder *)coder {
    [super restoreStateWithCoder:coder];
    if (![coder containsValueForKey:@"NSTabViewSelectedIndex"]) return;
    NSInteger i = [coder decodeIntegerForKey:@"NSTabViewSelectedIndex"];
    if (i >= 0 && i < self.numberOfTabViewItems) [self selectTabViewItemAtIndex:i];
}
@end

@implementation NSDocument (NSRestorableState)
+ (NSArray<NSString *> *)restorableStateKeyPaths { return @[]; }
+ (NSArray<Class> *)allowedClassesForRestorableStateKeyPath:(NSString *)keyPath { return @[]; }
- (void)encodeRestorableStateWithCoder:(NSCoder *)coder {
    if (self.fileURL) [coder encodeObject:self.fileURL.absoluteString forKey:@"NSDocumentURL"];
    if (self.fileType) [coder encodeObject:self.fileType forKey:@"NSDocumentType"];
}
- (void)encodeRestorableStateWithCoder:(NSCoder *)coder backgroundQueue:(NSOperationQueue *)queue {}
- (void)restoreStateWithCoder:(NSCoder *)coder {}
- (void)invalidateRestorableState { later(); }
- (void)restoreDocumentWindowWithIdentifier:(NSString *)identifier state:(NSCoder *)state
                          completionHandler:(void (^)(NSWindow *, NSError *))completion {
    for (NSWindowController *c in self.windowControllers)
        if ([c.window.identifier ?: @"" isEqual:identifier ?: @""]) return completion(c.window, nil);
    completion(nil, [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadUnknownError userInfo:nil]);
}
@end
@implementation NSDocumentController (NSWindowRestoration)
+ (void)restoreWindowWithIdentifier:(NSString *)identifier state:(NSCoder *)state
                  completionHandler:(void (^)(NSWindow *, NSError *))completion {
    NSString *where = [state decodeObjectOfClass:[NSString class] forKey:@"NSDocumentURL"];
    if (!where) return completion(nil, [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileNoSuchFileError userInfo:nil]);
    [[self sharedDocumentController] openDocumentWithContentsOfURL:[NSURL URLWithString:where] display:NO
                                                 completionHandler:^(NSDocument *document, BOOL was, NSError *error) {
        if (!document) return completion(nil, error);
        [document restoreDocumentWindowWithIdentifier:identifier state:state completionHandler:completion];
    }];
}
@end

/* ---- the file ------------------------------------------------------------- */

static BOOL secure(void) {
    id<NSApplicationDelegate> d = NSApp.delegate;
    return [d respondsToSelector:@selector(applicationSupportsSecureRestorableState:)] && [d applicationSupportsSecureRestorableState:NSApp];
}
static NSData *encoded(void (^with)(NSCoder *coder, NSOperationQueue *queue)) {
    NSKeyedArchiver *coder = [[NSKeyedArchiver alloc] initRequiringSecureCoding:secure()];
    NSOperationQueue *queue = [NSOperationQueue new];
    queue.maxConcurrentOperationCount = 1;
    with(coder, queue);
    [queue waitUntilAllOperationsAreFinished];
    [coder finishEncoding];
    return coder.encodedData;
}
static NSKeyedUnarchiver *decoder(NSData *data) {
    if (![data isKindOfClass:[NSData class]]) return nil;
    NSKeyedUnarchiver *coder = [[NSKeyedUnarchiver alloc] initForReadingFromData:data error:NULL];
    coder.requiresSecureCoding = secure();
    return coder;
}
/* One object's own record and its key paths, for a responder or a document. */
static void encode_one(id one, NSCoder *coder, NSOperationQueue *queue) {
    if (!one) return;
    [one encodeRestorableStateWithCoder:coder];
    [one encodeRestorableStateWithCoder:coder backgroundQueue:queue];
    for (NSString *path in [[one class] restorableStateKeyPaths]) {
        id value = [one valueForKeyPath:path];
        if (value) [coder encodeObject:value forKey:key_for(path)];
    }
}
static void restore_one(id one, NSCoder *coder) {
    if (!one || !coder) return;
    for (NSString *path in [[one class] restorableStateKeyPaths]) {
        if (![coder containsValueForKey:key_for(path)]) continue;
        NSSet *allowed = [NSSet setWithArray:[[one class] allowedClassesForRestorableStateKeyPath:path]];
        id value = !secure() ? [coder decodeObjectForKey:key_for(path)]
                 : [coder decodeObjectOfClasses:[allowed setByAddingObjectsFromArray:@[[NSString class], [NSNumber class]]] forKey:key_for(path)];
        if (value) [one setValue:value forKeyPath:path];
    }
    [one restoreStateWithCoder:coder];
}
static BOOL has_state(NSResponder *r) {
    Class c = [r class], base = [NSResponder class];
    for (NSString *name in @[@"encodeRestorableStateWithCoder:", @"encodeRestorableStateWithCoder:backgroundQueue:"])
        if ([c instanceMethodForSelector:NSSelectorFromString(name)] != [base instanceMethodForSelector:NSSelectorFromString(name)]) return YES;
    return [c restorableStateKeyPaths].count > 0;
}
/* The views under one, and their controllers, that record something, each
 * by its identifier or its place. */
static void each_part(NSView *view, NSString *place, void (^with)(NSString *name, NSResponder *part)) {
    NSString *name = view.identifier.length ? [@"#" stringByAppendingString:view.identifier] : place;
    if (has_state(view)) with(name, view);
    NSResponder *next = view.nextResponder;
    if ([next isKindOfClass:[NSViewController class]] && has_state(next)) with([name stringByAppendingString:@"@"], next);
    NSUInteger i = 0;
    for (NSView *child in [view.subviews copy]) each_part(child, [place stringByAppendingFormat:@"/%lu", (unsigned long)i++], with);
}

static NSURL *saved_file(void) {
    NSBundle *program = [NSBundle mainBundle];
    NSString *name = program.bundleIdentifier ?: [NSProcessInfo processInfo].processName;
    NSString *folder = [NSString stringWithFormat:@"Library/Saved Application State/%@.savedState", name];
    return [NSURL fileURLWithPath:[[NSHomeDirectory() stringByAppendingPathComponent:folder] stringByAppendingPathComponent:@"windows.plist"]];
}

@implementation NSApplication (NSRestorableState)
- (BOOL)restoreWindowWithIdentifier:(NSUserInterfaceItemIdentifier)identifier state:(NSCoder *)state
                  completionHandler:(void (^)(NSWindow *, NSError *))completion { return NO; }

- (void)_bn_saveWindows {
    NSURL *file = saved_file();
    NSFileManager *files = [NSFileManager defaultManager];
    if (!keeps_windows()) {
        [files removeItemAtURL:file.URLByDeletingLastPathComponent error:NULL];
        return;
    }
    NSMutableArray *windows = [NSMutableArray array];
    for (NSWindow *w in self.orderedWindows.reverseObjectEnumerator) {
        Class c = w.restorationClass;
        if (!w.isRestorable || (!w.isVisible && !w.isMiniaturized) || !c) continue;
        NSMutableDictionary *parts = [NSMutableDictionary dictionary];
        each_part(w._bn_frameView, @"", ^(NSString *name, NSResponder *part) {
            parts[name] = encoded(^(NSCoder *coder, NSOperationQueue *queue) { encode_one(part, coder, queue); });
        });
        NSWindowController *controller = w.windowController;
        NSData *state = encoded(^(NSCoder *coder, NSOperationQueue *queue) {
            encode_one(w, coder, queue);
            encode_one(controller, coder, queue);
            if ([controller isKindOfClass:[NSWindowController class]]) encode_one(controller.document, coder, queue);
        });
        [windows addObject:@{ @"identifier" : w.identifier ?: @"", @"class" : NSStringFromClass(c), @"state" : state, @"parts" : parts,
                              @"key" : @(w.isKeyWindow) }];
    }
    NSData *own = encoded(^(NSCoder *coder, NSOperationQueue *queue) {
        encode_one(self, coder, queue);
        if ([self.delegate respondsToSelector:@selector(application:willEncodeRestorableState:)])
            [self.delegate application:self willEncodeRestorableState:coder];
    });
    [files createDirectoryAtURL:file.URLByDeletingLastPathComponent withIntermediateDirectories:YES
                     attributes:@{ NSFilePosixPermissions : @0700 } error:NULL];
    [[NSPropertyListSerialization dataWithPropertyList:@{ @"application" : own, @"windows" : windows }
                                                format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL] writeToURL:file atomically:YES];
}

/* Asks for each window as it was, back to front; whether any was saved. */
- (BOOL)_bn_restoreWindows {
    if (!keeps_windows()) return NO;
    NSData *data = [NSData dataWithContentsOfURL:saved_file()];
    NSDictionary *saved = data ? [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:NULL] : nil;
    if (![saved isKindOfClass:[NSDictionary class]]) return NO;
    NSKeyedUnarchiver *own = decoder(saved[@"application"]);
    if (own) {
        restore_one(self, own);
        if ([self.delegate respondsToSelector:@selector(application:didDecodeRestorableState:)])
            [self.delegate application:self didDecodeRestorableState:own];
    }
    for (NSDictionary *one in saved[@"windows"]) {
        NSKeyedUnarchiver *state = decoder(one[@"state"]);
        Class c = NSClassFromString(one[@"class"]);
        if (!state || ![c respondsToSelector:@selector(restoreWindowWithIdentifier:state:completionHandler:)]) continue;
        [(Class<NSWindowRestoration>)c restoreWindowWithIdentifier:one[@"identifier"] state:state completionHandler:^(NSWindow *w, NSError *error) {
            if (!w) return;
            restore_one(w, state);
            NSWindowController *controller = w.windowController;
            restore_one(controller, state);
            if ([controller isKindOfClass:[NSWindowController class]]) restore_one(controller.document, state);
            NSDictionary *parts = one[@"parts"];
            each_part(w._bn_frameView, @"", ^(NSString *name, NSResponder *part) { restore_one(part, decoder(parts[name])); });
            if (w.isMiniaturized) return;
            if ([one[@"key"] boolValue]) [w makeKeyAndOrderFront:nil];
            else [w orderFront:nil];
        }];
    }
    return [saved[@"windows"] count] > 0;
}
@end
