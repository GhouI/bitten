/* CFUserNotification: an alert any program can put up, with buttons, text
 * fields, check boxes or radio buttons, and a pop-up menu. A Mac's are shown
 * by a process of the system's and outlive the program that asked. Here the
 * program shows them itself, on its main thread, and they go when it ends.
 * CoreFoundation's calls come here (corefoundation/user_notification.c). */
#import <AppKit/AppKit.h>

enum { kCaution = 2 }; /* an alert level; 0 is stop, 1 a note, 3 plain */
enum { kNoDefaultButton = 1 << 5, kUseRadioButtons = 1 << 6 };
enum { kDefaultResponse = 0, kAlternateResponse = 1, kOtherResponse = 2, kCancelResponse = 3 };
enum { kCheckBoxes = 8, kSecureFields = 16, kPopUp = 24, kMostFields = 8 }; /* where each is in the flags */
enum { kParamErr = -50, kNoAnswer = -1, USER_NOTIFICATION_TYPE = 211 };

@interface BNUserNotificationFields : NSView
@end
@implementation BNUserNotificationFields
- (BOOL)isFlipped { return YES; }
@end

static void on_main(void (^block)(void)) {
    if ([NSThread isMainThread]) block();
    else dispatch_async(dispatch_get_main_queue(), block);
}
static NSString *key(CFStringRef k) { return (__bridge NSString *)k; }
/* A value that may be one string or an array of them. */
static NSArray *several(id value) { return !value ? @[] : [value isKindOfClass:[NSArray class]] ? value : @[ value ]; }

@interface BNUserNotification : NSObject
@end
@implementation BNUserNotification {
  @public
    NSCondition *_changed;
    /* under the condition */
    BOOL _answered;
    CFOptionFlags _response;
    NSDictionary *_values;
    NSMutableArray *_sources; /* CFRunLoopSources to signal, and the loops they are on */
    NSMutableArray *_loops;
    /* the main thread's */
    NSDictionary *_description;
    CFOptionFlags _flags;
    CFTimeInterval _timeout;
    NSAlert *_alert;
    NSTimer *_expiry;
    NSMutableArray<NSTextField *> *_fields;
    NSMutableArray<NSButton *> *_boxes;
    NSPopUpButton *_popUp;
    BNUserNotification *_shown; /* itself while it is on the screen */
}
- (instancetype)init {
    if ((self = [super init])) {
        _changed = [NSCondition new];
        _sources = [NSMutableArray array];
        _loops = [NSMutableArray array];
    }
    return self;
}
- (CFTypeID)_cfTypeID { return USER_NOTIFICATION_TYPE; }

