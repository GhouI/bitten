/* NSViewController and NSWindowController: a view loaded on first use
 * (there are no nib files: loadView makes a plain view unless a subclass
 * provides one), the appearance callbacks, child controllers, and windows
 * that show a controller's view. */
#import <AppKit/AppKit.h>
#import "AppKitInternal.h"
#import <objc/runtime.h>
#import <objc/message.h>
#include <unistd.h>

/* Documents, which the headers do not declare. */
@interface NSDocument : NSObject
@property (copy) NSURL *fileURL;
@property (copy) NSString *fileType;
@property (copy) NSDate *fileModificationDate;
@property (copy) NSString *displayName;
@property (strong) NSUndoManager *undoManager;
@property (readonly) BOOL isDocumentEdited;
@property (readonly, copy) NSArray<NSWindowController *> *windowControllers;
@property (readonly) NSWindow *windowForSheet;
- (void)removeWindowController:(NSWindowController *)controller;
- (void)close;
@end
@interface NSDocumentController ()
@property (readonly, copy) NSArray<NSDocument *> *documents;
@property (readonly) NSDocument *currentDocument;
@property (readonly, copy) NSString *defaultType;
- (void)removeDocument:(NSDocument *)document;
@end

/* ---- appearance ----
 * A controller's view knows its controller. When the view comes into a
 * visible window (or its window is ordered in) the controller hears
 * viewWillAppear/viewDidAppear, and viewWillDisappear/viewDidDisappear
 * when it leaves (or the window goes away), once each way. */
@interface BNWeakController : NSObject
@property (weak) NSViewController *controller;
@property BOOL appeared;
@end
@implementation BNWeakController
@end
static const char kControllerKey;

void bn_view_visibility(NSView *view, BOOL visible) {
    BNWeakController *box = objc_getAssociatedObject(view, &kControllerKey);
    NSViewController *c = box.controller;
    if (!c || c.viewIfLoaded != view || box.appeared == visible) return;
    box.appeared = visible;
    if (visible) {
        [c viewWillAppear];
        [c viewDidAppear];
    } else {
        [c viewWillDisappear];
        [c viewDidDisappear];
    }
}
static NSDocumentController *bn_shared_doc_controller;
/* The controller of a view, which comes after it in the responder chain. */
NSViewController *bn_view_controller(NSView *view) {
    NSViewController *c = ((BNWeakController *)objc_getAssociatedObject(view, &kControllerKey)).controller;
    return c.viewIfLoaded == view ? c : nil;
}
/* The same for every view in the tree, parents first. */
void bn_tree_visibility(NSView *root, BOOL visible) {
    if (!root) return;
    bn_view_visibility(root, visible);
    for (NSView *v in root.subviews) bn_tree_visibility(v, visible);
}

extern BOOL _bn_load_nib_at_path(NSString *nibDirOrFile, id owner, NSArray **topLevelObjects);
static const char kStoryboardInfoKey;
static const char kStoryboardBundleKey;
static const char kStoryboardPathKey;
static const char kControllerStoryboardKey;

static const char kPresentingKey, kSheetWindowKey;

@implementation NSViewController {
    NSView *_view;
    NSString *_title;
    id _representedObject;
    NSString *_nibName;
    NSBundle *_nibBundle;
    NSSize _preferredContentSize;
    NSMutableArray<NSViewController *> *_children;
    __unsafe_unretained NSViewController *_parent;
}
- (instancetype)initWithNibName:(NSString *)nibNameOrNil bundle:(NSBundle *)nibBundleOrNil {
    if ((self = [super init])) {
        _nibName = [nibNameOrNil copy];
        _nibBundle = nibBundleOrNil;
        _children = [NSMutableArray array];
    }
    return self;
}
- (instancetype)init { return [self initWithNibName:nil bundle:nil]; }

