/* Dates in English text, for NSDataDetector and +dateWithNaturalLanguageString:
 * "tomorrow at 5pm", "next Friday", "March 3, 2024 14:30", "2024-03-03". A date
 * without a time is at noon, a time without a date is today, and a day and
 * month without a year are those nearest ahead. */
#import "FoundationInternal.h"

#define MONTH "(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sep(?:t(?:ember)?)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)\\.?"
#define WEEKDAY "(sun|mon|tues?|wed(?:nes)?|thu(?:rs)?|fri|sat(?:ur)?)(?:day)?"
#define TIME "(?:(noon|midnight)|(\\d{1,2})(?::(\\d{2})(?::(\\d{2}))?)?\\s*([ap])\\.?m\\b\\.?|([01]?\\d|2[0-3]):([0-5]\\d)(?::([0-5]\\d))?)"
enum { /* the groups, in the order they open */
    WORD = 1, WHICH, DAY_NAME, ISO_YEAR, ISO_MONTH, ISO_DAY, US_MONTH, US_DAY, US_YEAR, MONTH_NAME, MONTH_DAY, MONTH_YEAR, DAY_FIRST, MONTH_SECOND,
    DAY_FIRST_YEAR, AT_WORD, AT_HOUR, AT_MINUTE, AT_SECOND, AT_HALF, AT_HOUR24, AT_MINUTE24, AT_SECOND24, ALONE
};

static NSInteger month_number(NSString *name) {
    static const char *const months = "janfebmaraprmayjunjulaugsepoctnovdec";
    const char *at = strstr(months, [name substringToIndex:3].lowercaseString.UTF8String);
    return at ? (at - months) / 3 + 1 : 0;
}
static NSInteger weekday_number(NSString *name) {
    static const char *const days = "sunmontuewedthufrisat";
    const char *at = strstr(days, [name substringToIndex:3].lowercaseString.UTF8String);
    return at ? (at - days) / 3 + 1 : 0;
}

NSDate *BNFindDate(NSString *text, NSRange range, NSRange *found) {
    static NSRegularExpression *pattern;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *time = @TIME;
        NSString *day = @"(today|tonight|tomorrow|yesterday)|(?:(next|last|this)\\s+)?" WEEKDAY "|(\\d{4})-(\\d{2})-(\\d{2})|"
                         "(\\d{1,2})/(\\d{1,2})/(\\d{4}|\\d{2})|" MONTH "\\s+(\\d{1,2})(?:st|nd|rd|th)?(?:,?\\s+(\\d{4}))?|"
                         "(\\d{1,2})(?:st|nd|rd|th)?\\s+(?:of\\s+)?" MONTH "(?:,?\\s+(\\d{4}))?";
        NSString *all = [NSString stringWithFormat:@"\\b(?:(?:%@)(?:(?:,?\\s+(?:at\\s+)?|T)%@|\\b)|(?=(\\d|noon|midnight))%@)(?!\\w)", day, time, time];
        pattern = [[NSRegularExpression alloc] initWithPattern:all options:NSRegularExpressionCaseInsensitive error:NULL];
    });
    NSCalendar *calendar = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
    for (NSTextCheckingResult *m in [pattern matchesInString:text options:0 range:range]) {
        NSString *(^group)(int) = ^NSString *(int i) {
            NSRange r = [m rangeAtIndex:(NSUInteger)i];
            return r.location == NSNotFound ? nil : [text substringWithRange:r];
        };
        NSDate *now = [NSDate date];
        NSDateComponents *c = [calendar components:NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay | NSCalendarUnitWeekday fromDate:now];
        NSInteger today = c.weekday, move = 0;
        c.weekday = NSDateComponentUndefined;
        BOOL evening = NO, ahead = NO;
        NSString *s;
        if ((s = group(WORD).lowercaseString)) {
            move = [s isEqualToString:@"tomorrow"] ? 1 : [s isEqualToString:@"yesterday"] ? -1 : 0;
            evening = [s isEqualToString:@"tonight"];
        } else if ((s = group(DAY_NAME))) {
            NSString *which = group(WHICH).lowercaseString;
            move = (weekday_number(s) - today + 7) % 7;
            if ([which isEqualToString:@"last"]) move -= 7;
            else if (!move && ![which isEqualToString:@"this"]) move = 7;
        } else if ((s = group(ISO_YEAR))) {
            c.year = s.integerValue;
            c.month = group(ISO_MONTH).integerValue;
            c.day = group(ISO_DAY).integerValue;
        } else if ((s = group(US_YEAR))) {
            c.year = s.integerValue + (s.length == 2 ? (s.integerValue < 50 ? 2000 : 1900) : 0);
            c.month = group(US_MONTH).integerValue;
            c.day = group(US_DAY).integerValue;
        } else if (group(MONTH_NAME) || group(DAY_FIRST)) {
            BOOL first = group(MONTH_NAME) != nil;
            NSString *year = group(first ? MONTH_YEAR : DAY_FIRST_YEAR);
            c.month = month_number(group(first ? MONTH_NAME : MONTH_SECOND));
            c.day = group(first ? MONTH_DAY : DAY_FIRST).integerValue;
            if (year) c.year = year.integerValue;
            else ahead = YES;
        }
        int from = group(ALONE) ? ALONE + 1 : AT_WORD; /* the time's groups are there twice */
        #define AT(which) group(from + (which) - AT_WORD)
        NSInteger hour = evening ? 20 : 12;
        c.minute = c.second = 0;
        if ((s = AT(AT_WORD))) {
            hour = [s.lowercaseString isEqualToString:@"noon"] ? 12 : 0;
        } else if ((s = AT(AT_HOUR))) {
            hour = s.integerValue;
            if (hour < 1 || hour > 12) continue;
            hour = hour % 12 + ([AT(AT_HALF).lowercaseString isEqualToString:@"p"] ? 12 : 0);
            c.minute = AT(AT_MINUTE).integerValue;
            c.second = AT(AT_SECOND).integerValue;
        } else if ((s = AT(AT_HOUR24))) {
            hour = s.integerValue;
            c.minute = AT(AT_MINUTE24).integerValue;
            c.second = AT(AT_SECOND24).integerValue;
        }
        c.hour = hour;
        NSDate *date = nil;
        for (int year = 0; year < 9; year++, c.year++) { /* (29 February may be years ahead) */
            if (![c isValidDateInCalendar:calendar]) { if (ahead) continue; else break; }
            date = [calendar dateFromComponents:c];
            if (!ahead || [date compare:[calendar startOfDayForDate:now]] != NSOrderedAscending) break;
        }
        if (!date) continue;
        if (move) {
            NSDateComponents *days = [NSDateComponents new];
            days.day = move;
            date = [calendar dateByAddingComponents:days toDate:date options:0];
        }
        if (found) *found = m.range;
        return date;
    }
    return nil;
}