- (NSString *)_bn_text:(CFStringRef)name {
    return [self _bn_localized:[several(_description[key(name)]) componentsJoinedByString:@" "]];
}
- (NSString *)_bn_localized:(id)text {
    NSURL *where = _description[key(kCFUserNotificationLocalizationURLKey)];
    NSString *s = [text description];
    return where && s.length ? [[NSBundle bundleWithURL:where] localizedStringForKey:s value:s table:nil] ?: s : s;
}
- (void)_bn_add:(NSView *)view to:(NSView *)all height:(CGFloat)height {
    CGFloat y = NSMaxY(all.bounds);
    [all setFrameSize:NSMakeSize(all.frame.size.width, y + height + 6)];
    view.frame = NSMakeRect(0, y, all.frame.size.width, height);
    [all addSubview:view];
}
- (NSView *)_bn_fields {
    NSView *all = [[BNUserNotificationFields alloc] initWithFrame:NSMakeRect(0, 0, 300, 0)];
    _fields = [NSMutableArray array];
    _boxes = [NSMutableArray array];
    _popUp = nil;
    id progress = _description[key(kCFUserNotificationProgressIndicatorValueKey)];
    if (progress) { /* a fraction, or a Boolean for no telling how long */
        NSProgressIndicator *bar = [[NSProgressIndicator alloc] initWithFrame:NSMakeRect(0, 0, 300, 16)];
        bar.indeterminate = CFGetTypeID((__bridge CFTypeRef)progress) == CFBooleanGetTypeID();
        bar.minValue = 0;
        bar.maxValue = 1;
        if (bar.isIndeterminate) [bar startAnimation:nil];
        else bar.doubleValue = [progress doubleValue];
        [self _bn_add:bar to:all height:16];
    }
    NSArray *titles = several(_description[key(kCFUserNotificationTextFieldTitlesKey)]), *values = several(_description[key(kCFUserNotificationTextFieldValuesKey)]);
    for (NSUInteger i = 0; i < titles.count; i++) {
        [self _bn_add:[NSTextField labelWithString:[self _bn_localized:titles[i]] ?: @""] to:all height:17];
        Class kind = i < kMostFields && (_flags & (1ul << (kSecureFields + i))) ? [NSSecureTextField class] : [NSTextField class];
        NSTextField *field = [[kind alloc] initWithFrame:NSMakeRect(0, 0, 300, 22)];
        field.stringValue = i < values.count ? [values[i] description] : @"";
        [self _bn_add:field to:all height:22];
        [_fields addObject:field];
    }
    NSArray *choices = several(_description[key(kCFUserNotificationPopUpTitlesKey)]);
    if (choices.count) {
        _popUp = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0, 0, 300, 25) pullsDown:NO];
        for (id title in choices) [_popUp.menu addItemWithTitle:[self _bn_localized:title] ?: @"" action:NULL keyEquivalent:@""];
        id wanted = _description[key(kCFUserNotificationPopUpSelectionKey)];
        NSUInteger at = wanted ? [wanted unsignedIntegerValue] : (_flags >> kPopUp) & 0xff;
        if (at < choices.count) [_popUp selectItemAtIndex:(NSInteger)at];
        [self _bn_add:_popUp to:all height:25];
    }
    NSUInteger i = 0;
    for (id title in several(_description[key(kCFUserNotificationCheckBoxTitlesKey)])) {
        NSString *text = [self _bn_localized:title] ?: @"";
        NSButton *box = _flags & kUseRadioButtons ? [NSButton radioButtonWithTitle:text target:self action:@selector(_bn_picked:)]
                                                  : [NSButton checkboxWithTitle:text target:nil action:nil];
        box.state = i < kMostFields && (_flags & (1ul << (kCheckBoxes + i))) ? NSControlStateValueOn : NSControlStateValueOff;
        [self _bn_add:box to:all height:18];
        [_boxes addObject:box];
        i++;
    }
    return all.subviews.count ? all : nil;
}
- (void)_bn_picked:(NSButton *)sender {
    for (NSButton *b in _boxes) b.state = b == sender ? NSControlStateValueOn : NSControlStateValueOff;
}

