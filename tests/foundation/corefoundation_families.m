/* CoreFoundation's own collections, dates, bundles and allocators, through
 * the C calls. */
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); return 1; } } while (0)
typedef const void *Ref;
typedef CFIndex (*Compare)(const void *, const void *, void *);

extern const char kCFTypeBagCallBacks, kCFStringBinaryHeapCallBacks;
Ref CFBagCreateMutable(Ref, CFIndex, const void *);
Ref CFBagCreateCopy(Ref, Ref);
void CFBagAddValue(Ref, Ref), CFBagRemoveValue(Ref, Ref), CFBagSetValue(Ref, Ref), CFBagGetValues(Ref, Ref *);
CFIndex CFBagGetCount(Ref), CFBagGetCountOfValue(Ref, Ref);
Boolean CFBagContainsValue(Ref, Ref);
Ref CFBitVectorCreate(Ref, const uint8_t *, CFIndex), CFBitVectorCreateMutableCopy(Ref, CFIndex, Ref);
CFIndex CFBitVectorGetCount(Ref), CFBitVectorGetCountOfBit(Ref, CFRange, uint32_t), CFBitVectorGetFirstIndexOfBit(Ref, CFRange, uint32_t);
CFIndex CFBitVectorGetLastIndexOfBit(Ref, CFRange, uint32_t);
void CFBitVectorSetCount(Ref, CFIndex), CFBitVectorFlipBits(Ref, CFRange), CFBitVectorGetBits(Ref, CFRange, uint8_t *);
struct context { CFIndex version; void *info; Ref retain, release, describe; };
Ref CFTreeCreate(Ref, const struct context *), CFTreeGetChildAtIndex(Ref, CFIndex), CFTreeGetParent(Ref), CFTreeFindRoot(Ref), CFTreeGetNextSibling(Ref);
void CFTreeAppendChild(Ref, Ref), CFTreePrependChild(Ref, Ref), CFTreeInsertSibling(Ref, Ref), CFTreeRemove(Ref), CFTreeGetContext(Ref, struct context *);
void CFTreeSortChildren(Ref, Compare, void *);
CFIndex CFTreeGetChildCount(Ref);
Ref CFBinaryHeapCreate(Ref, CFIndex, const void *, const void *), CFBinaryHeapGetMinimum(Ref);
void CFBinaryHeapAddValue(Ref, Ref), CFBinaryHeapGetValues(Ref, Ref *);
Boolean CFBinaryHeapContainsValue(Ref, Ref);
void CFArraySortValues(CFMutableArrayRef, CFRange, Compare, void *), CFArrayReplaceValues(CFMutableArrayRef, CFRange, const void **, CFIndex);
CFIndex CFArrayBSearchValues(CFArrayRef, CFRange, Ref, Compare, void *), CFArrayGetLastIndexOfValue(CFArrayRef, CFRange, Ref);
CFIndex CFArrayGetCountOfValue(CFArrayRef, CFRange, Ref);
Boolean CFDictionaryContainsValue(CFDictionaryRef, Ref);
void CFSetSetValue(CFMutableSetRef, Ref);
typedef struct { int32_t year; int8_t month, day, hour, minute; double second; } Date;
typedef struct { int32_t years, months, days, hours, minutes; double seconds; } Units;
Date CFAbsoluteTimeGetGregorianDate(double, Ref);
double CFGregorianDateGetAbsoluteTime(Date, Ref);
Boolean CFGregorianDateIsValid(Date, CFOptionFlags);
Units CFAbsoluteTimeGetDifferenceAsGregorianUnits(double, double, Ref, CFOptionFlags);
int32_t CFAbsoluteTimeGetDayOfWeek(double, Ref), CFAbsoluteTimeGetWeekOfYear(double, Ref);
Ref CFTimeZoneCreateWithName(Ref, CFStringRef, Boolean);
Ref CFCalendarCreateWithIdentifier(Ref, CFStringRef);
void CFCalendarSetTimeZone(Ref, Ref);
Boolean CFCalendarComposeAbsoluteTime(Ref, double *, const char *, ...), CFCalendarDecomposeAbsoluteTime(Ref, double, const char *, ...);
Boolean CFCalendarAddComponents(Ref, double *, CFOptionFlags, const char *, ...), CFCalendarGetComponentDifference(Ref, double, double, CFOptionFlags, const char *, ...);
extern const CFStringRef kCFGregorianCalendar, kCFURLContentModificationDateKey, kCFErrorLocalizedRecoverySuggestionKey, kCFPlugInFactoriesKey;
extern const CFNumberRef kCFNumberNaN, kCFNumberPositiveInfinity;
struct allocator { CFIndex version; void *info; Ref retain, release, describe; void *(*allocate)(CFIndex, CFOptionFlags, void *); Ref reallocate; void (*deallocate)(void *, void *); Ref preferred; };
CFAllocatorRef CFAllocatorCreate(CFAllocatorRef, const struct allocator *), CFAllocatorGetDefault(void);
void CFAllocatorSetDefault(CFAllocatorRef);
void *CFAllocatorAllocate(CFAllocatorRef, CFIndex, CFOptionFlags);
void CFAllocatorDeallocate(CFAllocatorRef, void *);
CFErrorRef CFErrorCreateWithUserInfoKeysAndValues(Ref, CFStringRef, CFIndex, const void *const *, const void *const *, CFIndex);
CFStringRef CFErrorCopyRecoverySuggestion(CFErrorRef);
CFTypeID CFBundleGetTypeID(void), CFRunLoopGetTypeID(void), CFRunLoopTimerGetTypeID(void);
Boolean CFBundleIsArchitectureLoadable(int32_t), CFBundleIsExecutableLoaded(CFBundleRef), CFPreferencesAppValueIsForced(CFStringRef, CFStringRef);
CFIndex CFRunLoopTimerGetOrder(CFRunLoopTimerRef);
void CFRunLoopTimerGetContext(CFRunLoopTimerRef, CFRunLoopTimerContext *);
CFArrayRef CFRunLoopCopyAllModes(CFRunLoopRef);

