/* Shared by NSDateFormatter.m and NSDateComponentsFormatter.m. */
#import "FoundationInternal.h"

/* broken-down local time for a date in a zone (NSDateFormatter.m) */
typedef struct {
    int year, month, day, hour, minute, second, weekday, yday; /* month 1-12, weekday 0 = Sunday */
    double frac;
    NSInteger offset;
} BNDateFields;
BNDateFields BNDateFieldsFor(NSDate *date, NSTimeZone *tz);

/* A number with zeros in front, up to a width. */
static inline NSString *BNPadNumber(long v, int width) {
    char buf[32];
    if (v < 0) snprintf(buf, sizeof buf, "-%0*ld", width, -v);
    else snprintf(buf, sizeof buf, "%0*ld", width, v);
    return [NSString stringWithUTF8String:buf];
}
