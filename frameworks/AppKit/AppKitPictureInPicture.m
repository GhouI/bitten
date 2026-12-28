/* The private PIP framework's controller, which video players use: shows
 * another controller's view in a small window that floats above the rest. The
 * window has a close button; it draws no playback buttons of its own. */
#import <AppKit/AppKit.h>

@class PIPViewController;
@protocol PIPViewControllerDelegate <NSObject>
@optional
- (BOOL)pipShouldClose:(PIPViewController *)pip;
- (void)pipWillClose:(PIPViewController *)pip;
- (void)pipDidClose:(PIPViewController *)pip;
@end

@interface PIPViewController : NSViewController
@property (nullable, weak) id<PIPViewControllerDelegate> delegate;
@property (nullable, copy) NSString *name;
@property (nullable, weak) NSWindow *replacementWindow;
@property NSRect replacementRect;
@property (nullable, weak) NSView *replacementView;
@property BOOL playing;
@property BOOL userCanResize;
@property (nonatomic) NSSize aspectRatio;
- (void)presentViewControllerAsPictureInPicture:(NSViewController *)controller;
- (void)dismissViewController:(NSViewController *)controller;
@end
@interface PIPViewController ()
- (void)bn_closedByUser;
@end

@interface BNPictureInPicturePanel : NSPanel
@property (weak) PIPViewController *pip;
@end
@implementation BNPictureInPicturePanel
- (void)performClose:(id)sender { [self.pip bn_closedByUser]; }
@end

enum { Width = 320, Margin = 20 };

@implementation PIPViewController {
    BNPictureInPicturePanel *_panel;
    NSViewController *_shown;
}
- (instancetype)initWithNibName:(NSString *)name bundle:(NSBundle *)bundle {
    if ((self = [super initWithNibName:name bundle:bundle])) _userCanResize = YES;
    return self;
}
- (void)loadView { self.view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, Width, Width * 9 / 16)]; }
- (void)setTitle:(NSString *)title {
    [super setTitle:title];
    _panel.title = title ?: @"";
}
- (NSSize)bn_sizeOfWidth:(CGFloat)width {
    NSSize shape = _aspectRatio.width > 0 && _aspectRatio.height > 0 ? _aspectRatio : NSMakeSize(16, 9);
    return NSMakeSize(width, __builtin_floor(0.5 + width * shape.height / shape.width));
}
- (void)setAspectRatio:(NSSize)ratio {
    _aspectRatio = ratio;
    if (!_panel || !(ratio.width > 0 && ratio.height > 0)) return;
    _panel.contentAspectRatio = ratio;
    [_panel setContentSize:[self bn_sizeOfWidth:_panel.contentView.frame.size.width]];
}

- (void)presentViewControllerAsPictureInPicture:(NSViewController *)controller {
    if (!controller || _shown) return;
    _shown = controller;
    const NSSize size = [self bn_sizeOfWidth:Width];
    self.view.frame = NSMakeRect(0, 0, size.width, size.height);
    [self addChildViewController:controller];
    controller.view.frame = self.view.bounds;
    controller.view.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [self.view addSubview:controller.view];

    const NSRect screen = (NSScreen.mainScreen ?: NSScreen.screens.firstObject).visibleFrame;
    const NSWindowStyleMask style = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | (_userCanResize ? NSWindowStyleMaskResizable : 0);
    _panel = [[BNPictureInPicturePanel alloc]
        initWithContentRect:NSMakeRect(NSMaxX(screen) - size.width - Margin, NSMinY(screen) + Margin, size.width, size.height)
                  styleMask:style backing:NSBackingStoreBuffered defer:NO];
    _panel.pip = self;
    _panel.releasedWhenClosed = NO;
    _panel.hidesOnDeactivate = NO;
    _panel.level = NSFloatingWindowLevel;
    _panel.title = self.title ?: @"";
    _panel.contentViewController = self;
    [_panel setContentSize:size];
    _panel.contentAspectRatio = size;
    [_panel orderFront:nil];
}
- (void)bn_closedByUser {
    id<PIPViewControllerDelegate> delegate = self.delegate;
    if (!_shown || ([delegate respondsToSelector:@selector(pipShouldClose:)] && ![delegate pipShouldClose:self])) return;
    if ([delegate respondsToSelector:@selector(pipWillClose:)]) [delegate pipWillClose:self];
    [self dismissViewController:_shown];
}
- (void)dismissViewController:(NSViewController *)controller {
    if (!controller || controller != _shown) return;
    NSPanel *panel = _panel;
    _panel = nil;
    _shown = nil;
    panel.delegate = nil;
    [panel orderOut:nil];
    panel.contentViewController = nil;
    if (controller.view.superview == self.view) [controller.view removeFromSuperview];
    [controller removeFromParentViewController];
    dispatch_async(dispatch_get_main_queue(), ^{
        id<PIPViewControllerDelegate> delegate = self.delegate;
        if ([delegate respondsToSelector:@selector(pipDidClose:)]) [delegate pipDidClose:self];
    });
}
@end
