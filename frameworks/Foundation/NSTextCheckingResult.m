/* NSTextCheckingResult: what a regular expression or a data detector found. */
#import "NSRegularExpressionInternal.h"

NSTextCheckingKey const NSTextCheckingNameKey = @"Name";
NSTextCheckingKey const NSTextCheckingJobTitleKey = @"JobTitle";
NSTextCheckingKey const NSTextCheckingOrganizationKey = @"Organization";
NSTextCheckingKey const NSTextCheckingStreetKey = @"Street";
NSTextCheckingKey const NSTextCheckingCityKey = @"City";
NSTextCheckingKey const NSTextCheckingStateKey = @"State";
NSTextCheckingKey const NSTextCheckingZIPKey = @"ZIP";
NSTextCheckingKey const NSTextCheckingCountryKey = @"Country";
NSTextCheckingKey const NSTextCheckingPhoneKey = @"Phone";
NSTextCheckingKey const NSTextCheckingAirlineKey = @"Airline";
NSTextCheckingKey const NSTextCheckingFlightKey = @"Flight";

@implementation NSTextCheckingResult {
  @public
    NSTextCheckingType _type;
    NSRange *_ranges;
    NSUInteger _count;
    NSRegularExpression *_regex;
    NSURL *_url;
    NSString *_phone;
    NSDate *_date;
    NSTimeZone *_timeZone;
    NSTimeInterval _duration;
    NSDictionary<NSTextCheckingKey, NSString *> *_components;
    NSString *_replacement;
    NSArray *_alternatives, *_grammar;
    NSOrthography *_orthography;
}
static NSTextCheckingResult *made(Class cls, NSRange range, NSTextCheckingType type) {
    NSTextCheckingResult *r = [cls regularExpressionCheckingResultWithRanges:&range count:1 regularExpression:nil];
    r->_type = type;
    return r;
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
    return [self dateCheckingResultWithRange:range date:date timeZone:nil duration:0];
}
+ (NSTextCheckingResult *)dateCheckingResultWithRange:(NSRange)range date:(NSDate *)date timeZone:(NSTimeZone *)timeZone
                                             duration:(NSTimeInterval)duration {
    NSTextCheckingResult *r = made(self, range, NSTextCheckingTypeDate);
    r->_date = [date copy];
    r->_timeZone = [timeZone copy];
    r->_duration = duration;
    return r;
}
+ (NSTextCheckingResult *)linkCheckingResultWithRange:(NSRange)range URL:(NSURL *)url {
    NSTextCheckingResult *r = made(self, range, NSTextCheckingTypeLink);
    r->_url = url;
    return r;
}
+ (NSTextCheckingResult *)phoneNumberCheckingResultWithRange:(NSRange)range phoneNumber:(NSString *)phoneNumber {
    NSTextCheckingResult *r = made(self, range, NSTextCheckingTypePhoneNumber);
    r->_phone = [phoneNumber copy];
    return r;
}
+ (NSTextCheckingResult *)addressCheckingResultWithRange:(NSRange)range components:(NSDictionary<NSTextCheckingKey, NSString *> *)components {
    NSTextCheckingResult *r = made(self, range, NSTextCheckingTypeAddress);
    r->_components = [components copy];
    return r;
}
+ (NSTextCheckingResult *)transitInformationCheckingResultWithRange:(NSRange)range
                                                         components:(NSDictionary<NSTextCheckingKey, NSString *> *)components {
    NSTextCheckingResult *r = made(self, range, NSTextCheckingTypeTransitInformation);
    r->_components = [components copy];
    return r;
}
+ (NSTextCheckingResult *)orthographyCheckingResultWithRange:(NSRange)range orthography:(NSOrthography *)orthography {
    NSTextCheckingResult *r = made(self, range, NSTextCheckingTypeOrthography);
    r->_orthography = [orthography copy];
    return r;
}
+ (NSTextCheckingResult *)spellCheckingResultWithRange:(NSRange)range { return made(self, range, NSTextCheckingTypeSpelling); }
+ (NSTextCheckingResult *)grammarCheckingResultWithRange:(NSRange)range details:(NSArray<NSDictionary<NSString *, id> *> *)details {
    NSTextCheckingResult *r = made(self, range, NSTextCheckingTypeGrammar);
    r->_grammar = [details copy];
    return r;
}
static NSTextCheckingResult *replacing(Class cls, NSRange range, NSTextCheckingType type, NSString *replacement, NSArray *alternatives) {
    NSTextCheckingResult *r = made(cls, range, type);
    r->_replacement = [replacement copy];
    r->_alternatives = [alternatives copy];
    return r;
}
+ (NSTextCheckingResult *)quoteCheckingResultWithRange:(NSRange)range replacementString:(NSString *)replacement {
    return replacing(self, range, NSTextCheckingTypeQuote, replacement, nil);
}
+ (NSTextCheckingResult *)dashCheckingResultWithRange:(NSRange)range replacementString:(NSString *)replacement {
    return replacing(self, range, NSTextCheckingTypeDash, replacement, nil);
}
+ (NSTextCheckingResult *)replacementCheckingResultWithRange:(NSRange)range replacementString:(NSString *)replacement {
    return replacing(self, range, NSTextCheckingTypeReplacement, replacement, nil);
}
+ (NSTextCheckingResult *)correctionCheckingResultWithRange:(NSRange)range replacementString:(NSString *)replacement {
    return replacing(self, range, NSTextCheckingTypeCorrection, replacement, nil);
}
+ (NSTextCheckingResult *)correctionCheckingResultWithRange:(NSRange)range replacementString:(NSString *)replacement
                                         alternativeStrings:(NSArray<NSString *> *)alternatives {
    return replacing(self, range, NSTextCheckingTypeCorrection, replacement, alternatives);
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
- (NSDictionary<NSTextCheckingKey, NSString *> *)components { return _components; }
- (NSDictionary<NSTextCheckingKey, NSString *> *)addressComponents { return _type == NSTextCheckingTypeAddress ? _components : nil; }
- (NSString *)replacementString { return _replacement; }
- (NSArray<NSString *> *)alternativeStrings { return _alternatives; }
- (NSOrthography *)orthography { return _orthography; }
- (NSArray<NSDictionary<NSString *, id> *> *)grammarDetails { return _grammar; }
- (NSTimeZone *)timeZone { return _timeZone; }
- (NSTimeInterval)duration { return _duration; }
- (NSTextCheckingResult *)resultByAdjustingRangesWithOffset:(NSInteger)offset {
    NSTextCheckingResult *r = [[self class] regularExpressionCheckingResultWithRanges:_ranges count:_count regularExpression:_regex];
    for (NSUInteger i = 0; i < _count; i++)
        if (r->_ranges[i].location != NSNotFound) r->_ranges[i].location = (NSUInteger)((NSInteger)r->_ranges[i].location + offset);
    r->_type = _type;
    r->_url = _url;
    r->_phone = _phone;
    r->_date = _date;
    r->_timeZone = _timeZone;
    r->_duration = _duration;
    r->_components = _components;
    r->_replacement = _replacement;
    r->_alternatives = _alternatives;
    r->_grammar = _grammar;
    r->_orthography = _orthography;
    return r;
}
- (id)copyWithZone:(NSZone *)zone { return self; }
- (NSString *)description {
    NSRange r = self.range;
    return [NSString stringWithFormat:@"<NSTextCheckingResult: %p>{%lu, %lu}%@", (void *)self, (unsigned long)r.location,
                                      (unsigned long)r.length, _url ? [@"{" stringByAppendingFormat:@"%@}", _url] : @""];
}
@end