static CFIndex backwards(const void *a, const void *b, void *context) {
    ++*(int *)context;
    return CFStringCompare(b, a, 0);
}
static CFIndex by_info(const void *a, const void *b, void *unused) {
    struct context x, y;
    CFTreeGetContext(a, &x), CFTreeGetContext(b, &y);
    return (long)x.info - (long)y.info;
}
static int allocated;
static void *count_allocate(CFIndex size, CFOptionFlags hint, void *info) { allocated++; return malloc((size_t)size); }
static void count_free(void *ptr, void *info) { allocated--; free(ptr); }
static Ref tree(long info) { return CFTreeCreate(NULL, &(struct context){.info = (void *)info}); }
static void on_timer(CFRunLoopTimerRef timer, void *info) {}

int main(void) {
    @autoreleasepool {
        CFStringRef a = CFSTR("a"), b = CFSTR("b"), c = CFSTR("c");
        CFRange three = {0, 3};

        Ref bag = CFBagCreateMutable(NULL, 0, &kCFTypeBagCallBacks);
        CFBagAddValue(bag, a), CFBagAddValue(bag, b), CFBagAddValue(bag, a), CFBagSetValue(bag, b);
        CHECK(CFBagGetCount(bag) == 3 && CFBagGetCountOfValue(bag, a) == 2 && CFBagGetCountOfValue(bag, b) == 1);
        Ref all[3], copy = CFBagCreateCopy(NULL, bag);
        CFBagGetValues(bag, all);
        CHECK(CFEqual(all[0], a) && CFEqual(all[1], a) && CFEqual(all[2], b) && CFEqual(bag, copy));
        CFBagRemoveValue(bag, a);
        CHECK(CFBagContainsValue(bag, a) && !CFEqual(bag, copy));
        CFBagRemoveValue(bag, a);
        CHECK(!CFBagContainsValue(bag, a) && CFBagGetCount(bag) == 1);

        Ref bits = CFBitVectorCreateMutableCopy(NULL, 0, CFBitVectorCreate(NULL, (const uint8_t[]){0xa1, 0x80}, 9)); /* 1010 0001 1 */
        CHECK(CFBitVectorGetCount(bits) == 9 && CFBitVectorGetCountOfBit(bits, (CFRange){0, 9}, 1) == 4);
        CHECK(CFBitVectorGetFirstIndexOfBit(bits, (CFRange){3, 6}, 1) == 7 && CFBitVectorGetLastIndexOfBit(bits, (CFRange){0, 9}, 0) == 6);
        CFBitVectorFlipBits(bits, (CFRange){0, 4}), CFBitVectorSetCount(bits, 12);
        uint8_t out[2] = {0xff, 0xff};
        CFBitVectorGetBits(bits, (CFRange){1, 8}, out);
        CHECK(out[0] == 0xa3 && CFBitVectorGetCountOfBit(bits, (CFRange){9, 3}, 1) == 0);

        Ref root = tree(0), one = tree(1), two = tree(2), three_ = tree(3);
        CFTreeAppendChild(root, three_), CFTreePrependChild(root, one), CFTreeInsertSibling(three_, two);
        CHECK(CFTreeGetChildCount(root) == 3 && CFTreeGetChildAtIndex(root, 2) == two && CFTreeFindRoot(two) == root && CFGetRetainCount(two) == 2);
        CFTreeSortChildren(root, by_info, NULL);
        CHECK(CFTreeGetChildAtIndex(root, 1) == two && CFTreeGetNextSibling(two) == three_ && !CFTreeGetNextSibling(three_));
        CFTreeRemove(three_);
        CFTreeAppendChild(root, three_);
        CHECK(CFTreeGetNextSibling(two) == three_ && CFTreeGetParent(three_) == root);
        CFRelease(root);
        CHECK(!CFTreeGetParent(two) && CFGetRetainCount(two) == 1);

        Ref heap = CFBinaryHeapCreate(NULL, 0, &kCFStringBinaryHeapCallBacks, NULL);
        CFBinaryHeapAddValue(heap, c), CFBinaryHeapAddValue(heap, a), CFBinaryHeapAddValue(heap, b);
        CFBinaryHeapGetValues(heap, all);
        CHECK(CFEqual(CFBinaryHeapGetMinimum(heap), a) && CFEqual(all[1], b) && CFEqual(all[2], c) && CFBinaryHeapContainsValue(heap, b));

        CFMutableArrayRef array = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
        CFArrayAppendValue(array, b), CFArrayAppendValue(array, c), CFArrayAppendValue(array, a);
        int compared = 0;
        CFArraySortValues(array, three, backwards, &compared);
        CHECK(compared && CFEqual((__bridge CFArrayRef)@[ @"c", @"b", @"a" ], array));
        CHECK(CFArrayBSearchValues(array, three, b, backwards, &compared) == 1 && CFArrayBSearchValues(array, three, CFSTR("bb"), backwards, &compared) == 1);
        CFArrayReplaceValues(array, (CFRange){1, 1}, (const void *[]){c, c, a}, 3);
        CHECK(CFEqual((__bridge CFArrayRef)@[ @"c", @"c", @"c", @"a", @"a" ], array));
        CHECK(CFArrayGetCountOfValue(array, (CFRange){1, 4}, c) == 2 && CFArrayGetLastIndexOfValue(array, three, c) == 2 && CFArrayGetLastIndexOfValue(array, three, a) == -1);
        CHECK(CFDictionaryContainsValue((__bridge CFDictionaryRef)@{@"k": @"a"}, a) && !CFDictionaryContainsValue((__bridge CFDictionaryRef)@{@"k": @"a"}, b));

        Ref paris = CFTimeZoneCreateWithName(NULL, CFSTR("Europe/Paris"), 0);
        Date day = {2024, 2, 29, 13, 5, 7.5};
        double at = CFGregorianDateGetAbsoluteTime(day, paris);
        CHECK(at == 730901107.5);
        Date again = CFAbsoluteTimeGetGregorianDate(at, paris);
        CHECK(again.year == 2024 && again.month == 2 && again.day == 29 && again.hour == 13 && again.minute == 5 && again.second == 7.5);
        CHECK(CFGregorianDateIsValid(day, 63) && !CFGregorianDateIsValid((Date){2023, 2, 29}, 7));
        CHECK(CFAbsoluteTimeGetDayOfWeek(at, paris) == 4 && CFAbsoluteTimeGetWeekOfYear(at, paris) == 9);
        Units units = CFAbsoluteTimeGetDifferenceAsGregorianUnits(at, CFGregorianDateGetAbsoluteTime((Date){2022, 12, 31}, paris), paris, 7);
        CHECK(units.years == 1 && units.months == 2 && units.days == 0);

        Ref calendar = CFCalendarCreateWithIdentifier(NULL, kCFGregorianCalendar);
        CFCalendarSetTimeZone(calendar, paris);
        double composed = 0;
        int year = 0, month = 0, hours = 0;
        CHECK(CFCalendarComposeAbsoluteTime(calendar, &composed, "yMdHm", 2024, 2, 29, 13, 5) && composed == at - 7.5);
        CHECK(CFCalendarAddComponents(calendar, &composed, 0, "yM", 1, 1) && CFCalendarDecomposeAbsoluteTime(calendar, composed, "yM", &year, &month) && year == 2025 && month == 3);
        CHECK(CFCalendarGetComponentDifference(calendar, at, at + 7300, 0, "H", &hours) && hours == 2);

        CHECK(CFEqual(kCFURLContentModificationDateKey, (__bridge CFStringRef)NSURLContentModificationDateKey) && CFEqual(kCFPlugInFactoriesKey, CFSTR("CFPlugInFactories")));
        CHECK(((__bridge NSNumber *)kCFNumberPositiveInfinity).doubleValue > 1e308 && ((__bridge NSNumber *)kCFNumberNaN).doubleValue != ((__bridge NSNumber *)kCFNumberNaN).doubleValue);
        CFErrorRef error = CFErrorCreateWithUserInfoKeysAndValues(NULL, CFSTR("d"), 3, (const void *[]){kCFErrorLocalizedRecoverySuggestionKey}, (const void *[]){a}, 1);
        CHECK(CFEqual(CFErrorCopyRecoverySuggestion(error), a) && [((__bridge NSError *)error).localizedRecoverySuggestion isEqualToString:@"a"]);

        CFAllocatorRef counting = CFAllocatorCreate(NULL, &(struct allocator){.allocate = count_allocate, .deallocate = count_free});
        CFAllocatorSetDefault(counting);
        CHECK(CFAllocatorGetDefault() == counting);
        void *memory = CFAllocatorAllocate(NULL, 10, 0);
        CHECK(memory && allocated == 1);
        CFAllocatorDeallocate(NULL, memory);
        CHECK(!allocated);
        CFAllocatorSetDefault(kCFAllocatorSystemDefault);

        CHECK(CFGetTypeID(CFBundleGetMainBundle()) == CFBundleGetTypeID() && CFBundleIsExecutableLoaded(CFBundleGetMainBundle()));
        CHECK(CFBundleIsArchitectureLoadable(0x01000007) && !CFBundleIsArchitectureLoadable(0x0100000c) && !CFPreferencesAppValueIsForced(a, NULL));
        int info = 5;
        CFRunLoopTimerContext context = {.info = &info}, got;
        CFRunLoopTimerRef timer = CFRunLoopTimerCreate(NULL, CFAbsoluteTimeGetCurrent() + 100, 0, 0, 7, on_timer, &context);
        CFRunLoopTimerGetContext(timer, &got);
        CHECK(got.info == &info && CFRunLoopTimerGetOrder(timer) == 7 && CFGetTypeID(timer) == CFRunLoopTimerGetTypeID());
        CFRunLoopAddTimer(CFRunLoopGetCurrent(), timer, CFSTR("mine"));
        CHECK([(__bridge NSArray *)CFRunLoopCopyAllModes(CFRunLoopGetCurrent()) containsObject:@"mine"] && CFGetTypeID(CFRunLoopGetMain()) == CFRunLoopGetTypeID());
    }
    puts("corefoundation_families ok");
    return 0;
}
