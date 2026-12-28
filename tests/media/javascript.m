// JavaScriptCore without an engine: values keep what they are given and
// convert as in JavaScript, and scripts fail with an exception that says why.
#import <JavaScriptCore/JavaScriptCore.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

int main(void) {
    @autoreleasepool {
        JSContext *js = [JSContext new];
        js[@"answer"] = @42;
        js[@"api"] = @{@"names" : @[ @"a", @"b" ], @"on" : @YES};
        CHECK(js[@"answer"].isNumber && js[@"answer"].toInt32 == 42 && [js[@"answer"].toString isEqual:@"42"]);
        CHECK(js[@"nothing"].isUndefined && [js[@"nothing"].toString isEqual:@"undefined"] && !js[@"nothing"].toBool);
        CHECK([[js[@"api"][@"names"] toArray] isEqual:(@[ @"a", @"b" ])] && [js[@"api"][@"names"].toString isEqual:@"a,b"]);
        CHECK(js[@"api"][@"on"].isBoolean && [js[@"api"][@"on"].toString isEqual:@"true"] && js.globalObject.isObject);

        JSValue *object = [JSValue valueWithNewObjectInContext:js], *list = [JSValue valueWithNewArrayInContext:js];
        object[@"list"] = list;
        list[1] = @"second";
        CHECK(list[0].isUndefined && [[object toDictionary] isEqual:(@{@"list" : @[ NSNull.null, @"second" ]})]);
        CHECK([object hasProperty:@"list"] && [object deleteProperty:@"list"] && ![object hasProperty:@"list"]);
        CHECK([JSValue valueWithObject:@" 1.5 " inContext:js].toDouble == 1.5 && isnan([JSValue valueWithObject:@"x" inContext:js].toDouble));
        CHECK([JSValue valueWithDouble:4294967297.0 inContext:js].toInt32 == 1 && [JSValue valueWithDouble:-1 inContext:js].toUInt32 == 0xffffffffu);
        CHECK([[JSValue valueWithObject:@"7" inContext:js] isEqualWithTypeCoercionToObject:@7] && [JSValue valueWithNullInContext:js].isNull);

        CHECK([js evaluateScript:@"1 + 1"].isUndefined && [js.exception.toString hasPrefix:@"Error: bitten has no JavaScript engine"]);
        js.exception = nil;
        __block int told = 0;
        js.exceptionHandler = ^(JSContext *context, JSValue *exception) { told += [exception[@"message"].toString containsString:@"engine"]; };
        CHECK([js evaluateScript:@"f()" withSourceURL:nil].isUndefined && [js[@"Promise"] constructWithArguments:@[]].isUndefined);
        CHECK(told == 2 && !js.exception);
        printf("ok\n");
    }
    return 0;
}