- (NSView *)view {
    if (!_view) {
        [self loadView];
        if (!_view) self.view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
        [self viewDidLoad];
    }
    return _view;
}
- (void)setView:(NSView *)view {
    _view = view;
    if (!view) return;
    BNWeakController *box = [BNWeakController new];
    box.controller = self;
    objc_setAssociatedObject(view, &kControllerKey, box, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
/* What would come after its view, unless something else was set. */
- (NSResponder *)nextResponder { return [super nextResponder] ?: [_view _bn_responderAbove]; }
- (void)setNextResponder:(NSResponder *)next {
    if (next != self) [super setNextResponder:next];
}
- (NSView *)viewIfLoaded { return _view; }
- (BOOL)isViewLoaded { return _view != nil; }
- (void)loadView {
    NSString *name = _nibName;
    NSBundle *b = _nibBundle ?: [NSBundle mainBundle];
    NSStoryboard *sb = objc_getAssociatedObject(self, &kControllerStoryboardKey);
    NSString *sbDir = sb ? objc_getAssociatedObject(sb, &kStoryboardPathKey) : nil;
    if (name.length && sbDir.length) {
        NSString *p = [sbDir stringByAppendingPathComponent:[name stringByAppendingPathExtension:@"nib"]];
        if (_bn_load_nib_at_path(p, self, NULL)) return;
    }
    if (!name.length) {
        NSString *cn = NSStringFromClass([self class]);
        NSRange dot = [cn rangeOfString:@"." options:NSBackwardsSearch];
        if (dot.location != NSNotFound) cn = [cn substringFromIndex:dot.location + 1];
        if ([b pathForResource:cn ofType:@"nib"]) name = cn;
    }
    if (name.length) {
        NSString *p = [b pathForResource:name ofType:@"nib"];
        if (p) _bn_load_nib_at_path(p, self, NULL);
    }
}
- (void)loadViewIfNeeded { (void)[self view]; }
- (void)viewDidLoad {}
- (void)viewWillAppear {}
- (void)viewDidAppear {}
- (void)viewWillDisappear {}
- (void)viewDidDisappear {}
- (void)viewWillLayout {}
- (void)viewDidLayout {}
- (void)updateViewConstraints {}

- (NSString *)title { return _title; }
- (void)setTitle:(NSString *)title { _title = [title copy]; }
- (id)representedObject { return _representedObject; }
- (void)setRepresentedObject:(id)o { _representedObject = o; }
- (NSString *)nibName { return _nibName; }
- (NSBundle *)nibBundle { return _nibBundle; }
- (NSSize)preferredContentSize { return _preferredContentSize; }
- (void)setPreferredContentSize:(NSSize)s { _preferredContentSize = s; }

- (NSArray<NSViewController *> *)childViewControllers { return [_children copy]; }
- (void)setChildViewControllers:(NSArray<NSViewController *> *)children {
    for (NSViewController *old in [_children copy]) [old removeFromParentViewController];
    for (NSViewController *c in children) [self addChildViewController:c];
}
- (NSViewController *)parentViewController { return _parent; }
- (void)addChildViewController:(NSViewController *)child {
    [child removeFromParentViewController];
    [_children addObject:child];
    child->_parent = self;
}
- (void)removeFromParentViewController {
    if (!_parent) return;
    [_parent->_children removeObjectIdenticalTo:self];
    _parent = nil;
}
- (void)presentViewController:(NSViewController *)vc asPopoverRelativeToRect:(NSRect)rect ofView:(NSView *)view
                preferredEdge:(NSRectEdge)edge behavior:(NSPopoverBehavior)behavior {
    NSPopover *p = [NSPopover new];
    p.contentViewController = vc;
    p.behavior = behavior;
    [p showRelativeToRect:rect ofView:view preferredEdge:edge];
}
- (NSViewController *)presentingViewController { return objc_getAssociatedObject(self, &kPresentingKey); }
- (void)presentViewControllerAsSheet:(NSViewController *)vc {
    NSWindow *parent = self.view.window;
    NSView *v = vc.view;
    NSSize s = v.fittingSize;
    if (s.width < 1 || s.height < 1) s = v.frame.size;
    NSWindow *sheet = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, MAX(s.width, 100), MAX(s.height, 60))
                                                  styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO];
    sheet.contentViewController = vc;
    objc_setAssociatedObject(vc, &kPresentingKey, self, OBJC_ASSOCIATION_ASSIGN);
    objc_setAssociatedObject(vc, &kSheetWindowKey, sheet, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (parent) [parent beginSheet:sheet completionHandler:nil];
    else [sheet makeKeyAndOrderFront:nil];
}
- (void)presentViewControllerAsModalWindow:(NSViewController *)vc { [self presentViewControllerAsSheet:vc]; }
- (void)dismissViewController:(NSViewController *)vc {
    NSWindow *sheet = objc_getAssociatedObject(vc, &kSheetWindowKey);
    if (sheet) {
        if (sheet.sheetParent) [sheet.sheetParent endSheet:sheet];
        [sheet orderOut:nil];
    }
    objc_setAssociatedObject(vc, &kSheetWindowKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(vc, &kPresentingKey, nil, OBJC_ASSOCIATION_ASSIGN);
}
- (void)dismissController:(id)sender {
    NSViewController *p = self.presentingViewController;
    if (p) [p dismissViewController:self];
}
@end

@implementation NSWindow (NSViewControllerContent)
+ (instancetype)windowWithContentViewController:(NSViewController *)controller {
    NSView *v = controller ? controller.view : nil;
    NSSize s = controller ? controller.preferredContentSize : NSZeroSize;
    if (s.width <= 0 || s.height <= 0) s = v ? v.frame.size : NSZeroSize;
    if (s.width <= 0 || s.height <= 0) s = v ? v.fittingSize : NSZeroSize;
    if (s.width <= 0) s.width = 480;
    if (s.height <= 0) s.height = 320;
    NSWindowStyleMask mask = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                             NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable;
    NSWindow *w = [[self alloc] initWithContentRect:NSMakeRect(0, 0, s.width, s.height)
                                          styleMask:mask backing:NSBackingStoreBuffered defer:NO];
    w.contentViewController = controller;
    [w center];
    return w;
}
- (NSViewController *)contentViewController { return _contentViewController; }
- (void)setContentViewController:(NSViewController *)controller {
    _contentViewController = controller;
    if (!controller) return;
    NSView *v = controller.view;
    NSSize preferred = controller.preferredContentSize;
    if (preferred.width > 0 && preferred.height > 0) [self setContentSize:preferred];
    self.contentView = v;
    if (controller.title && !self.title.length) self.title = controller.title;
    if ([controller respondsToSelector:@selector(_bn_attachToolbarToWindow:)])
        ((void (*)(id, SEL, id))objc_msgSend)(controller, @selector(_bn_attachToolbarToWindow:), self);
}
@end

@implementation NSWindowController {
    NSWindow *_window;
    NSViewController *_contentViewController;
    NSString *_windowNibName, *_windowNibPath;
    __unsafe_unretained id _owner;
    __weak NSDocument *_document;
    BOOL _shouldCascadeWindows, _loaded, _shouldCloseDocument;
}
- (id)document { return _document; }
- (void)setDocument:(id)document {
    _document = document;
    [self synchronizeWindowTitleWithDocumentName];
}
- (BOOL)shouldCloseDocument { return _shouldCloseDocument; }
- (void)setShouldCloseDocument:(BOOL)close { _shouldCloseDocument = close; }
- (void)setDocumentEdited:(BOOL)edited { _window.documentEdited = edited; }
- (NSString *)windowTitleForDocumentDisplayName:(NSString *)name { return name; }
- (void)synchronizeWindowTitleWithDocumentName {
    NSDocument *document = _document;
    if (!document || !_window) return;
    _window.representedURL = document.fileURL;
    _window.title = [self windowTitleForDocumentDisplayName:document.displayName] ?: @"";
}
/* A document closes with its last window, or one that asks for it. */
- (void)_bn_windowWillClose:(NSNotification *)n {
    NSDocument *document = _document;
    if (!document) return;
    [document removeWindowController:self];
    if (_shouldCloseDocument || !document.windowControllers.count) [document close];
}
@dynamic windowFrameAutosaveName; /* AppKitControlOptions.m */
- (BOOL)shouldCascadeWindows { return _shouldCascadeWindows; }
- (void)setShouldCascadeWindows:(BOOL)cascade { _shouldCascadeWindows = cascade; }
- (instancetype)initWithWindow:(NSWindow *)window {
    if ((self = [super init])) {
        self.window = window;
        _shouldCascadeWindows = YES;
    }
    return self;
}
- (instancetype)initWithWindowNibName:(NSString *)windowNibName {
    if ((self = [self initWithWindow:nil])) _windowNibName = [windowNibName copy];
    return self;
}
- (instancetype)initWithWindowNibName:(NSString *)windowNibName owner:(id)owner {
    if ((self = [self initWithWindowNibName:windowNibName])) _owner = owner;
    return self;
}
- (instancetype)initWithWindowNibPath:(NSString *)path owner:(id)owner {
    if ((self = [self initWithWindowNibName:path.lastPathComponent.stringByDeletingPathExtension owner:owner]))
        _windowNibPath = [path copy];
    return self;
}
- (NSString *)windowNibName { return _windowNibName; }
- (NSString *)windowNibPath {
    if (_windowNibPath) return _windowNibPath;
    /* A subclass may name its nib by overriding windowNibName. */
    NSString *name = self.windowNibName;
    if (!name.length) return nil;
    /* A framework's window controller keeps its nib in the framework. */
    return [[NSBundle bundleForClass:[self.owner class]] pathForResource:name ofType:@"nib"]
               ?: [[NSBundle mainBundle] pathForResource:name ofType:@"nib"];
}
- (instancetype)init { return [self initWithWindow:nil]; }
- (NSWindow *)window {
    if (!_window && !_loaded) {
        [self windowWillLoad];
        [self loadWindow];
        if (self.windowFrameAutosaveName.length) [_window setFrameAutosaveName:self.windowFrameAutosaveName];
        /* A nib without a window leaves making one to -windowDidLoad. */
        _loaded = self.windowNibPath != nil;
        if (_window || _loaded) [self windowDidLoad];
    }
    return _window;
}
- (void)setWindow:(NSWindow *)window {
    if (_window != window && _window.windowController == self) _window.windowController = nil;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    if (_window) [center removeObserver:self name:NSWindowWillCloseNotification object:_window];
    _window = window;
    window.windowController = self;
    if (window) [center addObserver:self selector:@selector(_bn_windowWillClose:) name:NSWindowWillCloseNotification object:window];
    [self synchronizeWindowTitleWithDocumentName];
}
- (BOOL)isWindowLoaded { return _window != nil || _loaded; }
- (id)owner { return _owner ?: self; }
- (void)setOwner:(id)owner { _owner = owner; }
- (void)loadWindow {
    NSString *p = self.windowNibPath;
    if (p) _bn_load_nib_at_path(p, self.owner, NULL);
}
- (void)windowWillLoad {}
- (void)windowDidLoad {}
- (NSViewController *)contentViewController { return _contentViewController; }
- (void)setContentViewController:(NSViewController *)controller {
    _contentViewController = controller;
    self.window.contentViewController = controller;
}
- (void)showWindow:(id)sender { [self.window makeKeyAndOrderFront:sender]; }
- (void)close { [_window close]; }
@end

extern id _bn_storyboard_instantiate_nib(NSString *nibDirOrFile, NSBundle *bundle, NSString **outViewNibName);

@implementation NSViewController (BittenStoryboard)
- (NSStoryboard *)storyboard { return objc_getAssociatedObject(self, &kControllerStoryboardKey); }
- (void)_bn_setStoryboard:(NSStoryboard *)sb {
    objc_setAssociatedObject(self, &kControllerStoryboardKey, sb, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
@end

@implementation NSWindowController (BittenStoryboard)
- (NSStoryboard *)storyboard { return objc_getAssociatedObject(self, &kControllerStoryboardKey); }
- (void)_bn_setStoryboard:(NSStoryboard *)sb {
    objc_setAssociatedObject(self, &kControllerStoryboardKey, sb, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
@end

@implementation NSStoryboard (BittenStoryboard)
+ (NSStoryboard *)storyboardWithName:(NSString *)name bundle:(NSBundle *)bundle {
    NSBundle *b = bundle ?: [NSBundle mainBundle];
    NSStoryboard *sb = [NSStoryboard new];
    objc_setAssociatedObject(sb, &kStoryboardBundleKey, b, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    NSString *path = [b pathForResource:name ofType:@"storyboardc"];
    if (path) {
        objc_setAssociatedObject(sb, &kStoryboardPathKey, path, OBJC_ASSOCIATION_COPY_NONATOMIC);
        NSString *plistPath = [path stringByAppendingPathComponent:@"Info.plist"];
        NSData *data = [NSData dataWithContentsOfFile:plistPath];
        if (data) {
            id plist = [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:NULL];
            if ([plist isKindOfClass:[NSDictionary class]]) {
                objc_setAssociatedObject(sb, &kStoryboardInfoKey, plist, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
        }
    }
    return sb;
}
- (id)instantiateInitialController {
    NSDictionary *info = objc_getAssociatedObject(self, &kStoryboardInfoKey);
    NSString *ident = info[@"NSStoryboardDesignatedEntryPointIdentifier"];
    return ident ? [self instantiateControllerWithIdentifier:ident] : nil;
}
- (id)instantiateControllerWithIdentifier:(NSString *)identifier {
    if (!identifier) return nil;
    NSBundle *b = objc_getAssociatedObject(self, &kStoryboardBundleKey) ?: [NSBundle mainBundle];
    NSString *sbDir = objc_getAssociatedObject(self, &kStoryboardPathKey);
    NSDictionary *info = objc_getAssociatedObject(self, &kStoryboardInfoKey);
    if (sbDir.length) {
        NSString *nibName = info[@"NSViewControllerIdentifiersToNibNames"][identifier]
                         ?: info[@"NSWindowControllerIdentifiersToNibNames"][identifier]
                         ?: identifier;
        NSString *nibPath = [sbDir stringByAppendingPathComponent:[nibName stringByAppendingPathExtension:@"nib"]];
        id obj = _bn_storyboard_instantiate_nib(nibPath, b, NULL);
        if (obj) {
            if ([obj respondsToSelector:@selector(_bn_setStoryboard:)])
                ((void (*)(id, SEL, id))objc_msgSend)(obj, @selector(_bn_setStoryboard:), self);
            return obj;
        }
    }
    /* Fallback: instantiate a class matching the identifier (or module.identifier). */
    Class cls = NSClassFromString(identifier);
    if (!cls) {
        NSString *exec = b.infoDictionary[@"CFBundleExecutable"];
        if (exec.length) cls = NSClassFromString([NSString stringWithFormat:@"%@.%@", exec, identifier]);
    }
    id res = cls ? [cls new] : [NSViewController new];
    if ([res respondsToSelector:@selector(_bn_setStoryboard:)])
        ((void (*)(id, SEL, id))objc_msgSend)(res, @selector(_bn_setStoryboard:), self);
    return res;
}
- (id)instantiateControllerWithIdentifier:(NSString *)identifier creator:(id (^)(NSCoder *))block {
    if (block) {
        id res = block(nil);
        if (res) {
            if ([res respondsToSelector:@selector(_bn_setStoryboard:)])
                ((void (*)(id, SEL, id))objc_msgSend)(res, @selector(_bn_setStoryboard:), self);
            return res;
        }
    }
    return [self instantiateControllerWithIdentifier:identifier];
}
@end

/* ---- NSDocument & NSDocumentController --------------------------------------------------- */

@implementation NSDocument {
    NSURL *_fileURL;
    NSString *_fileType;
    NSDate *_fileModificationDate;
    NSString *_displayName;
    NSUndoManager *_undoManager;
    NSUserActivity *_userActivity;
    NSMutableArray<NSWindowController *> *_windowControllers;
    NSInteger _changeCount;
    BOOL _hasUndoManager;
}
+ (BOOL)autosavesInPlace { return NO; }
+ (BOOL)preservesVersions { return NO; }
+ (BOOL)isNativeType:(NSString *)type { return YES; }
+ (NSArray<NSString *> *)readableTypes { return @[]; }
+ (NSArray<NSString *> *)writableTypes { return @[]; }
- (instancetype)init {
    self = [super init];
    _windowControllers = [NSMutableArray array];
    _hasUndoManager = YES;
    return self;
}
- (instancetype)initWithType:(NSString *)typeName error:(NSError **)outError {
    self = [self init];
    _fileType = [typeName copy];
    return self;
}
- (instancetype)initWithContentsOfURL:(NSURL *)url ofType:(NSString *)typeName error:(NSError **)outError {
    self = [self init];
    _fileURL = [url copy];
    _fileType = [typeName copy];
    if (![self readFromURL:url ofType:typeName error:outError]) return nil;
    return self;
}
- (NSURL *)fileURL { return _fileURL; }
- (void)setFileURL:(NSURL *)u {
    _fileURL = [u copy];
    _userActivity.needsSave = YES;
}
- (NSUserActivity *)userActivity { return _userActivity; }
- (void)setUserActivity:(NSUserActivity *)activity { _userActivity = activity; }
- (void)updateUserActivityState:(NSUserActivity *)activity {
    if (_fileURL) [activity addUserInfoEntriesFromDictionary:@{NSUserActivityDocumentURLKey: _fileURL}];
}
- (NSString *)fileType { return _fileType; }
- (void)setFileType:(NSString *)t { _fileType = [t copy]; }
- (NSDate *)fileModificationDate { return _fileModificationDate; }
- (void)setFileModificationDate:(NSDate *)d { _fileModificationDate = [d copy]; }
- (NSString *)displayName {
    if (_displayName.length) return _displayName;
    if (_fileURL.lastPathComponent.length) return _fileURL.lastPathComponent;
    return @"Untitled";
}
- (void)setDisplayName:(NSString *)n { _displayName = [n copy]; }
- (BOOL)hasUndoManager { return _hasUndoManager; }
- (void)setHasUndoManager:(BOOL)b { _hasUndoManager = b; }
- (NSUndoManager *)undoManager {
    if (!_undoManager && _hasUndoManager) _undoManager = [NSUndoManager new];
    return _undoManager;
}
- (void)setUndoManager:(NSUndoManager *)u { _undoManager = u; }
- (BOOL)isDocumentEdited { return _changeCount != 0; }
- (void)updateChangeCount:(NSUInteger)change {
    if (change == 0) _changeCount++;
    else if (change == 1) _changeCount--;
    else if (change == 2) _changeCount = 0;
}
- (NSArray<NSWindowController *> *)windowControllers { return [_windowControllers copy]; }
- (void)addWindowController:(NSWindowController *)wc {
    if (!wc) return;
    if (![_windowControllers containsObject:wc]) [_windowControllers addObject:wc];
    wc.document = self;
}
- (void)removeWindowController:(NSWindowController *)wc {
    if (!wc) return;
    if (![_windowControllers containsObject:wc]) return;
    [_windowControllers removeObject:wc];
    wc.document = nil;
}
- (NSString *)windowNibName { return nil; }
- (void)makeWindowControllers {}
- (void)showWindows {
    for (NSWindowController *wc in _windowControllers) [wc showWindow:self];
}
- (NSWindow *)windowForSheet { return _windowControllers.firstObject.window; }
- (void)close {
    NSArray *controllers = _windowControllers;
    _windowControllers = [NSMutableArray array]; /* closing windows do not close it again */
    for (NSWindowController *wc in controllers) {
        wc.document = nil;
        [wc close];
    }
    [bn_shared_doc_controller removeDocument:self];
}
- (BOOL)readFromURL:(NSURL *)url ofType:(NSString *)typeName error:(NSError **)outError {
    NSData *data = [NSData dataWithContentsOfURL:url options:0 error:outError];
    if (!data) return NO;
    return [self readFromData:data ofType:typeName error:outError];
}
- (BOOL)readFromData:(NSData *)data ofType:(NSString *)typeName error:(NSError **)outError { return YES; }
- (NSData *)dataOfType:(NSString *)typeName error:(NSError **)outError { return [NSData data]; }
- (BOOL)writeToURL:(NSURL *)url ofType:(NSString *)typeName error:(NSError **)outError {
    NSData *d = [self dataOfType:typeName error:outError];
    return d ? [d writeToURL:url atomically:YES] : NO;
}
- (void)windowControllerDidLoadNib:(NSWindowController *)wc {}
- (void)windowControllerWillLoadNib:(NSWindowController *)wc {}
@end

@implementation NSDocumentController {
    NSMutableArray<NSDocument *> *_documents;
    NSMutableArray<NSURL *> *_recentURLs;
    NSTimeInterval _autosavingDelay;
}
+ (NSDocumentController *)sharedDocumentController {
    if (!bn_shared_doc_controller) bn_shared_doc_controller = [[self alloc] init];
    return bn_shared_doc_controller;
}
- (instancetype)init {
    self = [super init];
    _documents = [NSMutableArray array];
    _recentURLs = [NSMutableArray array];
    if (!bn_shared_doc_controller) bn_shared_doc_controller = self;
    return self;
}
- (NSArray<NSDocument *> *)documents { return [_documents copy]; }
- (NSDocument *)currentDocument { return _documents.firstObject; }
- (void)addDocument:(NSDocument *)document {
    if (document && ![_documents containsObject:document]) [_documents addObject:document];
}
- (void)removeDocument:(NSDocument *)document {
    if (document) [_documents removeObject:document];
}
- (NSArray<NSURL *> *)recentDocumentURLs { return [_recentURLs copy]; }
- (NSUInteger)maximumRecentDocumentCount { return 10; }
- (void)noteNewRecentDocument:(NSDocument *)document {
    if (document.fileURL) [self noteNewRecentDocumentURL:document.fileURL];
}
- (void)noteNewRecentDocumentURL:(NSURL *)url {
    if (!url) return;
    [_recentURLs removeObject:url];
    [_recentURLs insertObject:url atIndex:0];
    while (_recentURLs.count > self.maximumRecentDocumentCount) [_recentURLs removeLastObject];
    [NSApp _bn_listRecentDocuments:_recentURLs];
}
- (void)clearRecentDocuments:(id)sender {
    [_recentURLs removeAllObjects];
    [NSApp _bn_listRecentDocuments:_recentURLs];
}
- (NSTimeInterval)autosavingDelay { return _autosavingDelay; }
- (void)setAutosavingDelay:(NSTimeInterval)d { _autosavingDelay = d; }
- (NSString *)defaultType {
    NSArray *types = [NSBundle mainBundle].infoDictionary[@"CFBundleDocumentTypes"];
    if ([types isKindOfClass:[NSArray class]] && types.count) {
        NSDictionary *first = types.firstObject;
        if ([first isKindOfClass:[NSDictionary class]]) {
            NSString *n = first[@"CFBundleTypeName"];
            if (n.length) return n;
        }
    }
    return @"public.plain-text";
}
- (Class)documentClassForType:(NSString *)typeName {
    NSArray *types = [NSBundle mainBundle].infoDictionary[@"CFBundleDocumentTypes"];
    if ([types isKindOfClass:[NSArray class]]) {
        for (NSDictionary *d in types) {
            if (![d isKindOfClass:[NSDictionary class]]) continue;
            NSString *clsName = d[@"NSDocumentClass"];
            if (!clsName.length) continue;
            if (!typeName.length || [d[@"CFBundleTypeName"] isEqualToString:typeName]) {
                Class c = NSClassFromString(clsName);
                if (c) return c;
            }
        }
    }
    return [NSDocument class];
}
- (NSDocument *)makeUntitledDocumentOfType:(NSString *)typeName error:(NSError **)outError {
    Class cls = [self documentClassForType:typeName] ?: [NSDocument class];
    return [[cls alloc] initWithType:typeName error:outError];
}
- (NSDocument *)openUntitledDocumentAndDisplay:(BOOL)displayDocument error:(NSError **)outError {
    NSDocument *doc = [self makeUntitledDocumentOfType:self.defaultType error:outError];
    if (!doc) return nil;
    [self addDocument:doc];
    [doc makeWindowControllers];
    if (displayDocument) [doc showWindows];
    return doc;
}
- (void)newDocument:(id)sender { [self openUntitledDocumentAndDisplay:YES error:NULL]; }
- (NSDocument *)documentForURL:(NSURL *)url {
    for (NSDocument *d in _documents)
        if ([d.fileURL isEqual:url]) return d;
    return nil;
}
- (NSDocument *)documentForWindow:(NSWindow *)window {
    for (NSDocument *d in _documents)
        for (NSWindowController *wc in d.windowControllers)
            if (wc.window == window) return d;
    return nil;
}
- (void)openDocumentWithContentsOfURL:(NSURL *)url display:(BOOL)displayDocument
                    completionHandler:(void (^)(NSDocument *, BOOL, NSError *))completionHandler {
    NSDocument *existing = [self documentForURL:url];
    if (existing) {
        if (displayDocument) [existing showWindows];
        if (completionHandler) completionHandler(existing, YES, nil);
        return;
    }
    NSError *err = nil;
    Class cls = [self documentClassForType:self.defaultType] ?: [NSDocument class];
    NSDocument *doc = [[cls alloc] initWithContentsOfURL:url ofType:self.defaultType error:&err];
    if (doc) {
        [self addDocument:doc];
        [doc makeWindowControllers];
        if (displayDocument) [doc showWindows];
    }
    if (completionHandler) completionHandler(doc, NO, err);
}
@end

/* ---- NSUserDefaultsController ------------------------------------------------------------ */

@interface _BNUserDefaultsValuesProxy : NSObject {
  @public
    NSUserDefaults *_defaults;
    NSDictionary *_initialValues;
    NSMutableSet<NSString *> *_watched;
    NSMutableDictionary *_seen;
    BOOL _changing;
}
@end
@implementation _BNUserDefaultsValuesProxy
- (id)valueForKey:(NSString *)key {
    if (!key) return nil;
    id v = [_defaults objectForKey:key];
    return v ?: _initialValues[key];
}
- (void)setValue:(id)value forKey:(NSString *)key {
    if (!key) return;
    [self willChangeValueForKey:key];
    _changing = YES;
    if (value) [_defaults setObject:value forKey:key];
    else [_defaults removeObjectForKey:key];
    _changing = NO;
    if (value) _seen[key] = value;
    else [_seen removeObjectForKey:key];
    [self didChangeValueForKey:key];
}
/* Defaults changed elsewhere reach what observes them here. */
- (void)_bn_defaultsChanged:(NSNotification *)n {
    if (_changing) return;
    for (NSString *key in _watched.allObjects) {
        id now = [self valueForKey:key];
        if (now == _seen[key] || [now isEqual:_seen[key]]) continue;
        [self willChangeValueForKey:key];
        if (now) _seen[key] = now;
        else [_seen removeObjectForKey:key];
        [self didChangeValueForKey:key];
    }
}
- (id)valueForUndefinedKey:(NSString *)key { return [self valueForKey:key]; }
- (void)setValue:(id)value forUndefinedKey:(NSString *)key { [self setValue:value forKey:key]; }
- (void)addObserver:(NSObject *)observer forKeyPath:(NSString *)keyPath options:(NSKeyValueObservingOptions)options
            context:(void *)context {
    if (!_watched) {
        _watched = [NSMutableSet set];
        _seen = [NSMutableDictionary dictionary];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(_bn_defaultsChanged:)
                                                     name:NSUserDefaultsDidChangeNotification object:nil];
    }
    NSString *key = [keyPath componentsSeparatedByString:@"."].firstObject;
    [_watched addObject:key];
    _seen[key] = [self valueForKey:key];
    [super addObserver:observer forKeyPath:keyPath options:options context:context];
}
@end

static NSUserDefaultsController *bn_shared_defaults_controller;
static const char kUDDefaultsKey, kUDInitialKey, kUDValuesKey, kUDAppliesKey;

@implementation NSUserDefaultsController (BittenDefaultsController)
+ (NSUserDefaultsController *)sharedUserDefaultsController {
    if (!bn_shared_defaults_controller) {
        bn_shared_defaults_controller = [[NSUserDefaultsController alloc] initWithDefaults:[NSUserDefaults standardUserDefaults]
                                                                               initialValues:nil];
    }
    return bn_shared_defaults_controller;
}
- (instancetype)initWithDefaults:(NSUserDefaults *)defaults initialValues:(NSDictionary *)initialValues {
    self = [super init];
    if (self) {
        NSUserDefaults *d = defaults ?: [NSUserDefaults standardUserDefaults];
        objc_setAssociatedObject(self, &kUDDefaultsKey, d, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (initialValues) {
            objc_setAssociatedObject(self, &kUDInitialKey, [initialValues copy], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [d registerDefaults:initialValues];
        }
        objc_setAssociatedObject(self, &kUDAppliesKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return self;
}
- (NSUserDefaults *)defaults {
    NSUserDefaults *d = objc_getAssociatedObject(self, &kUDDefaultsKey);
    return d ?: [NSUserDefaults standardUserDefaults];
}
- (NSDictionary *)initialValues { return objc_getAssociatedObject(self, &kUDInitialKey); }
- (void)setInitialValues:(NSDictionary *)initialValues {
    objc_setAssociatedObject(self, &kUDInitialKey, [initialValues copy], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (initialValues) [self.defaults registerDefaults:initialValues];
}
- (BOOL)appliesImmediately {
    NSNumber *n = objc_getAssociatedObject(self, &kUDAppliesKey);
    return n ? n.boolValue : YES;
}
- (void)setAppliesImmediately:(BOOL)flag {
    objc_setAssociatedObject(self, &kUDAppliesKey, @(flag), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (id)values {
    _BNUserDefaultsValuesProxy *p = objc_getAssociatedObject(self, &kUDValuesKey);
    if (!p) {
        p = [_BNUserDefaultsValuesProxy new];
        p->_defaults = self.defaults;
        p->_initialValues = self.initialValues;
        objc_setAssociatedObject(self, &kUDValuesKey, p, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return p;
}
- (BOOL)hasUnappliedChanges { return NO; }
- (void)revert:(id)sender {}
- (void)save:(id)sender {}
- (void)revertToInitialValues:(id)sender {}
@end
