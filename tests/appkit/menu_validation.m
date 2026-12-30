#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

@interface Receiver : NSObject <NSMenuDelegate>
@property BOOL available;
@property int validations, choices;
@end
@implementation Receiver
- (void)menuWillOpen:(NSMenu *)menu { menu.itemArray.firstObject.target = self; }
- (BOOL)validateUserInterfaceItem:(id)item { self.validations++; return self.available; }
- (void)choose:(id)sender { self.choices++; }
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        Receiver *target = [Receiver new];
        NSMenu *menu = [NSMenu new];
        menu.delegate = target;
        NSMenuItem *item = [menu addItemWithTitle:@"Choose" action:@selector(choose:) keyEquivalent:@"j"];
        [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(80, 100) inView:nil];
        CHECK(!item.isEnabled && target.validations == 1);
        [menu cancelTracking];
        target.available = YES;
        NSEvent *key = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:NSEventModifierFlagCommand
                                       timestamp:0 windowNumber:0 context:nil characters:@"j" charactersIgnoringModifiers:@"j"
                                        isARepeat:NO keyCode:38];
        CHECK([menu performKeyEquivalent:key] && target.choices == 1);
        menu.autoenablesItems = NO;
        item.enabled = NO;
        [menu update];
        CHECK(!item.isEnabled && ![menu performKeyEquivalent:key] && target.validations == 2);
        puts("menu validation: ok");
    }
    return 0;
}
