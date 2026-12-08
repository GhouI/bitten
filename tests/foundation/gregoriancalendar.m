/* The VLC Cocoa module imports the deprecated Gregorian identifier. */
#import <Foundation/Foundation.h>

@interface NSCalendar : NSObject
- (instancetype)initWithCalendarIdentifier:(NSString *)ident;
@property (readonly) NSString *calendarIdentifier;
@end

int main(void) {
    @autoreleasepool {
        if (![NSGregorianCalendar isEqualToString:@"gregorian"] ||
            ![NSCalendarIdentifierGregorian isEqualToString:NSGregorianCalendar]) return 1;
        NSCalendar *cal = [[NSCalendar alloc] initWithCalendarIdentifier:NSGregorianCalendar];
        if (![cal.calendarIdentifier isEqualToString:NSCalendarIdentifierGregorian]) return 2;
    }
    return 0;
}
