// NSTextTab and the tab stops of a paragraph style.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

int main(void) {
    @autoreleasepool {
        NSTextTab *right = [[NSTextTab alloc] initWithType:NSRightTabStopType location:90];
        CHECK(right.alignment == NSTextAlignmentRight && right.location == 90 && right.options.count == 0);
        CHECK(right.tabStopType == NSRightTabStopType);
        NSTextTab *decimal = [[NSTextTab alloc] initWithType:NSDecimalTabStopType location:90];
        NSCharacterSet *ends = decimal.options[NSTabColumnTerminatorsAttributeName];
        CHECK(decimal.alignment == NSTextAlignmentRight && decimal.tabStopType == NSDecimalTabStopType);
        CHECK([ends characterIsMember:'.'] && ![ends characterIsMember:'5'] && ![decimal isEqual:right]);
        NSTextTab *natural = [[NSTextTab alloc] initWithTextAlignment:NSTextAlignmentNatural location:20 options:@{}];
        CHECK(natural.tabStopType == NSLeftTabStopType && [natural isEqual:[natural copy]]);
        CHECK([right isEqual:[[NSTextTab alloc] initWithTextAlignment:NSTextAlignmentRight location:90 options:@{}]]);

        NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
        [style addTabStop:right];
        [style addTabStop:natural];
        CHECK([style.tabStops isEqual:(@[ natural, right ])]);
        NSParagraphStyle *copy = [style copy];
        [style removeTabStop:[[NSTextTab alloc] initWithType:NSRightTabStopType location:90]];
        CHECK([style.tabStops isEqual:@[ natural ]] && copy.tabStops.count == 2 && ![copy isEqual:style]);

        NSTextTab *custom = [[NSTextTab alloc] initWithTextAlignment:NSTextAlignmentRight location:7.5
            options:@{NSTabColumnTerminatorsAttributeName : [NSCharacterSet characterSetWithCharactersInString:@",;\u20ac"]}];
        for (NSTextTab *tab in @[ right, natural, custom ]) {
            NSData *data = [NSKeyedArchiver archivedDataWithRootObject:tab requiringSecureCoding:YES error:NULL];
            NSTextTab *read = [NSKeyedUnarchiver unarchivedObjectOfClass:NSTextTab.class fromData:data error:NULL];
            CHECK(read.alignment == tab.alignment && read.location == tab.location && read.tabStopType == tab.tabStopType);
            NSCharacterSet *kept = read.options[NSTabColumnTerminatorsAttributeName];
            CHECK(tab == custom ? [kept characterIsMember:0x20ac] && [kept characterIsMember:';'] && ![kept characterIsMember:'.']
                                : [read isEqual:tab]);
        }
    }
    puts("texttab ok");
    return 0;
}
