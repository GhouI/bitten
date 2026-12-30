/* CFUserNotification: what each part of the alert says when a button is
 * pressed, giving up, cancelling, changing it, and a run loop source. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)
#define K(name) ((__bridge NSString *)kCFUserNotification##name##Key)

static void collect(NSView *v, Class kind, NSMutableArray *into) {
    if ([v isMemberOfClass:kind]) [into addObject:v];
    for (NSView *s in v.subviews) collect(s, kind, into);
}
static NSWindow *front(void) {
    for (NSWindow *w in NSApp.windows)
        if (w.isVisible) return w;
    return nil;
}
static NSArray *all(Class kind) {
    NSMutableArray *found = [NSMutableArray array];
    collect(front().contentView, kind, found);
    return found;
}
static NSButton *titled(NSString *title) {
    for (NSButton *b in all([NSButton class]))
        if ([b.title isEqual:title]) return b;
    return nil;
}
static void soon(void (^block)(void)) {
    [[NSRunLoop mainRunLoop] addTimer:[NSTimer timerWithTimeInterval:0.05 repeats:NO block:^(NSTimer *t) { block(); }] forMode:NSRunLoopCommonModes];
}
static int called;
static CFOptionFlags answer;
static void dismissed(CFUserNotificationRef n, CFOptionFlags response) {
    called++;
    answer = response;
    CFRunLoopStop(CFRunLoopGetMain());
}
static CFUserNotificationRef make(double timeout, CFOptionFlags flags, NSDictionary *more) {
    NSMutableDictionary *d = [@{K(AlertHeader) : @"Header"} mutableCopy];
    [d addEntriesFromDictionary:more];
    int32_t error = 1;
    CFUserNotificationRef n = CFUserNotificationCreate(NULL, timeout, flags, &error, (__bridge CFDictionaryRef)d);
    CHECK(n && !error);
    return n;
}

int main(void) {
    @autoreleasepool {
        int32_t error = 0;
        CFOptionFlags r = 99;
        CHECK(!CFUserNotificationCreate(NULL, 0, 0, &error, (__bridge CFDictionaryRef) @{}) && error);

        /* Fields, boxes and a menu, and what is in them when it is answered. */
        CFUserNotificationRef n = make(0, kCFUserNotificationNoteAlertLevel | CFUserNotificationCheckBoxChecked(1) | CFUserNotificationSecureTextField(1) |
                                              CFUserNotificationPopUpSelection(2),
                                       @{K(AlternateButtonTitle) : @"No", K(TextFieldTitles) : @[ @"Name", @"Password" ], K(TextFieldValues) : @[ @"me" ],
                                         K(CheckBoxTitles) : @[ @"A", @"B" ], K(PopUpTitles) : @[ @"x", @"y", @"z" ]});
        CHECK(CFGetTypeID(n) == CFUserNotificationGetTypeID() && front());
        CHECK(CFUserNotificationReceiveResponse(n, 0.1, &r) != 0 && r == 99 && front()); /* nobody answered yet */
        CHECK(!CFUserNotificationGetResponseValue(n, kCFUserNotificationTextFieldValuesKey, 0));
        soon(^{
            CHECK(titled(@"A").state == NSControlStateValueOff && titled(@"B").state == NSControlStateValueOn);
            titled(@"A").state = NSControlStateValueOn;
            [all([NSSecureTextField class])[0] setStringValue:@"secret"];
            [all([NSPopUpButton class])[0] selectItemAtIndex:1];
            [titled(@"No") performClick:nil];
        });
        CHECK(CFUserNotificationReceiveResponse(n, 0, &r) == 0);
        CHECK((r & 3) == kCFUserNotificationAlternateResponse && (r >> 24) == 1);
        CHECK((r & CFUserNotificationCheckBoxChecked(0)) && (r & CFUserNotificationCheckBoxChecked(1)) && !(r & CFUserNotificationCheckBoxChecked(2)));
        CHECK([(__bridge id)CFUserNotificationGetResponseValue(n, kCFUserNotificationTextFieldValuesKey, 0) isEqual:@"me"]);
        CHECK([(__bridge id)CFUserNotificationGetResponseValue(n, kCFUserNotificationTextFieldValuesKey, 1) isEqual:@"secret"]);
        CHECK(!CFUserNotificationGetResponseValue(n, kCFUserNotificationTextFieldValuesKey, 2) && !front());
        CHECK(CFUserNotificationReceiveResponse(n, 0, &r) == 0 && CFUserNotificationCancel(n) != 0); /* asked again; too late */
        CFRelease(n);

        /* It gives up by itself. */
        n = make(0.1, 0, @{});
        CHECK(CFUserNotificationReceiveResponse(n, 0, &r) == 0 && (r & 3) == kCFUserNotificationCancelResponse && !front());
        CFRelease(n);

        /* One radio button at a time; then the contents change. */
        n = make(0, kCFUserNotificationUseRadioButtonsFlag | CFUserNotificationCheckBoxChecked(0), @{K(CheckBoxTitles) : @[ @"A", @"B" ]});
        [titled(@"B") performClick:nil];
        CHECK(titled(@"A").state == NSControlStateValueOff && titled(@"B").state == NSControlStateValueOn);
        CHECK(CFUserNotificationUpdate(n, 0, 0, (__bridge CFDictionaryRef) @{K(AlertHeader) : @"Again", K(DefaultButtonTitle) : @"Fine"}) == 0);
        CHECK(titled(@"Fine") && !titled(@"B"));

        /* Told through the run loop, with nobody waiting. */
        CFRunLoopSourceRef source = CFUserNotificationCreateRunLoopSource(NULL, n, dismissed, 0);
        CFRunLoopAddSource(CFRunLoopGetMain(), source, kCFRunLoopDefaultMode);
        soon(^{ [titled(@"Fine") performClick:nil]; });
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 5, false);
        CHECK(called == 1 && answer == kCFUserNotificationDefaultResponse);
        CFRelease(source);
        CFRelease(n);

        /* Another thread waits; this one cancels. */
        n = make(0, 0, @{});
        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        __block CFOptionFlags seen = 99;
        dispatch_async(dispatch_get_global_queue(0, 0), ^{
            CFUserNotificationReceiveResponse(n, 0, &seen);
            dispatch_semaphore_signal(done);
        });
        CHECK(CFUserNotificationCancel(n) == 0 && !front());
        CHECK(!dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) && seen == kCFUserNotificationCancelResponse);
        CFRelease(n);

        /* The short forms. */
        CHECK(CFUserNotificationDisplayNotice(0.1, 0, NULL, NULL, NULL, CFSTR("Note"), NULL, NULL) == 0 && titled(@"OK"));
        [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.5]];
        CHECK(!front());
        soon(^{ [titled(@"Third") performClick:nil]; });
        CHECK(CFUserNotificationDisplayAlert(0, kCFUserNotificationCautionAlertLevel, NULL, NULL, NULL, CFSTR("Ask"), CFSTR("text"), NULL,
                                             CFSTR("Second"), CFSTR("Third"), &r) == 0 && r == kCFUserNotificationOtherResponse);
    }
    puts("user notification ok");
    return 0;
}
