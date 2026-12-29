/* NSAlert: a panel with a message, details and buttons, run on its own or as
 * a sheet. */
#import <AppKit/AppKit.h>
#import <objc/message.h>
#include <stdarg.h>

@interface BNAlertContent : NSView
@end
@implementation BNAlertContent
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)dirty {
    [NSColor.windowBackgroundColor setFill];
    NSRectFill(self.bounds);
}
@end

@implementation NSAlert {
    NSString *_messageText, *_informativeText;
    NSAlertStyle _style;
    NSImage *_icon;
    NSMutableArray<NSButton *> *_buttons;
    BOOL _defaultButton; /* only the OK -layout adds to an alert without buttons */
    NSView *_accessoryView;
    BOOL _showsSuppressionButton, _showsHelp;
    NSButton *_suppressionButton;
    NSPanel *_window;
    __weak id<NSAlertDelegate> _delegate;
    NSString *_helpAnchor;
}
/* The older alerts answer 1, 0 and -1 for their three buttons. */
+ (NSAlert *)alertWithMessageText:(NSString *)message defaultButton:(NSString *)first alternateButton:(NSString *)second
                      otherButton:(NSString *)third informativeTextWithFormat:(NSString *)format, ... {
    NSAlert *a = [[NSAlert alloc] init];
    a.messageText = message;
    va_list ap;
    va_start(ap, format);
    a.informativeText = format ? [[NSString alloc] initWithFormat:format arguments:ap] : @"";
    va_end(ap);
    [a addButtonWithTitle:first.length ? first : @"OK"].tag = 1;
    if (second.length) [a addButtonWithTitle:second].tag = 0;
    if (third.length) [a addButtonWithTitle:third].tag = -1;
    return a;
}
- (void)beginSheetModalForWindow:(NSWindow *)window modalDelegate:(id)delegate didEndSelector:(SEL)ended contextInfo:(void *)info {
    [self beginSheetModalForWindow:window completionHandler:^(NSModalResponse r) {
        if (delegate && ended) ((void (*)(id, SEL, id, NSInteger, void *))objc_msgSend)(delegate, ended, self, r, info);
    }];
}
+ (NSAlert *)alertWithError:(NSError *)error {
    NSAlert *a = [[NSAlert alloc] init];
    a.messageText = error.localizedDescription ?: @"";
    a.informativeText = error.userInfo[NSLocalizedRecoverySuggestionErrorKey] ?: (error.userInfo[NSLocalizedFailureReasonErrorKey] ?: @"");
    a.alertStyle = NSAlertStyleWarning;
    return a;
}
- (instancetype)init {
    self = [super init];
    _messageText = @"Alert";
    _informativeText = @"";
    _buttons = [NSMutableArray array];
    return self;
}
- (NSString *)messageText { return _messageText; }
- (void)setMessageText:(NSString *)t { _messageText = [t copy] ?: @""; }
- (NSString *)informativeText { return _informativeText; }
- (void)setInformativeText:(NSString *)t { _informativeText = [t copy] ?: @""; }
- (NSAlertStyle)alertStyle { return _style; }
- (void)setAlertStyle:(NSAlertStyle)s { _style = s; }
- (NSImage *)icon { return _icon ?: NSApp.applicationIconImage; }
- (void)setIcon:(NSImage *)i { _icon = i; }
- (NSArray<NSButton *> *)buttons { return [_buttons copy]; }
- (NSView *)accessoryView { return _accessoryView; }
- (void)setAccessoryView:(NSView *)v { _accessoryView = v; }
- (BOOL)showsSuppressionButton { return _showsSuppressionButton; }
- (void)setShowsSuppressionButton:(BOOL)b { _showsSuppressionButton = b; }
- (NSButton *)suppressionButton {
    if (!_suppressionButton) _suppressionButton = [NSButton checkboxWithTitle:@"Do not show this message again" target:nil action:nil];
    return _suppressionButton;
}
- (BOOL)showsHelp { return _showsHelp; }
- (void)setShowsHelp:(BOOL)b { _showsHelp = b; }
- (NSString *)helpAnchor { return _helpAnchor; }
- (void)setHelpAnchor:(NSString *)h { _helpAnchor = [h copy]; }
- (id<NSAlertDelegate>)delegate { return _delegate; }
- (void)setDelegate:(id<NSAlertDelegate>)d { _delegate = d; }
- (NSWindow *)window {
    [self layout];
    return _window;
}
- (NSButton *)addButtonWithTitle:(NSString *)title {
    if (_defaultButton) [_buttons removeAllObjects];
    _defaultButton = NO;
    NSButton *b = [NSButton buttonWithTitle:title target:self action:@selector(_bn_buttonPressed:)];
    b.tag = NSAlertFirstButtonReturn + (NSInteger)_buttons.count;
    if (_buttons.count == 0) b.keyEquivalent = @"\r";
    else if ([title isEqualToString:@"Cancel"]) b.keyEquivalent = @"\033";
    [_buttons addObject:b];
    return b;
}
- (void)_bn_buttonPressed:(NSButton *)sender {
    NSWindow *parent = _window.sheetParent;
    if (parent) [parent endSheet:_window returnCode:sender.tag];
    else if ([NSApp modalWindow] == _window) [NSApp stopModalWithCode:sender.tag];
    [_window orderOut:nil];
}
/* Lays out icon, texts, accessory and buttons (right to left) in a panel. */
- (void)layout {
    if (!_buttons.count) {
        [self addButtonWithTitle:@"OK"];
        _defaultButton = YES;
    }
    /* As wide as the buttons in their row and the accessory beside the icon take. */
    CGFloat pad = 20, y = pad, side = 64, left = pad + side + 16, row = 2 * pad - 8;
    for (NSButton *b in _buttons)
        if (!b.isHidden) row += MAX(b.intrinsicContentSize.width, 72) + 8;
    CGFloat w = MAX(MAX(420, row), left + _accessoryView.frame.size.width + pad), column = w - left - pad;
    if (!_window) {
        _window = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, w, 160)
                                             styleMask:NSWindowStyleMaskTitled
                                               backing:NSBackingStoreBuffered
                                                 defer:NO];
        _window.releasedWhenClosed = NO;
    }
    BNAlertContent *content = [[BNAlertContent alloc] initWithFrame:NSMakeRect(0, 0, w, 160)];
    NSImageView *icon = [[NSImageView alloc] initWithFrame:NSMakeRect(pad, pad, side, side)];
    icon.imageScaling = NSImageScaleProportionallyUpOrDown;
    icon.image = self.icon;
    [content addSubview:icon];
    NSTextField *msg = [NSTextField wrappingLabelWithString:_messageText];
    msg.font = [NSFont boldSystemFontOfSize:13];
    msg.preferredMaxLayoutWidth = column;
    NSSize ms = msg.intrinsicContentSize;
    msg.frame = NSMakeRect(left, y, column, ms.height);
    [content addSubview:msg];
    y += ms.height + 8;
    if (_informativeText.length) {
        NSTextField *info = [NSTextField wrappingLabelWithString:_informativeText];
        info.font = [NSFont systemFontOfSize:11];
        info.preferredMaxLayoutWidth = column;
        NSSize is = info.intrinsicContentSize;
        info.frame = NSMakeRect(left, y, column, is.height);
        [content addSubview:info];
        y += is.height + 8;
    }
    if (_accessoryView) {
        NSRect f = _accessoryView.frame;
        f.origin = NSMakePoint(left, y);
        _accessoryView.frame = f;
        [content addSubview:_accessoryView];
        y += f.size.height + 8;
    }
    if (_showsSuppressionButton) {
        NSButton *s = self.suppressionButton;
        NSSize ss = s.intrinsicContentSize;
        [content addSubview:s];
        s.frame = [s frameForAlignmentRect:NSMakeRect(left, y, ss.width, ss.height)];
        y += ss.height + 8;
    }
    y = MAX(y, pad + side + 8);
    y += 4;
    CGFloat x = w - pad, bh = 22;
    for (NSButton *b in _buttons) {
        if (b.isHidden) continue; /* Qt hides the one it adds for Escape */
        NSSize bs = b.intrinsicContentSize;
        CGFloat bw = MAX(bs.width, 72);
        bh = bs.height;
        x -= bw;
        [content addSubview:b];
        b.frame = [b frameForAlignmentRect:NSMakeRect(x, y, bw, bh)];
        x -= 8;
    }
    y += bh + pad;
    content.frame = NSMakeRect(0, 0, w, y);
    NSRect f = _window.frame;
    f.size = NSMakeSize(w, y + 28);
    [_window setFrame:f display:NO];
    _window.contentView = content;
}
- (NSModalResponse)runModal {
    [self layout];
    [_window center];
    return [NSApp runModalForWindow:_window];
}
- (void)beginSheetModalForWindow:(NSWindow *)window completionHandler:(void (^)(NSModalResponse))handler {
    [self layout];
    if (!window) {
        NSModalResponse r = [self runModal];
        if (handler) handler(r);
        return;
    }
    [window beginSheet:_window completionHandler:handler];
}
@end

