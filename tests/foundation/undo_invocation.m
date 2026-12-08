#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %d: %s\n", __LINE__, #__VA_ARGS__); exit(1); } } while (0)

@interface Model : NSObject
@property (strong) NSUndoManager *undoManager;
@property (copy) NSString *name;
@property long count;
@property double gain;
- (void)applyName:(NSString *)name count:(long)count gain:(double)gain;
@end

@implementation Model
- (void)applyName:(NSString *)name count:(long)count gain:(double)gain {
    [(Model *)[self.undoManager prepareWithInvocationTarget:self] applyName:self.name count:self.count gain:self.gain];
    self.name = name;
    self.count = count;
    self.gain = gain;
}
@end

int main(void) {
    @autoreleasepool {
        NSUndoManager *undo = [NSUndoManager new];
        undo.groupsByEvent = NO;
        Model *model = [Model new];
        model.undoManager = undo;
        model.name = [NSString stringWithFormat:@"%@ %d", @"initial", 1];
        model.count = 42;
        model.gain = 2.5;
        [undo beginUndoGrouping];
        [model applyName:@"updated" count:99 gain:4.5];
        [undo endUndoGrouping];
        CHECK(model.count == 99 && model.gain == 4.5 && undo.canUndo);
        [undo undo];
        CHECK([model.name isEqualToString:@"initial 1"] && model.count == 42 && model.gain == 2.5 && undo.canRedo);
        [undo redo];
        CHECK([model.name isEqualToString:@"updated"] && model.count == 99 && model.gain == 4.5);
        [undo removeAllActionsWithTarget:model];
        CHECK(!undo.canUndo && !undo.canRedo);

        [undo beginUndoGrouping];
        [model applyName:@"removed while open" count:17 gain:4.5];
        [undo removeAllActionsWithTarget:model];
        [undo endUndoGrouping];
        CHECK(!undo.canUndo);

        @autoreleasepool {
            [undo beginUndoGrouping];
            [model applyName:@"deallocated" count:1 gain:1];
            [undo endUndoGrouping];
        }
        __weak Model *observed = model;
        model = nil;
        CHECK(!observed);
        [undo undo];   // No stale receiver is messaged.
        puts("undo invocation and redo ok");
    }
    return 0;
}
