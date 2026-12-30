#import "FoundationInternal.h"

static inline CFDateRef CFDA(NSDate *d) { return (__bridge CFDateRef)d; }
static id make_date(NSTimeInterval reference) { return (__bridge_transfer id)CFDateCreate(NULL, reference); }

@implementation NSDate (Foundation)
+ (instancetype)date { return make_date(CFAbsoluteTimeGetCurrent()); }
+ (instancetype)dateWithTimeIntervalSinceNow:(NSTimeInterval)s { return make_date(CFAbsoluteTimeGetCurrent() + s); }
+ (instancetype)dateWithTimeIntervalSince1970:(NSTimeInterval)s { return make_date(s - NSTimeIntervalSince1970); }
+ (instancetype)dateWithTimeIntervalSinceReferenceDate:(NSTimeInterval)s { return make_date(s); }
+ (NSDate *)distantFuture { return make_date(63113904000.0); }
+ (NSDate *)distantPast { return make_date(-63114076800.0); }
+ (NSTimeInterval)timeIntervalSinceReferenceDate { return CFAbsoluteTimeGetCurrent(); }
- (instancetype)init {
    if (![self isMemberOfClass:[NSDate class]]) return [self initWithTimeIntervalSinceReferenceDate:CFAbsoluteTimeGetCurrent()];
    return make_date(CFAbsoluteTimeGetCurrent());
}
/* A subclass keeps the time itself. */
- (instancetype)initWithTimeIntervalSinceReferenceDate:(NSTimeInterval)s {
    return [self isMemberOfClass:[NSDate class]] ? make_date(s) : [super init];
}
- (instancetype)initWithTimeIntervalSince1970:(NSTimeInterval)s { return make_date(s - NSTimeIntervalSince1970); }
- (instancetype)initWithTimeIntervalSinceNow:(NSTimeInterval)s { return make_date(CFAbsoluteTimeGetCurrent() + s); }
- (NSTimeInterval)timeIntervalSinceReferenceDate { return CFDateGetAbsoluteTime(CFDA(self)); }
- (NSTimeInterval)timeIntervalSince1970 { return self.timeIntervalSinceReferenceDate + NSTimeIntervalSince1970; }
- (NSTimeInterval)timeIntervalSinceNow { return self.timeIntervalSinceReferenceDate - CFAbsoluteTimeGetCurrent(); }
- (NSTimeInterval)timeIntervalSinceDate:(NSDate *)other { return self.timeIntervalSinceReferenceDate - other.timeIntervalSinceReferenceDate; }
- (instancetype)dateByAddingTimeInterval:(NSTimeInterval)s { return make_date(self.timeIntervalSinceReferenceDate + s); }
- (NSComparisonResult)compare:(NSDate *)other {
    NSTimeInterval a = self.timeIntervalSinceReferenceDate, b = other.timeIntervalSinceReferenceDate;
    return a < b ? NSOrderedAscending : a > b ? NSOrderedDescending : NSOrderedSame;
}
- (NSDate *)earlierDate:(NSDate *)other { return [self compare:other] == NSOrderedDescending ? other : self; }
- (NSDate *)laterDate:(NSDate *)other { return [self compare:other] == NSOrderedAscending ? other : self; }
- (BOOL)isEqualToDate:(NSDate *)other { return other && [self compare:other] == NSOrderedSame; }
+ (NSDate *)now { return [self date]; }
+ (instancetype)dateWithTimeInterval:(NSTimeInterval)s sinceDate:(NSDate *)date {
    return [[self alloc] initWithTimeInterval:s sinceDate:date];
}
- (instancetype)initWithTimeInterval:(NSTimeInterval)s sinceDate:(NSDate *)date {
    return [self initWithTimeIntervalSinceReferenceDate:date.timeIntervalSinceReferenceDate + s];
}
/* "2001-03-24 10:45:32 +0600", as -description writes it. */
+ (id)dateWithString:(NSString *)s { return [[self alloc] initWithString:s]; }
- (instancetype)initWithString:(NSString *)s {
    int year, month, day, hour, minute, second, zone, used = 0;
    char sign;
    if (sscanf(s.UTF8String ?: "", "%d-%d-%d %d:%d:%d %c%4d%n", &year, &month, &day, &hour, &minute, &second, &sign, &zone, &used) != 8 ||
        (sign != '+' && sign != '-') || used != (int)strlen(s.UTF8String))
        return nil;
    struct tm tm = {.tm_year = year - 1900, .tm_mon = month - 1, .tm_mday = day, .tm_hour = hour, .tm_min = minute, .tm_sec = second};
    long east = (zone / 100 * 60 + zone % 100) * 60L;
    return [self initWithTimeIntervalSince1970:(double)timegm(&tm) - (sign == '-' ? -east : east)];
}
/* English only ("tomorrow at 5pm"). */
+ (id)dateWithNaturalLanguageString:(NSString *)s { return [self dateWithNaturalLanguageString:s locale:nil]; }
+ (id)dateWithNaturalLanguageString:(NSString *)s locale:(id)locale {
    return s ? BNFindDate(s, NSMakeRange(0, s.length), NULL) : nil;
}
- (NSString *)descriptionWithLocale:(id)locale {
    if (![locale isKindOfClass:[NSLocale class]]) return self.description;
    NSDateFormatter *f = [NSDateFormatter new];
    f.locale = locale;
    f.dateStyle = f.timeStyle = NSDateFormatterFullStyle;
    return [f stringFromDate:self];
}
- (NSString *)descriptionWithCalendarFormat:(NSString *)format timeZone:(NSTimeZone *)zone locale:(id)locale {
    if (!format) return self.description;
    NSDateFormatter *f = [NSDateFormatter new];
    if (zone) f.timeZone = zone;
    f.locale = [locale isKindOfClass:[NSLocale class]] ? locale : [NSLocale localeWithLocaleIdentifier:@"en_US"];
    f.dateFormat = BNDateFormatFromCalendarFormat(format);
    return [f stringFromDate:self];
}
- (id)copyWithZone:(NSZone *)zone { return self; }
- (NSString *)description {
    time_t t = (time_t)self.timeIntervalSince1970;
    struct tm tm;
    char buf[64];
    gmtime_r(&t, &tm);
    strftime(buf, sizeof buf, "%Y-%m-%d %H:%M:%S +0000", &tm);
    return [NSString stringWithUTF8String:buf];
}
@end