static NSAlert *alert_for(NSAlertStyle style, NSString *title, NSString *format, va_list args, NSString *first, NSString *second,
                          NSString *third) {
    NSAlert *alert = [NSAlert new];
    alert.alertStyle = style;
    alert.messageText = title ?: @"Alert";
    alert.informativeText = format ? [[NSString alloc] initWithFormat:format arguments:args] : @"";
    [alert addButtonWithTitle:first ?: @"OK"];
    if (second) [alert addButtonWithTitle:second];
    if (third) [alert addButtonWithTitle:third];
    return alert;
}

/* The default button is 1, the alternate one 0, the other one -1. */
static NSInteger classic_answer(NSModalResponse response, BOOL hasSecond) {
    NSInteger at = response - NSAlertFirstButtonReturn;
    return at <= 0 ? 1 : at == 1 && hasSecond ? 0 : -1;
}

#define ALERT_PANEL(name, style)                                                                                        \
    NSInteger name(NSString *title, NSString *format, NSString *first, NSString *second, NSString *third, ...) {        \
        va_list args;                                                                                                   \
        va_start(args, third);                                                                                          \
        NSAlert *alert = alert_for(style, title, format, args, first, second, third);                                   \
        va_end(args);                                                                                                   \
        return classic_answer([alert runModal], second != nil);                                                         \
    }

