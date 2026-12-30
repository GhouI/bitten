/* Shared by the Foundation implementation files. */
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

/* An unrecoverable API misuse (the cases where macOS raises NSException). */
void BNRaise(const char *name, const char *format, ...) __attribute__((noreturn, format(printf, 2, 3)));
/* printf-style formatting with %@ support; returns malloc'd UTF-8. */
char *BNFormatUTF8(NSString *format, va_list args);
/* The same as a string. A locale writes numbers with its separators (an
 * NSLocale's by BNLocaleSeparators; NULL formats as C does). */
struct BNFormatLocale {
    char decimal[8], group[8];
};
NSString *BNFormatString(NSString *format, va_list args, BOOL mutable);
NSString *BNFormatStringLocale(NSString *format, va_list args, BOOL mutable, const struct BNFormatLocale *loc);
const struct BNFormatLocale *BNLocaleSeparators(id locale, struct BNFormatLocale *out);
/* Whether a format asks only for the arguments another stands for. */
BOOL BNFormatMatches(NSString *format, NSString *valid);
/* An old text property list or .strings file; nil if it is not one. */
id BNOpenStepPropertyList(NSData *data);
/* A format of before Mac OS X 10.4 ("%m/%d/%y") as one of today's. */
NSString *BNDateFormatFromCalendarFormat(NSString *format);
/* The first date written in the range, and where (NSDateReading.m). */
NSDate *BNFindDate(NSString *text, NSRange range, NSRange *found);
NSString *BNDescribe(id object);
/* How a collection writes what it holds: a collection deeper in, other things
 * by their descriptions, quoted unless they are letters and digits only. */
void BNDescribeItem(NSMutableString *out, id item, id locale, NSUInteger level);
void BNDescribeList(NSMutableString *out, NSArray *items, id locale, NSUInteger level);
CFStringEncoding BNCFEncoding(NSStringEncoding encoding);
/* All of the string, with the nearest ASCII or '?' for what the encoding has
 * no form of (NSStringEncodings.m). */
NSData *BNLossyData(NSString *string, NSStringEncoding encoding);

static inline CFStringRef CFS(NSString *s) { return (__bridge CFStringRef)s; }

@interface NSArray (BittenSortDescriptors)
- (NSArray *)sortedArrayUsingDescriptors:(NSArray *)sortDescriptors;
@end

/* Run loop internals shared by NSRunLoop.m and CFRunLoop.m. The main run
 * loop's own work goes to a queue beside the main one (dispatch/queue.c). */
dispatch_queue_t _bn_dispatch_runloop_queue(void);
void _bn_runloop_note_nonsource(void);
/* What CFRunLoop calls added to a loop (CFRunLoop.m). */
@class __NSCFRunLoopObserver, __NSCFRunLoopTimer, __NSCFRunLoopSource;
@interface BNLoopItems : NSObject {
  @public
    NSMutableArray<__NSCFRunLoopObserver *> *_observers, *_commonObservers;
    NSMutableArray<__NSCFRunLoopTimer *> *_timers, *_commonTimers;
    NSMutableArray<__NSCFRunLoopSource *> *_sources, *_commonSources;
}
@end
/* Whether a mode is one of the loop's common modes. */
BOOL _bn_runloop_is_common(NSRunLoop *loop, NSString *mode);
@interface NSRunLoop (BittenRunLoop)
- (CFRunLoopRunResult)_bn_runMode:(NSRunLoopMode)mode until:(NSDate *)limit once:(BOOL)once;
- (void)_bn_stop;
- (dispatch_queue_t)_bn_queue;
- (BNLoopItems *)_bn_items;    /* CFRunLoop's observers, timers and sources */
- (void)_bn_noteSource;
- (void)_bn_wake;
@end

#include <errno.h>
void *BNReadFile(const char *path, size_t *length);
BOOL BNWriteFile(const char *path, const void *bytes, size_t length, BOOL atomically);
/* What Base64 text stands for, or nil if it is not Base64. `padded` asks for
 * whole groups of four with their '=', as NSData's initializers do. */
NSData *BNDecodeBase64(NSString *string, BOOL ignoreUnknown, BOOL padded);
/* What a class of ours allows inside itself with secure coding: what its own
 * decoding allows, and the classes of these names that are loaded. */
NSSet<Class> *BNClassesToDecode(NSCoder *coder, NSArray<NSString *> *names);
/* Fill *error (if non-NULL) from errno for a failed file operation. */
void BNSetPOSIXError(NSError **error, NSString *path, BOOL reading);
/* The same for NSSystemClockDidChangeNotification and NSCalendarDayChangedNotification. */
void _bn_watch_clock(void);
/* Starts the watch behind NSSystemTimeZoneDidChangeNotification (NSFormatters.m). */
void _bn_watch_time_zone(void);
/* The lines backtrace_symbols makes of return addresses (NSNotification.m). */
NSArray<NSString *> *_bn_call_stack_symbols(NSArray<NSNumber *> *addresses);

@interface NSThread (BittenRunLoop)
- (NSRunLoop *)_bn_runLoop;
- (void)_bn_setRunLoop:(NSRunLoop *)loop;
@end

/* The character at an index before `end`, which a surrogate pair is one of,
 * and how many units it takes; and the one that ends at an index. */
static inline uint32_t BNCharacterAt(NSString *s, NSUInteger i, NSUInteger end, NSUInteger *length) {
    unichar c = [s characterAtIndex:i], low;
    *length = 1;
    if (c < 0xd800 || c > 0xdbff || i + 1 >= end || (low = [s characterAtIndex:i + 1]) < 0xdc00 || low > 0xdfff) return c;
    *length = 2;
    return 0x10000 + (((uint32_t)c - 0xd800) << 10) + (low - 0xdc00);
}
static inline uint32_t BNCharacterBefore(NSString *s, NSUInteger end, NSUInteger start, NSUInteger *length) {
    unichar c = [s characterAtIndex:end - 1], high;
    *length = 1;
    if (c < 0xdc00 || c > 0xdfff || end - 1 <= start || (high = [s characterAtIndex:end - 2]) < 0xd800 || high > 0xdbff) return c;
    *length = 2;
    return 0x10000 + (((uint32_t)high - 0xd800) << 10) + (c - 0xdc00);
}
static inline BOOL BNSetHas(NSCharacterSet *set, uint32_t c) {
    return c > 0xffff ? [set longCharacterIsMember:c] : [set characterIsMember:(unichar)c];
}
