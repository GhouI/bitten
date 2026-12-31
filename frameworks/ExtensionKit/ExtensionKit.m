/* ExtensionKit's view controllers. bitten runs no app extensions: a host
 * shows its placeholder, and the browser says that there are none. */
#import <ExtensionKit/ExtensionKit.h>

@implementation EXHostViewController {
    NSView *_placeholder;
}
- (void)loadView {
    NSView *view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
    self.view = view;
    [self _bn_show];
}
- (void)_bn_show {
    if (!self.viewLoaded || !_placeholder) return;
    _placeholder.frame = self.view.bounds;
    _placeholder.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [self.view addSubview:_placeholder];
}
- (NSView *)placeholderView {
    if (!_placeholder) _placeholder = [[NSView alloc] initWithFrame:NSZeroRect];
    return _placeholder;
}
- (void)setPlaceholderView:(NSView *)view {
    [_placeholder removeFromSuperview];
    _placeholder = view;
    [self _bn_show];
}
@end

@implementation EXAppExtensionBrowserViewController
- (void)loadView {
    NSView *view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 400, 300)];
    NSTextField *label = [NSTextField labelWithString:@"No extensions are installed."];
    [label sizeToFit];
    NSSize size = label.frame.size;
    label.frame = NSMakeRect((400 - size.width) / 2, (300 - size.height) / 2, size.width, size.height);
    label.autoresizingMask = NSViewMinXMargin | NSViewMaxXMargin | NSViewMinYMargin | NSViewMaxYMargin;
    [view addSubview:label];
    self.view = view;
}
@end
