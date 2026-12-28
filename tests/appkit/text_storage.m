// NSTextStorage's editing rounds, text views over storage a program set
// up, replaced key bindings, and NSAnimation / NSViewAnimation.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

@interface Watcher : NSObject <NSTextStorageDelegate, NSAnimationDelegate> {
@public
    int will, did, ended, stopped, marks;
    NSRange range;
    NSInteger delta;
    NSTextStorageEditActions mask;
}
@end
@implementation Watcher
- (void)textStorage:(NSTextStorage *)s willProcessEditing:(NSTextStorageEditActions)m range:(NSRange)r changeInLength:(NSInteger)d {
    will++;
    [s addAttribute:@"seen" value:@YES range:r]; // joins this round
}
- (void)textStorage:(NSTextStorage *)s didProcessEditing:(NSTextStorageEditActions)m range:(NSRange)r changeInLength:(NSInteger)d {
    did++;
    mask = m;
    range = r;
    delta = d;
}
- (void)animationDidEnd:(NSAnimation *)a { ended++; }
- (void)animationDidStop:(NSAnimation *)a { stopped++; }
- (void)animation:(NSAnimation *)a didReachProgressMark:(NSAnimationProgress)p { marks++; }
@end

// A storage with its own contents, as an editor writes one.
@interface Lines : NSTextStorage {
    NSMutableAttributedString *_own;
}
@end
@implementation Lines
- (instancetype)init {
    self = [super init];
    _own = [NSMutableAttributedString new];
    return self;
}
- (NSString *)string { return _own.string; }
- (NSDictionary *)attributesAtIndex:(NSUInteger)i effectiveRange:(NSRangePointer)r { return [_own attributesAtIndex:i effectiveRange:r]; }
- (void)replaceCharactersInRange:(NSRange)r withString:(NSString *)s {
    [_own replaceCharactersInRange:r withString:s];
    [self edited:NSTextStorageEditedCharacters range:r changeInLength:(NSInteger)s.length - (NSInteger)r.length];
}
- (void)setAttributes:(NSDictionary *)a range:(NSRange)r {
    [_own setAttributes:a range:r];
    [self edited:NSTextStorageEditedAttributes range:r changeInLength:0];
}
@end