/* The three below are for the main thread. */
- (void)_bn_show {
    if (_answered) return;
    [NSApplication sharedApplication];
    [self _bn_hide];
    _alert = [NSAlert new];
    _alert.messageText = [self _bn_text:kCFUserNotificationAlertHeaderKey] ?: @"";
    _alert.informativeText = [self _bn_text:kCFUserNotificationAlertMessageKey] ?: @"";
    NSUInteger level = _flags & 3;
    _alert.alertStyle = level == 0 ? NSAlertStyleCritical : level == kCaution ? NSAlertStyleWarning : NSAlertStyleInformational;
    NSURL *icon = _description[key(kCFUserNotificationIconURLKey)];
    if (icon) _alert.icon = [[NSImage alloc] initWithContentsOfURL:icon];
    NSString *names[] = {[self _bn_text:kCFUserNotificationDefaultButtonTitleKey], [self _bn_text:kCFUserNotificationAlternateButtonTitleKey],
                         [self _bn_text:kCFUserNotificationOtherButtonTitleKey]};
    for (int i = kDefaultResponse; i <= kOtherResponse; i++) {
        if (i != kDefaultResponse && !names[i].length) continue;
        NSButton *b = [_alert addButtonWithTitle:names[i].length ? names[i] : @"OK"];
        b.tag = i;
        b.target = self;
        b.action = @selector(_bn_pressed:);
        b.hidden = i == kDefaultResponse && (_flags & kNoDefaultButton);
    }
    _alert.accessoryView = [self _bn_fields];
    _shown = self;
    NSDate *deadline = _timeout > 0 ? [NSDate dateWithTimeIntervalSinceNow:_timeout] : nil;
    if (deadline) {
        /* A dialog opened over this one is left alone until it closes. */
        __weak BNUserNotification *weak = self;
        _expiry = [NSTimer timerWithTimeInterval:MIN(0.1, _timeout) repeats:YES block:^(NSTimer *t) {
            BNUserNotification *n = weak;
            if (n && deadline.timeIntervalSinceNow <= 0 && (!NSApp.modalWindow || NSApp.modalWindow == n->_alert.window)) [n _bn_finish:kCancelResponse];
        }];
        [[NSRunLoop mainRunLoop] addTimer:_expiry forMode:NSRunLoopCommonModes];
    }
    NSWindow *window = _alert.window;
    window.level = NSModalPanelWindowLevel;
    [window center];
    [window makeKeyAndOrderFront:nil];
}
- (void)_bn_hide {
    [_expiry invalidate];
    _expiry = nil;
    NSWindow *window = _alert.window;
    if (window && NSApp.modalWindow == window) [NSApp stopModal];
    [window orderOut:nil];
    _alert = nil;
    _shown = nil;
}
- (void)_bn_pressed:(NSButton *)sender { [self _bn_finish:(CFOptionFlags)sender.tag]; }

- (void)_bn_finish:(CFOptionFlags)response {
    BNUserNotification *kept = self; /* hiding it may be the last of it */
    NSMutableDictionary *values = [NSMutableDictionary dictionary];
    if (_alert) {
        NSMutableArray *texts = [NSMutableArray array];
        for (NSTextField *f in _fields) [texts addObject:f.stringValue];
        if (texts.count) values[key(kCFUserNotificationTextFieldValuesKey)] = texts;
        for (NSUInteger i = 0; i < MIN(_boxes.count, (NSUInteger)kMostFields); i++)
            if (_boxes[i].state == NSControlStateValueOn) response |= 1ul << (kCheckBoxes + i);
        if (_popUp) response |= (CFOptionFlags)(_popUp.indexOfSelectedItem & 0xff) << kPopUp;
    }
    [kept _bn_answer:response values:values];
    [kept _bn_hide];
}
- (void)_bn_answer:(CFOptionFlags)response values:(NSDictionary *)values {
    [_changed lock];
    NSArray *sources = nil, *loops = nil;
    if (!_answered) {
        _answered = YES;
        _response = response;
        _values = values;
        sources = [_sources copy];
        loops = [_loops copy];
        [_sources removeAllObjects]; /* which hold this */
    }
    [_changed broadcast];
    [_changed unlock];
    for (id s in sources) CFRunLoopSourceSignal((__bridge CFRunLoopSourceRef)s);
    for (id l in loops) CFRunLoopWakeUp((__bridge CFRunLoopRef)l);
}
@end
#define N(ref) ((__bridge BNUserNotification *)(ref))

CFTypeID CFUserNotificationGetTypeID(void) { return USER_NOTIFICATION_TYPE; }

