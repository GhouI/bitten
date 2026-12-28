/* NSAccessibilityElement and the stand-in for another process's elements.
 * No assistive technology reads trees here. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <unistd.h>
#include <stdlib.h>
#include <string.h>

/* An element without a view: the same properties as a responder's, a frame
 * given in the parent's space or the screen's, and children. */
@interface NSAccessibilityElement : NSObject
@property NSRect accessibilityFrameInParentSpace;
- (void)setAccessibilityFrame:(NSRect)frame;
@end
@implementation NSAccessibilityElement {
    NSRect _frame;
    BOOL _hasFrame;
}
/* The property methods are the responder's: they keep their values as
 * associated objects, so they work on any object. */
+ (void)initialize {
    if (self != [NSAccessibilityElement class]) return;
    unsigned count = 0;
    Method *methods = class_copyMethodList([NSResponder class], &count);
    for (unsigned i = 0; i < count; i++) {
        const char *name = sel_getName(method_getName(methods[i]));
        if (strncmp(name, "accessibility", 13) && strncmp(name, "setAccessibility", 16) &&
            strncmp(name, "isAccessibility", 15)) continue;
        class_addMethod(self, method_getName(methods[i]), method_getImplementation(methods[i]),
                        method_getTypeEncoding(methods[i]));
    }
    free(methods);
}
+ (id)accessibilityElementWithRole:(NSAccessibilityRole)role frame:(NSRect)frame label:(NSString *)label
                            parent:(id)parent {
    NSAccessibilityElement *e = [self new];
    [(NSResponder *)e setAccessibilityRole:role];
    [(NSResponder *)e setAccessibilityLabel:label];
    [(NSResponder *)e setAccessibilityParent:parent];
    [e setAccessibilityFrame:frame];
    return e;
}
- (NSRect)accessibilityFrame {
    if (_hasFrame) return _frame;
    NSRect r = _accessibilityFrameInParentSpace;
    id parent = [(NSResponder *)self accessibilityParent];
    if (![parent respondsToSelector:@selector(accessibilityFrame)]) return r;
    NSRect p = [(NSResponder *)parent accessibilityFrame];
    return NSOffsetRect(r, p.origin.x, p.origin.y);
}
- (void)setAccessibilityFrame:(NSRect)frame {
    _frame = frame;
    _hasFrame = YES;
}
- (void)accessibilityAddChildElement:(NSAccessibilityElement *)child {
    NSResponder *me = (NSResponder *)self;
    [(NSResponder *)child setAccessibilityParent:self];
    [me setAccessibilityChildren:[[me accessibilityChildren] ?: @[] arrayByAddingObject:child]];
}
- (BOOL)isAccessibilityElement { return YES; }
@end

@interface NSAccessibilityRemoteUIElement : NSObject
@property (strong) id windowUIElement, topLevelUIElement;
@end
@implementation NSAccessibilityRemoteUIElement {
    NSData *_token;
}
+ (NSData *)remoteTokenForLocalUIElement:(id)element {
    uintptr_t words[2] = {(uintptr_t)getpid(), (uintptr_t)element};
    return [NSData dataWithBytes:words length:sizeof words];
}
static BOOL remote_app;
+ (void)setRemoteUIApp:(BOOL)remote { remote_app = remote; }
+ (BOOL)isRemoteUIApp { return remote_app; }
+ (void)registerRemoteUIProcessIdentifier:(int)pid {}
+ (void)unregisterRemoteUIProcessIdentifier:(int)pid {}
- (instancetype)initWithRemoteToken:(NSData *)token {
    if ((self = [super init])) _token = [token copy];
    return self;
}
- (int)pid {
    uintptr_t pid = 0;
    if (_token.length >= sizeof pid) memcpy(&pid, _token.bytes, sizeof pid);
    return (int)pid;
}
@end

/* The Accessibility framework's C settings: the user has none turned on. */
NSString *const AXPrefersNonBlinkingTextInsertionIndicatorDidChangeNotification =
    @"AXPrefersNonBlinkingTextInsertionIndicatorDidChangeNotification";
NSString *const AXAnimatedImagesEnabledDidChangeNotification = @"AXAnimatedImagesEnabledDidChangeNotification";
BOOL AXPrefersNonBlinkingTextInsertionIndicator(void) { return NO; }
BOOL AXAnimatedImagesEnabled(void) { return YES; }
