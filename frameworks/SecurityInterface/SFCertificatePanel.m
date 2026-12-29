/* The certificate panels: what is in each certificate, as text. */
#import <SecurityInterface/SecurityInterface.h>

CFDataRef bitten_certificate_text(const void *certificate); /* security/certificate.c */
CFArrayRef SecTrustCopyCertificateChain(SecTrustRef trust);
CFStringRef SecCertificateCopySubjectSummary(const void *certificate);

static NSButton *button(NSView *in, id target, SEL action, NSString *key) {
    NSButton *b = [[NSButton alloc] initWithFrame:NSZeroRect];
    b.bezelStyle = NSBezelStyleRounded;
    b.target = target;
    b.action = action;
    b.keyEquivalent = key;
    [in addSubview:b];
    return b;
}
static NSTextField *label(NSView *in, NSFont *font) {
    NSTextField *l = [NSTextField wrappingLabelWithString:@""];
    l.font = font;
    [in addSubview:l];
    return l;
}
static NSArray *chain_of(SecTrustRef trust) { return trust ? (__bridge_transfer NSArray *)SecTrustCopyCertificateChain(trust) : @[]; }

@interface SFCertificatePanel ()
- (void)show:(NSArray *)certificates group:(BOOL)group message:(NSString *)message detail:(NSString *)detail;
- (NSInteger)run;
- (void)beginFor:(NSWindow *)window delegate:(id)delegate selector:(SEL)selector context:(void *)context;
@end

@implementation SFCertificatePanel {
    NSTextView *_text;
    NSScrollView *_scroll;
    NSTextField *_message, *_detail;
    NSButton *_default, *_alternate;
}
static NSString *const plain = @"OK";
+ (SFCertificatePanel *)sharedCertificatePanel {
    static SFCertificatePanel *shared;
    if (!shared) shared = [[self alloc] init];
    return shared;
}
- (instancetype)init {
    self = [super initWithContentRect:NSMakeRect(0, 0, 560, 440) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:YES];
    if (!self) return nil;
    self.title = @"Certificate";
    NSView *content = self.contentView;
    _message = label(content, [NSFont boldSystemFontOfSize:13]);
    _detail = label(content, [NSFont systemFontOfSize:11]);
    _scroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    _scroll.hasVerticalScroller = YES;
    _scroll.borderType = NSBezelBorder;
    _text = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 500, 300)];
    _text.editable = NO;
    _text.font = [NSFont userFixedPitchFontOfSize:11];
    _scroll.documentView = _text;
    [content addSubview:_scroll];
    _default = button(content, self, @selector(chosen:), @"\r");
    _default.tag = NSModalResponseOK;
    _alternate = button(content, self, @selector(chosen:), @"\033");
    _alternate.tag = NSModalResponseCancel;
    [self setDefaultButtonTitle:nil];
    [self setAlternateButtonTitle:nil];
    return self;
}
- (void)setDefaultButtonTitle:(NSString *)title { _default.title = title.length ? title : plain; }
- (void)setAlternateButtonTitle:(NSString *)title {
    _alternate.title = title ?: @"";
    _alternate.hidden = !title.length;
}
- (void)arrange {
    NSSize size = self.contentView.bounds.size;
    CGFloat x = size.width - 20, top = size.height - 20;
    for (NSButton *b in @[ _default, _alternate ]) {
        if (b.hidden) continue;
        CGFloat width = MAX(80, b.intrinsicContentSize.width);
        b.frame = NSMakeRect(x -= width, 16, width, 28);
        x -= 12;
    }
    for (NSTextField *l in @[ _message, _detail ]) {
        l.hidden = !l.stringValue.length;
        if (l.hidden) continue;
        CGFloat height = [l.cell cellSizeForBounds:NSMakeRect(0, 0, size.width - 40, 10000)].height;
        l.frame = NSMakeRect(20, top -= height, size.width - 40, height);
        top -= 8;
    }
    _scroll.frame = NSMakeRect(20, 60, size.width - 40, top - 60);
}
- (void)show:(NSArray *)certificates group:(BOOL)group message:(NSString *)message detail:(NSString *)detail {
    NSMutableString *text = [NSMutableString string];
    for (id certificate in group ? certificates : [certificates subarrayWithRange:NSMakeRange(0, MIN(1, certificates.count))]) {
        NSString *name = (__bridge_transfer NSString *)SecCertificateCopySubjectSummary((__bridge const void *)certificate);
        NSData *all = (__bridge_transfer NSData *)bitten_certificate_text((__bridge const void *)certificate);
        [text appendFormat:@"%@%@\n%@", text.length ? @"\n" : @"", name ?: @"", all ? [[NSString alloc] initWithData:all encoding:NSUTF8StringEncoding] : @""];
    }
    _text.string = text;
    _message.stringValue = message ?: @"";
    _detail.stringValue = detail ?: @"";
    [self arrange];
}
- (void)chosen:(NSButton *)sender {
    if (self.sheetParent) [self.sheetParent endSheet:self returnCode:sender.tag];
    else [NSApp stopModalWithCode:sender.tag];
}
- (NSInteger)run {
    [self center];
    NSInteger response = [NSApp runModalForWindow:self];
    [self orderOut:nil];
    return response;
}
- (void)beginFor:(NSWindow *)window delegate:(id)delegate selector:(SEL)selector context:(void *)context {
    [window beginSheet:self
        completionHandler:^(NSModalResponse response) {
          [self orderOut:nil];
          if (!delegate || !selector) return;
          void (*tell)(id, SEL, id, NSInteger, void *) = (void *)[delegate methodForSelector:selector];
          tell(delegate, selector, self, response, context);
        }];
}

