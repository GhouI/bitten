/* NSResponder: the chain that events, actions and errors travel up. */
#import <AppKit/AppKit.h>
#import <objc/message.h>
#import <objc/runtime.h>

/* An activity shown by a responder. Its state is asked for when it is to go to
 * another device, which it never is here. */
NSString *const NSUserActivityDocumentURLKey = @"NSUserActivityDocumentURL";
@implementation NSResponder (NSUserActivity)
- (NSUserActivity *)userActivity { return objc_getAssociatedObject(self, @selector(userActivity)); }
- (void)setUserActivity:(NSUserActivity *)activity {
    objc_setAssociatedObject(self, @selector(userActivity), activity, OBJC_ASSOCIATION_RETAIN);
}
- (void)updateUserActivityState:(NSUserActivity *)activity {}
@end

@implementation NSResponder
static char responder_menu_key;
- (NSMenu *)menu { return objc_getAssociatedObject(self, &responder_menu_key); }
- (void)setMenu:(NSMenu *)menu {
    objc_setAssociatedObject(self, &responder_menu_key, menu, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (void)encodeWithCoder:(NSCoder *)coder {
    if (!coder.allowsKeyedCoding) return;
    NSMenu *m = self.menu;
    if (m) [coder encodeObject:m forKey:@"NSMenu"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [super init]) && coder.allowsKeyedCoding) {
        id m = [coder containsValueForKey:@"NSMenu"] ? [coder decodeObjectForKey:@"NSMenu"] : nil;
        if ([m isKindOfClass:[NSMenu class]]) self.menu = m;
    }
    return self;
}
- (BOOL)acceptsFirstResponder { return NO; }
- (BOOL)becomeFirstResponder { return YES; }
- (BOOL)resignFirstResponder { return YES; }
/* Unhandled events travel up the responder chain. */
- (void)mouseDown:(NSEvent *)event { [self.nextResponder mouseDown:event]; }
- (void)mouseUp:(NSEvent *)event { [self.nextResponder mouseUp:event]; }
- (void)mouseDragged:(NSEvent *)event { [self.nextResponder mouseDragged:event]; }
- (void)mouseMoved:(NSEvent *)event { [self.nextResponder mouseMoved:event]; }
- (void)rightMouseDown:(NSEvent *)event { [self.nextResponder rightMouseDown:event]; }
- (void)scrollWheel:(NSEvent *)event { [self.nextResponder scrollWheel:event]; }
- (void)keyDown:(NSEvent *)event { [self.nextResponder keyDown:event]; }
- (void)keyUp:(NSEvent *)event { [self.nextResponder keyUp:event]; }
- (void)flagsChanged:(NSEvent *)event { [self.nextResponder flagsChanged:event]; }
/* Gestures and tablets travel up the responder chain like other events. */
#define UP(sel) -(void)sel:(NSEvent *)event { [self.nextResponder sel:event]; }
UP(magnifyWithEvent) UP(smartMagnifyWithEvent) UP(rotateWithEvent) UP(swipeWithEvent) UP(beginGestureWithEvent)
UP(endGestureWithEvent) UP(tabletPoint) UP(tabletProximity) UP(touchesBeganWithEvent) UP(touchesMovedWithEvent)
UP(touchesEndedWithEvent) UP(touchesCancelledWithEvent) UP(pressureChangeWithEvent)
- (BOOL)tryToPerform:(SEL)action with:(id)object {
    for (NSResponder *r = self; r; r = r.nextResponder) {
        if (![r respondsToSelector:action]) continue;
        ((void (*)(id, SEL, id))objc_msgSend)(r, action, object);
        return YES;
    }
    return NO;
}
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
- (void)mouseEntered:(NSEvent *)event { [self.nextResponder mouseEntered:event]; }
- (void)mouseExited:(NSEvent *)event { [self.nextResponder mouseExited:event]; }
- (void)otherMouseDown:(NSEvent *)event { [self.nextResponder otherMouseDown:event]; }
- (void)otherMouseUp:(NSEvent *)event { [self.nextResponder otherMouseUp:event]; }
- (void)otherMouseDragged:(NSEvent *)event { [self.nextResponder otherMouseDragged:event]; }
- (void)cursorUpdate:(NSEvent *)event { [self.nextResponder cursorUpdate:event]; }
- (void)quickLookWithEvent:(NSEvent *)event { [self.nextResponder quickLookWithEvent:event]; }
- (NSUndoManager *)undoManager { return self.nextResponder.undoManager; }
- (id)validRequestorForSendType:(NSPasteboardType)sendType returnType:(NSPasteboardType)returnType {
    return [self.nextResponder validRequestorForSendType:sendType returnType:returnType];
}
@end