NSString *const NSCocoaErrorDomain = @"NSCocoaErrorDomain";
NSString *const NSURLErrorDomain = @"NSURLErrorDomain";
NSString *const NSURLErrorFailingURLErrorKey = @"NSErrorFailingURLKey";
NSString *const NSURLErrorFailingURLPeerTrustErrorKey = @"NSURLErrorFailingURLPeerTrustErrorKey";
NSString *const NSURLErrorFailingURLStringErrorKey = @"NSErrorFailingURLStringKey";
NSString *const NSPOSIXErrorDomain = @"NSPOSIXErrorDomain";
NSString *const NSOSStatusErrorDomain = @"NSOSStatusErrorDomain";
NSString *const NSLocalizedDescriptionKey = @"NSLocalizedDescription";
NSString *const NSLocalizedFailureReasonErrorKey = @"NSLocalizedFailureReason";
NSString *const NSUnderlyingErrorKey = @"NSUnderlyingError";
NSString *const NSDebugDescriptionErrorKey = @"NSDebugDescription";
NSString *const NSFilePathErrorKey = @"NSFilePath";
NSString *const NSURLErrorKey = @"NSURL";
NSString *const NSLocalizedRecoverySuggestionErrorKey = @"NSLocalizedRecoverySuggestion";
NSString *const NSLocalizedRecoveryOptionsErrorKey = @"NSLocalizedRecoveryOptions";
NSString *const NSRecoveryAttempterErrorKey = @"NSRecoveryAttempter";
NSString *const NSHelpAnchorErrorKey = @"NSHelpAnchor";
NSString *const NSMultipleUnderlyingErrorsKey = @"NSMultipleUnderlyingErrorsKey";
NSString *const NSDetailedErrorsKey = @"NSDetailedErrors";
NSString *const NSMachErrorDomain = @"NSMachErrorDomain";
NSString *const NSStringEncodingErrorKey = @"NSStringEncodingErrorKey";
NSString *const NSLocalizedFailureErrorKey = @"NSLocalizedFailure";

