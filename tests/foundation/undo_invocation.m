// NSUndoManager invocation recording (prepareWithInvocationTarget:) and
// NSInvocation argument/target retention lifecycle without retain cycles.
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

@interface UndoModel : NSObject
@property (strong) NSUndoManager *undoManager;
@property (copy) NSString *name;
@property long count;
@property double gain;
@property NSRect bounds;
- (void)applyName:(NSString *)name count:(long)count gain:(double)gain;
- (BOOL)applyBounds:(NSRect)bounds;
- (void)consumeObject:(id)obj;
@end

@implementation UndoModel
- (void)applyName:(NSString *)name count:(long)count gain:(double)gain {
    [(UndoModel *)[self.undoManager prepareWithInvocationTarget:self]
        applyName:self.name count:self.count gain:self.gain];
    self.name = name;
    self.count = count;
    self.gain = gain;
}
- (BOOL)applyBounds:(NSRect)bounds {
    [(UndoModel *)[self.undoManager prepareWithInvocationTarget:self] applyBounds:self.bounds];
    self.bounds = bounds;
    return YES;
}
- (void)consumeObject:(id)obj { (void)obj; }
@end

int main(void) {
    @autoreleasepool {
        // 1. Verify NSInvocation does NOT retain target/arguments unless retainArguments is called,
        // and releases replaced/cleared slots immediately when retainArguments IS active.
        NSMethodSignature *sig = [UndoModel instanceMethodSignatureForSelector:@selector(consumeObject:)];
        __weak NSObject *weakTarget = nil;
        __weak NSObject *weakArg1 = nil;
        __weak NSObject *weakArg2 = nil;
        @autoreleasepool {
            NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
            inv.selector = @selector(consumeObject:);
            CHECK(!inv.argumentsRetained);
            @autoreleasepool {
                NSObject *t = [NSObject new];
                NSObject *a = [NSObject new];
                weakTarget = t;
                weakArg1 = a;
                inv.target = t;
                [inv setArgument:&a atIndex:2];
            }
            // Without retainArguments, neither target nor argument was retained.
            CHECK(weakTarget == nil && weakArg1 == nil);

            @autoreleasepool {
                NSObject *t = [NSObject new];
                NSObject *a1 = [NSObject new];
                weakTarget = t;
                weakArg1 = a1;
                inv.target = t;
                [inv setArgument:&a1 atIndex:2];
                [inv retainArguments];
                CHECK(inv.argumentsRetained);
            }
            // With retainArguments, both target and argument stay alive.
            CHECK(weakTarget != nil && weakArg1 != nil);

            // Clearing target immediately releases it (no stale retention).
            inv.target = nil;
            CHECK(weakTarget == nil);
            CHECK(weakArg1 != nil);

            // Replacing argument 2 releases a1 and retains a2.
            @autoreleasepool {
                NSObject *a2 = [NSObject new];
                weakArg2 = a2;
                [inv setArgument:&a2 atIndex:2];
            }
            CHECK(weakArg1 == nil && weakArg2 != nil);
        }
        // Deallocating inv releases a2.
        CHECK(weakArg2 == nil);

        // 2. NSUndoManager prepareWithInvocationTarget: undo/redo with objects, scalars, structs.
        NSUndoManager *undo = [NSUndoManager new];
        undo.groupsByEvent = NO;
        UndoModel *model = [UndoModel new];
        model.undoManager = undo;
        model.name = [NSString stringWithFormat:@"%@ %d", @"initial", 1];
        model.count = 42;
        model.gain = 2.5;
        model.bounds = NSMakeRect(1, 2, 3, 4);

        [undo beginUndoGrouping];
        [model applyName:@"updated" count:99 gain:4.5];
        [undo endUndoGrouping];
        CHECK(model.count == 99 && model.gain == 4.5 && undo.canUndo);

        [undo undo];
        CHECK([model.name isEqualToString:@"initial 1"] && model.count == 42 && model.gain == 2.5 && undo.canRedo);

        [undo redo];
        CHECK([model.name isEqualToString:@"updated"] && model.count == 99 && model.gain == 4.5);

        // 3. Non-void returning method and struct argument via prepareWithInvocationTarget:.
        [undo beginUndoGrouping];
        CHECK([model applyBounds:NSMakeRect(10, 20, 30, 40)] == YES);
        [undo endUndoGrouping];
        CHECK(NSEqualRects(model.bounds, NSMakeRect(10, 20, 30, 40)));
        [undo undo];
        CHECK(NSEqualRects(model.bounds, NSMakeRect(1, 2, 3, 4)));
        [undo redo];
        CHECK(NSEqualRects(model.bounds, NSMakeRect(10, 20, 30, 40)));

        // 4. NSObject method (KVC -setValue:forKey:) must forward through the NSProxy undo proxy.
        [undo beginUndoGrouping];
        [[undo prepareWithInvocationTarget:model] setValue:@"before-kvc" forKey:@"name"];
        model.name = @"after-kvc";
        [undo endUndoGrouping];
        CHECK([model.name isEqualToString:@"after-kvc"]);
        [undo undo];
        CHECK([model.name isEqualToString:@"before-kvc"]);

        // 5. prepareWithInvocationTarget:nil is a safe no-op.
        [(UndoModel *)[undo prepareWithInvocationTarget:nil] applyName:@"ignored" count:0 gain:0];

        // 6. removeAllActionsWithTarget: clears closed and open groups.
        [undo removeAllActionsWithTarget:model];
        CHECK(!undo.canUndo && !undo.canRedo);

        [undo beginUndoGrouping];
        [model applyName:@"removed while open" count:17 gain:4.5];
        [undo removeAllActionsWithTarget:model];
        [undo endUndoGrouping];
        CHECK(!undo.canUndo);

        // 7. No retain cycle: model owns undo, undo records invocation for model,
        // dropping model deallocates it cleanly and undo ignores dead target.
        @autoreleasepool {
            [undo beginUndoGrouping];
            [model applyName:@"deallocated" count:1 gain:1];
            [undo endUndoGrouping];
        }
        __weak UndoModel *observed = model;
        model = nil;
        CHECK(observed == nil);
        [undo undo];

        puts("undo invocation and redo ok");
    }
    return 0;
}
