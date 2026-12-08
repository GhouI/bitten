/* VLC's Cocoa plug-in subclasses NSPopUpButtonCell. */
#import <AppKit/AppKit.h>

@interface NSPopUpButton (TestMethods)
@property (readonly) BOOL pullsDown;
@property (readonly) NSInteger numberOfItems, indexOfSelectedItem;
- (void)selectItemAtIndex:(NSInteger)i;
@end

@interface VLCStylePopUpCell : NSPopUpButtonCell
@end
@implementation VLCStylePopUpCell
@end

int main(void) {
    @autoreleasepool {
        VLCStylePopUpCell *cell = [[VLCStylePopUpCell alloc] initTextCell:@"Menu" pullsDown:YES];
        if (!cell.pullsDown || ![cell isKindOfClass:[NSButtonCell class]] || cell.indexOfSelectedItem != -1)
            return 1;
        [cell addItemsWithTitles:@[ @"Audio", @"Video" ]];
        [cell selectItemWithTitle:@"Video"];
        if (cell.indexOfSelectedItem != 1 || ![cell.titleOfSelectedItem isEqualToString:@"Video"])
            return 2;
        NSPopUpButton *button = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0, 0, 120, 20)];
        if (![button.cell isKindOfClass:[NSPopUpButtonCell class]]) return 3;
        button.cell = cell;
        if (button.pullsDown != YES || button.menu != cell.menu) return 4;
        [button selectItemAtIndex:0];
        if (![cell.titleOfSelectedItem isEqualToString:@"Audio"]) return 5;
        [cell removeAllItems];
        if (button.numberOfItems || button.indexOfSelectedItem != -1) return 6;
    }
    return 0;
}