@implementation NSError (Foundation)
+ (instancetype)errorWithDomain:(NSErrorDomain)domain code:(NSInteger)code userInfo:(NSDictionary *)userInfo {
    return [[self alloc] initWithDomain:domain code:code userInfo:userInfo];
}
- (instancetype)initWithDomain:(NSErrorDomain)domain code:(NSInteger)code userInfo:(NSDictionary *)userInfo {
    if (!domain) BNRaise("NSInvalidArgumentException", "-[NSError initWithDomain:code:userInfo:]: domain cannot be nil");
    return (__bridge_transfer id)CFErrorCreate(NULL, (__bridge CFStringRef)domain, (CFIndex)code, (__bridge CFDictionaryRef)userInfo);
}
- (NSErrorDomain)domain { return (__bridge NSString *)CFErrorGetDomain((__bridge CFErrorRef)self); }
- (NSInteger)code { return (NSInteger)CFErrorGetCode((__bridge CFErrorRef)self); }
- (NSDictionary *)userInfo {
    NSDictionary *info = (__bridge_transfer NSDictionary *)CFErrorCopyUserInfo((__bridge CFErrorRef)self);
    return info ?: @{};
}
/* The system's message for the common Cocoa (file, coder) and URL loading
 * errors, as macOS words them; a file's name, when the error carries its
 * path or URL, is quoted in the file messages. */