CFUserNotificationRef CFUserNotificationCreate(CFAllocatorRef allocator, CFTimeInterval timeout, CFOptionFlags flags, int32_t *error, CFDictionaryRef description) {
    NSDictionary *d = [(__bridge NSDictionary *)description copy];
    if (error) *error = d[key(kCFUserNotificationAlertHeaderKey)] ? 0 : kParamErr;
    if (!d[key(kCFUserNotificationAlertHeaderKey)]) return NULL; /* the one key it must have */
    BNUserNotification *n = [BNUserNotification new];
    n->_description = d;
    n->_flags = flags;
    n->_timeout = timeout;
    on_main(^{ [n _bn_show]; });
    return (__bridge_retained CFUserNotificationRef)n;
}
/* New contents in the same alert, which has not been answered. */
int32_t CFUserNotificationUpdate(CFUserNotificationRef ref, CFTimeInterval timeout, CFOptionFlags flags, CFDictionaryRef description) {
    BNUserNotification *n = N(ref);
    if (!n) return kParamErr;
    NSDictionary *d = [(__bridge NSDictionary *)description copy];
    [n->_changed lock];
    BOOL late = n->_answered;
    [n->_changed unlock];
    if (late) return kNoAnswer;
    on_main(^{
        if (d) n->_description = d;
        n->_flags = flags;
        n->_timeout = timeout;
        [n _bn_show];
    });
    return 0;
}
int32_t CFUserNotificationCancel(CFUserNotificationRef ref) {
    BNUserNotification *n = N(ref);
    if (!n) return kParamErr;
    [n->_changed lock];
    BOOL late = n->_answered;
    [n->_changed unlock];
    if (late) return kNoAnswer;
    [n _bn_answer:kCancelResponse values:@{}];
    on_main(^{ [n _bn_hide]; });
    return 0;
}

int32_t CFUserNotificationReceiveResponse(CFUserNotificationRef ref, CFTimeInterval timeout, CFOptionFlags *response) {
    BNUserNotification *n = N(ref);
    if (!n) return kParamErr;
    NSDate *deadline = timeout > 0 ? [NSDate dateWithTimeIntervalSinceNow:timeout] : NSDate.distantFuture;
    if ([NSThread isMainThread]) {
        while (!n->_answered && deadline.timeIntervalSinceNow > 0) {
            if (!n->_alert) [n _bn_show];
            NSWindow *window = n->_alert.window;
            NSTimer *late = timeout > 0 ? [NSTimer timerWithTimeInterval:0.05 repeats:YES block:^(NSTimer *t) {
                if (deadline.timeIntervalSinceNow <= 0 && NSApp.modalWindow == window) [NSApp abortModal];
            }] : nil;
            if (late) [[NSRunLoop mainRunLoop] addTimer:late forMode:NSRunLoopCommonModes];
            [NSApp runModalForWindow:window]; /* an update puts up another */
            [late invalidate];
        }
    }
    [n->_changed lock];
    while (!n->_answered && [n->_changed waitUntilDate:deadline]) {}
    BOOL answered = n->_answered;
    if (answered && response) *response = n->_response;
    [n->_changed unlock];
    return answered ? 0 : kNoAnswer;
}
CFDictionaryRef CFUserNotificationGetResponseDictionary(CFUserNotificationRef ref) {
    BNUserNotification *n = N(ref);
    return n ? (__bridge CFDictionaryRef)n->_values : NULL;
}
CFStringRef CFUserNotificationGetResponseValue(CFUserNotificationRef ref, CFStringRef name, CFIndex index) {
    BNUserNotification *n = N(ref);
    NSArray *all = n && name ? several(n->_values[key(name)]) : nil;
    return index >= 0 && (NSUInteger)index < all.count ? (__bridge CFStringRef)all[(NSUInteger)index] : NULL;
}

/* ---- as a run loop source ---- */

