// CoreML's arrays and values, and models that cannot be loaded.
#import <CoreML/CoreML.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

int main(void) {
    @autoreleasepool {
        NSError *error = nil;
        MLMultiArray *a = [[MLMultiArray alloc] initWithShape:@[@2, @3, @4] dataType:MLMultiArrayDataTypeFloat32 error:&error];
        CHECK(a.count == 24 && [a.strides isEqual:@[@12, @4, @1]] && !error);
        a[@[@1, @2, @3]] = @1.5;
        a[1] = @-2;
        CHECK(((float *)a.dataPointer)[23] == 1.5f && [a[23] isEqual:@1.5] && [a[@[@0, @0, @1]] isEqual:@-2] && [a[0] isEqual:@0]);
        // columns first, in the program's own memory
        __block BOOL freed = NO;
        static int32_t mine[] = {1, 2, 3, 4, 5, 6};
        @autoreleasepool {
            MLMultiArray *b = [[MLMultiArray alloc] initWithDataPointer:mine shape:@[@2, @3] dataType:MLMultiArrayDataTypeInt32 strides:@[@1, @2]
                                                            deallocator:^(void *p) { freed = p == mine; } error:&error];
            CHECK([b[1] isEqual:@3] && [b[@[@1, @0]] isEqual:@2] && [b[5] isEqual:@6]);
            __block NSInteger size = 0;
            [b getBytesWithHandler:^(const void *p, NSInteger n) { size = p == mine ? n : -1; }];
            CHECK(size == 24);
            BOOL threw = NO;
            @try { (void)b[6]; } @catch (NSException *e) { threw = [e.name isEqual:NSRangeException]; }
            CHECK(threw);
        }
        CHECK(freed);
        MLMultiArray *half = [[MLMultiArray alloc] initWithShape:@[@1] dataType:MLMultiArrayDataTypeFloat16 error:NULL];
        half[0] = @0.5;
        CHECK(*(uint16_t *)half.dataPointer == 0x3800 && [half[0] isEqual:@0.5]);
        CHECK(![[MLMultiArray alloc] initWithShape:@[] dataType:MLMultiArrayDataTypeDouble error:&error] && error);
        CHECK(![[MLMultiArray alloc] initWithShape:@[@-1] dataType:MLMultiArrayDataTypeDouble error:&error]);

        MLFeatureValue *v = [MLFeatureValue featureValueWithMultiArray:a];
        CHECK(v.type == MLFeatureTypeMultiArray && v.multiArrayValue == a && v.int64Value == 0 && v.stringValue.length == 0 && !v.undefined);
        CHECK([[MLFeatureValue featureValueWithInt64:4] isEqual:[MLFeatureValue featureValueWithInt64:4]] &&
              ![[MLFeatureValue featureValueWithInt64:4] isEqual:[MLFeatureValue featureValueWithDouble:4]]);
        CHECK([MLFeatureValue undefinedFeatureValueWithType:MLFeatureTypeString].undefined);
        CHECK([[MLFeatureValue featureValueWithDictionary:@{@"a": @1} error:NULL].dictionaryValue[@"a"] isEqual:@1]);
        CHECK(![MLFeatureValue featureValueWithDictionary:(id)@{@"a": @"b"} error:&error]);

        error = nil;
        NSURL *url = [NSURL fileURLWithPath:@"/tmp/x.mlmodelc"];
        CHECK(![MLModel modelWithContentsOfURL:url error:&error] && [error.domain isEqual:MLModelErrorDomain]);
        CHECK(MLModel.availableComputeDevices.count == 1 && [MLModel.availableComputeDevices[0] isKindOfClass:[MLCPUComputeDevice class]]);
        __block NSError *later = nil;
        [MLComputePlan loadContentsOfURL:url configuration:[MLModelConfiguration new] completionHandler:^(MLComputePlan *p, NSError *e) { later = p ? nil : e; }];
        for (int i = 0; i < 500 && !later; i++) [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
        CHECK(later && [MLModelConfiguration new].computeUnits == MLComputeUnitsAll);
        puts("model values ok");
    }
    return 0;
}