ALERT_PANEL(NSRunAlertPanel, NSAlertStyleWarning)

ALERT_PANEL(NSRunInformationalAlertPanel, NSAlertStyleInformational)

ALERT_PANEL(NSRunCriticalAlertPanel, NSAlertStyleCritical)

static void begin_sheet(NSAlert *alert, NSWindow *window, id delegate, SEL ended, SEL dismissed, void *context, BOOL hasSecond) {
    void (^answer)(NSModalResponse) = ^(NSModalResponse response) {
        NSInteger code = classic_answer(response, hasSecond);
        if (ended) ((void (*)(id, SEL, id, NSInteger, void *))objc_msgSend)(delegate, ended, window, code, context);
        if (dismissed) ((void (*)(id, SEL, id, NSInteger, void *))objc_msgSend)(delegate, dismissed, window, code, context);
    };
    if (window) [alert beginSheetModalForWindow:window completionHandler:answer];
    else answer([alert runModal]);
}

#define ALERT_SHEET(name, style)                                                                                        \
    void name(NSString *title, NSString *first, NSString *second, NSString *third, NSWindow *window, id delegate,       \
              SEL ended, SEL dismissed, void *context, NSString *format, ...) {                                         \
        va_list args;                                                                                                   \
        va_start(args, format);                                                                                         \
        NSAlert *alert = alert_for(style, title, format, args, first, second, third);                                   \
        va_end(args);                                                                                                   \
        begin_sheet(alert, window, delegate, ended, dismissed, context, second != nil);                                 \
    }

ALERT_SHEET(NSBeginAlertSheet, NSAlertStyleWarning)

ALERT_SHEET(NSBeginInformationalAlertSheet, NSAlertStyleInformational)

ALERT_SHEET(NSBeginCriticalAlertSheet, NSAlertStyleCritical)

/* A panel the program runs itself. Its buttons stop the modal session with
 * NSRunAlertPanel's answers; it lives until it is released. */
static NSMutableDictionary<NSValue *, NSAlert *> *panels;
@interface NSAlert (BittenClassicPanel)
- (void)_bn_classicPressed:(NSButton *)sender;
@end
@implementation NSAlert (BittenClassicPanel)
- (void)_bn_classicPressed:(NSButton *)sender { [NSApp stopModalWithCode:sender.tag]; }
@end
id NSGetAlertPanel(NSString *title, NSString *format, NSString *first, NSString *second, NSString *third, ...) {
    va_list args;
    va_start(args, third);
    NSAlert *alert = alert_for(NSAlertStyleWarning, title, format, args, first, second, third);
    va_end(args);
    for (NSButton *b in alert.buttons) {
        b.tag = classic_answer(b.tag, second != nil);
        b.action = @selector(_bn_classicPressed:);
    }
    NSWindow *window = alert.window;
    if (!panels) panels = [NSMutableDictionary dictionary];
    panels[[NSValue valueWithNonretainedObject:window]] = alert;
    [window center];
    return window;
}
void NSReleaseAlertPanel(id panel) {
    if (!panel) return;
    [panel orderOut:nil];
    [panels removeObjectForKey:[NSValue valueWithNonretainedObject:panel]];
}
