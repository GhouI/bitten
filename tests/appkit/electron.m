// What Electron's windows ask of AppKit: a spelling checker, menu item
// additions, an animation that reports its progress, sharing, colour lists,
// accessibility elements, a scrubber, and fonts nobody retains.
#import <AppKit/AppKit.h>
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

@interface NSObject (Electron)
+ (id)sharedSpellChecker;
+ (NSInteger)uniqueSpellDocumentTag;
- (NSRange)checkSpellingOfString:(NSString *)s startingAt:(NSInteger)at;
- (void)ignoreWord:(NSString *)w inSpellDocumentWithTag:(NSInteger)tag;
- (NSArray *)ignoredWordsInSpellDocumentWithTag:(NSInteger)tag;
- (void)closeSpellDocumentWithTag:(NSInteger)tag;
- (void)learnWord:(NSString *)w;
- (BOOL)hasLearnedWord:(NSString *)w;
- (void)unlearnWord:(NSString *)w;
- (instancetype)initWithDuration:(NSTimeInterval)d animationCurve:(NSInteger)c;
- (void)startAnimation;
- (BOOL)isAnimating;
- (float)currentValue;
- (void)setAnimationBlockingMode:(NSInteger)m;
- (void)addProgressMark:(float)m;
- (instancetype)initWithName:(NSString *)n;
- (void)setColor:(NSColor *)c forKey:(NSString *)k;
- (NSColor *)colorWithKey:(NSString *)k;
- (NSArray *)allKeys;
- (void)removeColorWithKey:(NSString *)k;
+ (NSArray *)sharingServicesForItems:(NSArray *)i;
+ (id)accessibilityElementWithRole:(NSString *)r frame:(NSRect)f label:(NSString *)l parent:(id)p;
@end
@interface NSMenuItem (Electron)
@property BOOL allowsKeyEquivalentWhenHidden;
@end
@interface NSScreen (Electron)
@property (readonly) NSTimeInterval minimumRefreshInterval, maximumRefreshInterval;
@end
@protocol Accessible
- (NSString *)accessibilityLabel;
- (NSString *)accessibilityRole;
- (NSRect)accessibilityFrame;
@end

@interface Listener : NSObject {
  @public
    int marks, ended, fired;
}
@end
@implementation Listener
- (void)animation:(id)a didReachProgressMark:(float)m { marks++; }
- (void)animationDidEnd:(id)a { ended++; }
- (void)fire:(id)sender { fired++; }
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        Listener *l = [Listener new];

        id checker = [NSClassFromString(@"NSSpellChecker") sharedSpellChecker];
        CHECK(checker && checker == [NSClassFromString(@"NSSpellChecker") sharedSpellChecker]);
        CHECK([checker checkSpellingOfString:@"zzyzx qwrt" startingAt:0].length == 0); /* no dictionary finds no mistakes */
        NSInteger tag = [NSClassFromString(@"NSSpellChecker") uniqueSpellDocumentTag];
        CHECK(tag != [NSClassFromString(@"NSSpellChecker") uniqueSpellDocumentTag]);
        [checker ignoreWord:@"qwrt" inSpellDocumentWithTag:tag];
        CHECK([[checker ignoredWordsInSpellDocumentWithTag:tag] isEqual:@[ @"qwrt" ]]);
        [checker closeSpellDocumentWithTag:tag];
        CHECK([checker ignoredWordsInSpellDocumentWithTag:tag].count == 0);
        [checker learnWord:@"bitten"];
        CHECK([checker hasLearnedWord:@"bitten"]);
        [checker unlearnWord:@"bitten"];
        CHECK(![checker hasLearnedWord:@"bitten"]);

        /* a hidden item keeps its shortcut only when it says so */
        NSMenu *menu = [[NSMenu alloc] initWithTitle:@"m"];
        menu.autoenablesItems = NO;
        NSMenuItem *item = [menu addItemWithTitle:@"Hidden" action:@selector(fire:) keyEquivalent:@"k"];
        item.target = l;
        item.hidden = YES;
        NSEvent *key = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:NSEventModifierFlagCommand
                                       timestamp:0 windowNumber:0 context:nil characters:@"k" charactersIgnoringModifiers:@"k"
                                       isARepeat:NO keyCode:40];
        CHECK(![menu performKeyEquivalent:key] && l->fired == 0);
        item.allowsKeyEquivalentWhenHidden = YES;
        CHECK([menu performKeyEquivalent:key] && l->fired == 1);

        id animation = [[NSClassFromString(@"NSAnimation") alloc] initWithDuration:0.1 animationCurve:3];
        [animation setDelegate:(id)l];
        [animation addProgressMark:0.5f];
        [animation startAnimation]; /* blocking: returns at the end */
        CHECK(l->marks == 1 && l->ended == 1 && ![animation isAnimating] && [animation currentValue] == 1);
        [animation setAnimationBlockingMode:1];
        [animation startAnimation];
        CHECK([animation isAnimating] && l->ended == 1);
        for (int i = 0; i < 200 && l->ended < 2; i++)
            [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
        CHECK(l->ended == 2 && l->marks == 2);

        id list = [[NSClassFromString(@"NSColorList") alloc] initWithName:@"mine"];
        [list setColor:[NSColor redColor] forKey:@"r"];
        [list setColor:[NSColor blueColor] forKey:@"b"];
        CHECK([[list allKeys] isEqual:(@[ @"r", @"b" ])] && [list colorWithKey:@"b"] && ![list colorWithKey:@"x"]);
        [list removeColorWithKey:@"r"];
        CHECK([[list allKeys] isEqual:@[ @"b" ]]);

        CHECK([NSClassFromString(@"NSSharingService") sharingServicesForItems:@[ @"text" ]].count == 0);
        id<Accessible> element = [NSClassFromString(@"NSAccessibilityElement") accessibilityElementWithRole:@"AXButton"
            frame:NSMakeRect(1, 2, 3, 4) label:@"Press" parent:nil];
        CHECK([[element accessibilityLabel] isEqual:@"Press"] && [[element accessibilityRole] isEqual:@"AXButton"]);
        CHECK(NSEqualRects([element accessibilityFrame], NSMakeRect(1, 2, 3, 4)));
        CHECK(dlopen("/System/Library/Frameworks/QuartzCore.framework/QuartzCore", 2));
        CHECK(NSClassFromString(@"NSScrubber"));
        CHECK(NSClassFromString(@"CALayerHost"));
        CHECK(NSClassFromString(@"CAContext"));
        NSScreen *screen = [NSScreen mainScreen];
        CHECK(!screen || (screen.minimumRefreshInterval > 0 && screen.maximumRefreshInterval >= screen.minimumRefreshInterval));

        /* Chromium keeps the menu font's pointer without retaining it */
        __unsafe_unretained NSFont *kept;
        @autoreleasepool { kept = [NSFont menuFontOfSize:0]; }
        @autoreleasepool { CHECK(kept == [NSFont menuFontOfSize:0]); }
        CHECK(kept.pointSize > 0);
        printf("ok\n");
    }
    return 0;
}
