/* NSByteCountFormatter, in the en_US way. */
#import "FoundationInternal.h"
#include <math.h>

static NSString *grouped(unsigned long long v) {
    char digits[32], out[48];
    snprintf(digits, sizeof digits, "%llu", v);
    size_t n = strlen(digits), k = 0;
    for (size_t i = 0; i < n; i++) {
        if (i && (n - i) % 3 == 0) out[k++] = ',';
        out[k++] = digits[i];
    }
    out[k] = 0;
    return [NSString stringWithUTF8String:out];
}

@implementation NSByteCountFormatter
@synthesize allowedUnits = _allowedUnits, countStyle = _countStyle, allowsNonnumericFormatting = _allowsNonnumericFormatting,
            includesUnit = _includesUnit, includesCount = _includesCount, includesActualByteCount = _includesActualByteCount,
            adaptive = _adaptive, zeroPadsFractionDigits = _zeroPadsFractionDigits, formattingContext = _formattingContext;
- (instancetype)init {
    if ((self = [super init])) {
        _allowsNonnumericFormatting = YES;
        _includesUnit = YES;
        _includesCount = YES;
        _adaptive = YES;
    }
    return self;
}
+ (NSString *)stringFromByteCount:(long long)count countStyle:(NSByteCountFormatterCountStyle)style {
    NSByteCountFormatter *f = [self new];
    f.countStyle = style;
    return [f stringFromByteCount:count];
}
- (NSString *)stringFromByteCount:(long long)count {
    static NSString *const units[] = {@"bytes", @"KB", @"MB", @"GB", @"TB", @"PB", @"EB", @"ZB", @"YB"};
    double base = (_countStyle == NSByteCountFormatterCountStyleMemory || _countStyle == NSByteCountFormatterCountStyleBinary) ? 1024 : 1000;
    NSByteCountFormatterUnits allowed = _allowedUnits ? _allowedUnits : NSByteCountFormatterUseAll;
    BOOL ok[9];
    for (int i = 0; i < 9; i++) ok[i] = i < 8 ? (allowed & (1u << i)) != 0 : (allowed & NSByteCountFormatterUseYBOrHigher) != 0;
    unsigned long long mag = count < 0 ? (unsigned long long)(-(count + 1)) + 1 : (unsigned long long)count;
    /* the largest allowed unit the count reaches, else the smallest allowed */
    int unit = -1;
    for (int i = 0; i < 9; i++)
        if (ok[i] && (double)mag >= pow(base, i)) unit = i;
    if (unit < 0)
        for (int i = 0; i < 9; i++)
            if (ok[i]) { unit = i; break; }
    if (unit < 0) unit = 0;
    if (count == 0 && _allowsNonnumericFormatting && _includesCount && _includesUnit) {
        int z = ok[1] ? 1 : unit;
        return [NSString stringWithFormat:@"Zero %@", z == 0 ? @"bytes" : units[z]];
    }
    static const int adaptiveDigits[] = {0, 0, 1, 2, 2, 2, 2, 2, 2};
    int digits = _adaptive ? adaptiveDigits[unit] : (unit == 0 ? 0 : 1);
    double value = (double)mag / pow(base, unit);
    double scale = pow(10, digits);
    double rounded = round(value * scale) / scale;
    /* 999.95 KB rounds up into the next unit */
    if (rounded >= base && unit < 8 && ok[unit + 1]) {
        unit++;
        digits = _adaptive ? adaptiveDigits[unit] : 1;
        value = (double)mag / pow(base, unit);
        scale = pow(10, digits);
        rounded = round(value * scale) / scale;
    }
    NSString *number;
    if (unit == 0) {
        number = grouped(mag);
    } else {
        char buf[64];
        snprintf(buf, sizeof buf, "%.*f", digits, rounded);
        if (!_zeroPadsFractionDigits && strchr(buf, '.')) {
            size_t l = strlen(buf);
            while (l && buf[l - 1] == '0') buf[--l] = 0;
            if (l && buf[l - 1] == '.') buf[--l] = 0;
        }
        char *dot = strchr(buf, '.');
        unsigned long long whole = strtoull(buf, NULL, 10);
        number = [grouped(whole) stringByAppendingString:dot ? [NSString stringWithUTF8String:dot] : @""];
    }
    if (count < 0) number = [@"-" stringByAppendingString:number];
    NSString *name = unit == 0 ? (mag == 1 ? @"byte" : @"bytes") : units[unit];
    NSString *s;
    if (_includesCount && _includesUnit) s = [NSString stringWithFormat:@"%@ %@", number, name];
    else if (_includesCount) s = number;
    else s = name;
    if (_includesActualByteCount && unit > 0)
        s = [s stringByAppendingFormat:@" (%@%@ bytes)", count < 0 ? @"-" : @"", grouped(mag)];
    return s;
}
- (NSString *)stringForObjectValue:(id)obj {
    return [obj respondsToSelector:@selector(longLongValue)] ? [self stringFromByteCount:[obj longLongValue]] : nil;
}
- (id)copyWithZone:(NSZone *)zone {
    NSByteCountFormatter *f = [[self class] new];
    f.allowedUnits = _allowedUnits;
    f.countStyle = _countStyle;
    f.allowsNonnumericFormatting = _allowsNonnumericFormatting;
    f.includesUnit = _includesUnit;
    f.includesCount = _includesCount;
    f.includesActualByteCount = _includesActualByteCount;
    f.adaptive = _adaptive;
    f.zeroPadsFractionDigits = _zeroPadsFractionDigits;
    return f;
}
@end
