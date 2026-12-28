/* Smaller methods native applications send to windows, menus, popovers and
 * the workspace. */
#import <AppKit/AppKit.h>
#import <objc/message.h>
#import <objc/runtime.h>

#define PROPERTY(type, getter, setter, policy)                                                    \
    -(type)getter { return objc_getAssociatedObject(self, @selector(getter)); }                   \
    -(void)setter:(type)v { objc_setAssociatedObject(self, @selector(getter), v, policy); }

@implementation NSWindow (BittenAppExtras)
/* Windows are not restored at launch: what would restore one is only kept. */
PROPERTY(Class, restorationClass, setRestorationClass, OBJC_ASSOCIATION_ASSIGN)
@end

@implementation NSResponder (BittenErrors)
- (NSError *)willPresentError:(NSError *)error { return error; }
- (BOOL)presentError:(NSError *)error {
    error = [self willPresentError:error];
    if (self.nextResponder) return [self.nextResponder presentError:error];
    if (self != NSApp) return [NSApp presentError:error];
    id d = NSApp.delegate;
    if ([d respondsToSelector:@selector(application:willPresentError:)])
        error = ((id (*)(id, SEL, id, id))objc_msgSend)(d, @selector(application:willPresentError:), NSApp, error);
    if (error) [[NSAlert alertWithError:error] runModal];
    return NO;
}
@end

@implementation NSMenuItem (BittenAppExtras)
+ (instancetype)sectionHeaderWithTitle:(NSString *)title {
    NSMenuItem *i = [[self alloc] initWithTitle:title action:NULL keyEquivalent:@""];
    i.enabled = NO;
    return i;
}
@end

@implementation NSPopover (BittenAppExtras)
- (void)showRelativeToToolbarItem:(NSToolbarItem *)item {
    if (item.view.window) [self showRelativeToRect:item.view.bounds ofView:item.view preferredEdge:NSRectEdgeMinY];
}
@end

/* There is no help viewer: anchors and books are accepted and not shown. */
@interface NSHelpManager : NSObject
@end
@implementation NSHelpManager
+ (NSHelpManager *)sharedHelpManager {
    static NSHelpManager *m;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ m = [NSHelpManager new]; });
    return m;
}
- (void)openHelpAnchor:(NSString *)anchor inBook:(NSString *)book {}
- (void)findString:(NSString *)query inBook:(NSString *)book {}
- (BOOL)registerBooksInBundle:(NSBundle *)bundle { return NO; }
@end

@implementation NSTokenField (BittenAppExtras)
PROPERTY(NSCharacterSet *, _bn_tokenizing, _bn_setTokenizing, OBJC_ASSOCIATION_RETAIN_NONATOMIC)
- (NSCharacterSet *)tokenizingCharacterSet { return [self _bn_tokenizing] ?: [[self class] defaultTokenizingCharacterSet]; }
- (void)setTokenizingCharacterSet:(NSCharacterSet *)s { [self _bn_setTokenizing:s]; }
+ (NSCharacterSet *)defaultTokenizingCharacterSet { return [NSCharacterSet characterSetWithCharactersInString:@","]; }
PROPERTY(NSNumber *, _bn_delay, _bn_setDelay, OBJC_ASSOCIATION_RETAIN_NONATOMIC)
- (NSTimeInterval)completionDelay { return [self _bn_delay].doubleValue; }
- (void)setCompletionDelay:(NSTimeInterval)d { [self _bn_setDelay:@(d)]; }
+ (NSTimeInterval)defaultCompletionDelay { return 0; }
@end

@implementation NSViewController (BittenAppExtras)
- (void)presentViewController:(NSViewController *)vc asPopoverRelativeToRect:(NSRect)rect ofView:(NSView *)view
                preferredEdge:(NSRectEdge)edge behavior:(NSPopoverBehavior)behavior {
    NSPopover *p = [NSPopover new];
    p.contentViewController = vc;
    p.behavior = behavior;
    [p showRelativeToRect:rect ofView:view preferredEdge:edge];
}
@end

@implementation NSWorkspace (BittenOpening)
- (BOOL)launchAppWithBundleIdentifier:(NSString *)identifier options:(NSUInteger)options
       additionalEventParamDescriptor:(id)descriptor launchIdentifier:(NSNumber **)launched {
    if (launched) *launched = nil;
    return NO;
}
@end

/* A file made only when it is dropped somewhere; nothing outside the app
 * can take one here, so it only says what it would be. */
@interface NSFilePromiseProvider : NSObject
@property (copy) NSString *fileType;
@property (weak) id delegate;
@property (strong) id userInfo;
@end
@implementation NSFilePromiseProvider
- (instancetype)initWithFileType:(NSString *)type delegate:(id)delegate {
    if ((self = [super init])) {
        _fileType = [type copy];
        _delegate = delegate;
    }
    return self;
}
- (NSArray *)writableTypesForPasteboard:(NSPasteboard *)p { return @[ @"com.apple.pasteboard.promised-file-content-type" ]; }
- (id)pasteboardPropertyListForType:(NSString *)type { return _fileType; }
@end

@interface NSSliderTouchBarItem : NSTouchBarItem
@property (strong) NSSlider *slider;
@property (copy) NSString *label, *customizationLabel;
@property (weak) id target;
@property SEL action;
@property double doubleValue;
@end
@implementation NSSliderTouchBarItem
- (instancetype)initWithIdentifier:(NSTouchBarItemIdentifier)identifier {
    if ((self = [super initWithIdentifier:identifier])) _slider = [[NSSlider alloc] initWithFrame:NSMakeRect(0, 0, 160, 22)];
    return self;
}
- (NSView *)view { return _slider; }
- (double)doubleValue { return _slider.doubleValue; }
- (void)setDoubleValue:(double)v { _slider.doubleValue = v; }
@end
