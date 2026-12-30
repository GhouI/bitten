/* NSTextCheckingResult: what a regular expression or a data detector found. */
#import "NSRegularExpressionInternal.h"

@implementation NSTextCheckingResult {
  @public
    NSTextCheckingType _type;
    NSRange *_ranges;
    NSUInteger _count;
    NSRegularExpression *_regex;
    NSURL *_url;
    NSString *_phone;
    NSDate *_date;
}
+ (NSTextCheckingResult *)regularExpressionCheckingResultWithRanges:(NSRangePointer)ranges
                                                              count:(NSUInteger)count
                                                  regularExpression:(NSRegularExpression *)regex {
    NSTextCheckingResult *r = [self new];
    r->_type = NSTextCheckingTypeRegularExpression;
    r->_count = count;
    r->_ranges = malloc((count ? count : 1) * sizeof(NSRange));
    if (count) memcpy(r->_ranges, ranges, count * sizeof(NSRange));
    r->_regex = regex;
    return r;
}
+ (NSTextCheckingResult *)dateCheckingResultWithRange:(NSRange)range date:(NSDate *)date {
    NSTextCheckingResult *r = [self regularExpressionCheckingResultWithRanges:&range count:1 regularExpression:nil];
    r->_type = NSTextCheckingTypeDate;
    r->_date = [date copy];
    return r;
}
+ (NSTextCheckingResult *)linkCheckingResultWithRange:(NSRange)range URL:(NSURL *)url {
    NSTextCheckingResult *r = [self regularExpressionCheckingResultWithRanges:&range count:1 regularExpression:nil];
    r->_type = NSTextCheckingTypeLink;
    r->_url = url;
    return r;
}
+ (NSTextCheckingResult *)phoneNumberCheckingResultWithRange:(NSRange)range phoneNumber:(NSString *)phoneNumber {
    NSTextCheckingResult *r = [self regularExpressionCheckingResultWithRanges:&range count:1 regularExpression:nil];
    r->_type = NSTextCheckingTypePhoneNumber;
    r->_phone = [phoneNumber copy];
    return r;
}
- (void)dealloc { free(_ranges); }
- (NSTextCheckingType)resultType { return _type; }
- (NSRange)range { return _count ? _ranges[0] : NSMakeRange(NSNotFound, 0); }
- (NSUInteger)numberOfRanges { return _count; }
- (NSRange)rangeAtIndex:(NSUInteger)idx {
    if (idx >= _count)
        [NSException raise:NSRangeException format:@"-[NSTextCheckingResult rangeAtIndex:]: index %lu out of bounds", (unsigned long)idx];
    return _ranges[idx];
}
- (NSRange)rangeWithName:(NSString *)name {
    NSInteger g = _regex ? [_regex _bn_groupNamed:name] : -1;
    return g > 0 && (NSUInteger)g < _count ? _ranges[g] : NSMakeRange(NSNotFound, 0);
}
- (NSRegularExpression *)regularExpression { return _regex; }
- (NSURL *)URL { return _url; }
- (NSString *)phoneNumber { return _phone; }
- (NSDate *)date { return _date; }
- (NSDictionary *)components { return nil; }
- (NSDictionary *)addressComponents { return nil; }
- (NSString *)replacementString { return nil; }
- (NSArray *)alternativeStrings { return nil; }
- (id)orthography { return nil; }
- (NSArray *)grammarDetails { return nil; }
- (NSTimeZone *)timeZone { return nil; }
- (NSTimeInterval)duration { return 0; }
- (NSTextCheckingResult *)resultByAdjustingRangesWithOffset:(NSInteger)offset {
    NSTextCheckingResult *r = [[self class] regularExpressionCheckingResultWithRanges:_ranges count:_count regularExpression:_regex];
    for (NSUInteger i = 0; i < _count; i++)
        if (r->_ranges[i].location != NSNotFound) r->_ranges[i].location = (NSUInteger)((NSInteger)r->_ranges[i].location + offset);
    r->_type = _type;
    r->_url = _url;
    r->_phone = _phone;
    r->_date = _date;
    return r;
}
- (id)copyWithZone:(NSZone *)zone { return self; }
- (NSString *)description {
    NSRange r = self.range;
    return [NSString stringWithFormat:@"<NSTextCheckingResult: %p>{%lu, %lu}%@", (void *)self, (unsigned long)r.location,
                                      (unsigned long)r.length, _url ? [@"{" stringByAppendingFormat:@"%@}", _url] : @""];
}
@end