@interface BNUserNotificationSource : NSObject
@end
@implementation BNUserNotificationSource {
  @public
    BNUserNotification *_notification;
    CFUserNotificationCallBack _callback;
}
@end
#define S(info) ((__bridge BNUserNotificationSource *)(info))
static void scheduled(void *info, CFRunLoopRef loop, CFRunLoopMode mode) {
    BNUserNotification *n = S(info)->_notification;
    [n->_changed lock];
    [n->_loops addObject:(__bridge id)loop];
    [n->_changed unlock];
}
static void cancelled(void *info, CFRunLoopRef loop, CFRunLoopMode mode) {
    BNUserNotification *n = S(info)->_notification;
    [n->_changed lock];
    NSUInteger at = [n->_loops indexOfObjectIdenticalTo:(__bridge id)loop];
    if (at != NSNotFound) [n->_loops removeObjectAtIndex:at];
    [n->_changed unlock];
}
static void perform(void *info) {
    BNUserNotification *n = S(info)->_notification;
    if (S(info)->_callback) S(info)->_callback((__bridge CFUserNotificationRef)n, n->_response);
}
CFRunLoopSourceRef CFUserNotificationCreateRunLoopSource(CFAllocatorRef allocator, CFUserNotificationRef ref, CFUserNotificationCallBack callback, CFIndex order) {
    BNUserNotification *n = N(ref);
    if (!n) return NULL;
    BNUserNotificationSource *info = [BNUserNotificationSource new];
    info->_notification = n;
    info->_callback = callback;
    CFRunLoopSourceContext context = {.info = (__bridge void *)info, .retain = CFRetain, .release = CFRelease,
                                      .schedule = scheduled, .cancel = cancelled, .perform = perform};
    CFRunLoopSourceRef source = CFRunLoopSourceCreate(allocator, order, &context);
    [n->_changed lock];
    BOOL answered = n->_answered;
    if (!answered) [n->_sources addObject:(__bridge id)source];
    [n->_changed unlock];
    if (answered) CFRunLoopSourceSignal(source);
    return source;
}

/* ---- in one call ---- */

static CFUserNotificationRef make(CFTimeInterval timeout, CFOptionFlags flags, CFURLRef icon, CFURLRef sound, CFURLRef strings, CFStringRef header,
                                  CFStringRef message, CFStringRef button, CFStringRef alternate, CFStringRef other, int32_t *error) {
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    void (^put)(CFStringRef, CFTypeRef) = ^(CFStringRef k, CFTypeRef v) { if (v) d[key(k)] = (__bridge id)v; };
    put(kCFUserNotificationIconURLKey, icon);
    put(kCFUserNotificationSoundURLKey, sound);
    put(kCFUserNotificationLocalizationURLKey, strings);
    put(kCFUserNotificationAlertHeaderKey, header);
    put(kCFUserNotificationAlertMessageKey, message);
    put(kCFUserNotificationDefaultButtonTitleKey, button);
    put(kCFUserNotificationAlternateButtonTitleKey, alternate);
    put(kCFUserNotificationOtherButtonTitleKey, other);
    return CFUserNotificationCreate(NULL, timeout, flags, error, (__bridge CFDictionaryRef)d);
}
/* Does not wait to be answered. */
int32_t CFUserNotificationDisplayNotice(CFTimeInterval timeout, CFOptionFlags flags, CFURLRef icon, CFURLRef sound, CFURLRef strings,
                                       CFStringRef header, CFStringRef message, CFStringRef button) {
    int32_t error = 0;
    CFUserNotificationRef n = make(timeout, flags, icon, sound, strings, header, message, button, NULL, NULL, &error);
    if (n) CFRelease(n);
    return error;
}
int32_t CFUserNotificationDisplayAlert(CFTimeInterval timeout, CFOptionFlags flags, CFURLRef icon, CFURLRef sound, CFURLRef strings,
                                      CFStringRef header, CFStringRef message, CFStringRef button, CFStringRef alternate, CFStringRef other,
                                      CFOptionFlags *response) {
    int32_t error = 0;
    CFUserNotificationRef n = make(timeout, flags, icon, sound, strings, header, message, button, alternate, other, &error);
    if (!n) return error;
    error = CFUserNotificationReceiveResponse(n, 0, response);
    CFRelease(n);
    return error;
}