static NSString *system_error_message(NSError *e) {
    NSString *domain = e.domain;
    NSInteger code = e.code;
    if ([domain isEqualToString:NSCocoaErrorDomain]) {
        NSString *path = e.userInfo[NSFilePathErrorKey];
        if (!path) path = [e.userInfo[NSURLErrorKey] path];
        NSString *file = path.length ? [NSString stringWithFormat:@"The file “%@”", path.lastPathComponent] : @"The file";
        switch (code) {
        case 4: return [file stringByAppendingString:@" doesn’t exist."];
        case 256: return [file stringByAppendingString:@" couldn’t be opened."];
        case 257: return [file stringByAppendingString:@" couldn’t be opened because you don’t have permission to view it."];
        case 260: return [file stringByAppendingString:@" couldn’t be opened because there is no such file."];
        case 512: return [file stringByAppendingString:@" couldn’t be saved."];
        case 513: return path.length ? [NSString stringWithFormat:@"You don’t have permission to save the file “%@”.", path.lastPathComponent]
                                     : @"You don’t have permission to save the file.";
        case 516: return [file stringByAppendingString:@" couldn’t be saved because a file with the same name already exists."];
        case 640: return [file stringByAppendingString:@" couldn’t be saved because there isn’t enough space."];
        case 3840: case 4864: return @"The data couldn’t be read because it isn’t in the correct format.";
        case 4865: return @"The data couldn’t be read because it is missing.";
        }
    } else if ([domain isEqualToString:NSURLErrorDomain]) {
        switch (code) {
        case -1: return @"An unknown error occurred.";
        case -999: return @"cancelled";
        case -1000: return @"unsupported URL";
        case -1001: return @"The request timed out.";
        case -1002: return @"unsupported URL";
        case -1003: return @"A server with the specified hostname could not be found.";
        case -1004: return @"Could not connect to the server.";
        case -1005: return @"The network connection was lost.";
        case -1009: return @"The Internet connection appears to be offline.";
        case -1011: return @"The server returned an invalid response.";
        case -1200: return @"An SSL error has occurred and a secure connection to the server cannot be made.";
        }
    }
    return nil;
}
/* What the error says itself, or else what its domain's provider says of it. */
static id told(NSError *e, NSString *key) {
    id value = e.userInfo[key];
    if (value) return value;
    id (^provider)(NSError *, NSString *) = [NSError userInfoValueProviderForDomain:e.domain];
    return provider ? provider(e, key) : nil;
}
static NSMutableDictionary *providers;
+ (void)setUserInfoValueProviderForDomain:(NSErrorDomain)domain provider:(id (^)(NSError *, NSString *))provider {
    @synchronized([NSError class]) {
        if (!providers) providers = [NSMutableDictionary dictionary];
        providers[domain] = [provider copy];
    }
}
+ (id (^)(NSError *, NSString *))userInfoValueProviderForDomain:(NSErrorDomain)domain {
    @synchronized([NSError class]) { return providers[domain]; }
}
- (NSString *)localizedDescription {
    NSString *d = told(self, NSLocalizedDescriptionKey);
    if (d) return d;
    NSString *failure = told(self, NSLocalizedFailureErrorKey), *reason = told(self, NSLocalizedFailureReasonErrorKey);
    if (failure) return reason ? [NSString stringWithFormat:@"%@ %@", failure, reason] : failure;
    if ([self.domain isEqualToString:NSPOSIXErrorDomain]) return [NSString stringWithUTF8String:strerror((int)self.code)];
    NSString *system = system_error_message(self);
    if (system) return system;
    if (reason) return [NSString stringWithFormat:@"The operation couldn’t be completed. %@", reason];
    return [NSString stringWithFormat:@"The operation couldn’t be completed. (%@ error %ld.)", self.domain, (long)self.code];
}
- (NSString *)localizedFailureReason { return told(self, NSLocalizedFailureReasonErrorKey); }
- (NSString *)localizedRecoverySuggestion { return told(self, NSLocalizedRecoverySuggestionErrorKey); }
- (NSArray<NSString *> *)localizedRecoveryOptions { return told(self, NSLocalizedRecoveryOptionsErrorKey); }
- (id)recoveryAttempter { return told(self, NSRecoveryAttempterErrorKey); }
- (NSString *)helpAnchor { return told(self, NSHelpAnchorErrorKey); }
- (NSArray<NSError *> *)underlyingErrors {
    NSMutableArray *all = [NSMutableArray array];
    id one = self.userInfo[NSUnderlyingErrorKey], many = self.userInfo[NSMultipleUnderlyingErrorsKey];
    if ([one isKindOfClass:[NSError class]]) [all addObject:one];
    if ([many isKindOfClass:[NSArray class]]) [all addObjectsFromArray:many];
    return all;
}
- (id)copyWithZone:(NSZone *)zone { return self; }
- (NSString *)description {
    return [NSString stringWithFormat:@"Error Domain=%@ Code=%ld \"%@\"", self.domain, (long)self.code, self.localizedDescription];
}
@end

/* For Foundation's Swift overlay: an error with plain arguments (building
 * userInfo dictionaries from Swift goes through generic bridging). */
@implementation NSError (BittenSwift)
+ (NSError *)_bn_errorWithDomain:(NSString *)domain code:(NSInteger)code
                        filePath:(NSString *)path underlyingPOSIX:(int)posix {
    NSMutableDictionary *info = [NSMutableDictionary dictionary];
    if (path) info[NSFilePathErrorKey] = path;
    if (posix) info[NSUnderlyingErrorKey] = [NSError errorWithDomain:NSPOSIXErrorDomain code:posix userInfo:nil];
    return [NSError errorWithDomain:domain code:code userInfo:info];
}
@end