@interface Keys : NSView {
@public
    NSMutableArray *log;
}
@end
@implementation Keys
- (void)doCommandBySelector:(SEL)s { [log addObject:NSStringFromSelector(s)]; }
- (void)insertText:(id)t { [log addObject:[@"text " stringByAppendingString:t]]; }
@end
static NSEvent *key(NSString *chars, NSEventModifierFlags m) {
    return [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:m timestamp:0 windowNumber:0 context:nil
                          characters:chars charactersIgnoringModifiers:chars isARepeat:NO keyCode:0];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        Watcher *w = [Watcher new];
        for (Class c in @[ [NSTextStorage class], [Lines class] ]) {
            NSTextStorage *s = [c new];
            w->will = w->did = 0;
            s.delegate = w;
            [s replaceCharactersInRange:NSMakeRange(0, 0) withString:@"one two three"];
            CHECK(w->will == 1 && w->did == 1 && w->delta == 13 && NSEqualRanges(w->range, NSMakeRange(0, 13)));
            CHECK(w->mask == (NSTextStorageEditedCharacters | NSTextStorageEditedAttributes));
            CHECK([s attribute:@"seen" atIndex:4 effectiveRange:NULL]);
            [s beginEditing];
            [s replaceCharactersInRange:NSMakeRange(4, 3) withString:@"2"];
            [s replaceCharactersInRange:NSMakeRange(0, 3) withString:@"1"];
            CHECK(w->did == 1);
            [s endEditing];
            CHECK([s.string isEqualToString:@"1 2 three"] && w->did == 2 && w->delta == -4);
            CHECK(NSEqualRanges(w->range, NSMakeRange(0, 3)) && s.editedMask == 0);
        }
        CHECK([[[NSTextStorage alloc] initWithString:@"abc"].string isEqualToString:@"abc"]);

        // A view over a program's storage, layout manager and container.
        Lines *lines = [Lines new];
        NSLayoutManager *lm = [NSLayoutManager new];
        [lines addLayoutManager:lm];
        NSTextContainer *tc = [[NSTextContainer alloc] initWithContainerSize:NSMakeSize(200, 1e7)];
        [lm addTextContainer:tc];
        NSTextView *tv = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 200, 100) textContainer:tc];
        CHECK(tv.textStorage == lines && tv.layoutManager == lm && lm.firstTextView == tv);
        [tv insertText:@"typed"];
        CHECK([lines.string isEqualToString:@"typed"]);
        tv.selectedRange = NSMakeRange(5, 0);
        [lines replaceCharactersInRange:NSMakeRange(2, 3) withString:@""];
        CHECK(tv.selectedRange.location == 2);
        NSTextStorage *other = [[NSTextStorage alloc] initWithString:@"x"];
        [lm replaceTextStorage:other];
        CHECK(tv.textStorage == other && [tv.string isEqualToString:@"x"] && tv.selectedRange.location == 1);
        [tv insertText:@"y"];
        CHECK([other.string isEqualToString:@"xy"] && [lines.string isEqualToString:@"ty"] && !lines.layoutManagers.count);
        NSTextView *plain = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)];
        CHECK([plain.textStorage isKindOfClass:[NSTextStorage class]]);

        // Key bindings: the standard ones, then a program's.
        Keys *k = [[Keys alloc] initWithFrame:NSZeroRect];
        k->log = [NSMutableArray array];
        [k interpretKeyEvents:@[ key(@"\r", 0), key(@"a", 0) ]];
        CHECK([k->log isEqual:@[ @"insertNewline:", @"text a" ]]);
        [k->log removeAllObjects];
        NSKeyBindingManager *mgr = [NSKeyBindingManager sharedKeyBindingManager];
        mgr.dictionary = @{@"$\r" : @"shifted:", @"^X" : @"upper:", @"~?" : @[ @"one:", @"two:" ], @"^k" : @{@"d" : @"sequence:"}};
        [k interpretKeyEvents:@[
            key(@"\r", NSEventModifierFlagShift), key(@"X", NSEventModifierFlagShift | NSEventModifierFlagControl),
            key(@"?", NSEventModifierFlagShift | NSEventModifierFlagOption), key(@"k", NSEventModifierFlagControl), key(@"d", 0),
            key(@"d", 0)
        ]];
        NSArray *want = @[ @"shifted:", @"upper:", @"one:", @"two:", @"sequence:", @"text d" ];
        CHECK([k->log isEqual:want]);
        mgr.dictionary = nil;

        // Animations.
        NSAnimation *a = [[NSAnimation alloc] initWithDuration:0.1 animationCurve:NSAnimationEaseInOut];
        a.delegate = w;
        [a addProgressMark:0.5];
        [a startAnimation]; // blocks until it ends
        CHECK(w->ended == 1 && w->marks == 1 && !a.isAnimating && a.currentProgress == 1);
        a.currentProgress = 0.5;
        CHECK(fabsf(a.currentValue - 0.5f) < 0.001f);
        a.currentProgress = 0.25;
        CHECK(a.currentValue > 0.1f && a.currentValue < 0.2f);
        NSView *out = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)], *in = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)];
        in.hidden = YES;
        NSViewAnimation *v = [[NSViewAnimation alloc] initWithViewAnimations:@[
            @{NSViewAnimationTargetKey : out, NSViewAnimationEffectKey : NSViewAnimationFadeOutEffect},
            @{NSViewAnimationTargetKey : in, NSViewAnimationEffectKey : NSViewAnimationFadeInEffect,
              NSViewAnimationEndFrameKey : [NSValue valueWithRect:NSMakeRect(100, 0, 20, 10)]},
        ]];
        v.animationCurve = NSAnimationLinear;
        v.currentProgress = 0.5;
        CHECK(in.frame.origin.x == 50 && in.frame.size.width == 15 && !in.isHidden && fabs(out.alphaValue - 0.5) < 0.001);
        v.currentProgress = 0;
        v.animationBlockingMode = NSAnimationNonblocking;
        v.duration = 0.1;
        v.delegate = w;
        [v startAnimation];
        CHECK(v.isAnimating);
        NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:5];
        while (v.isAnimating && limit.timeIntervalSinceNow > 0)
            [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        CHECK(w->ended == 2 && in.frame.origin.x == 100 && in.alphaValue == 1 && out.isHidden && out.alphaValue == 1);
        [v startAnimation];
        [v stopAnimation];
        CHECK(w->stopped == 1 && !v.isAnimating);
    }
    puts("ok");
    return 0;
}