- (NSInteger)runModalForCertificates:(NSArray *)certificates showGroup:(BOOL)group {
    [self show:certificates group:group message:nil detail:nil];
    return [self run];
}
- (NSInteger)runModalForTrust:(SecTrustRef)trust showGroup:(BOOL)group { return [self runModalForCertificates:chain_of(trust) showGroup:group]; }
- (void)beginSheetForWindow:(NSWindow *)window
              modalDelegate:(id)delegate
             didEndSelector:(SEL)selector
                contextInfo:(void *)context
               certificates:(NSArray *)certificates
                  showGroup:(BOOL)group {
    [self show:certificates group:group message:nil detail:nil];
    [self beginFor:window delegate:delegate selector:selector context:context];
}
- (void)beginSheetForWindow:(NSWindow *)window
              modalDelegate:(id)delegate
             didEndSelector:(SEL)selector
                contextInfo:(void *)context
                      trust:(SecTrustRef)trust
                  showGroup:(BOOL)group {
    [self beginSheetForWindow:window modalDelegate:delegate didEndSelector:selector contextInfo:context certificates:chain_of(trust) showGroup:group];
}
@end

@implementation SFCertificateTrustPanel
+ (SFCertificateTrustPanel *)sharedCertificateTrustPanel {
    static SFCertificateTrustPanel *shared;
    if (!shared) {
        shared = [[self alloc] init];
        [shared setDefaultButtonTitle:@"Continue"];
        [shared setAlternateButtonTitle:@"Cancel"];
    }
    return shared;
}
- (NSInteger)runModalForTrust:(SecTrustRef)trust message:(NSString *)message {
    [self show:chain_of(trust) group:YES message:message detail:self.informativeText];
    return [self run];
}
- (void)beginSheetForWindow:(NSWindow *)window
              modalDelegate:(id)delegate
             didEndSelector:(SEL)selector
                contextInfo:(void *)context
                      trust:(SecTrustRef)trust
                    message:(NSString *)message {
    [self show:chain_of(trust) group:YES message:message detail:self.informativeText];
    [self beginFor:window delegate:delegate selector:selector context:context];
}
@end
